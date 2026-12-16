import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Starts the screensaver after some time without a button press on the home screen.
class IdleScreensaver extends StatefulWidget {
  /// Zero turns it off.
  final Duration after;
  final VoidCallback onIdle;
  final Widget child;

  const IdleScreensaver({super.key, required this.after, required this.onIdle, required this.child});

  @override
  State<IdleScreensaver> createState() => _IdleScreensaverState();
}

class _IdleScreensaverState extends State<IdleScreensaver> {
  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  bool _active = true;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _active = true;
        _restart();
      },
      onInactive: () {
        _active = false;
        _timer?.cancel();
      },
    );
    HardwareKeyboard.instance.addHandler(_onKey);
    _restart();
  }

  @override
  void didUpdateWidget(IdleScreensaver old) {
    super.didUpdateWidget(old);
    if (old.after != widget.after) _restart();
  }

  bool _onKey(KeyEvent event) {
    _restart();
    return false;
  }

  void _restart() {
    _timer?.cancel();
    if (!_active || widget.after <= Duration.zero) return;
    _timer = Timer(widget.after, () {
      // With a menu or dialog open, wait for another full period.
      if (ModalRoute.of(context)?.isCurrent ?? true) {
        widget.onIdle();
      } else {
        _restart();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onKey);
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
