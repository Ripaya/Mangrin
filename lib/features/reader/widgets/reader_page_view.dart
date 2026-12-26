part of '../reader_screen.dart';

class _OverscrollPill extends StatelessWidget {
  const _OverscrollPill({
    required this.label,
    required this.progress,
    required this.colors,
  });

  final String label;
  final double progress;
  final MangrinColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.secondary.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              value: progress,
              strokeWidth: 2.4,
              color: colors.secondary,
              backgroundColor: Colors.white24,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _CachedReaderPageView extends StatefulWidget {
  const _CachedReaderPageView({
    super.key,
    required this.controller,
    required this.pageIndex,
    required this.fit,
    this.estimatedWidth,
    this.isHorizontal = false,
    this.isLightBackground = false,
  });

  final ReaderController controller;
  final int pageIndex;
  final BoxFit fit;
  final double? estimatedWidth;
  final bool isHorizontal;
  final bool isLightBackground;

  @override
  State<_CachedReaderPageView> createState() => _CachedReaderPageViewState();
}

class _CachedReaderPageViewState extends State<_CachedReaderPageView>
    with AutomaticKeepAliveClientMixin {
  Uint8List? _syncBytes;
  Future<Uint8List>? _future;
  double? _aspectRatio;
  String? _pageUrl;
  ImageStream? _imageStream;
  ImageStreamListener? _imageListener;
  bool _inLifecycleInit = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _inLifecycleInit = true;
    _initBytes();
    _inLifecycleInit = false;
  }

  @override
  void didUpdateWidget(covariant _CachedReaderPageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageIndex != widget.pageIndex ||
        oldWidget.controller != widget.controller) {
      _inLifecycleInit = true;
      _initBytes();
      _inLifecycleInit = false;
    }
  }

  @override
  void dispose() {
    _detachImageStream();
    super.dispose();
  }

  void _detachImageStream() {
    final stream = _imageStream;
    final listener = _imageListener;
    _imageStream = null;
    _imageListener = null;
    if (stream != null && listener != null) {
      stream.removeListener(listener);
    }
  }

  void _resolveAspectRatio(Uint8List bytes, String url) {
    final cached = widget.controller.cache.aspectRatioFor(url);
    if (cached != null) {
      _aspectRatio = cached;
      return;
    }
    _detachImageStream();
    final provider = MemoryImage(bytes);
    final stream = provider.resolve(const ImageConfiguration());
    final listener = ImageStreamListener(
      (info, synchronousCall) {
        final w = info.image.width.toDouble();
        final h = info.image.height.toDouble();
        if (w > 0 && h > 0) {
          final ratio = w / h;
          widget.controller.cache.putAspectRatio(url, ratio);
          if (_pageUrl == url && _aspectRatio == null) {
            if (synchronousCall && _inLifecycleInit) {
              _aspectRatio = ratio;
            } else if (mounted) {
              if (synchronousCall) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _pageUrl == url && _aspectRatio == null) {
                    setState(() => _aspectRatio = ratio);
                  }
                });
              } else {
                setState(() => _aspectRatio = ratio);
              }
            }
          }
        }
        _detachImageStream();
      },
      onError: (_, _) => _detachImageStream(),
    );
    _imageStream = stream;
    _imageListener = listener;
    stream.addListener(listener);
  }

  void _initBytes() {
    _detachImageStream();
    final ctrl = widget.controller;
    _aspectRatio = null;
    _pageUrl = widget.pageIndex < ctrl.pages.length
        ? ctrl.pages[widget.pageIndex].url.trim()
        : null;
    if (_pageUrl != null) {
      _aspectRatio = ctrl.cache.aspectRatioFor(_pageUrl!);
    }
    final local = ctrl.localBytesAt(widget.pageIndex);
    if (local != null) {
      _syncBytes = local;
      _future = null;
      if (_pageUrl != null && _aspectRatio == null) {
        _resolveAspectRatio(local, _pageUrl!);
      }
      return;
    }
    if (_pageUrl != null) {
      final cached = ctrl.cache.peek(_pageUrl!);
      if (cached != null) {
        _syncBytes = cached;
        _future = null;
        if (_aspectRatio == null) {
          _resolveAspectRatio(cached, _pageUrl!);
        }
        return;
      }
      final url = _pageUrl!;
      _syncBytes = null;
      _future = ctrl.loadPageBytes(widget.pageIndex).then((bytes) {
        if (mounted && _pageUrl == url) {
          _resolveAspectRatio(bytes, url);
        }
        return bytes;
      });
    }
  }

  void _retry() => setState(_initBytes);

  Widget _placeholder() {
    final tint = widget.isLightBackground
        ? Colors.black.withValues(alpha: 0.04)
        : Colors.white.withValues(alpha: 0.03);
    if (widget.isHorizontal) {
      return const SizedBox(
        width: 280,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
      );
    }
    final w = widget.estimatedWidth;
    final ratio = _aspectRatio;
    if (w != null && w > 0) {
      final h = ratio != null ? (w / ratio) : (w * 1.42);
      return SizedBox(
        width: w,
        height: h.clamp(220.0, 2600.0),
        child: ColoredBox(
          color: tint,
          child: const Center(
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ),
      );
    }
    return const SizedBox(
      height: 460,
      child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
    );
  }

  Widget _errorView(Object? error) {
    final msg = error == null
        ? 'Failed to load page'
        : friendlyErrorMessage(error, fallback: 'Failed to load page');
    final iconColor = widget.isLightBackground ? Colors.black45 : Colors.white54;
    final textColor = widget.isLightBackground ? Colors.black87 : Colors.white70;
    return SizedBox(
      width: widget.isHorizontal ? 280 : widget.estimatedWidth,
      height: 260,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.broken_image_rounded,
                color: iconColor,
                size: 32,
              ),
              const SizedBox(height: 8),
              Text(
                msg,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: textColor, fontSize: 12.5),
              ),
              TextButton(onPressed: _retry, child: const Text('Retry')),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImage(Uint8List bytes) {
    final img = Image.memory(
      bytes,
      fit: widget.fit,
      width: widget.isHorizontal ? null : widget.estimatedWidth,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded) return child;
        return AnimatedOpacity(
          opacity: frame == null ? 0.0 : 1.0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: child,
        );
      },
      errorBuilder: (_, _, _) => _errorView('Corrupt image data'),
    );
    final ratio = _aspectRatio;
    final wrapped = (!widget.isHorizontal && ratio != null)
        ? AspectRatio(aspectRatio: ratio, child: img)
        : img;
    return RepaintBoundary(child: wrapped);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_syncBytes != null) {
      return _buildImage(_syncBytes!);
    }
    return FutureBuilder<Uint8List>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) return _errorView(snap.error);
        if (snap.hasData) return _buildImage(snap.data!);
        return _placeholder();
      },
    );
  }
}
