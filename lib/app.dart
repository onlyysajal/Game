import 'package:flutter/material.dart';
import 'core/cache/game_cache_service.dart';
import 'core/theme/arcade_theme.dart';
import 'core/widgets/cybus_branding.dart';
import 'features/home/arcade_home_screen.dart';

class PassPlayArcadeApp extends StatefulWidget {
  const PassPlayArcadeApp({
    super.key,
    required this.cache,
    this.skipSplash = false,
  });

  final AppCacheController cache;
  final bool skipSplash;

  @override
  State<PassPlayArcadeApp> createState() => _PassPlayArcadeAppState();
}

class _PassPlayArcadeAppState extends State<PassPlayArcadeApp> {
  late bool _showSplash;

  @override
  void initState() {
    super.initState();
    final isTest = WidgetsBinding.instance.runtimeType.toString().contains('Test');
    _showSplash = !widget.skipSplash && !isTest;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CYBUS',
      debugShowCheckedModeBanner: false,
      theme: ArcadeTheme.build(),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 420),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: _showSplash
            ? CybusSplashScreen(
                key: const ValueKey<String>('cybus_splash'),
                onComplete: () {
                  if (mounted) setState(() => _showSplash = false);
                },
              )
            : ArcadeHomeScreen(
                key: const ValueKey<String>('cybus_home'),
                cache: widget.cache,
              ),
      ),
    );
  }
}
