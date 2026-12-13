import 'package:flutter_test/flutter_test.dart';

import 'package:fladder/jt/memory/jt_memory_budget.dart';
import 'package:fladder/jt/memory/jt_memory_monitor.dart';

void main() {
  const meminfo = '''
MemTotal:        1807408 kB
MemFree:           41232 kB
MemAvailable:     315220 kB
Buffers:            1024 kB
''';

  const status = '''
Name:	be.thoelen.jtstreaming
VmPeak:	 2345678 kB
VmRSS:	  141312 kB
''';

  test('MemAvailable en VmRSS uit /proc', () {
    expect(jtParseMemAvailableKb(meminfo), 315220);
    expect(jtParseVmRssKb(status), 141312);
    expect(jtParseMemAvailableKb('MemTotal: 1 kB'), isNull);
    expect(jtParseVmRssKb(''), isNull);
  });

  test('logregel bevat cache, limieten, MemAvailable en eerlijk "gpu=niet-leesbaar"', () {
    final line = jtMemoryLogLine(
      reason: 'push DetailsRoute',
      cacheCount: 42,
      cacheBytes: 15 << 20,
      liveCount: 30,
      pendingCount: 2,
      maxCount: 100,
      maxBytes: 20 << 20,
      skiaMaxBytes: 24 << 20,
      memAvailableKb: 315220,
      vmRssKb: 141312,
      nativeHeapBytes: 50 << 20,
      systemThresholdBytes: 216 << 20,
    );
    expect(line, startsWith('JT-geheugen: [push DetailsRoute] '));
    expect(line, contains('MemAvailable=307 MB (drempel 216 MB)'));
    expect(line, contains('beeldcache=42/100 beelden 15.0/20 MiB'));
    expect(line, contains('live=30 wachtend=2'));
    expect(line, contains('skiaMax=24 MiB'));
    expect(line, contains('rss=138 MB'));
    expect(line, contains('nativeHeap=50.0 MiB'));
    expect(line, endsWith('gpu=niet-leesbaar'));
  });

  test('ontbrekende waarden worden ?', () {
    final line = jtMemoryLogLine(
      reason: 'periodiek',
      cacheCount: 0,
      cacheBytes: 0,
      liveCount: 0,
      pendingCount: 0,
      maxCount: 100,
      maxBytes: 20 << 20,
    );
    expect(line, contains('MemAvailable=? (drempel ?)'));
    expect(line, contains('skiaMax=engine'));
    expect(line, contains('rss=? nativeHeap=?'));
  });

  group('observers per klasse', () {
    tearDown(() => jtDeviceMemoryClass = null);

    test('low: één observer per navigator (nieuwe instantie per aanroep)', () {
      jtDeviceMemoryClass = JtMemoryClass.low;
      final a = jtMemoryNavigatorObservers();
      final b = jtMemoryNavigatorObservers();
      expect(a, hasLength(1));
      expect(a.single, isA<JtMemoryRouteObserver>());
      expect(identical(a.single, b.single), isFalse);
    });

    test('normal en onbekend: geen observers', () {
      jtDeviceMemoryClass = JtMemoryClass.normal;
      expect(jtMemoryNavigatorObservers(), isEmpty);
      jtDeviceMemoryClass = null;
      expect(jtMemoryNavigatorObservers(), isEmpty);
    });

    test('zonder gestarte monitor doet een routewissel niets (geen timer)', () {
      expect(JtMemoryMonitor.active, isFalse);
      JtMemoryMonitor.routeChanged('push x');
    });
  });
}
