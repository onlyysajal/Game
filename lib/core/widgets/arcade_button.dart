import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/arcade_theme.dart';

/// Shared haptic trigger honoring the cached user preference.
abstract final class ArcadeHaptics {
  static void tap({bool enabled = true}) {
    if (enabled) HapticFeedback.lightImpact();
  }

  static void medium({bool enabled = true}) {
    if (enabled) HapticFeedback.mediumImpact();
  }

  static void heavy({bool enabled = true}) {
    if (enabled) HapticFeedback.heavyImpact();
  }
}

/// Tactile 3D-bevel arcade button with press animation and neon glow.
class ArcadeButton extends StatefulWidget {
  const ArcadeButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color = ArcadeColors.cyan,
    this.foregroundColor = ArcadeColors.bgDeep,
    this.compact = false,
    this.hapticsEnabled = true,
    this.outlined = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color color;
  final Color foregroundColor;
  final bool compact;
  final bool hapticsEnabled;
  final bool outlined;

  @override
  State<ArcadeButton> createState() => _ArcadeButtonState();
}

class _ArcadeButtonState extends State<ArcadeButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final accent = enabled ? widget.color : ArcadeColors.textMuted;
    final verticalPad = widget.compact ? 10.0 : 14.0;
    final horizontalPad = widget.compact ? 16.0 : 22.0;

    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: enabled
          ? (_) {
              setState(() => _pressed = false);
              ArcadeHaptics.tap(enabled: widget.hapticsEnabled);
              widget.onPressed?.call();
            }
          : null,
      onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: EdgeInsets.symmetric(
            vertical: verticalPad,
            horizontal: horizontalPad,
          ),
          decoration: BoxDecoration(
            color: widget.outlined
                ? accent.withValues(alpha: 0.12)
                : accent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: widget.outlined
                  ? accent.withValues(alpha: 0.65)
                  : Colors.white.withValues(alpha: 0.22),
              width: 1.4,
            ),
            boxShadow: !enabled || _pressed
                ? const <BoxShadow>[]
                : <BoxShadow>[
                    BoxShadow(
                      color: accent.withValues(alpha: widget.outlined ? 0.2 : 0.42),
                      blurRadius: 16,
                      offset: const Offset(0, 5),
                    ),
                  ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (widget.icon != null) ...<Widget>[
                Icon(
                  widget.icon,
                  size: widget.compact ? 17 : 20,
                  color: widget.outlined ? accent : widget.foregroundColor,
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: widget.outlined ? accent : widget.foregroundColor,
                    fontWeight: FontWeight.w800,
                    fontSize: widget.compact ? 13.5 : 15,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact circular/rounded icon pill for headers and HUD bars.
class ArcadeIconPill extends StatelessWidget {
  const ArcadeIconPill({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.color = ArcadeColors.textPrimary,
    this.badgeText,
    this.enabled = true,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final Color color;
  final String? badgeText;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final child = Material(
      color: ArcadeColors.bgElevated.withValues(alpha: 0.85),
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: ArcadeColors.borderSubtle),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                icon,
                size: 19,
                color: enabled ? color : ArcadeColors.textMuted,
              ),
              if (badgeText != null) ...<Widget>[
                const SizedBox(width: 6),
                Text(
                  badgeText!,
                  style: TextStyle(
                    color: enabled ? color : ArcadeColors.textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    if (tooltip != null) {
      return Tooltip(message: tooltip!, child: child);
    }
    return child;
  }
}
