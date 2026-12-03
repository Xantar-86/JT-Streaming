import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fladder/providers/arguments_provider.dart';

/// Wat Jellyfin op Android TV (leanBack) maximaal moet leveren (WP3.10).
///
/// [FladderImage] decodeert in leanBack nooit hoger dan 520 px (backdrop achter
/// de app: 64 px, detailpagina: schermhoogte / 1,5), dus 720 px hoog volstaat
/// overal zonder zichtbaar verlies. Upstream vraagt `fillWidth=2000&fillHeight=2000`
/// voor backdrops (bij 16:9 = het origineel, vaak 3840x2160) en 1200x1200 voor
/// thumbs (= ook bijna het origineel).
const Size jtLeanBackBackdropMax = Size(1280, 720);
const Size jtLeanBackThumbMax = Size(1280, 720);

/// Upstream-standaard voor posters; seizoenen vragen 2000x2000.
const Size jtLeanBackPrimaryMax = Size(600, 600);

class JtImageRequestSizes {
  final Size backDrop;
  final Size thumb;
  final Size primary;

  const JtImageRequestSizes({required this.backDrop, required this.thumb, required this.primary});

  /// Achtervoegsel voor de cachesleutel zodat een eerder (groot) gecachet bestand
  /// niet onder dezelfde sleutel blijft hangen. Leeg als de grootte niet wijzigt.
  static String keyTag(Size requested, Size capped) =>
      requested == capped ? '' : '_jt${capped.width.toInt()}x${capped.height.toInt()}';
}

Size _capSize(Size requested, Size max) => Size(
      requested.width < max.width ? requested.width : max.width,
      requested.height < max.height ? requested.height : max.height,
    );

/// Pure berekening: buiten leanBack blijven de aangevraagde maten ongewijzigd.
JtImageRequestSizes jtCapImageRequest({
  required bool leanBack,
  required Size backDrop,
  required Size thumb,
  required Size primary,
}) {
  if (!leanBack) return JtImageRequestSizes(backDrop: backDrop, thumb: thumb, primary: primary);
  return JtImageRequestSizes(
    backDrop: _capSize(backDrop, jtLeanBackBackdropMax),
    thumb: _capSize(thumb, jtLeanBackThumbMax),
    primary: _capSize(primary, jtLeanBackPrimaryMax),
  );
}

JtImageRequestSizes jtImageRequestSizes(
  Ref ref, {
  required Size backDrop,
  required Size thumb,
  required Size primary,
}) {
  final leanBack = ref.read(argumentsStateProvider).leanBackMode;
  return jtCapImageRequest(leanBack: leanBack, backDrop: backDrop, thumb: thumb, primary: primary);
}
