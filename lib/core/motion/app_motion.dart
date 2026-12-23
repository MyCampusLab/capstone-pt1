import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

/// Shared motion tokens and 60/120fps reduced-motion-safe primitives.
///
/// Customer uses fluid editorial curves (240–420ms); Partner uses crisp
/// Operate-Mode curves (90–200ms). Zero infinite repeat animations are used so
/// frames stay idle on battery and widget tests settle deterministically.
class AppMotion {
  const AppMotion._();

  static const Duration customerRoute = Duration(milliseconds: 280);
  static const Duration customerRouteReverse = Duration(milliseconds: 220);
  static const Duration customerReveal = Duration(milliseconds: 340);
  static const Duration customerFade = Duration(milliseconds: 240);
  static const Curve customerCurve = Curves.easeOutCubic;
  static const double customerPressScale = 0.97;

  static const Duration partnerRoute = Duration(milliseconds: 180);
  static const Duration partnerRouteReverse = Duration(milliseconds: 140);
  static const Duration partnerReveal = Duration(milliseconds: 200);
  static const Duration partnerFade = Duration(milliseconds: 180);
  static const Curve partnerCurve = Curves.easeOutQuart;
  static const double partnerPressScale = 0.98;

  static bool reduceMotion(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);
}

/// Finite 1-shot 3D settle entrance + pointer-reactive perspective tilt.
///
/// Uses [Listener] instead of [GestureDetector] so it never steals horizontal
/// swipes from [PageView] or vertical drags from scrollables.
class Motion3dTilt extends StatefulWidget {
  const Motion3dTilt({
    required this.child,
    super.key,
    this.isPartner = false,
    this.interactive = true,
    this.maxTilt = 0.18,
  });

  final Widget child;
  final bool isPartner;
  final bool interactive;
  final double maxTilt;

  @override
  State<Motion3dTilt> createState() => _Motion3dTiltState();
}

class _Motion3dTiltState extends State<Motion3dTilt>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance;
  late final Animation<double> _progress;
  Offset _tilt = Offset.zero;
  bool _hasStarted = false;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: widget.isPartner
          ? const Duration(milliseconds: 300)
          : const Duration(milliseconds: 420),
    );
    _progress = CurvedAnimation(
      parent: _entrance,
      curve: widget.isPartner ? AppMotion.partnerCurve : AppMotion.customerCurve,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasStarted) return;
    _hasStarted = true;
    if (AppMotion.reduceMotion(context)) {
      _entrance.value = 1;
    } else {
      unawaited(_entrance.forward());
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  void _updateTilt(PointerMoveEvent event, Size size) {
    if (!widget.interactive || size.isEmpty || AppMotion.reduceMotion(context)) {
      return;
    }
    final nx = ((event.localPosition.dx / size.width) - 0.5).clamp(-0.5, 0.5) * 2;
    final ny =
        ((event.localPosition.dy / size.height) - 0.5).clamp(-0.5, 0.5) * 2;
    setState(() {
      _tilt = Offset(-ny * widget.maxTilt, nx * widget.maxTilt);
    });
  }

  void _resetTilt() {
    if (_tilt == Offset.zero) return;
    setState(() => _tilt = Offset.zero);
  }

  @override
  Widget build(BuildContext context) {
    if (AppMotion.reduceMotion(context)) {
      return widget.child;
    }

    return LayoutBuilder(
      builder: (context, constraints) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerMove: (e) {
          final box = context.findRenderObject() as RenderBox?;
          if (box != null) _updateTilt(e, box.size);
        },
        onPointerUp: (_) => _resetTilt(),
        onPointerCancel: (_) => _resetTilt(),
        child: AnimatedBuilder(
          animation: _progress,
          child: TweenAnimationBuilder<Offset>(
            tween: Tween<Offset>(begin: Offset.zero, end: _tilt),
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutBack,
            child: widget.child,
            builder: (_, currentTilt, child) {
              final matrix = Matrix4.identity()
                ..setEntry(3, 2, 0.0014)
                ..rotateX(currentTilt.dx)
                ..rotateY(currentTilt.dy);
              return Transform(
                alignment: Alignment.center,
                transform: matrix,
                child: child,
              );
            },
          ),
          builder: (_, inner) {
            final t = _progress.value;
            final settleMatrix = Matrix4.identity()
              ..setEntry(3, 2, 0.0014)
              ..rotateY(-0.14 * (1 - t));
            return Transform(
              alignment: Alignment.center,
              transform: settleMatrix,
              child: Transform.scale(
                scale: 0.93 + (0.07 * t),
                child: Opacity(
                  opacity: t.clamp(0.0, 1.0),
                  child: inner,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Non-intrusive press feedback using [Listener] so parent [InkWell] and scroll
/// gestures remain unaffected.
class TactileScale extends StatefulWidget {
  const TactileScale({
    required this.child,
    super.key,
    this.isPartner = false,
    this.enabled = true,
    this.enableHaptics = false,
  });

  final Widget child;
  final bool isPartner;
  final bool enabled;
  final bool enableHaptics;

  @override
  State<TactileScale> createState() => _TactileScaleState();
}

class _TactileScaleState extends State<TactileScale> {
  static const double _touchSlop = 12;

  bool _pressed = false;
  Offset? _downPosition;

  void _onDown(PointerDownEvent event) {
    if (!widget.enabled || AppMotion.reduceMotion(context)) {
      if (_pressed) setState(() => _pressed = false);
      return;
    }
    _downPosition = event.position;
    if (!_pressed) setState(() => _pressed = true);
  }

  void _onMove(PointerMoveEvent event) {
    final start = _downPosition;
    if (start == null || !_pressed) return;
    if ((event.position - start).distance > _touchSlop) {
      _downPosition = null;
      setState(() => _pressed = false);
    }
  }

  void _onUp() {
    final wasTap = _downPosition != null && _pressed;
    _downPosition = null;
    if (wasTap && widget.enableHaptics && !AppMotion.reduceMotion(context)) {
      unawaited(HapticFeedback.selectionClick());
    }
    if (_pressed) setState(() => _pressed = false);
  }

  void _onCancel() {
    _downPosition = null;
    if (_pressed) setState(() => _pressed = false);
  }

  @override
  Widget build(BuildContext context) {
    final reduce = AppMotion.reduceMotion(context);
    final targetScale = _pressed && !reduce
        ? (widget.isPartner
            ? AppMotion.partnerPressScale
            : AppMotion.customerPressScale)
        : 1.0;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: (_) => _onUp(),
      onPointerCancel: (_) => _onCancel(),
      child: AnimatedScale(
        scale: targetScale,
        duration: reduce
            ? Duration.zero
            : (widget.isPartner
                ? const Duration(milliseconds: 90)
                : const Duration(milliseconds: 110)),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// Single-shot staggered mount reveal using composite-only opacity + slide.
class StaggeredReveal extends StatefulWidget {
  const StaggeredReveal({
    required this.child,
    super.key,
    this.index = 0,
    this.isPartner = false,
  });

  final Widget child;
  final int index;
  final bool isPartner;

  @override
  State<StaggeredReveal> createState() => _StaggeredRevealState();
}

class _StaggeredRevealState extends State<StaggeredReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  Timer? _delayTimer;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.isPartner
          ? AppMotion.partnerReveal
          : AppMotion.customerReveal,
    );
    final curved = CurvedAnimation(
      parent: _controller,
      curve: widget.isPartner ? AppMotion.partnerCurve : AppMotion.customerCurve,
    );
    _opacity = curved;
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.05),
      end: Offset.zero,
    ).animate(curved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (AppMotion.reduceMotion(context)) {
      _controller.value = 1;
      return;
    }
    final delayMs = (widget.index * 40).clamp(0, 200);
    if (delayMs == 0) {
      unawaited(_controller.forward());
    } else {
      _delayTimer = Timer(Duration(milliseconds: delayMs), () {
        if (mounted) unawaited(_controller.forward());
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (AppMotion.reduceMotion(context)) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(
        position: _slide,
        child: widget.child,
      ),
    );
  }
}

/// Flavor-aware GoRouter page transitions respecting reduced-motion settings.
class AppRouteTransitions {
  const AppRouteTransitions._();

  static final Animatable<double> _customerOpacity =
      CurveTween(curve: AppMotion.customerCurve);
  static final Animatable<double> _partnerOpacity =
      CurveTween(curve: AppMotion.partnerCurve);
  static final Animatable<Offset> _customerSlide = Tween<Offset>(
    begin: const Offset(0.045, 0),
    end: Offset.zero,
  ).chain(CurveTween(curve: AppMotion.customerCurve));
  static final Animatable<double> _partnerScale = Tween<double>(
    begin: 0.985,
    end: 1,
  ).chain(CurveTween(curve: AppMotion.partnerCurve));

  static CustomTransitionPage<T> buildPage<T>({
    required LocalKey key,
    required Widget child,
    required bool isPartner,
    bool fadeOnly = false,
  }) {
    final duration = fadeOnly
        ? (isPartner ? AppMotion.partnerFade : AppMotion.customerFade)
        : (isPartner ? AppMotion.partnerRoute : AppMotion.customerRoute);
    final reverseDuration = fadeOnly
        ? (isPartner ? AppMotion.partnerFade : AppMotion.customerFade)
        : (isPartner
            ? AppMotion.partnerRouteReverse
            : AppMotion.customerRouteReverse);

    return CustomTransitionPage<T>(
      key: key,
      child: child,
      transitionDuration: duration,
      reverseTransitionDuration: reverseDuration,
      transitionsBuilder: (context, animation, secondaryAnimation, pageChild) {
        if (AppMotion.reduceMotion(context)) {
          return pageChild;
        }
        final opacity = animation.drive(
          isPartner ? _partnerOpacity : _customerOpacity,
        );
        if (fadeOnly) {
          return FadeTransition(opacity: opacity, child: pageChild);
        }
        if (isPartner) {
          return FadeTransition(
            opacity: opacity,
            child: ScaleTransition(
              scale: animation.drive(_partnerScale),
              child: pageChild,
            ),
          );
        }
        return FadeTransition(
          opacity: opacity,
          child: SlideTransition(
            position: animation.drive(_customerSlide),
            child: pageChild,
          ),
        );
      },
    );
  }
}
