import 'package:flutter/material.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.enums.swagger.dart';
import 'package:fladder/models/item_base_model.dart';

/// Rijen van het startscherm, in de volgorde van [JtTheme.homeRows].
enum JtHomeRow {
  banner,
  liveTv,
  continueWatching,
  continueListening,
  continueReading,
  nextUp,
  continueCombined,
  latestPerLibrary,
}

/// HET thema-bestand van JT-Streaming.
///
/// Bijna elke stijlwijziging is één regel hier, gevolgd door een rebuild
/// (`pwsh tool/jt/build-web.ps1`). Zie CUSTOMIZING.md voor voorbeelden.
/// Standaardwaarden zijn gelijk aan upstream Fladder, behalve de NibeO-kleuren ([accent] e.v.)
/// en de tegelverhouding van kanalen.
abstract final class JtTheme {
  // ---------------------------------------------------------------- Kleuren

  /// Accentkleur (seed van het kleurenschema, knoppen, focus, accentlijn).
  /// #4FE0FF = cyaan van de NibeO-huisstijl (website en logo).
  static const Color accent = Color(0xFF4FE0FF);

  /// Middenkleur van de huisstijl (blauw): `secondary` in het donkere thema.
  static const Color accentMid = Color(0xFF5AA8FF);

  /// Tweede accent (paars): `tertiary` in het donkere thema en het einde van [accentGradient].
  static const Color accentSecond = Color(0xFFB45CFF);

  /// Verloop cyaan → blauw → paars zoals in het logo, voor randen en gloed (focusrand profieltegels).
  static const LinearGradient accentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accent, accentMid, accentSecond],
  );

  /// Tekst en iconen op [accent], [accentMid] en [accentSecond] (knoppen): donker.
  /// Contrast (WCAG): op cyaan 13,0:1, op blauw 8,2:1, op paars 5,7:1 (wit op cyaan: 1,6:1).
  static const Color onAccent = Color(0xFF03060E);

  /// `true`: `primary` is exact [accent] in plaats van de door Material 3 afgeleide tint.
  /// Geldt alleen zolang de gebruiker geen eigen themakleur kiest.
  static const bool exactAccent = true;

  /// `true`: ook het lichte thema krijgt exact [accent]. Standaard uit: cyaan op wit haalt maar
  /// 1,6:1 contrast, dus het lichte thema houdt de donkerdere tint die Material 3 uit [accent] afleidt.
  static const bool exactAccentInLight = false;

  /// `true`: het donkere thema gebruikt de achtergrond, panelen en tekstkleuren hieronder
  /// (NibeO-website) in plaats van de door Material 3 afgeleide grijstinten.
  static const bool brandDarkSurfaces = true;

  /// Achtergrond van het donkere thema (`surface`, scaffold).
  static const Color darkBackground = Color(0xFF03060E);

  /// Panelen (kaarten, zijbalk: `surfaceContainerLow`). Hogere lagen (dialogen, menu's) zijn
  /// telkens 4 % [darkText] meer, zie [_brand].
  static const Color darkPanel = Color(0xFF070B1A);

  /// Tekst (`onSurface`) en zachte tekst (`onSurfaceVariant`) in het donkere thema.
  static const Color darkText = Color(0xFFEDF2FA);
  static const Color darkTextSoft = Color(0xFF9FB0C8);

  /// `true`: de instelling "systeemkleur" (geen eigen themakleur gekozen) gebruikt [accent]
  /// in plaats van de accentkleur van het besturingssysteem.
  static const bool overrideSystemAccent = true;

  /// Kleurvariant van Material 3. `null` = de instelling van de gebruiker (upstream).
  static const DynamicSchemeVariant? schemeVariant = null;

  /// Achtergrond achter zenderlogo's. `null` = `colorScheme.surfaceContainerHigh`.
  static const Color? channelTileBackground = null;

  // ------------------------------------------------------- Vorm en afstand

  /// Hoekradius: kaarten, knoppen, posters (upstream 12).
  static const double radiusSmall = 12;

  /// Hoekradius: dialogen, menu's, lijsten (upstream 16).
  static const double radiusDefault = 16;

  /// Hoekradius: grote vlakken (upstream 32).
  static const double radiusLarge = 32;

  /// Verticale ruimte tussen de rijen van het startscherm (upstream 16).
  static const double rowSpacing = 16;

  /// Binnenmarge rond zenderlogo's in een kanaaltegel.
  static const double channelLogoPadding = 12;

  // ------------------------------------------------------------- Lettertype

  /// Lettertype van de hele app. Ander font: zet de bestanden in assets/jt/fonts/,
  /// declareer de familie in pubspec.yaml onder `fonts:` en vul de naam hier in.
  static const String fontFamily = 'Rubik';

  // ------------------------------------------------------------ Startscherm

  /// Volgorde van de rijen op het startscherm. Een rij weglaten = verbergen.
  /// [JtHomeRow.banner] staat altijd bovenaan; weglaten verbergt hem.
  static const List<JtHomeRow> homeRows = [
    JtHomeRow.banner,
    JtHomeRow.liveTv,
    JtHomeRow.continueWatching,
    JtHomeRow.continueListening,
    JtHomeRow.continueReading,
    JtHomeRow.nextUp,
    JtHomeRow.continueCombined,
    JtHomeRow.latestPerLibrary,
  ];

  /// Alleen deze bibliotheken (naam zoals in Jellyfin) op het startscherm. `null` = volg Jellyfin.
  static const List<String>? homeLibrariesOnly = null;

  /// Deze bibliotheken nooit op het startscherm, bv. `['Eigen muziek']`.
  static const List<String> homeLibrariesHidden = [];

  // ------------------------------------------------------ Tegelverhoudingen

  /// Verhouding (breedte/hoogte, kaart inclusief titelregels) per inhoudstype.
  /// Niet vermeld = upstream-waarde. Kanalen 1.35: het beeld zelf is dan ongeveer 16:9.
  static const Map<FladderItemType, double> tileRatio = {
    FladderItemType.tvchannel: 1.35,
  };

  /// Verhouding van de "Recent toegevoegd"-rij per bibliotheektype. Niet vermeld = upstream.
  static const Map<CollectionType, double> libraryTileRatio = {};

  // ------------------------------------------------------- Aanmeldpagina

  /// Achtergrondbeeld op de aanmeldpagina (server kiezen en inloggen). `false` = upstream.
  static const bool loginBackground = true;

  /// Het beeld. Gemaakt door `tool/jt/generate-icons.ps1` uit `assets/jt/source/NibeO_Streaming_achtergrond.png`.
  static const String loginBackgroundAsset = 'assets/jt/login_background.jpg';

  /// Dekking van het beeld boven de achtergrondkleur van het thema (0 = onzichtbaar, 1 = vol).
  static const double loginBackgroundOpacity = 0.35;

  /// Extra laag in de achtergrondkleur van het thema boven het beeld (0 = geen, 0.6 = sterk gedempt).
  static const double loginBackgroundOverlay = 0.0;

  /// Vervaging van het beeld in logische pixels (0 = uit).
  static const double loginBackgroundBlur = 2;

  // --------------------------------------------------------------- Intern

  /// Basisschema van NibeO Streaming (gebruikt als geen eigen themakleur gekozen is).
  static ColorScheme defaultScheme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: brightness);
    return _usesExactAccent(brightness) ? _brand(scheme) : scheme;
  }

  /// Nabewerking van het volledige thema. [source] is het schema waarmee het thema gebouwd werd.
  /// Upstream bouwt het schema opnieuw op uit `primary`; hier komen de huisstijlkleuren terug.
  static ThemeData apply(ThemeData theme, ColorScheme? source) {
    if (source == null || source.primary != accent || !_usesExactAccent(source.brightness)) return theme;
    final scheme = _brand(theme.colorScheme);
    final surfaces = scheme.brightness == Brightness.dark && brandDarkSurfaces;
    return theme.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: surfaces ? darkBackground : null,
      canvasColor: surfaces ? darkBackground : null,
    );
  }

  static bool _usesExactAccent(Brightness brightness) =>
      exactAccent && (brightness == Brightness.dark || exactAccentInLight);

  /// Huisstijlkleuren in [scheme]: accent altijd, de rest alleen in het donkere thema.
  static ColorScheme _brand(ColorScheme scheme) {
    scheme = scheme.copyWith(primary: accent, onPrimary: onAccent);
    if (scheme.brightness != Brightness.dark) return scheme;
    scheme = scheme.copyWith(
      secondary: accentMid,
      onSecondary: onAccent,
      tertiary: accentSecond,
      onTertiary: onAccent,
    );
    if (!brandDarkSurfaces) return scheme;
    Color layer(int step) => Color.alphaBlend(darkText.withValues(alpha: 0.04 * step), darkPanel);
    return scheme.copyWith(
      surface: darkBackground,
      surfaceDim: darkBackground,
      surfaceContainerLowest: darkBackground,
      surfaceContainerLow: darkPanel,
      surfaceContainer: layer(1),
      surfaceContainerHigh: layer(2),
      surfaceContainerHighest: layer(3),
      surfaceBright: layer(4),
      onSurface: darkText,
      onSurfaceVariant: darkTextSoft,
    );
  }
}
