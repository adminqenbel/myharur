import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/brand/writing_wordmark.dart';
import '../../core/services/auth_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/ui.dart';
import '../../core/widgets/ui_runtime_scope.dart';

/// Decode the static login mark before the app's first frame.
Future<void> warmBrandLogo() async {
  final done = Completer<void>();
  final stream =
      const AssetImage(BrandLogo.asset).resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  void finish() {
    if (!done.isCompleted) done.complete();
    stream.removeListener(listener);
  }

  listener =
      ImageStreamListener((_, __) => finish(), onError: (_, __) => finish());
  stream.addListener(listener);
  await done.future.timeout(const Duration(seconds: 2), onTimeout: () {});
}

/// One wordmark, written from M to r, then directly into the app.
class SplashGate extends StatefulWidget {
  final Widget child;
  final Duration duration;
  final Duration maxWait;
  const SplashGate({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 2200),
    this.maxWait = const Duration(seconds: 4),
  });

  @visibleForTesting
  static void debugReset() => _SplashGateState._playedThisLaunch = false;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate>
    with SingleTickerProviderStateMixin {
  static bool _playedThisLaunch = false;
  late final AnimationController _controller;
  bool _open = false, _started = false, _opening = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _open = _playedThisLaunch;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started || _open) return;
    _started = true;
    final branding = UiRuntimeScope.configOf(context).manifest.branding;
    if (widget.duration == const Duration(milliseconds: 2200)) {
      _controller.duration =
          Duration(milliseconds: branding['splash_ms'] as int);
    }
    if (branding['splash'] == 'none') {
      _controller.value = 1;
      unawaited(_openWhenReady());
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      Future<void>.delayed(const Duration(milliseconds: 350), _openWhenReady);
    } else {
      _controller.forward().whenComplete(_openWhenReady);
    }
  }

  Future<void> _openWhenReady() async {
    if (_opening || !mounted) return;
    _opening = true;
    await AuthService.ready.timeout(widget.maxWait, onTimeout: () {});
    if (!mounted) return;
    _playedThisLaunch = true;
    setState(() => _open = true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 320),
        child: _open
            ? KeyedSubtree(key: const ValueKey('app'), child: widget.child)
            : GestureDetector(
                key: const ValueKey('splash'),
                behavior: HitTestBehavior.opaque,
                onTap: _openWhenReady,
                child: AnnotatedRegion<SystemUiOverlayStyle>(
                  value: AppTheme.overlayStyle(Theme.of(context).brightness),
                  child: Material(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? Theme.of(context).scaffoldBackgroundColor
                        : Colors.white,
                    child: Center(
                        child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 36),
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: AnimatedBuilder(
                            animation: _controller,
                            builder: (_, __) => UiRuntimeScope.configOf(context)
                                            .manifest
                                            .branding['logo'] !=
                                        null ||
                                    UiRuntimeScope.configOf(context)
                                            .manifest
                                            .branding['splash'] ==
                                        'fade'
                                ? Opacity(
                                    opacity: _controller.value.clamp(0.0, 1.0),
                                    child: const BrandLogo(width: 240))
                                : WritingWordmark(
                                    progress: ((_controller.value - .03) / .77)
                                        .clamp(0.0, 1.0),
                                  ),
                          )),
                    )),
                  ),
                ),
              ),
      );
}
