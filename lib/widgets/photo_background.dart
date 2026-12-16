import 'dart:io';

import 'package:flutter/material.dart';

/// Shows a photo full screen and fades to the next one once it's decoded.
/// Only the shown photo stays in memory, and the next one during the fade.
class PhotoBackground extends StatefulWidget {
  final File photo;
  final ValueChanged<File> onUnreadable;

  /// Shown until the first photo is decoded.
  final Widget placeholder;

  const PhotoBackground({super.key, required this.photo, required this.onUnreadable, required this.placeholder});

  @override
  State<PhotoBackground> createState() => _PhotoBackgroundState();
}

class _PhotoBackgroundState extends State<PhotoBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _fade =
      AnimationController(vsync: this, duration: const Duration(seconds: 1), value: 1)
        ..addStatusListener(_onFadeStatus);
  ImageProvider? _shown, _previous;
  File? _loading;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void didUpdateWidget(PhotoBackground old) {
    super.didUpdateWidget(old);
    if (old.photo.path != widget.photo.path) _load();
  }

  Future<void> _load() async {
    final file = widget.photo;
    if (_loading?.path == file.path) return;
    _loading = file;
    final size = MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context);
    // Decoded at screen size: the feed's photos are 1920x1080, about 8 MB each.
    final image = ResizeImage(FileImage(file), width: size.width.round());
    var readable = true;
    await precacheImage(image, context, onError: (_, __) => readable = false);
    if (!mounted || _loading?.path != file.path) return;
    if (!readable) {
      widget.onUnreadable(file);
      return;
    }
    setState(() {
      _previous?.evict();
      _previous = _shown;
      _shown = image;
    });
    _fade.forward(from: 0);
  }

  void _onFadeStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    final previous = _previous;
    setState(() => _previous = null);
    if (previous != null) WidgetsBinding.instance.addPostFrameCallback((_) => previous.evict());
  }

  @override
  void dispose() {
    _fade.dispose();
    _shown?.evict();
    _previous?.evict();
    super.dispose();
  }

  Widget _image(ImageProvider image, {Animation<double>? opacity}) => Image(
      key: ObjectKey(image), image: image, fit: BoxFit.cover, gaplessPlayback: true, opacity: opacity,
      excludeFromSemantics: true);

  @override
  Widget build(BuildContext context) => Stack(
        fit: StackFit.expand,
        children: [
          if (_previous != null) _image(_previous!) else if (_shown == null || _fade.isAnimating) widget.placeholder,
          if (_shown != null) _image(_shown!, opacity: _fade),
        ],
      );
}
