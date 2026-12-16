import 'package:flutter/material.dart';

/// "Kuva Gallery" as text: "Kuva" follows the theme, "Gallery" is a gradient.
class AppWordmark extends StatelessWidget {
  const AppWordmark({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final style = theme.textTheme.titleLarge!.copyWith(
      fontSize: 20,
      fontWeight: FontWeight.w800,
      fontVariations: const [FontVariation('wght', 600)],
      letterSpacing: -0.5,
      color: theme.colorScheme.onSurface,
    );
    return Semantics(
      label: 'Kuva Gallery',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Kuva', style: style),
          const SizedBox(width: 3),
          ShaderMask(
            blendMode: BlendMode.srcIn,
            // Lighter violets on dark, so the word stays readable.
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: dark
                  ? const [Color(0xFFB794FF), Color(0xFF7C4DFF)]
                  : const [Color(0xFF6A00E0), Color(0xFF2E0080)],
            ).createShader(bounds),
            child: Text('Gallery', style: style),
          ),
        ],
      ),
    );
  }
}
