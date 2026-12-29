import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Digits to type a PIN or a code with, which works without the phone's
/// keyboard. Calls [onDone] once there are [length] of them, then starts over.
class PinPad extends StatefulWidget {
  final int length;
  // Shown as dots.
  final bool secret;
  final bool enabled;
  final Future<void> Function(String digits) onDone;

  const PinPad({
    super.key,
    required this.length,
    this.secret = true,
    this.enabled = true,
    required this.onDone,
  });

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _digits = '';
  bool _busy = false;

  bool get _enabled => widget.enabled && !_busy;

  Future<void> _add(String digit) async {
    if (!_enabled || _digits.length >= widget.length) return;
    setState(() => _digits += digit);
    if (_digits.length < widget.length) return;
    setState(() => _busy = true);
    // Lets the last dot show first.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    try {
      if (mounted) await widget.onDone(_digits);
    } finally {
      if (mounted) {
        setState(() {
          _digits = '';
          _busy = false;
        });
      }
    }
  }

  void _remove() {
    if (!_enabled || _digits.isEmpty) return;
    setState(() => _digits = _digits.substring(0, _digits.length - 1));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _remove();
      return KeyEventResult.handled;
    }
    final character = event.character;
    if (character == null || !RegExp(r'^\d$').hasMatch(character)) {
      return KeyEventResult.ignored;
    }
    _add(character);
    return KeyEventResult.handled;
  }

  /// "1234 56" for a code; dots for a PIN.
  Widget _typed(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    if (!widget.secret) {
      return Text(
        _digits.isEmpty ? ' ' : groupDigits(_digits),
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < widget.length; i++)
          Container(
            width: 14,
            height: 14,
            margin: const EdgeInsets.symmetric(horizontal: 7),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < _digits.length ? color : null,
              border: Border.all(color: color, width: 1.5),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget key(Widget child, VoidCallback? onTap, {String? label}) => SizedBox(
          width: 76,
          height: 60,
          child: Semantics(
            label: label,
            child: TextButton(
              onPressed: _enabled ? onTap : null,
              style: TextButton.styleFrom(shape: const StadiumBorder()),
              child: child,
            ),
          ),
        );
    Widget digit(String d) =>
        key(Text(d, style: const TextStyle(fontSize: 26)), () => _add(d));
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: 30, child: Center(child: _typed(context))),
          const SizedBox(height: 16),
          for (final row in ['123', '456', '789'])
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [for (final d in row.split('')) digit(d)],
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 76, height: 60),
              digit('0'),
              key(const Icon(Icons.backspace_outlined), _remove,
                  label: 'Delete'),
            ],
          ),
        ],
      ),
    );
  }
}

/// "1234 5678 9012".
String groupDigits(String digits) => digits.replaceAllMapped(
    RegExp(r'\d{4}(?=\d)'), (m) => '${m.group(0)} ');

/// What is asked, above the digits, in the middle of the screen.
class PinLayout extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  // In red, and in the place of the message.
  final String? error;
  final List<Widget> children;

  const PinLayout({
    super.key,
    this.icon = Icons.lock_outline,
    required this.title,
    this.message,
    this.error,
    required this.children,
  });

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon,
                    size: 40, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 12),
                Text(title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(error ?? message ?? '',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: error == null
                            ? Colors.grey.shade700
                            : Theme.of(context).colorScheme.error)),
                const SizedBox(height: 16),
                ...children,
              ],
            ),
          ),
        ),
      );
}
