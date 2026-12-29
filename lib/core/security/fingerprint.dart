import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

/// The fingerprint, or face, the phone itself is unlocked with.
class Fingerprint {
  const Fingerprint();

  /// Whether the phone has one set up.
  Future<bool> available() async {
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    try {
      return (await LocalAuthentication().getAvailableBiometrics()).isNotEmpty;
    } catch (e) {
      debugPrint('No fingerprint: $e');
      return false;
    }
  }

  /// Asks for it to [reason]. False when refused, cancelled or not possible,
  /// which leaves the PIN.
  Future<bool> ask(String reason) async {
    try {
      return await LocalAuthentication()
          .authenticate(localizedReason: reason, biometricOnly: true);
    } catch (e) {
      debugPrint('Fingerprint failed: $e');
      return false;
    }
  }
}
