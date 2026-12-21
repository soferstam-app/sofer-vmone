import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Requests Android's window flag only while this route is current.
class HomeScreenDisplay extends StatefulWidget {
  const HomeScreenDisplay({
    super.key,
    required this.keepScreenOn,
    required this.child,
  });

  final bool keepScreenOn;
  final Widget child;

  @override
  State<HomeScreenDisplay> createState() => _HomeScreenDisplayState();
}

class _HomeScreenDisplayState extends State<HomeScreenDisplay> {
  static const _channel = MethodChannel('sofer_vmone/screen');
  bool _enabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncFlag();
  }

  @override
  void didUpdateWidget(HomeScreenDisplay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncFlag();
  }

  void _syncFlag() {
    final enabled =
        widget.keepScreenOn && ModalRoute.isCurrentOf(context) == true;
    if (_enabled == enabled) return;
    _enabled = enabled;
    unawaited(_setFlag(enabled));
  }

  Future<void> _setFlag(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setKeepScreenOn', enabled);
    } catch (error) {
      debugPrint('Could not change Android screen timeout behavior: $error');
    }
  }

  @override
  void dispose() {
    if (_enabled) unawaited(_setFlag(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
