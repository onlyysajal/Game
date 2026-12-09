import 'package:flutter/material.dart';
import '../theme/arcade_theme.dart';
import 'arcade_button.dart';

/// Privacy screen shown between Pass & Play turns in hidden-hand or secret-input games.
class PassDeviceCurtain extends StatelessWidget {
  const PassDeviceCurtain({
    super.key,
    required this.playerName,
    required this.playerColor,
    required this.prompt,
    required this.onReveal,
    this.buttonLabel = 'TAP TO REVEAL',
    this.hapticsEnabled = true,
  });

  final String playerName;
  final Color playerColor;
  final String prompt;
  final VoidCallback onReveal;
  final String buttonLabel;
  final bool hapticsEnabled;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: ArcadeColors.bgSurface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: playerColor.withValues(alpha: 0.6),
          width: 1.8,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: playerColor.withValues(alpha: 0.2),
            blurRadius: 24,
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: playerColor.withValues(alpha: 0.16),
              border: Border.all(color: playerColor.withValues(alpha: 0.6)),
            ),
            child: Icon(
              Icons.visibility_off_rounded,
              color: playerColor,
              size: 32,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'PASS TO ${playerName.toUpperCase()}',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: playerColor,
              fontSize: 20,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            prompt,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: ArcadeColors.textSecondary,
              fontSize: 13.5,
            ),
          ),
          const SizedBox(height: 22),
          ArcadeButton(
            label: buttonLabel,
            icon: Icons.visibility_rounded,
            color: playerColor,
            hapticsEnabled: hapticsEnabled,
            onPressed: onReveal,
          ),
        ],
      ),
    );
  }
}
