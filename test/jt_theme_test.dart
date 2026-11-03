import 'package:flutter/material.dart';

import 'package:flutter_test/flutter_test.dart';

import 'package:fladder/jt/jt_home.dart';
import 'package:fladder/jt/jt_theme.dart';
import 'package:fladder/jt/profiles/jt_profile_widgets.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/theme.dart';

void main() {
  group('JtHome.arrange', () {
    test('orders tagged rows by JtTheme.homeRows and keeps the order within a row type', () {
      const libA = SizedBox(key: JtRowKey(JtHomeRow.latestPerLibrary, 'a'));
      const libB = SizedBox(key: JtRowKey(JtHomeRow.latestPerLibrary, 'b'));
      const nextUp = SizedBox(key: JtRowKey(JtHomeRow.nextUp));
      const live = SizedBox(key: JtRowKey(JtHomeRow.liveTv));
      const untagged = SizedBox(key: ValueKey('other'));

      final arranged = JtHome.arrange([libA, untagged, nextUp, libB, live]);

      final expected = [...JtTheme.homeRows.where((r) => r != JtHomeRow.banner)];
      int pos(JtHomeRow row) => expected.indexOf(row);
      final rows = arranged.map((w) => w.key is JtRowKey ? (w.key as JtRowKey).row : null).toList();
      final tagged = rows.nonNulls.toList();
      for (var i = 1; i < tagged.length; i++) {
        expect(pos(tagged[i - 1]) <= pos(tagged[i]), isTrue);
      }
      expect(arranged.indexOf(libA) < arranged.indexOf(libB), isTrue);
      expect(arranged.last, untagged);
      expect(arranged.length, 5);
    });
  });

  group('JtTheme', () {
    test('channel tiles are landscape', () {
      expect(FladderItemType.tvchannel.aspectRatio, greaterThan(1));
      expect(FladderItemType.movie.aspectRatio, 0.55);
    });

    test('default scheme uses the JT accent', () {
      final scheme = FladderTheme.defaultScheme(Brightness.dark);
      if (JtTheme.exactAccent) expect(scheme.primary, JtTheme.accent);
      final theme = FladderTheme.theme(scheme, DynamicSchemeVariant.tonalSpot);
      if (JtTheme.exactAccent) expect(theme.colorScheme.primary, JtTheme.accent);
    });

    test('radius comes from JtTheme', () {
      expect(FladderTheme.smallShape.borderRadius, BorderRadius.circular(JtTheme.radiusSmall));
    });
  });

  group('NibeO-huisstijl', () {
    test('accent is NibeO cyan with dark text on it', () {
      expect(JtTheme.accent, const Color(0xFF4FE0FF));
      expect(JtTheme.onAccent, const Color(0xFF03060E));
      // WCAG: (L1 + 0.05) / (L2 + 0.05) >= 4.5 voor gewone tekst op knoppen.
      double ratio(Color a, Color b) {
        final la = a.computeLuminance(), lb = b.computeLuminance();
        return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
      }

      expect(ratio(JtTheme.onAccent, JtTheme.accent), greaterThan(12.9));
      expect(ratio(JtTheme.onAccent, JtTheme.accentMid), greaterThan(4.5));
      expect(ratio(JtTheme.onAccent, JtTheme.accentSecond), greaterThan(4.5));
    });

    test('dark theme uses the NibeO colours after the upstream scheme rebuild', () {
      final source = FladderTheme.defaultScheme(Brightness.dark);
      final theme = FladderTheme.theme(source, DynamicSchemeVariant.tonalSpot);
      final s = theme.colorScheme;
      expect(s.primary, JtTheme.accent);
      expect(s.onPrimary, JtTheme.onAccent);
      expect(s.secondary, JtTheme.accentMid);
      expect(s.tertiary, JtTheme.accentSecond);
      if (JtTheme.brandDarkSurfaces) {
        expect(s.surface, JtTheme.darkBackground);
        expect(s.surfaceContainerLow, JtTheme.darkPanel);
        expect(s.onSurface, JtTheme.darkText);
        expect(s.onSurfaceVariant, JtTheme.darkTextSoft);
        expect(theme.scaffoldBackgroundColor, JtTheme.darkBackground);
        expect(s.surfaceContainerHighest.computeLuminance(), greaterThan(s.surfaceContainerLow.computeLuminance()));
      }
    });

    test('light theme keeps the readable Material 3 tint unless exactAccentInLight', () {
      final theme = FladderTheme.theme(FladderTheme.defaultScheme(Brightness.light), DynamicSchemeVariant.tonalSpot);
      if (JtTheme.exactAccentInLight) {
        expect(theme.colorScheme.primary, JtTheme.accent);
      } else {
        expect(theme.colorScheme.primary, isNot(JtTheme.accent));
        expect(theme.colorScheme.surface, isNot(JtTheme.darkBackground));
      }
    });

    test('a colour chosen by the user is left alone', () {
      final own = ColorScheme.fromSeed(seedColor: const Color(0xFF2E7DFF), brightness: Brightness.dark);
      final theme = FladderTheme.theme(own, DynamicSchemeVariant.tonalSpot);
      expect(theme.colorScheme.primary, isNot(JtTheme.accent));
      expect(theme.colorScheme.surface, isNot(JtTheme.darkBackground));
    });

    test('profile initials stay readable on every palette colour', () {
      for (final name in ['Jochen', 'Lotte', 'Mila', 'Oma Rita', 'Ibe', 'Linds', 'Nio', 'A', 'B', 'C', 'D', 'E']) {
        final bg = jtAvatarColor(name);
        final fg = jtAvatarTextColor(bg);
        final lb = bg.computeLuminance(), lf = fg.computeLuminance();
        final ratio = (lb > lf ? lb + 0.05 : lf + 0.05) / (lb > lf ? lf + 0.05 : lb + 0.05);
        // Grote letter (45 % van de tegel): WCAG-drempel voor grote tekst is 3:1.
        expect(ratio, greaterThan(4.4), reason: '$name: $bg / $fg');
      }
      expect(jtAvatarTextColor(JtTheme.accent), JtTheme.onAccent);
    });
  });
}
