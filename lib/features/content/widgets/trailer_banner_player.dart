import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/navigation/trailer_route_observer.dart';
import '../../../data/models/media_item.dart';
import '../../../data/services/trailer_service.dart';

/// Plays an official YouTube trailer inline over a banner area after the user
/// stays on the same screen for [delay] (default 5s) AND [enabled] is true.
///
/// Pauses immediately whenever **more than 40%** of the banner is clipped out
/// of the viewport (`visibleFraction < 0.60`), and resumes smoothly when the
/// banner returns into view (`>= 0.60`). Stops completely when covered by
/// another route, hidden tab, or backgrounded app.
class TrailerBannerOverlay extends StatefulWidget {
  const TrailerBannerOverlay({
    super.key,
    required this.media,
    required this.enabled,
    this.delay = const Duration(seconds: 5),
    this.volume = 35,
    this.minVisibleFraction = 0.60,
    this.externalScrollListenable,
    this.onPlayingChanged,
  });

  final MediaItem media;
  final bool enabled;
  final Duration delay;
  final int volume;

  /// Minimum visible area fraction required to keep playing (`0.60` = pauses
  /// as soon as more than 40% is cut off from the viewport).
  final double minVisibleFraction;

  /// Optional external scroll listenable when the banner is pinned outside
  /// its driving `Scrollable` so clip-ratio visibility checks still run.
  final Listenable? externalScrollListenable;
  final ValueChanged<bool>? onPlayingChanged;

  @override
  State<TrailerBannerOverlay> createState() => _TrailerBannerOverlayState();
}

class _TrailerBannerOverlayState extends State<TrailerBannerOverlay>
    with WidgetsBindingObserver, RouteAware {
  Timer? _timer;
  TrailerInfo? _trailer;
  bool _readyToShow = false;
  bool _playerPlaying = false;
  bool _paused = false;
  String? _playedMediaId;
  MethodChannel? _trailerChannel;

  bool _treeVisible = true;
  bool _tickerEnabled = true;
  bool _routeIsCurrent = true;
  bool _lifecycleActive = true;
  bool _subscribingToRoute = false;
  bool _evalScheduled = false;
  Size? _screenSize;

  ModalRoute<dynamic>? _subscribedRoute;
  Map<ScrollableState, ScrollPosition> _scrollPositions = {};
  Listenable? _externalScrollListenable;

  bool get _supportsPlatformView => !kIsWeb && Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    _lifecycleActive = switch (WidgetsBinding.instance.lifecycleState) {
      null || AppLifecycleState.resumed => true,
      _ => false,
    };
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _treeVisible = Visibility.of(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _screenSize = MediaQuery.maybeSizeOf(context);
    _attachRoute();
    _syncScrollListeners();
    _scheduleEvaluate();
  }

  @override
  void didUpdateWidget(covariant TrailerBannerOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final mediaChanged = oldWidget.media.id != widget.media.id;
    if (mediaChanged) {
      _playedMediaId = null;
      _stopTimer();
      _hideTrailer();
    }
    if (oldWidget.externalScrollListenable != widget.externalScrollListenable) {
      _externalScrollListenable?.removeListener(_onScrollActivity);
      _externalScrollListenable = widget.externalScrollListenable;
      _externalScrollListenable?.addListener(_onScrollActivity);
    }
    if (mediaChanged || oldWidget.enabled != widget.enabled) {
      if (!widget.enabled) {
        _stopTimer();
        _hideTrailer();
      } else {
        _scheduleEvaluate();
      }
    }
  }

  @override
  void dispose() {
    final wasPlaying = _playerPlaying && !_paused;
    WidgetsBinding.instance.removeObserver(this);
    trailerRouteObserver.unsubscribe(this);
    _subscribedRoute = null;
    _detachScrollListeners();
    _timer?.cancel();
    _sendPaused(true);
    _detachChannel();
    if (wasPlaying) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        widget.onPlayingChanged?.call(false);
      });
    }
    super.dispose();
  }

  void _attachRoute() {
    final route = ModalRoute.of(context);
    if (identical(route, _subscribedRoute)) return;
    if (_subscribedRoute != null) {
      trailerRouteObserver.unsubscribe(this);
    }
    _subscribedRoute = route;
    _routeIsCurrent = true;
    if (route != null) {
      _subscribingToRoute = true;
      trailerRouteObserver.subscribe(this, route);
      _subscribingToRoute = false;
    }
  }

  @override
  void didPush() {
    _routeIsCurrent = true;
    if (!_subscribingToRoute) _onVisibilityMaybeChanged();
  }

  @override
  void didPopNext() {
    _routeIsCurrent = true;
    _onVisibilityMaybeChanged();
  }

  @override
  void didPushNext() {
    _routeIsCurrent = false;
    _stopForHidden();
  }

  @override
  void didPop() {
    _routeIsCurrent = false;
    _stopForHidden();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleActive = state == AppLifecycleState.resumed;
    if (!_lifecycleActive) {
      _setPaused(true);
      _stopTimer();
    } else {
      _onVisibilityMaybeChanged();
    }
  }

  void _syncScrollListeners() {
    if (!identical(_externalScrollListenable, widget.externalScrollListenable)) {
      _externalScrollListenable?.removeListener(_onScrollActivity);
      _externalScrollListenable = widget.externalScrollListenable;
      _externalScrollListenable?.addListener(_onScrollActivity);
    }
    final current = <ScrollableState, ScrollPosition>{};
    context.visitAncestorElements((element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        final scrollable = element.state as ScrollableState;
        try {
          current[scrollable] = scrollable.position;
        } catch (_) {}
      }
      return true;
    });

    for (final entry in _scrollPositions.entries) {
      if (!identical(current[entry.key], entry.value)) {
        entry.value.removeListener(_onScrollActivity);
      }
    }
    for (final entry in current.entries) {
      if (!identical(_scrollPositions[entry.key], entry.value)) {
        entry.value.addListener(_onScrollActivity);
      }
    }
    _scrollPositions = current;
  }

  void _detachScrollListeners() {
    _externalScrollListenable?.removeListener(_onScrollActivity);
    _externalScrollListenable = null;
    for (final position in _scrollPositions.values) {
      position.removeListener(_onScrollActivity);
    }
    _scrollPositions = {};
  }

  void _onScrollActivity() => _scheduleEvaluate();

  bool get _inBuildPhase =>
      SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks;

  void _scheduleEvaluate() {
    if (_evalScheduled) return;
    _evalScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _evalScheduled = false;
      if (!mounted) return;
      _syncScrollListeners();
      _evaluate();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _onVisibilityMaybeChanged() {
    if (!_isHardVisible()) {
      _stopForHidden();
    } else {
      _scheduleEvaluate();
    }
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _detachChannel() {
    _trailerChannel?.setMethodCallHandler(null);
    _trailerChannel = null;
  }

  void _notifyPlaying(bool playing) {
    final cb = widget.onPlayingChanged;
    if (cb == null) return;
    if (_inBuildPhase) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) cb(playing);
      });
    } else {
      cb(playing);
    }
  }

  void _bindChannel(int viewId) {
    _detachChannel();
    final channel = MethodChannel('manga.grin/trailer_$viewId');
    _trailerChannel = channel;
    channel.setMethodCallHandler((call) async {
      if (!mounted) return null;
      if (call.method == 'playing') {
        if (!_playerPlaying) {
          setState(() => _playerPlaying = true);
          if (!_paused) _notifyPlaying(true);
        }
      } else if (call.method == 'ended') {
        _handleTrailerEnded();
      }
      return null;
    });
    if (_paused) _sendPaused(true);
  }

  void _sendPaused(bool paused) {
    final ch = _trailerChannel;
    if (ch == null) return;
    unawaited(
      ch.invokeMethod<void>('setPaused', paused).catchError((_) {}),
    );
  }

  void _setPaused(bool paused) {
    if (_paused == paused) return;
    _paused = paused;
    _sendPaused(paused);
    if (mounted && _readyToShow && _playerPlaying && !_inBuildPhase) {
      setState(() {});
      _notifyPlaying(!paused);
    } else if (_readyToShow && _playerPlaying) {
      _notifyPlaying(!paused);
    }
  }

  void _clearTrailer({required bool notify}) {
    final hadTrailer = _readyToShow || _trailer != null;
    final wasPlaying = _playerPlaying;
    _sendPaused(true);
    _detachChannel();
    _paused = false;
    _playerPlaying = false;
    if (!hadTrailer) return;
    if (notify && !_inBuildPhase) {
      setState(() {
        _readyToShow = false;
        _trailer = null;
      });
    } else {
      _readyToShow = false;
      _trailer = null;
      if (notify && mounted) _scheduleEvaluate();
    }
    if (wasPlaying) _notifyPlaying(false);
  }

  void _hideTrailer() => _clearTrailer(notify: true);

  void _stopForHidden() {
    _stopTimer();
    _sendPaused(true);
    if (!_readyToShow && _trailer == null) return;
    if (_inBuildPhase) {
      _scheduleEvaluate();
      return;
    }
    _hideTrailer();
  }

  void _handleTrailerEnded() {
    _detachChannel();
    if (!mounted) return;
    _stopTimer();
    _clearTrailer(notify: true);
  }

  /// Fraction of the banner's own area currently visible inside the viewport
  /// (`0.0` = completely off-screen, `1.0` = fully visible).
  double _computeVisibleFraction() {
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox ||
        !renderObject.attached ||
        !renderObject.hasSize) {
      return 1.0;
    }
    final size = renderObject.size;
    final totalArea = size.width * size.height;
    if (totalArea <= 0) return 0.0;
    final screen = _screenSize ?? MediaQuery.maybeSizeOf(context);
    if (screen == null || screen.isEmpty) return 1.0;
    final pad = MediaQuery.maybePaddingOf(context) ?? EdgeInsets.zero;
    final rect = renderObject.localToGlobal(Offset.zero) & size;
    final visibleRect = Rect.fromLTRB(
      pad.left,
      pad.top,
      math.max(pad.left, screen.width - pad.right),
      math.max(pad.top, screen.height - pad.bottom),
    );
    final overlap = rect.intersect(visibleRect);
    final w = math.max(0.0, overlap.width);
    final h = math.max(0.0, overlap.height);
    return ((w * h) / totalArea).clamp(0.0, 1.0);
  }

  bool _isHardVisible() {
    if (!mounted || !widget.enabled || !_supportsPlatformView) return false;
    if (!_treeVisible || !_tickerEnabled) return false;
    if (!_routeIsCurrent || !_lifecycleActive) return false;
    return true;
  }

  bool _isSufficientlyVisible() =>
      _isHardVisible() && _computeVisibleFraction() >= widget.minVisibleFraction;

  void _evaluate() {
    if (!mounted) return;
    if (!_isHardVisible()) {
      _stopTimer();
      _hideTrailer();
      return;
    }
    final sufficientlyVisible =
        _computeVisibleFraction() >= widget.minVisibleFraction;
    if (_readyToShow && _trailer != null) {
      // Pause when >40% clipped off screen; resume seamlessly when back in view.
      _setPaused(!sufficientlyVisible);
      return;
    }
    if (!sufficientlyVisible) {
      _stopTimer();
      return;
    }
    if (_playedMediaId == widget.media.id) return;
    if (_timer != null) return;
    _armTimer();
  }

  void _armTimer() {
    _stopTimer();
    final expectedId = widget.media.id;
    _timer = Timer(widget.delay, () async {
      _timer = null;
      if (!mounted ||
          widget.media.id != expectedId ||
          !_isSufficientlyVisible() ||
          _playedMediaId == expectedId) {
        return;
      }
      final found = await TrailerService.shared.findTrailer(widget.media);
      if (!mounted ||
          widget.media.id != expectedId ||
          !_isSufficientlyVisible() ||
          _playedMediaId == expectedId ||
          found == null) {
        return;
      }
      _playedMediaId = expectedId;
      _paused = false;
      _playerPlaying = false;
      setState(() {
        _trailer = found;
        _readyToShow = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final active =
        widget.enabled &&
        _readyToShow &&
        _trailer != null &&
        _treeVisible &&
        _tickerEnabled &&
        _routeIsCurrent &&
        _lifecycleActive;
    final visible = _playerPlaying && !_paused;
    return SizedBox.expand(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 400),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: active
            ? IgnorePointer(
                key: ValueKey('trailer_${_trailer!.videoId}'),
                child: AnimatedOpacity(
                  opacity: visible ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 280),
                  child: AndroidView(
                    viewType: 'manga.grin/trailer_view',
                    onPlatformViewCreated: _bindChannel,
                    creationParams: <String, dynamic>{
                      'videoId': _trailer!.videoId,
                      'volume': widget.volume,
                    },
                    creationParamsCodec: const StandardMessageCodec(),
                  ),
                ),
              )
            : const SizedBox.shrink(key: ValueKey('trailer_off')),
      ),
    );
  }
}
