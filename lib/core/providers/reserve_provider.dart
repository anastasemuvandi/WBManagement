import 'package:flutter/foundation.dart';
import '../database/database_helper.dart';
import '../models/business_year.dart';
import '../models/reserve_ledger.dart';
import '../models/year_closing.dart';

/// The targets and the virtual accounts they fill.
class ReserveProvider extends ChangeNotifier {
  final _db = DatabaseHelper();
  final DateTime Function() _now;

  ReserveProvider({DateTime Function()? now}) : _now = now ?? DateTime.now;

  ReserveLedger _ledger = ReserveLedger.empty;
  String? _error;
  Future<void>? _loading;
  bool _changed = false;
  bool _disposed = false;

  ReserveLedger get ledger => _ledger;
  String? get error => _error;

  /// Works everything out again. Called while already doing so, it does so
  /// once more afterwards, so what changed meanwhile is not missed.
  Future<void> load() {
    _changed = true;
    return _loading ??= _load();
  }

  Future<void> _load() async {
    while (_changed) {
      _changed = false;
      try {
        _ledger = await _db.getReserveLedger(_now());
        _error = null;
      } catch (e) {
        _error = e.toString();
      }
    }
    // At once, so that a call from here on starts afresh.
    _loading = null;
    if (!_disposed) notifyListeners();
  }

  /// What the business is worth now, to set targets by.
  Future<double> businessValueNow() async =>
      (await _db.getStandingBefore(_now())).net;

  /// What the business was worth when [year] ended.
  Future<double> businessValueAtEnd(BusinessYear year) async {
    final now = _now();
    return (await _db
            .getStandingBefore(year.end.isBefore(now) ? year.end : now))
        .net;
  }

  /// Saves the targets of a business year, new or changed. Once it has
  /// started, changing them takes a [reason].
  Future<bool> saveYear(BusinessYear year, {String? reason}) =>
      _change(() => _db.saveBusinessYear(year, reason: reason, now: _now()));

  /// Closes [year]: what is left in the funds goes to the reserve, apart
  /// from [schoolKept]. Fails before the year is over.
  Future<bool> closeYear(BusinessYear year, {double schoolKept = 0}) =>
      _change(() async {
        final now = _now();
        if (now.isBefore(year.end)) throw StateError('The year is not over');
        // The figures kept are those of the records as they are now.
        final ledger = await _db.getReserveLedger(now);
        await _db.insertYearClosing(YearClosing.of(year, ledger,
            closedAt: now,
            valueAtEnd: await businessValueAtEnd(year),
            schoolKept: schoolKept));
      });

  /// Opens the last closed year again.
  Future<bool> undoClosing(YearClosing closing) =>
      _change(() => _db.deleteYearClosing(closing.id!));

  Future<bool> _change(Future<void> Function() change) async {
    try {
      await change();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
    await load();
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
