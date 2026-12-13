import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:fladder/jt/memory/jt_image_request.dart';
import 'package:fladder/jt/memory/jt_memory_budget.dart';

void main() {
  group('jtClassifyMemory', () {
    test('TCL 55P7L (MemTotal 1807408 kB) is laag', () {
      expect(jtClassifyMemory(totalMemBytes: 1807408 * 1024), JtMemoryClass.low);
    });

    test('2 GB-toestel (1,95 GiB gemeld) is laag', () {
      expect(jtClassifyMemory(totalMemBytes: 1950 << 20), JtMemoryClass.low);
    });

    test('grens 2,25 GiB valt nog in laag, daarboven normaal', () {
      expect(jtClassifyMemory(totalMemBytes: jtLowRamTotalMemBytes), JtMemoryClass.low);
      expect(jtClassifyMemory(totalMemBytes: jtLowRamTotalMemBytes + 1), JtMemoryClass.normal);
    });

    test('3 GB-toestel is normaal', () {
      expect(jtClassifyMemory(totalMemBytes: 2800 << 20), JtMemoryClass.normal);
    });

    test('isLowRamDevice wint altijd', () {
      expect(jtClassifyMemory(totalMemBytes: 4096 << 20, lowRamDevice: true), JtMemoryClass.low);
    });

    test('onbekend of ongeldig geheugen blijft normaal', () {
      expect(jtClassifyMemory(), JtMemoryClass.normal);
      expect(jtClassifyMemory(totalMemBytes: 0), JtMemoryClass.normal);
      expect(jtClassifyMemory(totalMemBytes: -1), JtMemoryClass.normal);
    });
  });

  group('JtMemoryBudget', () {
    test('laag begrenst beeldcache op 20 MiB / 100 en Skia op 24 MiB (WP3.12)', () {
      final budget = JtMemoryBudget.forClass(JtMemoryClass.low);
      expect(budget.imageCacheBytes, 20 * 1024 * 1024);
      expect(budget.imageCacheCount, 100);
      expect(budget.skiaResourceCacheBytes, 24 * 1024 * 1024);
    });

    test('normaal laat de Flutter-standaard staan', () {
      final budget = JtMemoryBudget.forClass(JtMemoryClass.normal);
      expect(budget.imageCacheBytes, isNull);
      expect(budget.imageCacheCount, isNull);
      expect(budget.skiaResourceCacheBytes, isNull);
    });

    test('laag past onder de Flutter-standaard (100 MiB / 1000)', () {
      expect(JtMemoryBudget.low.imageCacheBytes!, lessThan(100 << 20));
      expect(JtMemoryBudget.low.imageCacheCount!, lessThan(1000));
    });
  });

  group('jtCapImageRequest', () {
    const upstreamBackdrop = Size(2000, 2000);
    const upstreamThumb = Size(1200, 1200);
    const upstreamPrimary = Size(600, 600);

    test('buiten leanBack (web, Windows, telefoon) niets gewijzigd', () {
      final sizes = jtCapImageRequest(
        leanBack: false,
        backDrop: upstreamBackdrop,
        thumb: upstreamThumb,
        primary: const Size(2000, 2000),
      );
      expect(sizes.backDrop, upstreamBackdrop);
      expect(sizes.thumb, upstreamThumb);
      expect(sizes.primary, const Size(2000, 2000));
    });

    test('leanBack: backdrop 2000x2000 wordt 1280x720, thumb 1200x720', () {
      final sizes = jtCapImageRequest(
        leanBack: true,
        backDrop: upstreamBackdrop,
        thumb: upstreamThumb,
        primary: upstreamPrimary,
      );
      expect(sizes.backDrop, const Size(1280, 720));
      expect(sizes.thumb, const Size(1200, 720));
      expect(sizes.primary, upstreamPrimary);
    });

    test('leanBack: seizoensposter 2000x2000 wordt 600x600', () {
      final sizes = jtCapImageRequest(
        leanBack: true,
        backDrop: upstreamBackdrop,
        thumb: upstreamThumb,
        primary: const Size(2000, 2000),
      );
      expect(sizes.primary, const Size(600, 600));
    });

    test('leanBack vergroot nooit een kleinere aanvraag', () {
      final sizes = jtCapImageRequest(
        leanBack: true,
        backDrop: const Size(800, 450),
        thumb: const Size(400, 400),
        primary: const Size(300, 300),
      );
      expect(sizes.backDrop, const Size(800, 450));
      expect(sizes.thumb, const Size(400, 400));
      expect(sizes.primary, const Size(300, 300));
    });

    test('aangevraagde hoogte blijft boven de decodeerhoogte van FladderImage (520)', () {
      expect(jtLeanBackBackdropMax.height, greaterThanOrEqualTo(520));
      expect(jtLeanBackThumbMax.height, greaterThanOrEqualTo(520));
      // fill 600x600 levert voor een 2:3-poster 600x900.
      expect(jtLeanBackPrimaryMax.width * 1.5, greaterThanOrEqualTo(520));
    });
  });

  group('JtImageRequestSizes.keyTag', () {
    test('leeg als er niets wijzigt', () {
      expect(JtImageRequestSizes.keyTag(const Size(600, 600), const Size(600, 600)), '');
    });

    test('nieuwe sleutel bij een kleinere aanvraag', () {
      expect(JtImageRequestSizes.keyTag(const Size(2000, 2000), const Size(1280, 720)), '_jt1280x720');
    });
  });

  group('geheugenschatting (RGBA, 4 bytes per pixel)', () {
    int rgba(int w, int h) => w * h * 4;

    test('backdrop-decode in een tv-rij: origineel 3840x2160 vs 924x520', () {
      expect(rgba(3840, 2160), 33177600); // ~31,6 MiB als het volledig gedecodeerd wordt
      expect(rgba(924, 520), 1921920); // ~1,8 MiB na ResizeImage(height: 520)
    });
  });
}
