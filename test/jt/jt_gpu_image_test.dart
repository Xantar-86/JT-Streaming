import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fladder/jt/memory/jt_gpu_image.dart';
import 'package:fladder/jt/memory/jt_memory_budget.dart';
import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/settings/arguments_model.dart';
import 'package:fladder/providers/arguments_provider.dart';
import 'package:fladder/util/fladder_image.dart';

const int _mib = 1 << 20;

void main() {
  group('jtNextPow2 / jtEstimatedGpuBytes', () {
    test('machten van 2', () {
      expect(jtNextPow2(0), 1);
      expect(jtNextPow2(1), 1);
      expect(jtNextPow2(256), 256);
      expect(jtNextPow2(257), 512);
      expect(jtNextPow2(347), 512);
      expect(jtNextPow2(520), 1024);
    });

    test('poster 347x520 = 512x1024 met mipmaps = 2,67 MiB (IMGSRV-melding TCL)', () {
      expect(jtEstimatedGpuBytes(347, 520), 512 * 1024 * 4 * 4 ~/ 3);
      expect(jtEstimatedGpuBytes(347, 520) / _mib, closeTo(2.67, 0.01));
      expect(jtEstimatedGpuBytes(347, 520, mipmaps: false), 2 * _mib);
    });
  });

  group('jtFitToHeight (= ResizeImage fit, alleen hoogte)', () {
    test('verkleint met behoud van verhouding', () {
      expect(jtFitToHeight(1000, 1500, 520), (346, 520));
      expect(jtFitToHeight(1280, 720, 520), (924, 520));
    });

    test('vergroot nooit', () {
      expect(jtFitToHeight(300, 450, 520), (300, 450));
    });
  });

  group('jtGpuFriendlySize', () {
    test('poster 347x520 → 256x383 (512x1024 → 256x512, 4x minder)', () {
      final (w, h) = jtGpuFriendlySize(347, 520);
      expect((w, h), (256, 383));
      expect(jtEstimatedGpuBytes(w, h, mipmaps: false) * 4, jtEstimatedGpuBytes(347, 520, mipmaps: false));
    });

    test('16:9 924x520 → 909x512 (1024x1024 → 1024x512, 2x minder)', () {
      final (w, h) = jtGpuFriendlySize(924, 520);
      expect((w, h), (909, 512));
      expect(jtEstimatedGpuBytes(w, h, mipmaps: false) * 2, jtEstimatedGpuBytes(924, 520, mipmaps: false));
    });

    test('vierkant 520x520 → 512x512 (4x minder)', () {
      expect(jtGpuFriendlySize(520, 520), (512, 512));
    });

    test('al een macht van 2: ongewijzigd', () {
      expect(jtGpuFriendlySize(512, 512), (512, 512));
      expect(jtGpuFriendlySize(256, 383), (256, 383));
    });

    test('nooit kleiner dan minScale (0,7)', () {
      // 1000 → 512 zou 0,51 zijn, 380 → 256 0,67: geen van beide toegestaan.
      expect(jtGpuFriendlySize(1000, 380), (1000, 380));
      // 300 → 256 = 0,85 mag wel (1024x512 → 1024x256).
      expect(jtGpuFriendlySize(1000, 300), (853, 256));
      for (final (w, h) in [(347, 520), (924, 520), (600, 900), (700, 400), (1100, 619)]) {
        final (nw, nh) = jtGpuFriendlySize(w, h);
        expect(nw / w, greaterThanOrEqualTo(jtGpuMinScale - 0.01), reason: '$w x $h');
        expect(nh / h, greaterThanOrEqualTo(jtGpuMinScale - 0.01), reason: '$w x $h');
        expect(jtEstimatedGpuBytes(nw, nh), lessThanOrEqualTo(jtEstimatedGpuBytes(w, h)));
      }
    });

    test('kleine of ongeldige maten blijven staan', () {
      expect(jtGpuFriendlySize(1, 1), (1, 1));
      expect(jtGpuFriendlySize(0, 10), (0, 10));
    });
  });

  group('beslissingen per klasse', () {
    test('low: GPU-vriendelijk decoderen, beelden loslaten, 16 vergelijkbare, hoofdstukken 256 px', () {
      expect(jtUseGpuFriendlyDecode(JtMemoryClass.low), isTrue);
      expect(jtReleaseImagesOffstage(JtMemoryClass.low), isTrue);
      expect(jtSimilarItemsLimit(JtMemoryClass.low), 16);
      expect(jtChapterImageDecodeHeight(JtMemoryClass.low), 256);
    });

    test('normal en onbekend (web, Windows, iOS): upstream ongewijzigd', () {
      for (final c in [JtMemoryClass.normal, null]) {
        expect(jtUseGpuFriendlyDecode(c), isFalse);
        expect(jtReleaseImagesOffstage(c), isFalse);
        expect(jtSimilarItemsLimit(c), 50);
        expect(jtChapterImageDecodeHeight(c), isNull);
      }
    });

    test('provider: low = JtGpuFriendlyResizeImage, anders ResizeImage(fit, 520)', () {
      const base = AssetImage('x.png');
      expect(jtLeanBackImageProvider(base, 520, JtMemoryClass.low), isA<JtGpuFriendlyResizeImage>());
      final upstream = jtLeanBackImageProvider(base, 520, JtMemoryClass.normal) as ResizeImage;
      expect(upstream.height, 520);
      expect(upstream.width, isNull);
      expect(upstream.policy, ResizeImagePolicy.fit);
      expect(jtLeanBackImageProvider(base, 520, null), isA<ResizeImage>());
    });
  });

  group('echte decode', () {
    late Directory dir;
    late File poster;
    var fileIndex = 0;

    setUpAll(() => dir = Directory.systemTemp.createTempSync('jt_gpu_image_test'));

    tearDownAll(() => dir.deleteSync(recursive: true));

    Future<void> writePng(int w, int h) async {
      poster = File('${dir.path}${Platform.pathSeparator}beeld${fileIndex++}.png');
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = Colors.teal);
      final image = await recorder.endRecording().toImage(w, h);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      poster.writeAsBytesSync(png!.buffer.asUint8List(), flush: true);
    }

    Future<ui.Image> resolve(ImageProvider provider) {
      final completer = Completer<ui.Image>();
      provider.resolve(ImageConfiguration.empty).addListener(ImageStreamListener(
            (info, _) => completer.complete(info.image),
            onError: (e, s) => completer.completeError(e, s),
          ));
      return completer.future;
    }

    testWidgets('poster 1000x1500: upstream 346x520, low 256x384', (tester) async {
      await tester.runAsync(() async {
        await writePng(1000, 1500);
        final upstream = await resolve(jtLeanBackImageProvider(FileImage(poster), 520, JtMemoryClass.normal));
        expect((upstream.width, upstream.height), (346, 520));
        PaintingBinding.instance.imageCache.clear();
        final low = await resolve(jtLeanBackImageProvider(FileImage(poster), 520, JtMemoryClass.low));
        expect((low.width, low.height), (256, 384));
        PaintingBinding.instance.imageCache.clear();
      });
    });

    testWidgets('backdrop 1280x720: upstream 924x520, low 909x512', (tester) async {
      await tester.runAsync(() async {
        await writePng(1280, 720);
        final upstream = await resolve(jtLeanBackImageProvider(FileImage(poster), 520, JtMemoryClass.normal));
        expect((upstream.width, upstream.height), (924, 520));
        PaintingBinding.instance.imageCache.clear();
        final low = await resolve(jtLeanBackImageProvider(FileImage(poster), 520, JtMemoryClass.low));
        expect((low.width, low.height), (909, 512));
        PaintingBinding.instance.imageCache.clear();
      });
    });

    test('cachesleutel verschilt van upstream ResizeImage', () async {
      poster = File('${dir.path}${Platform.pathSeparator}sleutel.png');
      final a = JtGpuFriendlyResizeImage(FileImage(poster), maxHeight: 520);
      final b = JtGpuFriendlyResizeImage(FileImage(poster), maxHeight: 520);
      expect(a, b);
      final keyA = await a.obtainKey(ImageConfiguration.empty);
      final keyB = await b.obtainKey(ImageConfiguration.empty);
      expect(keyA, keyB);
      final upstreamKey = await ResizeImage(FileImage(poster), policy: ResizeImagePolicy.fit, height: 520)
          .obtainKey(ImageConfiguration.empty);
      expect((keyA as Object) == upstreamKey, isFalse);
    });
  });

  group('FladderImage onder een andere pagina (TickerMode uit)', () {
    tearDown(() => jtDeviceMemoryClass = null);

    Widget harness({required bool tickerEnabled}) => ProviderScope(
          overrides: [
            argumentsStateProvider.overrideWith((ref) => ArgumentsModel(leanBackMode: true)),
          ],
          child: MaterialApp(
            home: TickerMode(
              enabled: tickerEnabled,
              child: SizedBox(
                width: 200,
                height: 300,
                child: FladderImage(
                  image: ImageData(path: 'bestaat-niet.png', key: 'poster', hash: ''),
                  imageErrorBuilder: (context, error, stack) => const SizedBox(),
                ),
              ),
            ),
          ),
        );

    testWidgets('low: geen FadeInImage (beeld losgelaten) zolang TickerMode uit staat', (tester) async {
      jtDeviceMemoryClass = JtMemoryClass.low;
      await tester.pumpWidget(harness(tickerEnabled: false));
      expect(find.byType(FadeInImage), findsNothing);
      await tester.pumpWidget(harness(tickerEnabled: true));
      expect(find.byType(FadeInImage), findsOneWidget);
    });

    testWidgets('normal: beeld blijft staan zoals upstream', (tester) async {
      jtDeviceMemoryClass = JtMemoryClass.normal;
      await tester.pumpWidget(harness(tickerEnabled: false));
      expect(find.byType(FadeInImage), findsOneWidget);
    });

    testWidgets('low: echte navigatie — startpagina laat los na de overgang, krijgt beelden terug bij terug',
        (tester) async {
      jtDeviceMemoryClass = JtMemoryClass.low;
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          argumentsStateProvider.overrideWith((ref) => ArgumentsModel(leanBackMode: true)),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          home: Scaffold(
            body: SizedBox(
              width: 200,
              height: 300,
              child: FladderImage(
                image: ImageData(path: 'bestaat-niet.png', key: 'thuis', hash: ''),
                imageErrorBuilder: (context, error, stack) => const SizedBox(),
              ),
            ),
          ),
        ),
      ));
      expect(find.byType(FadeInImage), findsOneWidget);

      navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('detail'))));
      await tester.pumpAndSettle();
      expect(find.byType(FadeInImage, skipOffstage: false), findsNothing);

      navigatorKey.currentState!.pop();
      await tester.pump();
      expect(find.byType(FadeInImage, skipOffstage: false), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byType(FadeInImage), findsOneWidget);
    });
  });
}
