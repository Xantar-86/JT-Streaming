import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fladder/jt/dvr/jt_dvr_permissions.dart';
import 'package:fladder/jt/dvr/jt_timers_provider.dart';
import 'package:fladder/jt/guide/jt_guide_cache.dart';
import 'package:fladder/jt/guide/jt_guide_controller.dart';
import 'package:fladder/jt/guide/jt_guide_day.dart';
import 'package:fladder/jt/guide/jt_guide_toolbar.dart';
import 'package:fladder/jt/guide/jt_live_tv_guide.dart';
import 'package:fladder/l10n/generated/app_localizations.dart';
import 'package:fladder/models/items/channel_model.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/items/overview_model.dart';
import 'package:fladder/models/live_tv_model.dart';
import 'package:fladder/providers/live_tv_provider.dart';
import 'package:fladder/screens/home_screen.dart';
import 'package:fladder/screens/live_tv/widgets/timeline_header.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout_model.dart';
import 'package:fladder/util/poster_defaults.dart';

import 'jt_guide_day_test.dart' show noBrussels;
import 'jt_guide_test_helpers.dart';

ChannelModel _channel(String id) => ChannelModel(
      channelId: id,
      id: id,
      name: 'Zender $id',
      startDate: DateTime(2026, 11, 3),
      endDate: DateTime(2026, 11, 3),
      iCurrentProgram: null,
      overview: const OverviewModel(),
      parentId: '',
      playlistId: '',
      images: null,
      childCount: 0,
      primaryRatio: 0,
      userData: const UserData(),
      canDownload: false,
      canDelete: false,
    );

class _FakeLiveTv extends LiveTv {
  @override
  LiveTvModel build() => LiveTvModel(
        startDate: DateTime(2026, 11, 3),
        endDate: DateTime(2026, 11, 3, 16),
        channels: [_channel('c1'), _channel('c3'), _channel('c4')],
      );
}

class _EmptyTimers extends JtTimers {
  @override
  Future<JtTimersState> build() async => JtTimersState.empty;
}

Widget _wrap(Widget child, {required List<Override> overrides, InputDevice inputDevice = InputDevice.pointer}) =>
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: const Locale('nl'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => AdaptiveLayout(
          data: AdaptiveLayoutModel(
            viewSize: ViewSize.desktop,
            layoutMode: LayoutMode.single,
            inputDevice: inputDevice,
            platform: TargetPlatform.windows,
            isDesktop: true,
            posterDefaults: const PosterDefaults(size: 350, ratio: 0.55),
            controller: {for (final tab in HomeTabs.values) tab: ScrollController()},
            sideBarWidth: 0,
            topBarHeight: 0,
            statusBarHeight: 0,
          ),
          child: child!,
        ),
        home: child,
      ),
    );

/// Same layout as LiveTvScreen: toolbar and guide share one horizontal controller.
class _GuidePage extends StatefulWidget {
  const _GuidePage();
  @override
  State<_GuidePage> createState() => _GuidePageState();
}

class _GuidePageState extends State<_GuidePage> {
  final ScrollController horizontal = ScrollController();
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(
          children: [
            JtGuideToolbar(horizontalScrollController: horizontal),
            Expanded(child: JtLiveTvGuide(horizontalScrollController: horizontal)),
          ],
        ),
      );
}

/// WP3.7 (THEAAA-208). Jochen, 3/11/2026 22:28, Windows: the guide shows
/// ~20:35-24:00, the now label says 22:28, but line and label stand on the
/// channel column edge. The time axis is a local calendar day, so the
/// scenario only needs local DateTimes; the Brussels offset (UTC+1) is checked
/// separately where the machine runs in that zone (this VM: W. Europe
/// Standard Time; Flutter tests on Windows have no TZ override).
void main() {
  late FakeGuideApi api;
  late DateTime now;

  List<Override> overrides() => [
        liveTvProvider.overrideWith(_FakeLiveTv.new),
        jtGuideApiProvider.overrideWithValue(api),
        jtGuideClockProvider.overrideWithValue(() => now),
        jtTimersProvider.overrideWith(_EmptyTimers.new),
        jtCanManageRecordingsProvider.overrideWithValue(false),
      ];

  setUp(() {
    api = FakeGuideApi()..coverageResult = (DateTime(2026, 11, 1, 4), DateTime(2026, 11, 9, 6));
    now = DateTime(2026, 11, 3, 22, 28);
  });

  Future<JtGuideController> pumpGuide(WidgetTester tester,
      {double width = 1920, InputDevice inputDevice = InputDevice.pointer}) async {
    tester.view.physicalSize = Size(width, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_wrap(const _GuidePage(), overrides: overrides(), inputDevice: inputDevice));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(JtLiveTvGuide)));
    return container.read(jtGuideControllerProvider);
  }

  Future<void> resize(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 1080);
    await tester.pumpAndSettle();
  }

  final nowLine = find.byKey(const ValueKey('jt-guide-now-line'));

  /// x of [t] on the time axis: left edge of the scrolled header timeline +
  /// minutes since the day start (independent of the now line code).
  double axisX(WidgetTester tester, JtGuideController guide, DateTime t) {
    final timeline = find.descendant(of: find.byType(TimelineHeader), matching: find.byType(Stack)).first;
    return tester.getTopLeft(timeline).dx + guide.day.offsetOf(t);
  }

  String describe(WidgetTester tester, JtGuideController guide) =>
      'visible ${hm(guide.visibleStart)}-${hm(guide.visibleEnd)}, offset ${guide.offset}, '
      'line x ${nowLine.evaluate().isEmpty ? '-' : tester.getCenter(nowLine).dx}, '
      'axis x(${hm(now)}) ${axisX(tester, guide, now)}';

  void expectLineAtNow(WidgetTester tester, JtGuideController guide) {
    expect(nowLine, findsOneWidget, reason: describe(tester, guide));
    expect(tester.getCenter(nowLine).dx, moreOrLessEquals(axisX(tester, guide, now), epsilon: 2),
        reason: describe(tester, guide));
  }

  void expectVisibleAround(JtGuideController guide, DateTime from, DateTime to) {
    expect(guide.visibleStart.isBefore(from), isFalse, reason: 'visible start ${guide.visibleStart}');
    expect(guide.visibleStart.isAfter(to), isFalse, reason: 'visible start ${guide.visibleStart}');
  }

  final at2015 = DateTime(2026, 11, 3, 20, 15);
  final at2045 = DateTime(2026, 11, 3, 20, 45);

  test('3/11/2026 22:28 is CET (UTC+1) on this machine', () {
    expect(now.timeZoneOffset, const Duration(hours: 1));
    expect(now.toUtc(), DateTime.utc(2026, 11, 3, 21, 28));
  }, skip: noBrussels);

  group('Jochen 3/11 22:28: guide at the end of the day, viewport widened', () {
    // Opened while the guide is narrow (window not yet maximized / smaller
    // window): "Nu" = 22:18 is clamped to the end of the day, 22:28 lies left
    // of the visible window. Widening to 175 + 2050 px shows 20:35-24:00.
    for (final device in [InputDevice.pointer, InputDevice.dPad]) {
      testWidgets('${device.name}: line at 22:28 on the time axis', (tester) async {
        final guide = await pumpGuide(tester, width: 800, inputDevice: device);
        await resize(tester, device == InputDevice.dPad ? 2225 + 48 : 2225);
        expect(hm(guide.visibleStart), '20:35');
        expect(hm(guide.visibleEnd), '00:00');
        expect(find.text('22:28'), findsOneWidget);
        expectLineAtNow(tester, guide);
      });
    }

    testWidgets('maximize from 1280 to 1920 after opening', (tester) async {
      final guide = await pumpGuide(tester, width: 1280);
      expectLineAtNow(tester, guide);
      await resize(tester, 1920);
      expectLineAtNow(tester, guide);
      await resize(tester, 1280);
      expectLineAtNow(tester, guide);
    });
  });

  group('scrolled to ~20:30 the way a user does it', () {
    testWidgets('buttons Eerder / Later / Nu', (tester) async {
      final guide = await pumpGuide(tester);
      expectLineAtNow(tester, guide);
      await tester.tap(find.text('Eerder'));
      await tester.pumpAndSettle();
      expectVisibleAround(guide, at2015, at2045);
      expectLineAtNow(tester, guide);
      await tester.tap(find.text('Eerder'));
      await tester.pumpAndSettle();
      expectLineAtNow(tester, guide);
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expectLineAtNow(tester, guide);
      await tester.tap(find.text('Nu'));
      await tester.pumpAndSettle();
      expectLineAtNow(tester, guide);
    });

    testWidgets('dragging a row left and right', (tester) async {
      final guide = await pumpGuide(tester);
      final toward2030 = guide.offset - guide.day.offsetOf(DateTime(2026, 11, 3, 20, 30));
      await tester.drag(find.text('c1-h21').first, Offset(toward2030, 0));
      await tester.pumpAndSettle();
      expectVisibleAround(guide, at2015, at2045);
      expectLineAtNow(tester, guide);
      await tester.drag(find.text('c3-h21').first, const Offset(-200, 0));
      await tester.pumpAndSettle();
      expectLineAtNow(tester, guide);
    });

    testWidgets('mouse wheel / touchpad on a row', (tester) async {
      final guide = await pumpGuide(tester);
      final toward2030 = guide.offset - guide.day.offsetOf(DateTime(2026, 11, 3, 20, 30));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(tester.getCenter(find.text('c1-h21').first)));
      await tester.sendEventToBinding(pointer.scroll(Offset(-toward2030, 0)));
      await tester.pumpAndSettle();
      expectVisibleAround(guide, at2015, at2045);
      expectLineAtNow(tester, guide);
      await tester.sendEventToBinding(pointer.scroll(const Offset(150, 0)));
      await tester.pumpAndSettle();
      expectLineAtNow(tester, guide);
    });

    testWidgets('dragging the time axis', (tester) async {
      final guide = await pumpGuide(tester);
      final toward2030 = guide.offset - guide.day.offsetOf(DateTime(2026, 11, 3, 20, 30));
      await tester.drag(
          find.descendant(of: find.byType(TimelineHeader), matching: find.text('22:00')), Offset(toward2030, 0));
      await tester.pumpAndSettle();
      expectVisibleAround(guide, at2015, at2045);
      expectLineAtNow(tester, guide);
    });
  });

  group('other times of day', () {
    testWidgets('morning 07:05', (tester) async {
      now = DateTime(2026, 11, 4, 7, 5);
      final guide = await pumpGuide(tester);
      expect(hm(guide.visibleStart), '06:55');
      expectLineAtNow(tester, guide);
    });

    testWidgets('just after midnight 00:03: timeline starts at 00:00', (tester) async {
      now = DateTime(2026, 11, 4, 0, 3);
      final guide = await pumpGuide(tester);
      expect(guide.offset, 0);
      expectLineAtNow(tester, guide);
    });

    testWidgets('just before midnight 23:58, then widened', (tester) async {
      now = DateTime(2026, 11, 3, 23, 58);
      final guide = await pumpGuide(tester, width: 1280);
      expectLineAtNow(tester, guide);
      await resize(tester, 2560);
      expectLineAtNow(tester, guide);
    });
  });

  group('now outside the visible window', () {
    testWidgets('now left of the window: no line on the channel column edge', (tester) async {
      now = DateTime(2026, 11, 4, 7, 5);
      final guide = await pumpGuide(tester);
      guide.pickHour(12);
      await tester.pumpAndSettle();
      expect(guide.visibleStart.isAfter(now), isTrue);
      expect(nowLine, findsNothing, reason: describe(tester, guide));
    });

    testWidgets('now right of the window: line not on screen', (tester) async {
      final guide = await pumpGuide(tester);
      guide.pickHour(18);
      await tester.pumpAndSettle();
      expect(guide.visibleEnd.isBefore(now), isTrue);
      final screen = tester.view.physicalSize.width;
      expect(nowLine.evaluate().isEmpty || tester.getCenter(nowLine).dx > screen, isTrue,
          reason: describe(tester, guide));
    });
  });

  testWidgets('another day chosen: no line; back with Nu: line at now', (tester) async {
    final guide = await pumpGuide(tester);
    guide.changeDay(1);
    await tester.pumpAndSettle();
    expect(guide.day, const JtGuideDay(2026, 11, 4));
    expect(nowLine, findsNothing);
    guide.changeDay(-2);
    await tester.pumpAndSettle();
    expect(nowLine, findsNothing);
    await tester.tap(find.text('Nu'));
    await tester.pumpAndSettle();
    expect(guide.day, const JtGuideDay(2026, 11, 3));
    expectLineAtNow(tester, guide);
  });

  testWidgets('Android TV (dPad, tvMargin 24): Eerder and Nu', (tester) async {
    final guide = await pumpGuide(tester, inputDevice: InputDevice.dPad);
    expectLineAtNow(tester, guide);
    await tester.tap(find.text('Eerder'));
    await tester.pumpAndSettle();
    expectVisibleAround(guide, DateTime(2026, 11, 3, 20), at2045);
    expectLineAtNow(tester, guide);
    await tester.tap(find.text('Nu'));
    await tester.pumpAndSettle();
    expectLineAtNow(tester, guide);
  });
}

String hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
