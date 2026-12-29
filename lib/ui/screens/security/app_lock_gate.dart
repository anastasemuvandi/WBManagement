import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/security/app_lock.dart';
import 'pin_check.dart';
import 'pin_pad.dart';

/// Tells the lock when the app is left and is back. Goes around the
/// [MaterialApp], to hear of the back button before it does.
class AppLockGate extends StatefulWidget {
  final Widget child;

  const AppLockGate({super.key, required this.child});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate>
    with WidgetsBindingObserver {
  late final AppLock _lock = context.read<AppLock>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _lock.left();
      // Coming back, before anything can be seen.
      case AppLifecycleState.inactive || AppLifecycleState.resumed:
        _lock.cameBack();
      case AppLifecycleState.detached:
    }
  }

  /// While covered, going back would close screens underneath.
  @override
  Future<bool> didPopRoute() async => _lock.isCovered;

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Covers the whole app while it is locked. What was open underneath stays as
/// it was.
class AppLockCover extends StatelessWidget {
  final Widget child;

  const AppLockCover({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final lock = context.watch<AppLock>();
    final covered = lock.isCovered;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: covered,
          child: IgnorePointer(
            ignoring: covered,
            child: ExcludeFocus(excluding: covered, child: child),
          ),
        ),
        if (covered)
          Material(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: lock.isLocked
                ? const FocusScope(autofocus: true, child: _LockScreen())
                : null,
          ),
      ],
    );
  }
}

enum _Step { pin, code, recovered }

class _LockScreen extends StatefulWidget {
  const _LockScreen();

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  _Step _step = _Step.pin;

  void _go(_Step step) => setState(() => _step = step);

  @override
  Widget build(BuildContext context) {
    final lock = context.read<AppLock>();
    return switch (_step) {
      _Step.pin => PinCheck(
          key: const ValueKey(_Step.pin),
          title: 'TimberB is locked',
          message: 'Enter your PIN to open it',
          fingerprintReason: 'To open TimberB',
          onPassed: lock.unlock,
          footer: TextButton(
              onPressed: () => _go(_Step.code),
              child: const Text('Forgot PIN?')),
        ),
      _Step.code => PinCheck(
          key: const ValueKey(_Step.code),
          title: 'Enter your recovery code',
          message: 'The ${AppLock.codeLength} digits you wrote down when you '
              'set the PIN',
          recovery: true,
          onPassed: () => _go(_Step.recovered),
          footer: TextButton(
              onPressed: () => _go(_Step.pin),
              child: const Text('Back to PIN')),
        ),
      _Step.recovered => PinLayout(
          icon: Icons.lock_open_outlined,
          title: 'The code is right',
          message: 'The old PIN will be removed. Set a new one in Settings, '
              'App Lock.',
          children: [
            ElevatedButton(
                onPressed: lock.turnOff, child: const Text('Open the App')),
          ],
        ),
    };
  }
}
