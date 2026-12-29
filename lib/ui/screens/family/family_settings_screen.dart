import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/family/family_provider.dart';
import 'family_style.dart';
import '../security/pin_check.dart';

/// share_plus can't share files on Linux/Windows, so desktop saves instead.
bool get _isDesktop =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// Copies the exported CSVs into a timestamped folder in Downloads (or
/// Documents if there is no Downloads folder), so exports never overwrite.
Future<Directory> _saveToDownloads(List<File> files) async {
  final base =
      await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  final stamp = DateFormat('yyyy-MM-dd_HHmmss').format(DateTime.now());
  final dir = Directory(p.join(base.path, 'Family_expenses_$stamp'));
  await dir.create(recursive: true);
  for (final f in files) {
    await f.copy(p.join(dir.path, p.basename(f.path)));
  }
  return dir;
}

void _openFolder(String path) {
  final cmd = Platform.isWindows
      ? 'explorer'
      : Platform.isMacOS
          ? 'open'
          : 'xdg-open';
  Process.run(cmd, [path]).ignore();
}

class FamilySettingsScreen extends StatelessWidget {
  const FamilySettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Family Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const _SectionHeader(label: 'Data'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.download_outlined, color: kPrimary),
                  title: const Text('Export to CSV'),
                  subtitle: Text(_isDesktop
                      ? 'Save family expenses as a CSV file in Downloads'
                      : 'Share family expenses as a CSV file'),
                  trailing:
                      const Icon(Icons.chevron_right, color: kTextSecondary),
                  onTap: () async {
                    if (!await confirmPin(context, 'To export records') ||
                        !context.mounted) {
                      return;
                    }
                    try {
                      final provider = context.read<FamilyProvider>();
                      final files = [await provider.exportCsv()];
                      if (_isDesktop) {
                        final saved = await _saveToDownloads(files);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              duration: const Duration(seconds: 8),
                              content: Text('Saved to ${saved.path}'),
                              action: SnackBarAction(
                                label: 'Open folder',
                                onPressed: () => _openFolder(saved.path),
                              ),
                            ),
                          );
                        }
                      } else {
                        await Share.shareXFiles(
                          [for (final f in files) XFile(f.path)],
                          subject: 'Family expenses',
                        );
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Export failed: $e')),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const _SectionHeader(label: 'Categories'),
          Card(
            child: Column(
              children: [
                _CategoryManagerTile(),
              ],
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String label;
  const _SectionHeader({required this.label});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
        child: Text(label.toUpperCase(),
            style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: kTextSecondary,
                letterSpacing: 0.8)),
      );
}

class _CategoryManagerTile extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.category_outlined, color: kPrimary),
      title: const Text('Manage Categories'),
      subtitle: const Text('Add or remove custom categories'),
      trailing: const Icon(Icons.chevron_right, color: kTextSecondary),
      onTap: () => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (_) => const _CategoriesSheet(),
      ),
    );
  }
}

class _CategoriesSheet extends StatefulWidget {
  const _CategoriesSheet();

  @override
  State<_CategoriesSheet> createState() => _CategoriesSheetState();
}

class _CategoriesSheetState extends State<_CategoriesSheet> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  // A dialog, as a snack bar would be hidden behind this sheet.
  void _tell(String message) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(message),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FamilyProvider>();
    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      maxChildSize: 0.9,
      minChildSize: 0.4,
      expand: false,
      builder: (ctx, scrollCtrl) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          children: [
            const SizedBox(height: 8),
            Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: kDivider, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 12),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Text('Categories',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      decoration: const InputDecoration(
                        hintText: 'New category name…',
                        isDense: true,
                      ),
                      textCapitalization: TextCapitalization.words,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: () async {
                      final name = _ctrl.text.trim();
                      if (name.isEmpty) return;
                      final added = await provider.addCategory(name);
                      if (!context.mounted) return;
                      if (added) {
                        _ctrl.clear();
                      } else {
                        _tell('There is already a category "$name"');
                      }
                    },
                    style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 13)),
                    child: const Text('Add'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                controller: scrollCtrl,
                itemCount: provider.categories.length,
                separatorBuilder: (_, __) =>
                    const Divider(height: 1, indent: 56),
                itemBuilder: (ctx, i) {
                  final cat = provider.categories[i];
                  return ListTile(
                    leading: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: categoryColor(i).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Center(
                        child: Text(
                          cat.name.substring(0, 1),
                          style: TextStyle(
                              color: categoryColor(i),
                              fontWeight: FontWeight.w700,
                              fontSize: 14),
                        ),
                      ),
                    ),
                    title: Text(cat.name),
                    subtitle: Text(cat.isCustom ? 'Custom' : 'Default',
                        style: const TextStyle(fontSize: 11)),
                    trailing: cat.isCustom
                        ? IconButton(
                            icon: const Icon(Icons.delete_outline,
                                color: kDanger, size: 20),
                            onPressed: () async {
                              final deleted =
                                  await provider.deleteCategory(cat.id!);
                              if (!deleted && context.mounted) {
                                _tell('${cat.name} is used by expenses or '
                                    'budgets, so it cannot be deleted');
                              }
                            },
                          )
                        : null,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
