import 'dart:io';

import 'package:file_selector/file_selector.dart' as picker;
import 'package:flutter/material.dart';
import 'package:path/path.dart' show basename;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/backup/backup_service.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../reload_all.dart';
import '../../widgets/confirmation_dialog.dart';
import '../security/pin_check.dart';

/// Makes a backup and hands it over: to the apps it can be shared with on a
/// phone, or to a place of the user's choice on a computer. Returns whether
/// it was.
Future<bool> backUp(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final dashboard = context.read<DashboardProvider>();
  final service = BackupService();
  if (!await confirmPin(context, 'To back up all records')) return false;
  File? file;
  try {
    final directory = await getTemporaryDirectory();
    if (Platform.isAndroid || Platform.isIOS) {
      // The app's own folder there, so only earlier shared copies.
      await for (final old in directory.list()) {
        if (basename(old.path).startsWith('timberb_backup_')) {
          await old.delete();
        }
      }
    }
    file = await service.create(directory);
    final name = basename(file.path);
    if (Platform.isAndroid || Platform.isIOS) {
      final result = await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/octet-stream')],
        subject: name,
      );
      // The app shared with may still be reading the file, so it stays in
      // the temporary folder.
      if (result.status != ShareResultStatus.success) return false;
    } else {
      final place = await picker.getSaveLocation(suggestedName: name);
      if (place != null) await file.copy(place.path);
      await file.delete();
      if (place == null) return false;
    }
    await service.markBackedUp();
    messenger.showSnackBar(const SnackBar(content: Text('Backup made')));
    dashboard.load();
    return true;
  } catch (e) {
    debugPrint('Backup failed: $e');
    messenger.showSnackBar(
        const SnackBar(content: Text('The backup could not be made')));
    return false;
  }
}

/// The settings to back up all records and bring them back.
class BackupSection extends StatefulWidget {
  const BackupSection({super.key});

  @override
  State<BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends State<BackupSection> {
  final _service = BackupService();
  DateTime? _last;
  bool _canUndo = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final last = await _service.lastBackup();
    final canUndo = await _service.canUndo();
    if (!mounted) return;
    setState(() {
      _last = last;
      _canUndo = canUndo;
    });
  }

  Future<void> _run(Future<void> Function() work) async {
    setState(() => _busy = true);
    try {
      await work();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        await _refresh();
      }
    }
  }

  Future<void> _restoreFile() async {
    // Backups have no type of their own to filter by; the file is checked.
    final file = await picker.openFile();
    if (file == null || !mounted) return;
    await _restore(
      title: 'Restore Backup',
      source: 'The backup',
      prepare: () => _service.prepare(file.saveTo),
    );
  }

  Future<void> _restore({
    required String title,
    required String source,
    required Future<RecordsSummary> Function() prepare,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final found = await prepare();
      final current = await _service.currentSummary();
      if (!mounted) return await _service.cancel();
      final confirmed = await showConfirmationDialog(
        context,
        title: title,
        message: '$source has ${_describe(found)}.\n\n'
            'It replaces everything in the app now: ${_describe(current)}.\n\n'
            'You can go back with Undo Last Restore.',
        confirmLabel: 'Replace Everything',
        isDestructive: true,
      );
      if (!confirmed ||
          !mounted ||
          !await confirmPin(context, 'To replace all records')) {
        return await _service.cancel();
      }
      await _service.restorePrepared();
      if (!mounted) return;
      await reloadAllProviders(context);
      messenger
          .showSnackBar(const SnackBar(content: Text('Records restored')));
    } on BackupException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      debugPrint('Restore failed: $e');
      messenger.showSnackBar(const SnackBar(
          content: Text('The records could not be restored')));
    }
  }

  static String _describe(RecordsSummary s) =>
      '${s.products} products, ${s.sales} sales and ${s.expenses} expenses'
      '${s.lastSale == null ? '' : ', the last sale on ${formatDate(s.lastSale!)}'}';

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (_busy) const LinearProgressIndicator(),
        ListTile(
          leading: const Icon(Icons.backup_outlined),
          title: const Text('Back Up Now'),
          subtitle: Text(_last == null
              ? 'Save all records to a file. No backup made yet'
              : 'Last backup: ${formatDateTime(_last!)}'),
          enabled: !_busy,
          onTap: () => _run(() => backUp(context)),
        ),
        ListTile(
          leading: const Icon(Icons.restore),
          title: const Text('Restore From Backup'),
          subtitle: const Text('Replace all records with those of a backup'),
          enabled: !_busy,
          onTap: () => _run(_restoreFile),
        ),
        if (_canUndo)
          ListTile(
            leading: const Icon(Icons.undo),
            title: const Text('Undo Last Restore'),
            subtitle: const Text('Bring back the records it replaced'),
            enabled: !_busy,
            onTap: () => _run(() => _restore(
                  title: 'Undo Last Restore',
                  source: 'What was there before',
                  prepare: _service.prepareUndo,
                )),
          ),
      ],
    );
  }
}
