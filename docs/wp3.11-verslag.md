# WP3.11a: detailpagina TCL, 4096x2048-texturen (jt.6.15)

Issue THEAAA-222 (parent THEAAA-221). Branch `jt/wp3.11-detail` vanaf `a9b74aa9` (jt.6.14), worktree
`src\wt-wp3.11`. Niet gepusht, niet gemerged, tag `v0.11.1-jt.6.15` alleen lokaal.

## 1. Analyse: waar komen de grote texturen vandaan?

### 1.1 Wat de driver-log zegt

De PowerVR-driver (IMGSRV) meldt texturen met afmetingen die een macht van 2 zijn. Dat is de opslag van de
driver, niet de grootte die Flutter/Skia vraagt. Dat blijkt uit de posters: in leanBack decodeert `FladderImage`
posters op 520 px hoog (`lib/util/fladder_image.dart:35`, `:75-76`, `ResizeImagePolicy.fit`), dus ongeveer
347x520. Flutter laadt elk gedecodeerd beeld op als textuur **met mipmaps**
(`engine/src/flutter/lib/ui/painting/image_decoder_skia.cc:204-208`, `buildMips = true`). Afgerond naar machten
van 2 geeft dat precies de gemelde **512x1024 L=11** (11 niveaus voor 1024).

Met die regel betekent:

| Driver-log | Echte grootte | Wat |
|---|---|---|
| 512x1024 L=11 (6x) | ~347x520, met mipmaps | posters (`FladderImage`, decode 520 px) |
| 2048x2048 L=1 (9x) | 1025-2048 breed én hoog, zonder mipmaps | offscreen laag ter grootte van het scherm (1920x1080) |
| **4096x2048 L=13 (5x)** | **2049-4096 breed, 1025-2048 hoog, met mipmaps** | iets dat breder getekend wordt dan het scherm (1920) |

Netwerkbeelden zijn hoogstens 1280 breed (NPM-log) en worden kleiner gedecodeerd. Een textuur van meer dan 2048
breed moet dus in de app zelf ontstaan.

### 1.2 Oorzaak: `MediaQueryScaler` geeft een verkeerde devicePixelRatio, de paginaovergang maakt daarmee te grote momentopnames

1. **Schaal op de TCL.** `wm size` 1920x1080 en density 320 geven devicePixelRatio 2, dus een logisch scherm van
   960x540 (gewone Android TV-maat).
2. **`MediaQueryScaler` (alleen leanBack).** `lib/main.dart:110-115` zet `MediaQueryScaler(enable: leanBackMode)`
   rond de hele app. `lib/widgets/media_query_scaler.dart` (upstream, regel 19-26 in `a9b74aa9`) legt de app
   1,3x groter op (`size * 1.3` = 1248x702) en verkleint die met een `FittedBox` weer tot het scherm. Maar het
   geeft de kinderen `devicePixelRatio: mediaQuery.devicePixelRatio * scale` = **2,6**. Na de FittedBox zijn er
   echter maar 2 / 1,3 = **1,54** echte pixels per logische pixel. Wie in de app op `MediaQuery.devicePixelRatio`
   een beeld maakt, maakt het dus 1,3 x 1,3 = 1,69 keer te groot.
3. **De paginaovergang maakt een beeld van de hele pagina.** Een route (auto_route `RouteType.adaptive`,
   `lib/routes/auto_router.dart:34`) gebruikt op Android de Flutter-standaard `ZoomPageTransitionsBuilder`
   (`flutter/lib/src/material/page_transitions_theme.dart:1094`; het thema van de app zet geen eigen overgang).
   Die legt tijdens de overgang een `SnapshotWidget` rond de inkomende én de uitgaande pagina
   (`page_transitions_theme.dart:419` en `:521`). `SnapshotWidget` neemt de verhouding uit MediaQuery
   (`flutter/lib/src/widgets/snapshot_widget.dart:143`, `:155`) en maakt `toImageSync(Offset.zero & size,
   pixelRatio: devicePixelRatio)` (`snapshot_widget.dart:314-316`): **1248 x 2,6 = 3245 bij 702 x 2,6 = 1826 px**.
   De driver rondt dat af naar **4096x2048**. Zonder de fout zou het 1920x1080 zijn.
4. **Waarom mipmaps (L=13).** De momentopname is een render-target zonder mipmaps
   (`engine/src/flutter/shell/common/rasterizer.cc:405-407`, `Mipmapped::kNo`). De overgang tekent ze met
   `FilterQuality.medium` (`page_transitions_theme.dart:1230-1255`, regel 1241) en verkleind: 3245 px op een
   scherm van 1920, maal de zoom 0,85 → 1,0 (inkomend, `:355-357`) of 1,0 → 1,05 (uitgaand, `:460-462`). Voor
   verkleind tekenen met `medium` heeft Skia een textuur met mipmaps nodig, dus maakt het er een kopie met de
   hele mipmapketen van: 4096 → 13 niveaus. Dit laatste stuk (de kopie) is gedrag van Skia (Ganesh); de
   Skia-bron zit niet in de SDK op de VM, dus dat heb ik niet regel voor regel kunnen nalezen.
5. **Rekensom.** Per overgang twee pagina's: elk een momentopname van 3245x1826 (opslag 4096x2048x4 = 32 MiB)
   plus een kopie met mipmaps (≈ 42,7 MiB): **tot ~150 MiB GPU-geheugen** in een paar honderd milliseconden,
   op een toestel met ~340 MB vrij. Dat past bij de log: vrij geheugen van ~340 naar 67 MB, daarna de
   lowmemorykiller. Bladeren op het startscherm opent geen nieuwe route en gaf dus geen probleem; het openen
   van een detailpagina is de eerste route-overgang.

Het verband "3245x1826 → 4096x2048 L=13" is berekend, niet op de TCL gemeten. Een widgettest bewijst wel het
eerste deel: een `SnapshotWidget` onder de upstream-scaler maakt op een scherm van 1920x1080 bij verhouding 2
een beeld van **3245x1826**, onder de nieuwe scaler **1920x1080** (`test/jt/jt_snapshot_size_test.dart`).

### 1.3 De 2048x2048 L=1

Schermgrote offscreen-lagen (1920x1080 → 2048x2048): op de detailpagina de `AnimatedSwitcher` van 1 s die de
pagina laat invloeien (`lib/routes/nested_details_screen.dart:85-88`, `FadeTransition` = `OpacityLayer` over de
hele pagina), de `FadeEdges`-laag rond de achtergrond (`lib/shaders/fade_edges.dart:102` `saveLayer`, gebruikt
in `lib/screens/shared/detail_scaffold.dart:227`) en de vervaging van de overgang zelf. Welke van deze precies
faalden, is uit de code niet af te leiden. Ze zijn hoogstens zo groot als het scherm; ze faalden omdat het
geheugen op dat moment al op was. Die laat ik ongemoeid.

### 1.4 Nagekeken en uitgesloten

- `lib/widgets/shared/ambient_blur.dart`: alleen in de videospeler (`lib/screens/video_player/video_player.dart:136`),
  instelling `ambientBlur` staat standaard uit. Niet op de detailpagina.
- `lib/widgets/shared/custom_shader_mask.dart` (`assets/gradient.png` 1024x768 als `ImageShader`): alleen in
  `DetailedBanner` op het startscherm (`home_banner_widget.dart:46`), niet op de detailpagina. 1024x768 →
  1024x1024 L=11, komt niet in de log voor.
- `BackdropFilter`: komt in `lib/` niet voor. `ImageFiltered`/`ImageFilter.blur`: alleen aanmeldscherm
  (`jt_login_background.dart`) en video-info.
- Kleurafleiding: `getDominantColor` (`detail_scaffold.dart:31-39`, `:131-157`) decodeert de poster (≤ 600x900
  via jt.6.14) en leest ze terug: 1024x1024 L=11, niet in de log. `dynamicPosterColors` staat in leanBack al uit
  (`client_settings_model.dart:114`).
- `FilterQuality.high/medium` in eigen code: alleen JT-logo, streamingdiensten, aanmeldscherm. Niet op de
  detailpagina.
- Hero: `nested_details_screen.dart:74-83` vliegt de poster (decode 520) schermvullend; vergroten vraagt geen
  mipmaps of laag.
- "Similar"/gerelateerd (`PosterRow` via `HorizontalList`): lui opgebouwd, elk item een poster van 520 px.

## 2. Fix

| Bestand | Wijziging |
|---|---|
| `lib/jt/memory/jt_render_budget.dart` (nieuw) | `jtScaledDevicePixelRatio(dpr, scale) = dpr / scale`; `jtAllowRouteSnapshots(klasse)` = niet in `low`; `jtPageTransitionsThemeFor(klasse)` = `null` (Flutter-standaard), of in `low` `ZoomPageTransitionsBuilder(allowSnapshotting: false)` voor Android (andere platformen: Flutter-standaard). |
| `lib/jt/memory/jt_memory_budget.dart` | globale `jtDeviceMemoryClass`, gezet door `jtApplyMemoryBudget()` (WP3.10). |
| `lib/widgets/media_query_scaler.dart` (upstream) | 1 hook: `devicePixelRatio: jtScaledDevicePixelRatio(...)` i.p.v. `* scale` (+ import). |
| `lib/theme.dart` (upstream) | 1 hook: `pageTransitionsTheme: jtPageTransitionsTheme()` in `ThemeData` (+ import). |
| `CUSTOMIZING.md` | paragraaf WP3.11, hook-telling 84 regels in 40 bestanden. |
| `test/jt/jt_render_budget_test.dart`, `test/jt/jt_snapshot_size_test.dart` (nieuw) | zie §3. |

`git diff --stat a9b74aa9..f0acc374` (zonder docs): 6 bestanden, +162 / -2 (`CUSTOMIZING.md` 10,
`jt_memory_budget.dart` 5, `jt_render_budget.dart` 41, `theme.dart` 2, `media_query_scaler.dart` 5,
`jt_render_budget_test.dart` 101). Geen Kotlin, geen manifest, geen andere schermen. Upstream geraakt: 2 bestanden,
elk 1 hookregel + 1 import.

**Waarom dit de texturen verlaagt.**

1. **Verhouding (alle leanBack-toestellen).** Logische grootte x verhouding is weer de schermgrootte (1248 x
   1,54 = 1920). De momentopname van een pagina is 1920x1080 in plaats van 3245x1826 (opslag 2048x2048 i.p.v.
   4096x2048), en de uitgaande pagina (zoom 1,0 → 1,05) wordt niet meer verkleind en heeft dus geen
   mipmap-kopie meer nodig. Geen zichtbaar verlies: de momentopname heeft nu precies de pixels van het scherm
   (eerder werd ze van 3245 naar 1920 verkleind). Daarom op alle leanBack-toestellen, ook de Mi Box. Andere
   gebruikers van de verhouding in de app: `AmbientBlur` (videospeler, standaard uit) wordt goedkoper;
   `screenshot_runner.dart` is een ontwikkeltool. Er zijn geen beeldbestanden met 2.0x/3.0x-varianten, dus de
   keuze van assets verandert niet. Tekst en vectoren tekent Flutter op de echte transformatie, los van deze
   waarde.
2. **Geen momentopnames in klasse `low` (TCL, Mi Box).** Met `allowSnapshotting: false` tekent de zoom-overgang de
   pagina's rechtstreeks (`_ZoomEnterTransitionPainter.paint`, `page_transitions_theme.dart:1355-1378`:
   transformatie + doorzichtigheid). Er is dan geen beeld van de pagina en geen mipmap-kopie meer: van ~150 MiB
   (vóór) of ~50 MiB (alleen fix 1) naar hoogstens één schermgrote laag (≤ 16 MiB in driveropslag) tijdens
   300 ms. Dezelfde animatie (zoom + vervagen). Risico: het rechtstreeks tekenen kost per beeld iets meer
   GPU-werk dan een beeld schalen; op een trage tv kan de overgang een beeld overslaan. Dat is niet gemeten.

Buiten klasse `low` en buiten Android verandert de overgang niet (`null` → standaard van Flutter). Web en Windows:
`MediaQueryScaler` staat daar uit (`leanBackMode` is buiten Android altijd `false`) en `jtDeviceMemoryClass`
blijft `null` (`jtApplyMemoryBudget` stopt meteen buiten Android), dus beide hooks geven het oude gedrag.

## 3. Kwaliteit

- `flutter analyze`: **No issues found** (`tests\wp3.11\flutter-analyze-jt615.log`).
- `flutter test` op de bouwcommit (zonder `JELLYFIN_FORGE_TEST`): **+294 ~1 -1**
  (`tests\wp3.11\flutter-test-jt615.log`). De enige fout is `test/widget_test.dart` (bekende upstream-fout). jt.6.14
  had 284/1/1; de 10 extra zijn `test/jt/jt_render_budget_test.dart` (beslisregel per klasse/platform, verhouding,
  `MediaQueryScaler` aan/uit).
- `test/jt/jt_snapshot_size_test.dart` (2 tests, na de bouw gecommit, raakt de apk niet): **2/2 groen**
  (`tests\wp3.11\flutter-test-snapshot-size.log`). Een `SnapshotWidget` op een testscherm van 1920x1080 bij
  verhouding 2 maakt onder de upstream-scaler een beeld van **3245x1826**, onder de jt.6.15-scaler **1920x1080**.
  Daarna opnieuw `flutter analyze`: No issues found. Volledige suite met deze test erbij: **296/1/1**, weer alleen `widget_test.dart` rood (`tests\wp3.11\flutter-test-volledig-na-bouw.log`).
- Bij de bouw meldde het script "Werkmap is niet schoon": dat was alleen dit testbestand (nog niet gecommit).
  Het zit niet in de apk; de apk is gebouwd van `f0acc374`.

## 4. Build

- Commits op `jt/wp3.11-detail`: `86541d8f` (fix + unit-test), `f0acc374` (CUSTOMIZING), daarna de commit met dit
  verslag en `jt_snapshot_size_test.dart`. Tag **`v0.11.1-jt.6.15`** (annotated, object `6ddadf35`) op
  **`f0acc374`**, alleen lokaal.
- Keten `tests\wp3.11\run-build-jt615.ps1` (kopie van jt.6.14, repo = `wt-wp3.11`, enkel `armeabi-v7a`,
  `-JtVersion 6.15`): pub get, analyze, test, apk. Start 14:43:47, klaar 14:58:51 (15 min). Log
  `tests\wp3.11\build-android-jt615.log`, status `build-status-jt615.txt`.
- **apk** `dist-android\NibeO-Streaming-AndroidTV-0.11.1-jt.6.15-armeabi-v7a.apk`, 76 098 216 bytes,
  **SHA256 `f232709c7ff627d31599cbc5bbcd36da5e65f360f72569f7f0abeba012adad84`** (= `.sha256`-bestand, zelf
  nagerekend).
- `aapt2 dump badging` (`tests\wp3.11\aapt2-badging-jt615.txt`):
  `package: name='be.thoelen.jtstreaming' versionCode='60151' versionName='0.11.1-jt.6.15'`,
  `application-label:'NibeO Streaming'`, `leanback-launchable-activity`, `native-code: 'armeabi-v7a'`.
  60151 > 60141 (jt.6.14).
- `apksigner verify --print-certs -v` (`tests\wp3.11\apksigner-jt615.txt`): v2 geverifieerd,
  `CN=JT-Streaming, O=fam. Thoelen, L=Belgium, C=BE`, certificaat-SHA-256
  **`e7bcbf44f7a9dc9575835e68745f3a88b3128b47b0e121d4d354a82eede60d3f`** = jt.6.14. Installeren als update kan.
- Toevallig dezelfde bestandsgrootte als jt.6.14 (76 098 216): de `.so`-bestanden staan op paginagrenzen in de apk.
  `lib/armeabi-v7a/libapp.so` (Dart-code) verschilt wel: SHA256 begint met `12CBB398…` (jt.6.14 `0116AC09…`).
  `libflutter.so` (motor, Impeller uit) is byte-gelijk aan die van jt.6.14 (`3B01CB37…`).

## 5. Niet gemeten / eerlijk

- Geen toegang tot de TCL of de Mi Box: niets op het toestel gemeten. De oorzaak is afgeleid uit de code en de
  driver-log; de rekensom 3245x1826 → 4096x2048 L=13 past exact, maar is niet op het toestel bevestigd
  (`dumpsys gfxinfo`/GPU-tracing ontbrak).
- Het maken van de mipmap-kopie door Skia is niet in de lokale bron na te lezen (Skia-bron ontbreekt in de SDK).
- Of de 2048x2048-lagen en de posters na de fix nog falen, hangt af van het vrije geheugen op het moment zelf;
  ze zijn wel hoogstens schermgroot.
- De vloeiendheid van de overgang zonder momentopname op de TCL en de Mi Box is niet gemeten.
- Upstream-voorstel (niet gedaan): de deling in `MediaQueryScaler` is ook upstream een fout; een PR kan pas
  met akkoord.
