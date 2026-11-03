import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:cached_network_image/cached_network_image.dart';

import 'package:fladder/jt/jt_theme.dart';
import 'package:fladder/models/account_model.dart';
import 'package:fladder/util/custom_cache_manager.dart';

/// Pijltoetsen = focus verplaatsen, ook op web (daar zijn ze standaard ScrollIntent, zie WP2.8c D3).
const Map<ShortcutActivator, Intent> jtProfileArrowShortcuts = {
  SingleActivator(LogicalKeyboardKey.arrowLeft): DirectionalFocusIntent(TraversalDirection.left),
  SingleActivator(LogicalKeyboardKey.arrowRight): DirectionalFocusIntent(TraversalDirection.right),
  SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(TraversalDirection.up),
  SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(TraversalDirection.down),
};

/// Vaste kleuren voor profielen zonder foto; de naam kiest er altijd dezelfde uit.
/// NibeO-palet: cyaan, blauw en paars, elk in een heldere en een diepere tint (witte letter
/// op de diepe tinten, donkere letter op de heldere, zie [jtAvatarTextColor]).
const List<Color> _jtAvatarColors = [
  JtTheme.accent,
  Color(0xFF1B7FA6),
  JtTheme.accentMid,
  Color(0xFF2F5FC4),
  JtTheme.accentSecond,
  Color(0xFF7438B8),
  Color(0xFF8A7CFF),
  Color(0xFF3E3A9E),
];

Color jtAvatarColor(String name) {
  var h = 0;
  for (final c in name.toLowerCase().codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return _jtAvatarColors[h % _jtAvatarColors.length];
}

/// Beginletter op [background]: wit of [JtTheme.onAccent], wat het meeste contrast geeft.
Color jtAvatarTextColor(Color background) {
  final l = background.computeLuminance();
  final onWhite = 1.05 / (l + 0.05);
  final onDark = (l + 0.05) / (JtTheme.onAccent.computeLuminance() + 0.05);
  return onWhite >= onDark ? Colors.white : JtTheme.onAccent;
}

String jtInitial(String name) {
  final trimmed = name.trim();
  return trimmed.isEmpty ? '?' : String.fromCharCode(trimmed.runes.first).toUpperCase();
}

/// Ronde profielfoto (Jellyfin-gebruikersfoto) of een gekleurde cirkel met de beginletter.
class JtProfileAvatar extends StatelessWidget {
  final AccountModel account;
  final double size;
  const JtProfileAvatar({required this.account, required this.size, super.key});

  @override
  Widget build(BuildContext context) {
    final color = jtAvatarColor(account.name);
    final fallback = Container(
      color: color,
      alignment: Alignment.center,
      child: Text(
        jtInitial(account.name),
        style: TextStyle(
          fontSize: size * 0.45,
          fontWeight: FontWeight.w600,
          color: jtAvatarTextColor(color),
        ),
      ),
    );
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: account.avatar.isEmpty
            ? fallback
            : CachedNetworkImage(
                imageUrl: account.avatar,
                cacheManager: CustomCacheManager.instance,
                placeholder: (_, __) => fallback,
                errorWidget: (_, __, ___) => fallback,
                memCacheHeight: (size * 2).round(),
                fit: BoxFit.cover,
              ),
      ),
    );
  }
}

/// Grote ronde tegel met naam eronder. Focus (D-pad/toetsenbord) en muisaanwijzer
/// geven een dikke rand en een lichte vergroting. Focusrand: het verloop [JtTheme.accentGradient]
/// (of de accentkleur als de gebruiker zelf een themakleur koos).
class JtProfileTile extends StatefulWidget {
  final Widget circle;
  final String label;
  final double size;
  final bool autofocus;
  final FocusNode? focusNode;
  final VoidCallback onTap;
  final IconData? badge;
  const JtProfileTile({
    required this.circle,
    required this.label,
    required this.size,
    required this.onTap,
    this.autofocus = false,
    this.focusNode,
    this.badge,
    super.key,
  });

  @override
  State<JtProfileTile> createState() => _JtProfileTileState();
}

class _JtProfileTileState extends State<JtProfileTile> {
  bool focused = false;
  bool hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = focused || hovered;
    final ring = widget.size * 0.04 + 2;
    final gradientRing = focused && scheme.primary == JtTheme.accent;
    return Semantics(
      button: true,
      label: widget.label,
      child: InkWell(
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        onTap: widget.onTap,
        onFocusChange: (value) => setState(() => focused = value),
        onHover: (value) => setState(() => hovered = value),
        customBorder: const CircleBorder(),
        focusColor: Colors.transparent,
        hoverColor: Colors.transparent,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: SizedBox(
          width: widget.size + ring * 2 + 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: active ? 1.08 : 1.0,
                duration: const Duration(milliseconds: 150),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CustomPaint(
                      foregroundPainter: gradientRing ? _JtGradientRingPainter(ring) : null,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        padding: EdgeInsets.all(ring),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: gradientRing
                                ? Colors.transparent
                                : focused
                                    ? scheme.primary
                                    : (hovered ? scheme.onSurface : Colors.transparent),
                            width: ring,
                          ),
                        ),
                        child: SizedBox.square(dimension: widget.size - ring * 2, child: widget.circle),
                      ),
                    ),
                    if (widget.badge != null)
                      Positioned(
                        right: ring,
                        bottom: ring,
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(color: scheme.surface, shape: BoxShape.circle),
                          child: Icon(widget.badge, size: widget.size * 0.14, color: scheme.onSurface),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                widget.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      color: active ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.8),
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ronde rand van [width] in het verloop [JtTheme.accentGradient], op de plaats van de gewone rand.
class _JtGradientRingPainter extends CustomPainter {
  final double width;
  const _JtGradientRingPainter(this.width);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..shader = JtTheme.accentGradient.createShader(rect);
    canvas.drawCircle(rect.center, (size.shortestSide - width) / 2, paint);
  }

  @override
  bool shouldRepaint(_JtGradientRingPainter oldDelegate) => oldDelegate.width != width;
}

/// Rand in de accentkleur rond elk element dat de focus krijgt (knoppen in dialogen e.d.).
class JtFocusRing extends StatefulWidget {
  final Widget child;
  final BorderRadius radius;
  const JtFocusRing({required this.child, this.radius = const BorderRadius.all(Radius.circular(28)), super.key});

  @override
  State<JtFocusRing> createState() => _JtFocusRingState();
}

class _JtFocusRingState extends State<JtFocusRing> {
  bool focused = false;

  @override
  Widget build(BuildContext context) {
    final highlight = focused && FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (value) => setState(() => focused = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          borderRadius: widget.radius,
          border: Border.all(
            color: highlight ? Theme.of(context).colorScheme.primary : Colors.transparent,
            width: 3,
          ),
        ),
        padding: const EdgeInsets.all(2),
        child: widget.child,
      ),
    );
  }
}
