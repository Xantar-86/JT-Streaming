import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'package:fladder/jt/memory/jt_memory_budget.dart';

// GPU-vriendelijk decoderen op toestellen in klasse low (WP3.12).
//
// De Skia-engine van Flutter laadt elk gedecodeerd beeld op als textuur MET
// mipmaps (`image_decoder_skia.cc`: `CrossContextTextureFromPixmap(..., buildMips
// = true)`), los van de FilterQuality van de widget. De PowerVR-driver van de TCL
// rondt elke textuur bovendien af naar machten van 2: een poster van 347x520
// (decode op 520 px hoog) kost daar 512x1024 x 4 x 4/3 = 2,67 MiB in plaats van
// 0,69 MiB. Door de decodemaat net onder een macht van 2 te leggen (hier
// 256x383) daalt dat naar 0,67 MiB, zonder zichtbaar verschil: de poster staat
// op de TCL ongeveer 385 px hoog op het scherm.

/// Kleinste macht van 2 die >= [value] is (1 voor 0 of minder).
int jtNextPow2(int value) {
  var p = 1;
  while (p < value) {
    p <<= 1;
  }
  return p;
}

/// Wat een textuur van [width]x[height] op een driver met afronding naar machten
/// van 2 kost (RGBA, met volledige mipmapketen = 4/3).
int jtEstimatedGpuBytes(int width, int height, {bool mipmaps = true}) {
  final base = jtNextPow2(width) * jtNextPow2(height) * 4;
  return mipmaps ? base * 4 ~/ 3 : base;
}

/// Zelfde rekenwijze als `ResizeImage(policy: fit, height: maxHeight)`: nooit
/// vergroten, verhouding behouden.
(int, int) jtFitToHeight(int width, int height, int maxHeight) {
  if (width <= 0 || height <= 0 || height <= maxHeight) return (width, height);
  final aspectRatio = width / height;
  return ((maxHeight * aspectRatio).floor(), maxHeight);
}

/// Hoeveel een beeld hooguit kleiner mag worden om onder een macht van 2 te
/// vallen. 0,7 laat een poster van 520 px naar 383 px gaan (= de weergavehoogte
/// op de TCL), een 16:9-beeld van 924x520 wordt 909x512.
const double jtGpuMinScale = 0.7;

/// Verkleint [width]x[height] met hoogstens [minScale] als de textuur daardoor
/// een macht van 2 kleiner wordt in breedte, hoogte of beide. Kiest de
/// kandidaat met de kleinste GPU-kost; bij gelijke kost de grootste.
(int, int) jtGpuFriendlySize(int width, int height, {double minScale = jtGpuMinScale}) {
  if (width <= 1 || height <= 1) return (width, height);
  var best = (width, height);
  var bestBytes = jtEstimatedGpuBytes(width, height);

  final halfW = jtNextPow2(width) ~/ 2;
  final halfH = jtNextPow2(height) ~/ 2;
  final scaleW = halfW / width;
  final scaleH = halfH / height;
  // Gehele rekenkunde: de gekozen zijde komt exact op de halve macht van 2,
  // de andere zijde volgt de verhouding (afgerond naar beneden, zoals ResizeImage).
  final candidates = <(double, int, int)>[
    if (scaleW < 1) (scaleW, halfW, height * halfW ~/ width),
    if (scaleH < 1) (scaleH, width * halfH ~/ height, halfH),
  ];
  for (final (scale, w, h) in candidates) {
    if (scale < minScale || w < 1 || h < 1) continue;
    final bytes = jtEstimatedGpuBytes(w, h);
    if (bytes < bestBytes || (bytes == bestBytes && w * h > best.$1 * best.$2)) {
      best = (w, h);
      bestBytes = bytes;
    }
  }
  return best;
}

/// Decodemaat voor een beeld van [intrinsicWidth]x[intrinsicHeight] dat
/// FladderImage in leanBack op [maxHeight] px decodeert.
(int, int) jtLowMemoryDecodeSize(int intrinsicWidth, int intrinsicHeight, int maxHeight) {
  final (w, h) = jtFitToHeight(intrinsicWidth, intrinsicHeight, maxHeight);
  return jtGpuFriendlySize(w, h);
}

/// GPU-vriendelijk decoderen: alleen in klasse low.
bool jtUseGpuFriendlyDecode(JtMemoryClass? memoryClass) => memoryClass == JtMemoryClass.low;

/// Beelden van een pagina die onder een andere (ondoorzichtige) pagina ligt
/// loslaten: alleen in klasse low. De Overlay zet die pagina's op
/// `TickerMode(enabled: false)`, ze worden dan niet getekend maar hielden hun
/// beelden (en dus hun GPU-texturen) wel vast.
bool jtReleaseImagesOffstage(JtMemoryClass? memoryClass) => memoryClass == JtMemoryClass.low;

/// Aantal "Vergelijkbaar"-items op een detailpagina (upstream 50). Eén rij op een
/// tv toont er 6 à 7; 16 laat nog twee keer doorbladeren toe.
int jtSimilarItemsLimit(JtMemoryClass? memoryClass) => memoryClass == JtMemoryClass.low ? 16 : 50;

/// Decodehoogte van hoofdstukbeelden (upstream: volle grootte, Jellyfin levert
/// tot 1200 px breed = 2048x1024-textuur op PowerVR, ~10,7 MiB per beeld). De
/// rij is op een tv ongeveer 245 px hoog. `null` = ongewijzigd.
int? jtChapterImageDecodeHeight(JtMemoryClass? memoryClass) => memoryClass == JtMemoryClass.low ? 256 : null;

/// Decode zoals FladderImage in leanBack: upstream `ResizeImage(fit, height)`,
/// in klasse low [JtGpuFriendlyResizeImage].
ImageProvider jtLeanBackImageProvider(ImageProvider imageProvider, int decodeHeight, JtMemoryClass? memoryClass) {
  if (jtUseGpuFriendlyDecode(memoryClass)) {
    return JtGpuFriendlyResizeImage(imageProvider, maxHeight: decodeHeight);
  }
  return ResizeImage(imageProvider, policy: ResizeImagePolicy.fit, height: decodeHeight);
}

@immutable
class JtGpuFriendlyResizeKey {
  final Object providerKey;
  final int maxHeight;

  const JtGpuFriendlyResizeKey(this.providerKey, this.maxHeight);

  @override
  bool operator ==(Object other) =>
      other is JtGpuFriendlyResizeKey && other.providerKey == providerKey && other.maxHeight == maxHeight;

  @override
  int get hashCode => Object.hash(providerKey, maxHeight, 'jtGpu');
}

/// Als `ResizeImage(policy: fit, height: maxHeight)`, maar de uiteindelijke maat
/// komt uit [jtLowMemoryDecodeSize] (pas bekend als de echte beeldmaat gekend is).
class JtGpuFriendlyResizeImage extends ImageProvider<JtGpuFriendlyResizeKey> {
  final ImageProvider imageProvider;
  final int maxHeight;

  const JtGpuFriendlyResizeImage(this.imageProvider, {required this.maxHeight});

  @override
  Future<JtGpuFriendlyResizeKey> obtainKey(ImageConfiguration configuration) {
    // Zelfde patroon als ResizeImage: synchroon blijven als de onderliggende
    // provider synchroon is (anders flikkert een beeld dat al in de cache zit).
    Completer<JtGpuFriendlyResizeKey>? completer;
    SynchronousFuture<JtGpuFriendlyResizeKey>? result;
    imageProvider.obtainKey(configuration).then((Object key) {
      if (completer == null) {
        result = SynchronousFuture<JtGpuFriendlyResizeKey>(JtGpuFriendlyResizeKey(key, maxHeight));
      } else {
        completer.complete(JtGpuFriendlyResizeKey(key, maxHeight));
      }
    });
    if (result != null) return result!;
    completer = Completer<JtGpuFriendlyResizeKey>();
    return completer.future;
  }

  @override
  ImageStreamCompleter loadImage(JtGpuFriendlyResizeKey key, ImageDecoderCallback decode) {
    Future<ui.Codec> decodeResize(ui.ImmutableBuffer buffer, {ui.TargetImageSizeCallback? getTargetSize}) {
      assert(getTargetSize == null, 'JtGpuFriendlyResizeImage kan niet in een andere ResizeImage zitten.');
      return decode(
        buffer,
        getTargetSize: (int intrinsicWidth, int intrinsicHeight) {
          final (width, height) = jtLowMemoryDecodeSize(intrinsicWidth, intrinsicHeight, maxHeight);
          return ui.TargetImageSize(width: width, height: height);
        },
      );
    }

    final completer = imageProvider.loadImage(key.providerKey, decodeResize);
    completer.addEphemeralErrorListener((Object exception, StackTrace? stackTrace) {
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
    });
    return completer;
  }

  @override
  bool operator ==(Object other) =>
      other is JtGpuFriendlyResizeImage && other.imageProvider == imageProvider && other.maxHeight == maxHeight;

  @override
  int get hashCode => Object.hash(imageProvider, maxHeight);
}
