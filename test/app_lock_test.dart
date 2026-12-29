import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:timberb_management/core/security/app_lock.dart';
import 'package:timberb_management/core/security/fingerprint.dart';
import 'package:timberb_management/ui/screens/security/app_lock_gate.dart';
import 'package:timberb_management/ui/screens/security/app_lock_screen.dart';
import 'package:timberb_management/ui/screens/security/pin_check.dart';

class _Finger extends Fingerprint {
  bool accepts = false;
  int asked = 0;

  @override
  Future<bool> available() async => true;

  @override
  Future<bool> ask(String reason) async {
    asked++;
    return accepts;
  }
}

/// The PIN that keeps others out of the app.
void main() {
  const pin = '274916', code = '123456789012';
  late Directory dir;
  late DateTime now;
  late _Finger finger;
  File file() => File('${dir.path}/app_lock.json');
  AppLock newLock() => AppLock(now: () => now, fingerprint: finger);

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    now = DateTime(2026, 12, 29, 15);
    finger = _Finger();
    dir = await Directory.systemTemp.createTemp('wb_app_lock_test');
    await databaseFactory.setDatabasesPath(dir.path);
  });
  tearDown(() => dir.delete(recursive: true));

  Future<AppLock> locked() async {
    await newLock().turnOn(pin, code);
    final lock = newLock();
    await lock.load();
    return lock;
  }

  test('without a PIN the app opens', () async {
    final lock = newLock();
    expect(lock.isCovered, isTrue); // until it is read
    await lock.load();
    expect(lock.isCovered, isFalse);
    lock.left();
    now = now.add(const Duration(hours: 5));
    lock.cameBack();
    expect(lock.isLocked, isFalse);
  });

  test('locks at the start, and opens with the PIN only', () async {
    final lock = await locked();
    expect(lock.isLocked, isTrue);
    expect(await lock.checkPin('274917'), PinResult.wrong);
    expect(await lock.checkPin(code), PinResult.wrong);
    expect(lock.isLocked, isTrue);
    expect(await lock.checkPin(pin), PinResult.right);
    lock.unlock();
    expect(lock.isCovered, isFalse);
    final kept = await file().readAsString();
    expect(kept, isNot(contains(pin)));
    expect(kept, isNot(contains(code)));

    await lock.changePin('505172');
    expect(await lock.checkPin(pin), PinResult.wrong);
    expect(await lock.checkPin('505172'), PinResult.right);
    expect(await lock.checkCode(code), PinResult.right);
    await lock.changeCode('999988887777');
    expect(await lock.checkCode(code), PinResult.wrong);
    await lock.turnOff();
    expect(await file().exists(), isFalse);
  });

  test('locks after a while away, not before', () async {
    final lock = await locked();
    lock.unlock();
    void away(Duration time) {
      lock.left();
      now = now.add(time);
      lock.left(); // said more than once while leaving and coming back
      lock.cameBack();
    }

    away(const Duration(seconds: 119));
    expect(lock.isLocked, isFalse);
    away(const Duration(minutes: 2));
    expect(lock.isLocked, isTrue);
    lock.unlock();
    // The clock set back does not keep it open.
    away(const Duration(hours: -3));
    expect(lock.isLocked, isTrue);
  });

  test('wrong tries make it wait, also after a restart', () async {
    var lock = await locked();
    for (var i = 0; i < 5; i++) {
      expect(await lock.checkPin('000000'), PinResult.wrong);
    }
    expect(lock.waitLeft, const Duration(seconds: 30));
    expect(await lock.checkPin(pin), PinResult.wait);
    expect(await lock.checkCode(code), PinResult.wait);
    lock = newLock();
    await lock.load();
    expect(await lock.checkPin(pin), PinResult.wait);
    now = now.add(const Duration(seconds: 31));
    expect(await lock.checkPin('000000'), PinResult.wrong);
    expect(lock.waitLeft, const Duration(minutes: 1));
    now = now.subtract(const Duration(days: 9));
    expect(lock.waitLeft, const Duration(minutes: 1));
    now = now.add(const Duration(days: 10));
    expect(await lock.checkPin(pin), PinResult.right);
    expect(await lock.checkPin('000000'), PinResult.wrong);
    expect(lock.waitLeft, Duration.zero);
  });

  test('a broken file does not lock the owner out', () async {
    await locked();
    for (final text in ['', '{"pin": 1}', '[]']) {
      await file().writeAsString(text);
      final lock = newLock();
      await lock.load();
      expect(lock.isCovered, isFalse, reason: text);
    }
  });

  test('refuses PINs anyone would try', () {
    for (final easy in ['000000', '123456', '987654']) {
      expect(AppLock.weakness(easy), isNotNull, reason: easy);
    }
    for (final fine in [pin, '112233', '135791']) {
      expect(AppLock.weakness(fine), isNull, reason: fine);
    }
    expect(AppLock.newCode(), matches(RegExp(r'^\d{12}$')));
  });

  group('the screens', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> type(WidgetTester tester, String digits) async {
      for (final d in digits.split('')) {
        await tester.tap(find.widgetWithText(TextButton, d).last);
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 60));
      await settle(tester);
    }

    Future<void> show(WidgetTester tester, AppLock lock, Widget home) async {
      // A small phone.
      tester.view.physicalSize = const Size(640, 1136);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: lock,
        child: AppLockGate(
          child: MaterialApp(
            builder: (_, child) => AppLockCover(child: child!),
            home: home,
          ),
        ),
      ));
      await settle(tester);
    }

    testWidgets('covers what is open, and gives it back as it was',
        (tester) async {
      final lock = (await tester.runAsync(locked))!;
      lock.unlock();
      await show(
          tester,
          lock,
          Builder(
              builder: (context) => TextButton(
                  onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                          builder: (_) => const Scaffold(body: TextField()))),
                  child: const Text('New Sale'))));
      await tester.tap(find.text('New Sale'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'half a sale');
      final binding = tester.binding;
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused
      ]) {
        binding.handleAppLifecycleStateChanged(s);
      }
      now = now.add(const Duration(minutes: 5));
      for (final s in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed
      ]) {
        binding.handleAppLifecycleStateChanged(s);
      }
      await settle(tester);
      expect(find.text('TimberB is locked'), findsOneWidget);
      expect(find.byType(TextField).hitTestable(), findsNothing);
      // Going back does nothing underneath.
      await binding.handlePopRoute();
      await settle(tester);

      await type(tester, '999999');
      expect(find.text('Wrong PIN'), findsOneWidget);
      // A real keyboard works too.
      for (final key in [
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit7,
        LogicalKeyboardKey.digit4,
        LogicalKeyboardKey.digit9,
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit6,
      ]) {
        await tester.sendKeyEvent(key);
      }
      await tester.pump(const Duration(milliseconds: 60));
      await settle(tester);
      expect(find.text('TimberB is locked'), findsNothing);
      expect(find.text('half a sale').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the recovery code opens it and removes the PIN',
        (tester) async {
      final lock = (await tester.runAsync(locked))!;
      await show(tester, lock, const Text('Records'));
      await tester.ensureVisible(find.text('Forgot PIN?'));
      await tester.tap(find.text('Forgot PIN?'));
      await settle(tester);
      await type(tester, code);
      expect(lock.isLocked, isTrue);
      await tester.tap(find.text('Open the App'));
      await settle(tester);
      expect(lock.isOn, isFalse);
      expect(find.text('Records').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the fingerprint opens it, else the PIN still does',
        (tester) async {
      final lock = (await tester.runAsync(() async {
        await (await locked()).useFingerprint(true);
        final lock = newLock();
        await lock.load();
        return lock;
      }))!;
      await show(tester, lock, const Text('Records'));
      expect(finger.asked, 1);
      expect(lock.isLocked, isTrue);
      finger.accepts = true;
      await tester.ensureVisible(find.text('Use fingerprint'));
      await tester.tap(find.text('Use fingerprint'));
      await settle(tester);
      expect(lock.isLocked, isFalse);
    });

    testWidgets('is set up in the settings, then asked for', (tester) async {
      final lock = newLock();
      await tester.runAsync(lock.load);
      bool? passed;
      await show(
          tester,
          lock,
          Builder(
              builder: (context) => Column(children: [
                    TextButton(
                        onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                                builder: (_) => const AppLockScreen())),
                        child: const Text('Lock')),
                    TextButton(
                        onPressed: () async => passed =
                            await confirmPin(context, 'To delete this sale'),
                        child: const Text('Remove')),
                  ])));
      // Not in the way while there is no PIN.
      await tester.tap(find.text('Remove'));
      await settle(tester);
      expect(passed, isTrue);

      await tester.tap(find.text('Lock'));
      await settle(tester);
      await tester.tap(find.text('Set a PIN'));
      await settle(tester);
      await type(tester, '123456');
      expect(find.textContaining('Too easy'), findsOneWidget);
      await type(tester, pin);
      await type(tester, '274910');
      expect(find.textContaining('not the same'), findsOneWidget);
      await type(tester, pin);
      await type(tester, pin);
      expect(find.text('Write this code on paper'), findsOneWidget);
      // Not on before the code is noted.
      expect(lock.isOn, isFalse);
      await tester.ensureVisible(find.text('I Wrote It Down'));
      await tester.tap(find.text('I Wrote It Down'));
      await settle(tester);
      expect(lock.isOn, isTrue);
      expect(lock.isLocked, isFalse);
      await tester.pageBack();
      await settle(tester);

      passed = null;
      await tester.tap(find.text('Remove'));
      await settle(tester);
      expect(find.text('To delete this sale'), findsOneWidget);
      await tester.tap(find.byType(CloseButton));
      await settle(tester);
      expect(passed, isFalse);
      passed = null;
      await tester.tap(find.text('Remove'));
      await settle(tester);
      await type(tester, '000000');
      expect(passed, isNull);
      await type(tester, pin);
      expect(passed, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
