import 'package:flutter/material.dart';

import 'package:fladder/jt/memory/jt_memory_budget.dart';

// Offscreen-texturen op Android TV begrenzen tot de schermgrootte (WP3.11).
//
// In leanBack legt [MediaQueryScaler] de app 1,3x groter op (960x540 → 1248x702
// logisch) en verkleint ze daarna met een FittedBox. Upstream gaf de kinderen
// `devicePixelRatio * 1,3` (2 → 2,6), terwijl er na de FittedBox maar
// 2 / 1,3 = 1,54 echte pixels per logische pixel zijn. Alles wat op die
// verhouding een beeld maakt, werd 1,3 x 1,3 = 1,69 keer te groot: de
// paginaovergang (`SnapshotWidget`) maakte zo een momentopname van
// 1248 x 2,6 = 3245 bij 1826 px in plaats van 1920x1080. De GPU-driver van de
// TCL rondt die af naar 4096x2048 en tekent ze verkleind met mipmaps (L=13).

/// Echte pixels per logische pixel onder een [MediaQueryScaler] met [scale]:
/// fysieke grootte = logische grootte x verhouding blijft dan gelijk.
double jtScaledDevicePixelRatio(double devicePixelRatio, double scale) =>
    scale > 0 ? devicePixelRatio / scale : devicePixelRatio;

/// Momentopnames van hele pagina's tijdens de zoom-overgang: niet op toestellen
/// in [JtMemoryClass.low]. De overgang zelf (zoom + vervagen) blijft dezelfde,
/// ze wordt dan rechtstreeks getekend in plaats van via een beeld van de pagina.
bool jtAllowRouteSnapshots(JtMemoryClass? memoryClass) => memoryClass != JtMemoryClass.low;

/// `null` = standaard van Flutter (ongewijzigd buiten klasse [JtMemoryClass.low]).
PageTransitionsTheme? jtPageTransitionsThemeFor(JtMemoryClass? memoryClass) {
  if (jtAllowRouteSnapshots(memoryClass)) return null;
  return const PageTransitionsTheme(
    builders: <TargetPlatform, PageTransitionsBuilder>{
      TargetPlatform.android: ZoomPageTransitionsBuilder(allowSnapshotting: false),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: ZoomPageTransitionsBuilder(),
      TargetPlatform.linux: ZoomPageTransitionsBuilder(),
    },
  );
}

/// Overgangen voor het thema, volgens de klasse die bij de start gemeten werd.
PageTransitionsTheme? jtPageTransitionsTheme() => jtPageTransitionsThemeFor(jtDeviceMemoryClass);
