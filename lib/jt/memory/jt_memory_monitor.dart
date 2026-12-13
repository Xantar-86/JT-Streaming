import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:fladder/jt/memory/jt_memory_budget.dart';

// Meetbaarheid in klasse low (WP3.12): een logregel `JT-geheugen:` bij elke
// routewissel en elke 10 s.
//
// Op de TCL (PowerVR) telt `dumpsys meminfo` het grafisch geheugen niet mee
// (Graphics = 0). Flutter en Android bieden geen API om het werkelijke Skia- of
// GPU-gebruik te lezen; de bruikbare maat is daarom MemAvailable uit
// /proc/meminfo (wat het hele systeem nog heeft), naast de beeldcache van
// Flutter (gedecodeerde pixels, zonder afronding en mipmaps) en de native heap.

const Duration jtMemoryLogInterval = Duration(seconds: 10);

/// Wachttijd na een routewissel voor de beeldcache geleegd wordt: de
/// zoomovergang duurt 300 ms, pas daarna zijn de beelden van de verborgen
/// pagina losgelaten.
const Duration jtRouteSettleDelay = Duration(milliseconds: 700);

const MethodChannel _jtMemoryChannel = MethodChannel('be.jt.streaming/memory');

/// `MemAvailable` in kB uit de inhoud van /proc/meminfo.
int? jtParseMemAvailableKb(String procMeminfo) => _parseKbField(procMeminfo, 'MemAvailable');

/// `VmRSS` in kB uit de inhoud van /proc/self/status.
int? jtParseVmRssKb(String procStatus) => _parseKbField(procStatus, 'VmRSS');

int? _parseKbField(String text, String field) {
  final match = RegExp('^$field:\\s+(\\d+)\\s*kB', multiLine: true).firstMatch(text);
  return match == null ? null : int.tryParse(match.group(1)!);
}

String _mib(int bytes) => (bytes / (1 << 20)).toStringAsFixed(1);

/// De logregel zelf (pure functie, getest). Ontbrekende waarden worden `?`.
String jtMemoryLogLine({
  required String reason,
  required int cacheCount,
  required int cacheBytes,
  required int liveCount,
  required int pendingCount,
  required int maxCount,
  required int maxBytes,
  int? skiaMaxBytes,
  int? memAvailableKb,
  int? vmRssKb,
  int? nativeHeapBytes,
  int? systemThresholdBytes,
}) {
  final memAvail = memAvailableKb == null ? '?' : '${memAvailableKb ~/ 1024} MB';
  final rss = vmRssKb == null ? '?' : '${vmRssKb ~/ 1024} MB';
  final native = nativeHeapBytes == null ? '?' : '${_mib(nativeHeapBytes)} MiB';
  final threshold = systemThresholdBytes == null ? '?' : '${systemThresholdBytes >> 20} MB';
  final skia = skiaMaxBytes == null ? 'engine' : '${skiaMaxBytes >> 20} MiB';
  return 'JT-geheugen: [$reason] MemAvailable=$memAvail (drempel $threshold) '
      'beeldcache=$cacheCount/$maxCount beelden ${_mib(cacheBytes)}/${maxBytes >> 20} MiB '
      'live=$liveCount wachtend=$pendingCount skiaMax=$skia rss=$rss nativeHeap=$native '
      'gpu=niet-leesbaar';
}

Future<String?> _readFile(String path) async {
  try {
    return await File(path).readAsString();
  } catch (_) {
    return null;
  }
}

class JtMemoryMonitor {
  JtMemoryMonitor._();

  static JtMemoryBudget? _budget;
  static Timer? _periodic;
  static Timer? _settle;

  static bool get active => _budget != null;

  /// Start de periodieke logregel (alleen aangeroepen in klasse low).
  static void start(JtMemoryBudget budget) {
    _budget = budget;
    _periodic?.cancel();
    _periodic = Timer.periodic(jtMemoryLogInterval, (_) => log('periodiek'));
  }

  static Future<void> log(String reason) async {
    final budget = _budget;
    if (budget == null) return;
    final cache = PaintingBinding.instance.imageCache;
    final meminfo = await _readFile('/proc/meminfo');
    final status = await _readFile('/proc/self/status');
    int? nativeHeap;
    int? threshold;
    try {
      final info = await _jtMemoryChannel.invokeMapMethod<String, Object?>('memorySnapshot');
      nativeHeap = (info?['nativeHeapAllocated'] as num?)?.toInt();
      threshold = (info?['threshold'] as num?)?.toInt();
    } catch (_) {
      // Oude MainActivity of geen Android: de rest van de regel blijft bruikbaar.
    }
    debugPrint(jtMemoryLogLine(
      reason: reason,
      cacheCount: cache.currentSize,
      cacheBytes: cache.currentSizeBytes,
      liveCount: cache.liveImageCount,
      pendingCount: cache.pendingImageCount,
      maxCount: cache.maximumSize,
      maxBytes: cache.maximumSizeBytes,
      skiaMaxBytes: budget.skiaResourceCacheBytes,
      memAvailableKb: meminfo == null ? null : jtParseMemAvailableKb(meminfo),
      vmRssKb: status == null ? null : jtParseVmRssKb(status),
      nativeHeapBytes: nativeHeap,
      systemThresholdBytes: threshold,
    ));
  }

  /// Na een routewissel: meteen loggen, en na de overgang de beelden die geen
  /// widget meer gebruikt uit de cache halen (gebruikte beelden blijven staan).
  static void routeChanged(String reason) {
    if (!active) return;
    log(reason);
    _settle?.cancel();
    _settle = Timer(jtRouteSettleDelay, () {
      PaintingBinding.instance.imageCache.clear();
      log('na $reason, cache geleegd');
    });
  }
}

String _routeName(Route<dynamic>? route) => route?.settings.name ?? route?.runtimeType.toString() ?? '-';

/// Logt elke routewissel en leegt daarna de beeldcache (alleen klasse low).
class JtMemoryRouteObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      JtMemoryMonitor.routeChanged('push ${_routeName(route)}');

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      JtMemoryMonitor.routeChanged('pop ${_routeName(route)}');

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      JtMemoryMonitor.routeChanged('vervang ${_routeName(newRoute)}');

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      JtMemoryMonitor.routeChanged('verwijder ${_routeName(route)}');
}

/// Voor `RootStackRouter.config(navigatorObservers: ...)`; auto_route roept dit
/// ook aan voor de geneste navigators (elke navigator een eigen observer).
List<NavigatorObserver> jtMemoryNavigatorObservers() =>
    jtDeviceMemoryClass == JtMemoryClass.low ? [JtMemoryRouteObserver()] : const [];
