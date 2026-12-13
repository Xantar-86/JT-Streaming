import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'package:flutter_test/flutter_test.dart';

import 'package:fladder/widgets/media_query_scaler.dart';

/// Meet de momentopname die [SnapshotWidget] maakt (zoals de zoom-paginaovergang van
/// Android, die de verhouding ook uit MediaQuery haalt) op een tv-scherm 1920x1080 bij
/// verhouding 2 (WP3.11).
class _RecordingPainter extends SnapshotPainter {
  ui.Size? imageSize;

  @override
  void paintSnapshot(PaintingContext context, Offset offset, Size size, ui.Image image, Size sourceSize,
      double pixelRatio) {
    imageSize = ui.Size(image.width.toDouble(), image.height.toDouble());
  }

  @override
  void paint(PaintingContext context, Offset offset, Size size, PaintingContextCallback painter) =>
      painter(context, offset);

  @override
  bool shouldRepaint(covariant SnapshotPainter oldPainter) => false;
}

/// Wat upstream (vóór jt.6.15) aan de kinderen gaf: grootte en verhouding allebei x 1,3.
class _UpstreamScaler extends StatelessWidget {
  final Widget child;
  const _UpstreamScaler({required this.child});

  @override
  Widget build(BuildContext context) {
    const scale = 1.3;
    final mediaQuery = MediaQuery.of(context);
    final screenSize = mediaQuery.size * scale;
    return FittedBox(
      child: SizedBox(
        width: screenSize.width,
        height: screenSize.height,
        child: MediaQuery(
          data: mediaQuery.copyWith(size: screenSize, devicePixelRatio: mediaQuery.devicePixelRatio * scale),
          child: child,
        ),
      ),
    );
  }
}

Future<ui.Size?> _snapshotSize(WidgetTester tester, Widget Function(Widget child) scaler) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  final painter = _RecordingPainter();
  final controller = SnapshotController(allowSnapshotting: true);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => scaler(child!),
      home: SnapshotWidget(
        controller: controller,
        painter: painter,
        mode: SnapshotMode.permissive,
        child: const ColoredBox(color: Colors.blue, child: SizedBox.expand()),
      ),
    ),
  );
  return painter.imageSize;
}

void main() {
  testWidgets('upstream-scaler: momentopname van een pagina is 3245x1826 (driver: 4096x2048)', (tester) async {
    final size = await _snapshotSize(tester, (child) => _UpstreamScaler(child: child));
    expect(size, isNotNull);
    expect(size!.width, 3245);
    expect(size.height, 1826);
  });

  testWidgets('jt.6.15-scaler: momentopname = schermgrootte 1920x1080', (tester) async {
    final size = await _snapshotSize(tester, (child) => MediaQueryScaler(enable: true, child: child));
    expect(size, isNotNull);
    expect(size!.width, 1920);
    expect(size.height, 1080);
  });
}
