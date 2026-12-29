import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/security/app_lock.dart';
import '../../widgets/confirmation_dialog.dart';
import 'pin_check.dart';
import 'pin_pad.dart';

/// Sets, changes and removes the PIN of the app.
class AppLockScreen extends StatefulWidget {
  const AppLockScreen({super.key});

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  late final AppLock _lock = context.read<AppLock>();
  bool _hasFingerprint = false;

  @override
  void initState() {
    super.initState();
    _lock.fingerprintAvailable().then((has) {
      if (mounted) setState(() => _hasFingerprint = has);
    });
  }

  Future<void> _save(Future<void> Function() work, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await work();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      debugPrint('The lock could not be saved: $e');
      messenger.showSnackBar(
          const SnackBar(content: Text('The change could not be saved')));
    }
  }

  Future<String?> _newPin() => Navigator.push<String>(
      context, MaterialPageRoute(builder: (_) => const _NewPinScreen()));

  /// Shows a new recovery code: null unless it was noted.
  Future<String?> _newCode() async {
    final code = AppLock.newCode();
    final noted = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => _CodeScreen(code)));
    return noted == true ? code : null;
  }

  Future<void> _turnOn() async {
    final pin = await _newPin();
    if (pin == null || !mounted) return;
    final code = await _newCode();
    if (code == null || !mounted) return;
    await _save(() => _lock.turnOn(pin, code), 'App lock is on');
  }

  Future<void> _changePin() async {
    if (!await confirmPin(context, 'To change the PIN') || !mounted) return;
    final pin = await _newPin();
    if (pin == null || !mounted) return;
    await _save(() => _lock.changePin(pin), 'PIN changed');
  }

  Future<void> _changeCode() async {
    if (!await confirmPin(context, 'To get a new recovery code') || !mounted) {
      return;
    }
    final code = await _newCode();
    if (code == null || !mounted) return;
    await _save(() => _lock.changeCode(code), 'Recovery code changed');
  }

  Future<void> _useFingerprint(bool use) async {
    if (!await confirmPin(context, 'To change how the app opens') ||
        !mounted) {
      return;
    }
    await _save(() => _lock.useFingerprint(use),
        use ? 'Fingerprint on' : 'Fingerprint off');
  }

  Future<void> _turnOff() async {
    final sure = await showConfirmationDialog(
      context,
      title: 'Turn Off App Lock',
      message: 'Anyone holding this phone unlocked could then open the app '
          'and change its records.',
      confirmLabel: 'Turn Off',
      isDestructive: true,
    );
    if (!sure || !mounted) return;
    if (!await confirmPin(context, 'To turn off the app lock') || !mounted) {
      return;
    }
    await _save(_lock.turnOff, 'App lock is off');
  }

  @override
  Widget build(BuildContext context) {
    final lock = context.watch<AppLock>();
    return Scaffold(
      appBar: AppBar(title: const Text('App Lock')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'A PIN of ${AppLock.pinLength} digits opens the app, when it '
              'starts and after ${AppLock.grace.inMinutes} minutes away from '
              'it. It is asked again before clearing all data, restoring, '
              'backing up, exporting and deleting a sale.',
              style: TextStyle(color: Colors.grey.shade700),
            ),
          ),
          if (!lock.isOn)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ElevatedButton.icon(
                onPressed: _turnOn,
                icon: const Icon(Icons.lock_outline),
                label: const Text('Set a PIN'),
              ),
            )
          else ...[
            if (_hasFingerprint || lock.usesFingerprint)
              SwitchListTile(
                secondary: const Icon(Icons.fingerprint),
                title: const Text('Use fingerprint'),
                subtitle: const Text(
                    'Any fingerprint or face saved on this phone opens it'),
                value: lock.usesFingerprint,
                onChanged: _useFingerprint,
              ),
            ListTile(
              leading: const Icon(Icons.pin_outlined),
              title: const Text('Change PIN'),
              onTap: _changePin,
            ),
            ListTile(
              leading: const Icon(Icons.key_outlined),
              title: const Text('New recovery code'),
              subtitle: const Text('The one before stops working'),
              onTap: _changeCode,
            ),
            ListTile(
              leading: const Icon(Icons.lock_open_outlined, color: Colors.red),
              title:
                  const Text('Turn off', style: TextStyle(color: Colors.red)),
              onTap: _turnOff,
            ),
          ],
        ],
      ),
    );
  }
}

/// Asks for a new PIN twice, and gives it back.
class _NewPinScreen extends StatefulWidget {
  const _NewPinScreen();

  @override
  State<_NewPinScreen> createState() => _NewPinScreenState();
}

class _NewPinScreenState extends State<_NewPinScreen> {
  String? _first;
  String? _error;

  Future<void> _done(String pin) async {
    final first = _first;
    if (first == null) {
      final weakness = AppLock.weakness(pin);
      setState(() {
        _error = weakness;
        if (weakness == null) _first = pin;
      });
    } else if (pin == first) {
      Navigator.pop(context, pin);
    } else {
      setState(() {
        _first = null;
        _error = 'The two were not the same. Start again';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('New PIN')),
        body: PinLayout(
          title: _first == null ? 'Choose a PIN' : 'Enter it again',
          message: _first == null
              ? '${AppLock.pinLength} digits, not those of your mobile money'
              : 'To be sure of it',
          error: _error,
          children: [PinPad(length: AppLock.pinLength, onDone: _done)],
        ),
      );
}

/// Shows the recovery code, the only time it can be seen.
class _CodeScreen extends StatelessWidget {
  final String code;

  const _CodeScreen(this.code);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Recovery Code')),
        body: PinLayout(
          icon: Icons.key_outlined,
          title: 'Write this code on paper',
          message: 'It opens the app if you forget the PIN. It is not shown '
              'again. Keep it away from the phone.\n\nWithout the PIN and the '
              'code, the records can only come back from a backup.',
          children: [
            FittedBox(
              child: Text(groupDigits(code),
                  style: const TextStyle(
                      fontSize: 28, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('I Wrote It Down'),
            ),
          ],
        ),
      );
}
