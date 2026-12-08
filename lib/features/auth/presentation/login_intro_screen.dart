import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The two KLIK loading frames from Figma, before the login form.
class LoginIntroScreen extends StatefulWidget {
  const LoginIntroScreen({required this.onComplete, super.key});

  final VoidCallback onComplete;

  static const logoAsset = 'assets/figma/klik-loading-logo.png';
  // Figma supplies the 20% and 100% states; these timings are app defaults.
  static const revealDuration = Duration(milliseconds: 900);
  static const holdDuration = Duration(milliseconds: 500);

  @override
  State<LoginIntroScreen> createState() => _LoginIntroScreenState();
}

class _LoginIntroScreenState extends State<LoginIntroScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: LoginIntroScreen.revealDuration,
  )..addStatusListener(_onAnimationStatus);
  late final Animation<double> _opacity = Tween<double>(
    begin: .2,
    end: 1,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic));
  Timer? _holdTimer;
  bool _started = false;
  bool _reducedMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (!_started) {
      _started = true;
      unawaited(_start());
    } else if (_reducedMotion && _controller.isAnimating) {
      _controller.value = 1;
    }
  }

  Future<void> _start() async {
    // Start only once the local logo is decoded, so the reveal has no flash.
    await precacheImage(const AssetImage(LoginIntroScreen.logoAsset), context);
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_reducedMotion) {
        _controller.value = 1;
      } else {
        _controller.forward();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _onAnimationStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _holdTimer = Timer(
      _reducedMotion
          ? const Duration(milliseconds: 200)
          : LoginIntroScreen.holdDuration,
      () {
        if (mounted) widget.onComplete();
      },
    );
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light.copyWith(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.black,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
    child: Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        // Preserve the reference composition (402 x 874) on other screens.
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: 402,
            height: 874,
            child: Stack(
              children: [
                Positioned(
                  left: 71,
                  top: 270,
                  width: 260,
                  height: 260,
                  child: FadeTransition(
                    key: const ValueKey('login-intro-logo'),
                    opacity: _opacity,
                    child: Image.asset(
                      LoginIntroScreen.logoAsset,
                      fit: BoxFit.cover,
                      semanticLabel: 'KLIK',
                    ),
                  ),
                ),
                const Positioned(
                  left: 24,
                  right: 24,
                  top: 543,
                  child: Text(
                    'Siap untuk main bareng.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 16,
                      height: 19 / 16,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFF5F3ED),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
