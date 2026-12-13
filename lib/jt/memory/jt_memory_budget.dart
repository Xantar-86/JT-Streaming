import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import 'package:fladder/jt/memory/jt_memory_monitor.dart';

/// Geheugenklasse van het toestel (WP3.10). Toestellen met 2 GB RAM of minder
/// (de TCL 55P7L meldt 1,8 GB, de Mi Box S 2 GB) of met
/// `ActivityManager.isLowRamDevice()` vallen in [low].
enum JtMemoryClass { low, normal }

/// Grens voor [JtMemoryClass.low]: een "2 GB"-toestel meldt na aftrek van de
/// kernel- en GPU-reservaties tussen 1,7 en 1,95 GiB, een "3 GB"-toestel ruim
/// boven 2,5 GiB. 2,25 GiB scheidt die twee.
const int jtLowRamTotalMemBytes = 2304 << 20;

JtMemoryClass jtClassifyMemory({int? totalMemBytes, bool lowRamDevice = false}) {
  if (lowRamDevice) return JtMemoryClass.low;
  if (totalMemBytes != null && totalMemBytes > 0 && totalMemBytes <= jtLowRamTotalMemBytes) {
    return JtMemoryClass.low;
  }
  return JtMemoryClass.normal;
}

/// Plafonds per geheugenklasse. `null` = standaard van Flutter laten staan.
class JtMemoryBudget {
  /// Maximum aan gedecodeerde beelden in [ImageCache] dat niet op het scherm staat.
  final int? imageCacheBytes;
  final int? imageCacheCount;

  /// Plafond van de Skia-resourcecache (GPU-texturen, offscreen lagen). Standaard
  /// rekent de engine breedte x hoogte x 4 x 12 (1080p: ~95 MiB, 4K: ~380 MiB).
  final int? skiaResourceCacheBytes;

  const JtMemoryBudget({this.imageCacheBytes, this.imageCacheCount, this.skiaResourceCacheBytes});

  /// WP3.12: 48 MiB / 200 / 48 MiB (jt.6.14) was op de TCL nog te ruim. De
  /// beeldcache telt gedecodeerde pixels; op de GPU kost elk beeld daar met
  /// afronding naar machten van 2 en mipmaps 1,7 tot 4 keer meer.
  static const JtMemoryBudget low = JtMemoryBudget(
    imageCacheBytes: 20 << 20,
    imageCacheCount: 100,
    skiaResourceCacheBytes: 24 << 20,
  );

  /// Ongewijzigd: Flutter-standaard 100 MiB / 1000 beelden, Skia volgens de engine.
  static const JtMemoryBudget normal = JtMemoryBudget();

  static JtMemoryBudget forClass(JtMemoryClass memoryClass) => switch (memoryClass) {
        JtMemoryClass.low => low,
        JtMemoryClass.normal => normal,
      };
}

const MethodChannel _jtMemoryChannel = MethodChannel('be.jt.streaming/memory');

/// Klasse die [jtApplyMemoryBudget] bij de start bepaalde; `null` buiten Android of
/// als het kanaal faalde (WP3.11 gebruikt dit voor de paginaovergangen).
JtMemoryClass? jtDeviceMemoryClass;

/// Leest op Android het RAM van het toestel en begrenst daarna de beeldcache en de
/// Skia-cache. Op web, Windows en andere platformen gebeurt er niets: daar blijft
/// het gedrag van vóór WP3.10.
Future<JtMemoryClass?> jtApplyMemoryBudget() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
  int? totalMem;
  bool lowRam = false;
  try {
    final info = await _jtMemoryChannel.invokeMapMethod<String, Object?>('memoryInfo');
    totalMem = (info?['totalMem'] as num?)?.toInt();
    lowRam = info?['lowRamDevice'] == true;
  } on PlatformException catch (e) {
    debugPrint('JT-geheugen: memoryInfo mislukt: $e');
    return null;
  } on MissingPluginException catch (e) {
    debugPrint('JT-geheugen: geheugenkanaal ontbreekt: $e');
    return null;
  }

  final memoryClass = jtClassifyMemory(totalMemBytes: totalMem, lowRamDevice: lowRam);
  jtDeviceMemoryClass = memoryClass;
  final budget = JtMemoryBudget.forClass(memoryClass);
  final imageCache = PaintingBinding.instance.imageCache;
  if (budget.imageCacheBytes != null) imageCache.maximumSizeBytes = budget.imageCacheBytes!;
  if (budget.imageCacheCount != null) imageCache.maximumSize = budget.imageCacheCount!;
  if (budget.skiaResourceCacheBytes != null) {
    try {
      await SystemChannels.skia.invokeMethod<void>('Skia.setResourceCacheMaxBytes', budget.skiaResourceCacheBytes);
    } catch (e) {
      debugPrint('JT-geheugen: Skia-cache begrenzen mislukt: $e');
    }
  }
  debugPrint('JT-geheugen: totalMem=$totalMem lowRam=$lowRam klasse=${memoryClass.name} '
      'imageCache=${imageCache.maximumSizeBytes >> 20} MiB/${imageCache.maximumSize} '
      'skia=${budget.skiaResourceCacheBytes == null ? 'engine' : '${budget.skiaResourceCacheBytes! >> 20} MiB'}');
  if (memoryClass == JtMemoryClass.low) {
    JtMemoryMonitor.start(budget); // WP3.12: logregel elke 10 s en bij elke routewissel
    unawaited(JtMemoryMonitor.log('start'));
  }
  return memoryClass;
}
