# WP3.12 (THEAAA-224): GPU-/beeldgeheugen klasse low, jt.6.16

Parent THEAAA-221. Vertrek: `jt/wp3.11-detail` 409837bb (jt.6.15). Branch `jt/wp3.12-geheugen`,
worktree `src\wt-wp3.12`. Codecommit **5aba2627**, tag `v0.11.1-jt.6.16` (tag-object cb4584c2) **alleen lokaal**.
Niets gepusht, niet gemerged naar `jt/main`, geen workflow, geen iOS-werk.

## 1. Probleem (adb-test jt.6.15 op de TCL, comment f1c513c2 op THEAAA-221)

Detailpagina 1 opent, maar na scrollen, terug en detailpagina 2 zakt MemAvailable in enkele seconden van
~315 MB naar 63 MB en de app wordt gedood. IMGSRV faalt op 6x `512x1024 L=11` (posters met mipmaps),
2x `512x512 L=1` en 2x `256x512 L=1` (render targets). `dumpsys meminfo` telt het GPU-geheugen op deze
PowerVR-driver niet mee (Graphics = 0).

## 2. Wat ik in de bron vond

1. **Flutter maakt altijd mipmaps, ongeacht FilterQuality.** `engine/src/flutter/lib/ui/painting/image_decoder_skia.cc`
   r. 203-209: `SkImages::CrossContextTextureFromPixmap(context, pixmap, true /* buildMips */, ...)`. Elk
   gedecodeerd beeld wordt bij het opladen een textuur met volledige mipmapketen (+33 %). `FilterQuality` van
   de widget bepaalt alleen hoe er gesampled wordt, niet wat er opgeladen wordt.
2. **De PowerVR-driver rondt texturen af naar machten van 2.** De logmaten tonen het: een poster die
   FladderImage op 520 px hoog decodeert (2:3 → 347x520) verschijnt als `512x1024 L=11` (L = log2(1024)+1),
   de momentopname van jt.6.15 (3245x1826) als `4096x2048`. Zo kost één poster 512x1024x4x4/3 = **2,67 MiB**
   op de GPU, terwijl Flutter er in de beeldcache 0,69 MiB voor telt (factor 3,9).
3. **Het startscherm houdt zijn beelden vast onder de detailpagina.** `MaterialPageRoute` is ondoorzichtig:
   de Overlay tekent het startscherm niet meer, maar houdt het gemonteerd (`maintainState`) met
   `TickerMode(enabled: false)` (`overlay.dart` r. 878-886). Elke `Image`-widget daarin blijft op zijn
   beeld geabonneerd, dus de beelden blijven "live" en hun texturen blijven bestaan. De beeldcachelimiet
   geldt niet voor live beelden.
4. **De beeldcache telt geen GPU-bytes.** 48 MiB / 200 beelden (jt.6.14) aan posters van 347x520 = ~70
   posters = tot ~185 MiB op de GPU.
5. FladderImage (`lib/util/fladder_image.dart`) is de centrale beeld-widget (posters, backdrops, cast,
   logo's). Hoofdstukbeelden gebruiken `CachedNetworkImage` zonder decodemaat (Jellyfin levert ze tot
   1200 px breed → 2048x1024 op PowerVR = ~10,7 MiB per beeld). De backdrop bovenaan de detailpagina
   (`detail_scaffold.dart`) decodeert al op `maxHeight / 1,5` (~460 px → 1024x512): niet gewijzigd.

## 3. Maatregelen (alleen klasse `low`: TCL 55P7L en Mi Box S)

Geschatte besparing = GPU-bytes volgens de afronding naar machten van 2 + mipmaps (zie §2). Niet op het
toestel gemeten (§8).

| # | Maatregel | Waar | Geschatte besparing |
|---|---|---|---|
| M1 | **Decode net onder een macht van 2.** `JtGpuFriendlyResizeImage` (zelfde rekenwijze als `ResizeImage(fit, height)`, daarna hoogstens 0,7x kleiner als de textuur daardoor een macht van 2 kleiner wordt). Poster 347x520 → 256x383 (512x1024 → 256x512); 16:9 924x520 → 909x512 (1024x1024 → 1024x512); vierkant 520 → 512 (1024² → 512²). | `jt_gpu_image.dart`, hook in FladderImage | poster 2,67 → 0,67 MiB (**-2,0 MiB per poster, 4x**); 16:9-beeld 5,33 → 2,67 MiB (-2,67 MiB). Met ~40 posters op het startscherm en ~20 op een detailpagina: **~-120 MiB** |
| M2 | **Pagina onder een andere pagina laat haar beelden los.** FladderImage tekent geen `FadeInImage` als `TickerMode` uit staat (= de Overlay heeft de pagina onder een ondoorzichtige pagina gezet). Dialogen en menu's zijn niet ondoorzichtig: daarachter blijft alles staan. | hook in FladderImage | het hele startscherm onder de detailpagina: ~40 live beelden, met M1 ~27 MiB, in jt.6.15 ~107 MiB. Ook detailpagina 1 onder detailpagina 2 (via "Vergelijkbaar"/cast) en alles onder de speler. |
| M3 | **Beeldcache 20 MiB / 100 beelden, Skia-resourcecache 24 MiB** (was 48/200/48). | `JtMemoryBudget.low` | cache: max. ~185 MiB GPU (jt.6.15-posters) → met M1 ~34 MiB (20 MiB x 1,7): **tot -150 MiB**; Skia: **-24 MiB** plafond voor tussenlagen/render targets |
| M4 | **Beeldcache leegmaken 700 ms na elke routewissel** (`JtMemoryRouteObserver` via `RootStackRouter.config(navigatorObservers:)`, auto_route geeft hem door aan de geneste navigator van het startscherm). 700 ms = na de zoomovergang (300 ms), dus nadat M2 de beelden losliet. `clear()` raakt geen beelden die nog op het scherm staan. | `jt_memory_monitor.dart`, hook in `main.dart` | wat niet meer gebruikt wordt (tot 20 MiB getelde pixels ≈ 34 MiB GPU) is weg vóór de volgende pagina laadt |
| M5 | **"Vergelijkbaar" 16 i.p.v. 50 items.** | hook in `related_provider.dart` | klein: de rij is lui (ListView), alleen zichtbare items + `cacheExtent` worden gedecodeerd. Wint vooral JSON/modellen en minder beelden bij doorbladeren. Eerlijk: weinig GPU-winst. |
| M6 | **Hoofdstukbeelden op 256 px hoog decoderen** (`memCacheHeight`). | hook in `chapter_row.dart` | alleen bij films met hoofdstukbeelden: 10,7 → 0,67 MiB per beeld, ~7 zichtbaar: **~-70 MiB** |
| M7 | **Logregel `JT-geheugen`** bij elke routewissel en elke 10 s (§6). | `jt_memory_monitor.dart`, `memorySnapshot` in `MainActivity.kt` | – (meetbaarheid) |

**Bewust niet gedaan:**

- **FilterQuality.low/none**: bespaart op deze engine 0 bytes. De mipmaps worden bij het opladen gemaakt
  (§2.1), niet bij het tekenen. Een andere FilterQuality zou alleen de beeldkwaliteit verlagen.
- **Cast begrenzen**: de castrij is lui; alleen zichtbare personen worden gedecodeerd. Een grens zou
  informatie verbergen zonder GPU-winst.
- **maintainState uit / pagina's opnieuw opbouwen**: zou de focus en scrollpositie van het startscherm
  verliezen. M2 houdt de widgetboom (focus, scrollpositie, geladen rijen) en laat alleen de beelden los.
- Backdrop bovenaan de detailpagina: decodeert al op ~460 px (1024x512, ~2,67 MiB), één per pagina.

## 4. Diff-overzicht (409837bb..5aba2627)

```
 CUSTOMIZING.md                                     |  13 +-
 .../kotlin/nl/jknaapen/fladder/MainActivity.kt     |  14 ++   (memorySnapshot)
 lib/jt/memory/jt_gpu_image.dart                    | 179 +++   (nieuw: M1, beslissingen M2/M5/M6)
 lib/jt/memory/jt_memory_budget.dart                |  17 +-    (M3, monitor starten)
 lib/jt/memory/jt_memory_monitor.dart               | 158 +++   (nieuw: M4, M7)
 lib/main.dart                                      |   2 +     (hook observers)
 lib/providers/related_provider.dart                |   5 +-    (hook M5)
 lib/screens/shared/media/chapter_row.dart          |   3 +     (hook M6)
 lib/util/fladder_image.dart                        |  15 +-    (hooks M1, M2)
 test/jt/jt_gpu_image_test.dart                     | 253 +++   (nieuw)
 test/jt/jt_memory_budget_test.dart                 |   8 +-
 test/jt/jt_memory_monitor_test.dart                |  91 +++   (nieuw)
 12 files changed, 741 insertions(+), 17 deletions(-)
```

`JT-HOOK`-markeringen buiten `lib/jt`: 89 regels in 43 bestanden (was 84 in 40). Alle nieuwe hooks heten
`wp3.12-geheugen`. Buiten klasse `low` geeft elke beslisfunctie de upstreamwaarde terug
(`ResizeImage(fit, height: decodeHeight)`, limit 50, geen `memCacheHeight`, geen observer, geen
`TickerMode`-afhankelijkheid). Web en Windows hebben geen klasse (`jtDeviceMemoryClass == null`) en
veranderen dus niet; Android-toestellen boven 2,25 GiB ook niet.

## 5. Tests

- `flutter analyze`: **No issues found** (`tests\wp3.12\analyze.txt`, `flutter-analyze-jt616.log`).
- `flutter test` (volledig, in de bouwketen): **321 geslaagd, 1 overgeslagen, 1 gefaald**; de enige fout is
  de bekende upstream `test/widget_test.dart` (Counter increments smoke test, geen ProviderScope).
  jt.6.15 was 294/1/1. Log: `tests\wp3.12\flutter-test-jt616.log` (en `flutter-test.txt`, zelfde uitkomst).
- Nieuwe tests (25):
  - `test/jt/jt_gpu_image_test.dart`: machten van 2 en GPU-schatting (poster = 2,67 MiB), fit-berekening,
    `jtGpuFriendlySize` (poster, 16:9, vierkant, al-macht-van-2, nooit onder 0,7x), beslissingen per klasse
    (low/normal/null) voor M1/M2/M5/M6; **echte decode** van een PNG via de provider (1000x1500: upstream
    346x520, low 256x384; 1280x720: upstream 924x520, low 909x512); cachesleutel ≠ upstream;
    **widgettests**: FladderImage zonder `FadeInImage` bij `TickerMode` uit in low, ongewijzigd in normal,
    en echte navigatie (push → startpagina laat los na de overgang; pop → beeld meteen terug).
  - `test/jt/jt_memory_monitor_test.dart`: MemAvailable/VmRSS-parser, logregel (alle velden en `?`),
    observers alleen in low en één per navigator.
  - `test/jt/jt_memory_budget_test.dart`: low = 20 MiB / 100 / Skia 24 MiB.

## 6. De logregel `JT-geheugen`

Alleen in klasse low, via `debugPrint` (logcat-tag `flutter`), bij de start, bij elke push/pop/vervang/
verwijder en 700 ms later (na het leegmaken), en elke 10 s:

```
JT-geheugen: [push DetailsRoute] MemAvailable=307 MB (drempel 216 MB) beeldcache=42/100 beelden 15.0/20 MiB live=30 wachtend=2 skiaMax=24 MiB rss=138 MB nativeHeap=50.0 MiB gpu=niet-leesbaar
```

- `MemAvailable` uit `/proc/meminfo` (door de app zelf gelezen) = **de bruikbare maat**: wat het hele
  systeem nog heeft, inclusief wat de GPU-driver opslokt. `drempel` = `ActivityManager.MemoryInfo.threshold`
  (onder die waarde begint Android processen te doden).
- `beeldcache=a/b beelden x/y MiB`: beelden en gedecodeerde pixels in de Flutter-cache t.o.v. de limiet.
  Op de GPU kost dat met M1 ongeveer 1,7x, zonder M1 tot 3,9x.
- `live`: beelden die nu door een widget gebruikt worden (ook op verborgen pagina's, zonder M2);
  `wachtend`: nog aan het laden/decoderen.
- `skiaMax`: ingesteld plafond van de Skia-resourcecache (het werkelijke gebruik is niet uitleesbaar).
- `rss` uit `/proc/self/status`, `nativeHeap` = `Debug.getNativeHeapAllocatedSize()`.
- `gpu=niet-leesbaar`: **eerlijk**: Flutter/Skia hebben geen API voor het actuele textuurgebruik, en op deze
  PowerVR-driver telt ook Android het niet (`dumpsys` Graphics = 0). Een daling van MemAvailable bij gelijke
  rss is het GPU-deel.

## 7. Build

- Keten `tests\wp3.12\run-build-jt616.ps1` (pub get, analyze, test, apk) met
  `tests\wp3.12\build-android-v7a.ps1 -JtVersion 6.16` (kopie van de jt.6.15-scripts, repo = wt-wp3.12),
  15:44 → 15:59 (15 min), exit 0. Gewoon script, niet parallel, enkel `armeabi-v7a`.
- `dist-android\NibeO-Streaming-AndroidTV-0.11.1-jt.6.16-armeabi-v7a.apk`, 76 114 600 bytes,
  **SHA-256 `a5a6661d1d636ad9caaaeca5ef4db213ace68210bb8cea426269bfdbf3b7bbeb`** (+ `.sha256`).
- `libapp.so` sha256 31b0cc02…caf22; bevat `JtGpuFriendlyResizeImage`, `JtMemoryRouteObserver`,
  `memorySnapshot`, `gpu=niet-leesbaar` (code zit in de apk).

`aapt2 dump badging` (`tests\wp3.12\aapt2-badging-jt616.txt`):

```
package: name='be.thoelen.jtstreaming' versionCode='60161' versionName='0.11.1-jt.6.16' platformBuildVersionName='17' platformBuildVersionCode='37' compileSdkVersion='37' compileSdkVersionCodename='17'
minSdkVersion:'24'
targetSdkVersion:'37'
application-label:'NibeO Streaming'
leanback-launchable-activity: name='nl.jknaapen.fladder.MainActivity'  label='' icon='' banner=''
native-code: 'armeabi-v7a'
```

`apksigner verify --verbose --print-certs` (`tests\wp3.12\apksigner-jt616.txt`):

```
Verified using v2 scheme (APK Signature Scheme v2): true
Number of signers: 1
Signer #1 certificate SHA-256 digest: e7bcbf44f7a9dc9575835e68745f3a88b3128b47b0e121d4d354a82eede60d3f
```

Certificaat = dat van jt.6.15 (e7bcbf44…0d3f), versionCode 60161 > 60151 → installeert als update.

## 8. Wat er zichtbaar verandert op `low` (TCL én Mi Box S)

- Posters worden op ~383 px hoog gedecodeerd i.p.v. 520 px; ze staan ~385 px hoog op het scherm, dus
  geen zichtbaar verschil verwacht. 16:9-beelden 512 i.p.v. 520 px: niet zichtbaar.
- **Terug naar het startscherm**: de posters laden opnieuw (eerst de blurhash/lege tegel, dan inschuiven
  zoals bij de eerste keer), omdat ze onder de detailpagina losgelaten en uit de cache gehaald zijn.
  Focus, scrollpositie en geladen rijen blijven behouden. Hetzelfde na het sluiten van de speler.
- Door de kleinere cache laden posters bij heen-en-weer scrollen vaker opnieuw (kort blurhash).
- "Vergelijkbaar" toont hoogstens 16 titels i.p.v. 50.
- Hoofdstukbeelden zijn op 256 px gedecodeerd (staan ~245 px hoog): niet zichtbaar.
- Elke 10 s een `JT-geheugen`-regel in logcat.
- Klasse `normal`, web en Windows: niets.

## 9. Wat NIET gemeten is

- **Niet op de TCL of de Mi Box getest**: geen toestel, geen adb vanaf deze VM. Of detailpagina 1 →
  scrollen → terug → detailpagina 2 t/m 6 nu overleeft, is pas bewezen na de adb-test van de board.
- De besparingen in §3 zijn **schattingen** uit de afronding naar machten van 2 die de IMGSRV-meldingen
  tonen, niet gemeten GPU-bytes. Het aantal live beelden per scherm (~40 startscherm, ~20 detail) is
  geschat uit de rijopbouw (zichtbare items + `cacheExtent` 250), niet geteld.
- Het werkelijke Skia/GPU-gebruik blijft onleesbaar (§6); MemAvailable is de proxy.
- Of de driver ook render targets (de `512x512 L=1`) afrondt, en hoeveel de Skia-limiet van 24 MiB daar
  wint, is niet gemeten.
- Geen live server-test (geen forge-test-login gebruikt), geen GUI-test van de apk.

## 10. Testscenario voor de board

Zie `dist-android\LEESMIJ-jt.6.16.md`.
