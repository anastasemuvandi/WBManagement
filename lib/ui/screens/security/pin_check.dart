import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/security/app_lock.dart';
import 'pin_pad.dart';

/// Asks for the PIN again before something that cannot be taken back or that
/// takes records out of the app: true once it is right, or when the app has
/// no lock.
Future<bool> confirmPin(BuildContext context, String reason) async {
  if (!context.read<AppLock>().isOn) return true;
  final passed = await Navigator.push<bool>(
    context,
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (context) => Scaffold(
        appBar: AppBar(title: const Text('Confirm It Is You')),
        body: PinCheck(
          title: 'Enter your PIN',
          message: reason,
          onPassed: () => Navigator.pop(context, true),
        ),
      ),
    ),
  );
  return passed ?? false;
}

/// Asks for the PIN, or the fingerprint where it is used, or with
/// [recovery] for the recovery code.
class PinCheck extends StatefulWidget {
  final String title;
  final String message;
  // What the phone says when it asks for the fingerprint, if not [message].
  final String? fingerprintReason;
  final bool recovery;
  final VoidCallback onPassed;
  final Widget? footer;

  const PinCheck({
    super.key,
    required this.title,
    required this.message,
    this.fingerprintReason,
    this.recovery = false,
    required this.onPassed,
    this.footer,
  });

  @override
  State<PinCheck> createState() => _PinCheckState();
}

class _PinCheckState extends State<PinCheck> with WidgetsBindingObserver {
  late final AppLock _lock = context.read<AppLock>();
  Timer? _timer;
  String? _error;
  bool _askedFingerprint = false;
  bool _passed = false;

  bool get _fingerprint => _lock.usesFingerprint && !widget.recovery;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_waiting || _lock.waitLeft > Duration.zero) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerFingerprint());
  }

  // Whether the wait was still on when last shown.
  bool _waiting = false;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _offerFingerprint();
  }

  /// Once by itself, when the app is in front; then by its button.
  void _offerFingerprint() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (!mounted ||
        !_fingerprint ||
        _askedFingerprint ||
        state != null && state != AppLifecycleState.resumed) {
      return;
    }
    _askFingerprint();
  }

  Future<void> _askFingerprint() async {
    _askedFingerprint = true;
    final reason = widget.fingerprintReason ?? widget.message;
    if (await _lock.checkFingerprint(reason)) _pass();
  }

  void _pass() {
    if (!mounted || _passed) return;
    _passed = true;
    widget.onPassed();
  }

  Future<void> _check(String digits) async {
    final result = widget.recovery
        ? await _lock.checkCode(digits)
        : await _lock.checkPin(digits);
    if (!mounted) return;
    if (result == PinResult.right) return _pass();
    setState(() => _error = widget.recovery ? 'Wrong code' : 'Wrong PIN');
  }

  @override
  Widget build(BuildContext context) {
    final wait = _lock.waitLeft;
    _waiting = wait > Duration.zero;
    final seconds = wait.inSeconds + 1;
    final time = '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';
    return PinLayout(
      title: widget.title,
      message: widget.message,
      error: _waiting ? 'Too many wrong tries. Try again in $time' : _error,
      children: [
        PinPad(
          length: widget.recovery ? AppLock.codeLength : AppLock.pinLength,
          secret: !widget.recovery,
          enabled: !_waiting,
          onDone: _check,
        ),
        if (_fingerprint)
          TextButton.icon(
            onPressed: _askFingerprint,
            icon: const Icon(Icons.fingerprint),
            label: const Text('Use fingerprint'),
          ),
        if (widget.footer != null) widget.footer!,
      ],
    );
  }
}
