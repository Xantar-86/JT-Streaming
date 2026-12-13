import 'package:flutter/material.dart';

import 'package:flutter_test/flutter_test.dart';

import 'package:fladder/jt/memory/jt_memory_budget.dart';
import 'package:fladder/jt/memory/jt_render_budget.dart';
import 'package:fladder/widgets/media_query_scaler.dart';

void main() {
  group('jtScaledDevicePixelRatio (MediaQueryScaler)', () {
    test('TCL/Mi Box: 1920x1080 bij verhouding 2 en schaal 1,3 geeft 1,54', () {
      expect(jtScaledDevicePixelRatio(2.0, 1.3), closeTo(1.5385, 0.0001));
    });

    test('logische grootte x verhouding blijft de fysieke schermgrootte', () {
      const scale = 1.3;
      final dpr = jtScaledDevicePixelRatio(2.0, scale);
      expect(960 * scale * dpr, closeTo(1920, 0.001));
      expect(540 * scale * dpr, closeTo(1080, 0.001));
    });

    test('momentopname van een hele pagina: upstream 3245 px breed, nu schermbreed', () {
      const logicalWidth = 960 * 1.3;
      const logicalHeight = 540 * 1.3;
      expect((logicalWidth * 2.0 * 1.3).ceil(), 3245); // > 2048 → driver 4096x2048
      expect((logicalHeight * 2.0 * 1.3).ceil(), 1826);
      final dpr = jtScaledDevicePixelRatio(2.0, 1.3);
      expect((logicalWidth * dpr).round(), 1920);
      expect((logicalHeight * dpr).round(), 1080);
    });

    test('schaal 1 of ongeldige schaal laat de verhouding staan', () {
      expect(jtScaledDevicePixelRatio(2.0, 1.0), 2.0);
      expect(jtScaledDevicePixelRatio(2.0, 0), 2.0);
    });
  });

  group('jtAllowRouteSnapshots / jtPageTransitionsThemeFor', () {
    test('klasse low: geen momentopnames, zoom-overgang zonder snapshot op Android', () {
      expect(jtAllowRouteSnapshots(JtMemoryClass.low), isFalse);
      final theme = jtPageTransitionsThemeFor(JtMemoryClass.low);
      expect(theme, isNotNull);
      final android = theme!.builders[TargetPlatform.android];
      expect(android, isA<ZoomPageTransitionsBuilder>());
      expect((android as ZoomPageTransitionsBuilder).allowSnapshotting, isFalse);
    });

    test('klasse low: andere platformen houden de Flutter-standaard', () {
      final builders = jtPageTransitionsThemeFor(JtMemoryClass.low)!.builders;
      expect(builders[TargetPlatform.iOS], isA<CupertinoPageTransitionsBuilder>());
      expect(builders[TargetPlatform.macOS], isA<CupertinoPageTransitionsBuilder>());
      expect((builders[TargetPlatform.windows] as ZoomPageTransitionsBuilder).allowSnapshotting, isTrue);
      expect((builders[TargetPlatform.linux] as ZoomPageTransitionsBuilder).allowSnapshotting, isTrue);
    });

    test('klasse normal en onbekend (web, Windows, kanaal faalt): ongewijzigd', () {
      expect(jtAllowRouteSnapshots(JtMemoryClass.normal), isTrue);
      expect(jtAllowRouteSnapshots(null), isTrue);
      expect(jtPageTransitionsThemeFor(JtMemoryClass.normal), isNull);
      expect(jtPageTransitionsThemeFor(null), isNull);
    });

    test('ThemeData met null-overgangen = Flutter-standaard', () {
      expect(ThemeData(pageTransitionsTheme: jtPageTransitionsThemeFor(null)).pageTransitionsTheme,
          const PageTransitionsTheme());
    });
  });

  group('MediaQueryScaler', () {
    Future<MediaQueryData> pumpScaler(WidgetTester tester, {required bool enable}) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      late MediaQueryData data;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQueryScaler(enable: enable, child: child!),
          home: Builder(builder: (context) {
            data = MediaQuery.of(context);
            return const SizedBox.expand();
          }),
        ),
      );
      return data;
    }

    testWidgets('aan (leanBack): 1,3x groter opgelegd, verhouding past bij het scherm', (tester) async {
      final data = await pumpScaler(tester, enable: true);
      expect(data.size.width, closeTo(1248, 0.001));
      expect(data.size.height, closeTo(702, 0.001));
      expect(data.size.width * data.devicePixelRatio, closeTo(1920, 0.01));
      expect(data.size.height * data.devicePixelRatio, closeTo(1080, 0.01));
    });

    testWidgets('uit (web, Windows, telefoon): MediaQuery ongewijzigd', (tester) async {
      final data = await pumpScaler(tester, enable: false);
      expect(data.size, const Size(960, 540));
      expect(data.devicePixelRatio, 2.0);
    });
  });
}
