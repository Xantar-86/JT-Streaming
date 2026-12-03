# WP3.10a — jt.6.14: geheugenfix beelden (TCL 1,8 GB RAM)

Issue THEAAA-219 (parent THEAAA-218). Engineer, 3 december 2026.
Branch `jt/wp3.10-geheugen` (worktree `src\wt-wp3.10`) vanaf `jt/wp3.9-impeller` = `30475e1f` (jt.6.13).
Broncommit `79d4419e`, tag `v0.11.1-jt.6.14` alleen lokaal. Niets gepusht, niet gemerged naar `jt/main`.

## 1. Analyse: waar gaat het geheugen heen bij bladeren?

Regelnummers verwijzen naar `30475e1f` (jt.6.13), tenzij anders vermeld.

### 1.1 Aangevraagde beeldgrootte bij Jellyfin

- `lib/providers/image_provider.dart:41-45` en `:93-96`: elke aanvraag gebruikt `fillWidth` + `fillHeight`
  + `quality=90` (`:8`).
- Jellyfin `MediaBrowser.Model/Drawing/DrawingUtils.cs:68-102` (`ResizeFill`): het beeld wordt zo geschaald
  dat het het hele vak vult (`Math.Min` van de twee verhoudingen), nooit groter dan het origineel.
- `lib/models/items/images_models.dart:42-45`, standaardwaarden van `fromBaseItem` (idem `fromBaseItemParent:133-136`):
  - backdrop `Size(2000, 2000)`: voor een 16:9-origineel 3840x2160 wordt dat 3556x2000, voor 1920x1080 het
    origineel zelf. **In de praktijk = (bijna) het origineel.**
  - thumb `Size(1200, 1200)`: 16:9 → 2134x1200, dus ook meestal het origineel (1920x1080).
  - primary `Size(600, 600)`: poster 2:3 → 600x900. Redelijk.
  - logo `Size(500, 500)`: logo's zijn breed en klein; niet aangeraakt.
- Uitzonderingen: `season_model.dart:68` vraagt de serieposter met `primary: Size(2000, 2000)` (→ tot 2000x3000);
  `person_model.dart:55` en `photos_model.dart:133` gebruiken `getOriginalSize: true` (personen in de
  castrij, foto's). Niet gewijzigd: personen staan niet in de filmrijen, foto's moeten origineel blijven.

### 1.2 Decodering

- `lib/util/fladder_image.dart:72-78`: **in leanBack (Android TV) decodeert upstream al via
  `ResizeImage(policy: fit, height: decodeHeight)` met `decodeHeight = 520` (`:35`).** De hypothese "decode op
  volle resolutie" klopt dus níet voor de posterrijen: elk beeld via `FladderImage` wordt op tv hoogstens
  520 px hoog gedecodeerd. Op web/Windows/telefoon decodeert `FladderImage` wél op volle grootte.
- `cached_network_image` 3.4.1 implementeert `loadImage(key, ImageDecoderCallback)`
  (`cached_network_image_provider.dart:126-132`), dus de `ResizeImage`-callback komt echt bij de decoder.
- `lib/widgets/navigation_scaffold/components/background_image.dart:94`: achtergrond achter de app 64 px hoog.
- `lib/screens/shared/detail_scaffold.dart:233-245`: backdrop op de detailpagina via `ResizeImage(height: maxHeight ~/ 1.5)`.
- Zonder `ResizeImage`, buiten het bladerpad:
  - `detail_scaffold.dart:31-38` + `:145-148`: `getDominantColor` → `PaletteGeneratorMaster.fromImageProvider`
    decodeert de poster (600x900 = 2,1 MiB) één keer per geopende detailpagina.
  - chapters (`video_progress_bar.dart:301`), fotoviewer, profiel-avatars (`jt_profile_widgets.dart:79`), Seerr.
  Niet gewijzigd (niet in de filmrijen; zie §5).
- Blurhash: `fladder_image.dart:56-64` decodeert 16x16 (1 KiB). Verwaarloosbaar.
- Tv-rij (`useTVExpandedLayout`, `tv_poster_row.dart:212-224`): per poster worden **twee** beelden gedecodeerd,
  `tvPosterLarge` (= backdrop, `item_base_model.dart:143`) en `tvPosterSmall` (= poster), ook als de poster niet
  gefocust is. Upstream-gedrag; de grootte ervan valt onder §1.1/§1.2.

### 1.3 Caches

- `PaintingBinding.instance.imageCache`: nergens aangepast (enige verwijzing `client_settings_page.dart:108`,
  `clear()` op knopdruk). Standaard 1000 beelden / 100 MiB (`flutter/lib/src/painting/image_cache.dart:18-19`)
  voor beelden die niet meer op het scherm staan, bovenop de beelden die wél zichtbaar zijn.
- Skia-resourcecache (GPU-texturen, offscreen lagen van blur/ShaderMask/FadeEdges, rastercache): de engine zet
  die op `breedte x hoogte x 12 x 4` (`engine/src/flutter/shell/common/shell.cc:1083-1091`): 1920x1080 → 94,9 MiB,
  3840x2160 → 379,7 MiB. Op Android met Skia worden gedecodeerde beelden als GPU-textuur bijgehouden; dat geheugen
  telt bij "Graphics/GL mtrack", niet bij de RSS. Dat past bij de logcat van de TCL: de app werd gedood met maar
  106 MB RSS + 70 MB swap, terwijl het hele systeem al zonder geheugen zat.
- Precaching: `precacheImage` alleen in de fotoviewer (`photo_viewer_screen.dart:552-560`). Niet in de filmrijen.
- Geheugendruk: Flutter regelt `onTrimMemory` al zelf. `FlutterActivityAndFragmentDelegate.java:1040-1043`
  (bij `TRIM_MEMORY_RUNNING_LOW` of hoger) → `notifyLowMemoryWarning` (Skia `performDeferredCleanup`,
  `rasterizer.cc:171-189`) + `sendMemoryPressureWarning` → `PaintingBinding.handleMemoryPressure` →
  `imageCache.clear()` (`painting/binding.dart:158-161`). Een eigen `didHaveMemoryPressure` zou dus niets
  toevoegen: niet gebouwd.

### 1.4 Ruwe schatting per scherm (RGBA = 4 bytes/pixel)

| Beeld | Aangevraagd (jt.6.13) | Gedecodeerd op tv | Volledige decode zou zijn |
|---|---|---|---|
| backdrop 16:9 (4K-origineel) | 3556x2000 (≈ origineel) | 924x520 = 1,83 MiB | 3840x2160 = 31,6 MiB |
| thumb 16:9 | 1920x1080 | 924x520 = 1,83 MiB | 7,9 MiB |
| poster 2:3 | 600x900 | 347x520 = 0,69 MiB | 2,06 MiB |
| seizoensposter | tot 2000x3000 | 347x520 = 0,69 MiB | 22,9 MiB |

- Tv-rij: 2,52 MiB per poster (backdrop + poster), bij ~7 opgebouwde posters per rij en 3 rijen ≈ 53 MiB zichtbaar.
  Gewone rij: 0,69 MiB per poster.
- Daarbovenop jt.6.13: tot 100 MiB in de beeldcache + tot 95 MiB (1080p) of 380 MiB (4K-tekenvlak) in de
  Skia-cache, plus tijdelijk geheugen om de grote originelen (tot 3840x2160, gecomprimeerd 1-3 MB) te downloaden
  en te decoderen voordat ze verkleind worden.
- Conclusie: de gedecodeerde beelden op het scherm zijn op tv al redelijk klein; het geheugen loopt op via
  (a) twee caches die op een 1,8 GB-toestel samen 195-480 MiB mogen worden en (b) originelen die voor elke
  poster binnenkomen en gedecodeerd worden.

### 1.5 Decoderen op layoutgrootte: bewust niet

Gevraagd was decoderen op weergavegrootte (layout x devicePixelRatio). In leanBack is dat er al in de vorm
van het vaste plafond 520 px. Layoutgebaseerd decoderen levert hier weinig op en brengt risico:
- tv-rij: posterhoogte = `350 / 0,67^0,55 x 0,7` ≈ 305 logische px (`tv_poster_row.dart:72-76`, posterSize 1,0);
  bij DPR 2 is dat 610 fysieke px (> 520, dus geen winst), bij DPR 1,5 458 px (hoogstens 22 % winst);
- bij focus animeert de breedte van het vak (`tv_poster_row.dart:78-83`, 200 ms); een decodeergrootte die van
  het vak afhangt, geeft bij elke focus een nieuwe decodeer-sleutel en een flits van het beeld;
- bij `BoxFit.cover` in een vak dat breder is dan het beeld, wordt een hoogte-gebaseerde decode onscherp.
Daarom: de aanvraag verkleind (§2.3) en de caches begrensd (§2.1-2.2); de decodeerhoogte ongewijzigd.

## 2. Wijzigingen (`git diff --stat 30475e1f 79d4419e`)

```
 CUSTOMIZING.md                                     |  10 +-
 .../kotlin/nl/jknaapen/fladder/MainActivity.kt     |  21 ++++
 lib/jt/memory/jt_image_request.dart                |  61 +++++++++
 lib/jt/memory/jt_memory_budget.dart                |  87 +++++++++++++
 lib/main.dart                                      |   2 +
 lib/models/items/images_models.dart                |  29 ++++-
 test/jt/jt_memory_budget_test.dart                 | 136 +++++++++++++++++++++
 7 files changed, 339 insertions(+), 7 deletions(-)
```

Volledige diff: `tests\wp3.10\diff-jt613-jt614-volledig.txt`. Upstream-bestanden: 3 (hooks `wp3.10-geheugen`:
`main.dart` 1 regel, `images_models.dart` 2 blokken, `MainActivity.kt` 1 kanaal). `git grep -c "JT-HOOK" -- lib ":!lib/jt"`
= 82 regels in 39 bestanden (was 79/38).

### 2.1 Beeldcache begrensd op toestellen met weinig RAM

`lib/jt/memory/jt_memory_budget.dart`. Bij de start (`main.dart`, vóór de bootstrap) vraagt de app via het
kanaal `be.jt.streaming/memory` (`MainActivity.kt`) `ActivityManager.MemoryInfo.totalMem` en
`ActivityManager.isLowRamDevice()` op. Klasse `low` = low-RAM-vlag of `totalMem` ≤ 2,25 GiB (een "2 GB"-toestel
meldt 1,7-1,95 GiB; de TCL 1807408 kB = 1,72 GiB; een "3 GB"-toestel > 2,5 GiB). Dan:
`imageCache.maximumSizeBytes = 48 MiB`, `maximumSize = 200`. Klasse `normal`: niets gewijzigd (Flutter-standaard
100 MiB / 1000, al begrensd).
**Effect:** de niet-zichtbare beelden kosten hoogstens 48 MiB in plaats van 100 MiB (−52 MiB in het slechtste geval).
Met 0,69-1,83 MiB per beeld blijven er nog 26-70 beelden in de cache: terug naar een net bezochte rij laadt
uit de cache, verder terug uit de schijfcache (geen netwerk).

### 2.2 Skia-resourcecache begrensd op dezelfde toestellen

Zelfde functie: `SystemChannels.skia.invokeMethod('Skia.setResourceCacheMaxBytes', 48 MiB)`. De engine verwerkt
dat in `shell.cc:1475-1487` en markeert het als gebruikerswaarde; een latere schermwijziging overschrijft het niet
(`rasterizer.cc:1113-1120`, `from_user`). Komt de waarde vóór het tekenvlak, dan past de rasterizer hem toe zodra
het tekenvlak er is (`rasterizer.cc:85`). Met Impeller zou de oproep niets doen; jt.6.13/6.14 draaien op Skia.
**Effect:** 48 MiB in plaats van 94,9 MiB (1080p) of 379,7 MiB (4K-tekenvlak): −47 tot −332 MiB in het slechtste
geval. Skia mag het plafond tijdelijk overschrijden voor wat een frame nodig heeft en ruimt daarna op; het risico
is iets meer herberekening van offscreen lagen (blur) bij het scrollen, geen fout.

### 2.3 Kleinere aanvraag op Android TV

`lib/jt/memory/jt_image_request.dart` (`jtCapImageRequest`), aangeroepen vanuit `images_models.dart`
(`fromBaseItem`, `fromBaseItemParent`), alleen als `argumentsStateProvider.leanBackMode` waar is (elk Android
TV-toestel, ongeacht RAM):
- backdrop `fill` hoogstens 1280x720 (was 2000x2000), thumb hoogstens 1280x720 (was 1200x1200 → 1200x720),
  primary hoogstens 600x600 (standaard al 600; seizoensposter was 2000x2000).
- `getOriginalSize: true` blijft ongewijzigd (geen sleutel-achtervoegsel, origineel).
- Cachesleutel krijgt `_jt<b>x<h>` als de grootte wijzigt, zodat de oude grote bestanden uit de schijfcache van
  jt.6.13 niet onder dezelfde sleutel blijven terugkomen.
**Effect:** een 4K-backdrop komt binnen als 1280x720 (gecomprimeerd naar schatting ~0,1-0,3 MB in plaats van
1-3 MB, niet gemeten); een
volledige decode kost hoogstens 3,5 MiB in plaats van 31,6 MiB. De gedecodeerde grootte in de cache blijft
924x520 (FladderImage-plafond 520 ≤ 720), dus **geen zichtbaar verschil**: alle decodeerhoogtes op tv
(520, 64, schermhoogte/1,5) liggen onder de nieuwe aanvraag. Seizoensposter: 600x900 in plaats van tot
2000x3000.
Web en Windows: `leanBackMode` is daar onwaar → identieke URL's en sleutels als jt.6.13 (unit-test).

### 2.4 Schatting vóór/na (TCL, slechtste geval, alleen beelden en caches)

| Post | jt.6.13 | jt.6.14 |
|---|---|---|
| Zichtbare beelden (tv-rij, 3 rijen) | ~53 MiB | ~53 MiB (ongewijzigd) |
| Beeldcache (niet zichtbaar) | ≤ 100 MiB | ≤ 48 MiB |
| Skia-cache | ≤ 95 MiB (1080p) / 380 MiB (4K) | ≤ 48 MiB |
| Tijdelijke decode per backdrop | tot 31,6 MiB | tot 3,5 MiB |
| **Plafond samen** | **~280-565 MiB** | **~150 MiB** |

Dit zijn plafonds uit de broncode, geen metingen. Welk deel op de TCL werkelijk volliep, moet de meting via adb
uitwijzen (§6).

## 3. Kwaliteit

- `flutter analyze`: **No issues found** (`tests\wp3.10\flutter-analyze-jt614.log`).
- `flutter test` (zonder `JELLYFIN_FORGE_TEST`): **284 geslaagd, 1 overgeslagen, 1 mislukt** (`tests\wp3.10\flutter-test-jt614.log`).
  De mislukte is de bekende upstream-test `test/widget_test.dart` (Counter increments smoke test, geen ProviderScope).
  jt.6.13 had 267/1/1; het verschil zijn de 17 nieuwe tests.
- Nieuw: `test/jt/jt_memory_budget_test.dart` (17 tests, apart 17/17 groen: `tests\wp3.10\flutter-test-memory.txt`):
  klasse per RAM (TCL 1807408 kB → low, grens 2,25 GiB, 3 GB → normal, isLowRamDevice wint, onbekend → normal),
  plafonds per klasse, aanvraaggrootte in/buiten leanBack, nooit vergroten, aanvraag ≥ decodeerhoogte 520,
  sleutel-achtervoegsel, RGBA-schatting.
- Kotlin-kanaal: alleen via de build gecompileerd (geen apart Kotlin-testje); de string `be.jt.streaming/memory`
  staat in `classes3.dex` en in `libapp.so`.

## 4. Build

- Script `tests\wp3.10\run-build-jt614.ps1` → kopie van `tool/jt/build-android.ps1` met repo `wt-wp3.10`,
  enkel `--target-platform android-arm` (`tests\wp3.10\build-android-v7a.ps1`), `-JtVersion 6.14`.
  Bouw 18:19-18:31 (12 min), exit 0 (`tests\wp3.10\build-status-jt614.txt`, `build-android-jt614.log`).
- `dist-android\NibeO-Streaming-AndroidTV-0.11.1-jt.6.14-armeabi-v7a.apk` (76 098 216 bytes) + `.sha256`
  + `LEESMIJ-jt.6.14.md`.
- SHA256 `80854850e05c3b45b542fa4f61aca61a128e1ad4e0642cda3a7f828efc0fad55`.

Bewijs `tests\wp3.10\apk-bewijs-jt614.txt`:

```
aapt dump badging:
package: name='be.thoelen.jtstreaming' versionCode='60141' versionName='0.11.1-jt.6.14' ...
leanback-launchable-activity: name='nl.jknaapen.fladder.MainActivity'
native-code: 'armeabi-v7a'

apksigner verify --print-certs (jt.6.14):
Signer #1 certificate DN: CN=JT-Streaming, O=fam. Thoelen, L=Belgium, C=BE
Signer #1 certificate SHA-256 digest: e7bcbf44f7a9dc9575835e68745f3a88b3128b47b0e121d4d354a82eede60d3f
apksigner jt.6.13: e7bcbf44f7a9dc9575835e68745f3a88b3128b47b0e121d4d354a82eede60d3f   (gelijk)

AndroidManifest: io.flutter.embedding.android.EnableImpeller = false   (zoals jt.6.13)
libapp.so bevat: be.jt.streaming/memory, JT-geheugen, Skia.setResourceCacheMaxBytes, _jt
classes3.dex bevat: be.jt.streaming/memory
libflutter.so jt.6.13 = jt.6.14 = 3b01cb37...a0e176c5 (byte-gelijk)
```

versionCode 60141 > 60131 (jt.6.13): installeerbaar als update met dezelfde sleutel.

## 5. Niet gedaan / niet gemeten (eerlijk)

- **Niets op de TCL of de Mi Box gemeten.** Geen toegang vanaf de VM. Het effect is een berekend plafond uit de
  broncode (§2.4), geen gemeten winst. Meten doet Claude via adb (§6).
- Niet bewezen welk deel (beeldcache, Skia-cache, tijdelijke decodes, iets anders zoals de Dart-heap) op de TCL
  de grootste was. Als jt.6.14 nog gedood wordt, zegt `dumpsys meminfo` (Graphics vs Native Heap) waar verder te zoeken.
- Geen layoutgebaseerde decodering (§1.5). Geen wijziging aan `getDominantColor`, personen, foto's, chapters.
- Mogelijke vervolgstap als het niet volstaat (niet gebouwd, zou een zichtbare wijziging zijn): in de tv-rij het
  grote backdrop-beeld pas laden bij focus in plaats van voor elke poster (−1,83 MiB per niet-gefocuste poster).
- Mi Box (2 GB) valt ook in klasse `low`: daar gelden dezelfde plafonds. Verwacht: hooguit iets vaker een
  beeld opnieuw uit de schijfcache. Web/Windows: ongewijzigd (unit-test + `kIsWeb`/platformcontrole), niet
  opnieuw gebouwd in dit werkpakket.

## 6. Meten op de TCL (voorstel voor Claude via adb)

Zie ook `dist-android\LEESMIJ-jt.6.14.md`.

```
adb install -r NibeO-Streaming-AndroidTV-0.11.1-jt.6.14-armeabi-v7a.apk
adb shell wm size & adb shell wm density
adb logcat -d -s flutter | findstr JT-geheugen        (verwacht klasse=low imageCache=48 MiB/200 skia=48 MiB)
adb shell dumpsys meminfo be.thoelen.jtstreaming > voor.txt
   ... 2 minuten bladeren door filmrijen + bibliotheek Films ...
adb shell dumpsys meminfo be.thoelen.jtstreaming > na.txt
adb logcat -d | findstr /i lowmemorykiller
adb shell cat /proc/meminfo | findstr /i "MemAvailable SwapFree"
```
