import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' show join;
import 'package:sqflite/sqflite.dart' show getDatabasesPath;

import 'fingerprint.dart';

enum PinResult { right, wrong, wait }

/// Keeps others out of the app with a PIN. What is kept of the PIN and of the
/// recovery code are salted hashes, in a file beside the records and not among
/// them: backups are without it, and restoring one leaves the lock as it is.
class AppLock extends ChangeNotifier {
  static const pinLength = 6;
  static const codeLength = 12;

  /// How long the app may be left before it locks. Shorter would lock it
  /// while picking a file or sharing one.
  static const grace = Duration(minutes: 2);

  static const _fileName = 'app_lock.json';
  static const _rounds = 10000;
  static const _freeTries = 5;

  final DateTime Function() _now;
  final Fingerprint _fingerprint;

  AppLock({DateTime Function()? now, Fingerprint? fingerprint})
      : _now = now ?? DateTime.now,
        _fingerprint = fingerprint ?? const Fingerprint();

  Map<String, dynamic>? _saved;
  bool _loaded = false;
  bool _locked = false;
  DateTime? _leftAt;

  bool get isOn => _saved != null;

  /// Whether the app is to be covered, as it also is until the lock is read.
  bool get isCovered => !_loaded || _locked;
  bool get isLocked => _locked;
  bool get usesFingerprint => _saved?['fingerprint'] == true;

  Future<bool> fingerprintAvailable() => _fingerprint.available();

  Future<File> _file() async =>
      File(join(await getDatabasesPath(), _fileName));

  /// Reads the lock as the app starts, which locks the app when it is on.
  Future<void> load() async {
    try {
      final file = await _file();
      if (await file.exists()) {
        final saved =
            jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        // Whole, or there would be no way in.
        if (saved['pin'] is String && saved['code'] is String) _saved = saved;
      }
    } catch (e) {
      debugPrint('The lock could not be read: $e');
    }
    _locked = isOn;
    _loaded = true;
    notifyListeners();
  }

  /// Written aside and then put in place, so that it is never half there.
  Future<void> _save(Map<String, dynamic> saved) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    final aside = File('${file.path}.new');
    await aside.writeAsString(jsonEncode(saved), flush: true);
    await aside.rename(file.path);
    _saved = saved;
    notifyListeners();
  }

  /// PBKDF2 with SHA-256, as "salt:hash".
  static String _hash(String secret, [String? salt]) {
    salt ??= base64Encode(
        List.generate(16, (_) => Random.secure().nextInt(256)));
    final hmac = Hmac(sha256, utf8.encode(secret));
    var block = hmac.convert([...base64Decode(salt), 0, 0, 0, 1]).bytes;
    final result = [...block];
    for (var i = 1; i < _rounds; i++) {
      block = hmac.convert(block).bytes;
      for (var j = 0; j < result.length; j++) {
        result[j] ^= block[j];
      }
    }
    return '$salt:${base64Encode(result)}';
  }

  static bool _matches(String secret, String hash) =>
      _hash(secret, hash.split(':').first) == hash;

  /// What is wrong with [pin] as a new one, null when nothing is.
  static String? weakness(String pin) {
    final digits = pin.codeUnits;
    final steps = {
      for (var i = 1; i < digits.length; i++) digits[i] - digits[i - 1],
    };
    return steps.length == 1 && steps.single.abs() <= 1
        ? 'Too easy to guess. Choose another PIN'
        : null;
  }

  /// A code to write down, which opens the app when the PIN is forgotten.
  static String newCode() =>
      List.generate(codeLength, (_) => Random.secure().nextInt(10)).join();

  Future<void> turnOn(String pin, String code) => _save({
        'pin': _hash(pin),
        'code': _hash(code),
        'fingerprint': false,
      });

  Future<void> changePin(String pin) => _save({..._saved!, 'pin': _hash(pin)});

  Future<void> changeCode(String code) =>
      _save({..._saved!, 'code': _hash(code)});

  Future<void> useFingerprint(bool use) =>
      _save({..._saved!, 'fingerprint': use});

  /// Removes the PIN, which also opens the app.
  Future<void> turnOff() async {
    final file = await _file();
    if (await file.exists()) await file.delete();
    _saved = null;
    _locked = false;
    notifyListeners();
  }

  /// How long to wait before the next try, after several wrong ones: 30
  /// seconds, then twice as long each time, up to 15 minutes. Kept over
  /// restarts.
  Duration get waitLeft {
    final failures = _saved?['failures'] as int? ?? 0;
    final last = DateTime.tryParse(_saved?['failed_at'] as String? ?? '');
    if (failures < _freeTries || last == null) return Duration.zero;
    final wait = Duration(
        seconds: min(900, 30 * pow(2, min(failures - _freeTries, 10)).toInt()));
    final left = last.add(wait).difference(_now());
    if (left.isNegative) return Duration.zero;
    // No longer than that when the clock was set back.
    return left > wait ? wait : left;
  }

  Future<PinResult> checkPin(String pin) => _check(pin, 'pin');

  Future<PinResult> checkCode(String code) => _check(code, 'code');

  Future<PinResult> _check(String secret, String against) async {
    final saved = _saved;
    if (saved == null) return PinResult.right;
    if (waitLeft > Duration.zero) return PinResult.wait;
    if (_matches(secret, saved[against] as String)) {
      await _forgetFailures();
      return PinResult.right;
    }
    await _save({
      ...saved,
      'failures': (saved['failures'] as int? ?? 0) + 1,
      'failed_at': _now().toIso8601String(),
    });
    return PinResult.wrong;
  }

  Future<bool> checkFingerprint(String reason) async {
    if (!usesFingerprint || !await _fingerprint.ask(reason)) return false;
    await _forgetFailures();
    return true;
  }

  Future<void> _forgetFailures() async {
    final saved = _saved;
    if (saved == null || saved['failures'] == null) return;
    await _save({...saved}
      ..remove('failures')
      ..remove('failed_at'));
  }

  void unlock() {
    _locked = false;
    _leftAt = null;
    notifyListeners();
  }

  /// The app went out of sight.
  void left() => _leftAt ??= _now();

  /// The app is back, and locks if it was away for long.
  void cameBack() {
    final leftAt = _leftAt;
    _leftAt = null;
    if (leftAt == null || !isOn || _locked) return;
    final away = _now().difference(leftAt);
    // Negative when the clock was set back meanwhile.
    if (away >= grace || away.isNegative) {
      _locked = true;
      notifyListeners();
    }
  }
}
