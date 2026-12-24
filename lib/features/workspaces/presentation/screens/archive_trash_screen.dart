import 'package:flutter/material.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../archive/data/archive_repository.dart';
import '../vault_home_screen.dart';

/// شاشة الأرشيف والمجلدات والوسوم والحقول المخصصة وسلة المحذوفات.
class ArchiveTrashScreen extends StatefulWidget {
  const ArchiveTrashScreen({super.key, required this.open});
  final OpenVault open;

  @override
  State<ArchiveTrashScreen> createState() => _ArchiveTrashScreenState();
}

class _ArchiveTrashScreenState extends State<ArchiveTrashScreen> {
  late final PermissionGuard _guard = widget.open.guard;
  late final ArchiveRepository _archiveRepo =
      ArchiveRepository(widget.open.db, _guard);

  bool _busy = false;
  late Future<List<Map<String, Object?>>> _foldersFuture =
      widget.open.db.rows('folders', orderBy: 'created_at DESC');
  late Future<List<Map<String, Object?>>> _trashFuture =
      widget.open.db.rows('trash_items', orderBy: 'deleted_at DESC');

  void _refresh() {
    _foldersFuture = widget.open.db.rows('folders', orderBy: 'created_at DESC');
    _trashFuture = widget.open.db.rows('trash_items', orderBy: 'deleted_at DESC');
  }

  Future<void> _run(Future<String?> Function() action) async {
    setState(() => _busy = true);
    String? msg;
    try {
      msg = await action();
    } on AppError catch (e) {
      msg = e.messageAr;
    } catch (_) {
      msg = 'فشلت العملية';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _refresh();
    });
    if (msg != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _addFolder() async {
    final name = await askDialog(context, 'اسم المجلد');
    if (name == null || name.trim().isEmpty) return;
    await _run(() async {
      await _archiveRepo.createFolder(name: name);
      return 'تم إنشاء المجلد.';
    });
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('الأرشيف والسلة'),
            bottom: const TabBar(
              tabs: [
                Tab(icon: Icon(Icons.folder_copy_outlined), text: 'المجلدات'),
                Tab(icon: Icon(Icons.delete_outline), text: 'سلة المحذوفات'),
              ],
            ),
          ),
          body: _busy
              ? const Center(child: CircularProgressIndicator())
              : TabBarView(
                  children: [
                    FutureBuilder<List<Map<String, Object?>>>(
                      future: _foldersFuture,
                      builder: (_, snap) {
                        final list = snap.data ?? const [];
                        if (list.isEmpty) {
                          return const Center(
                            child: Text('لا توجد مجلدات أرشيف بعد.'),
                          );
                        }
                        return ListView(
                          children: [
                            for (final f in list)
                              ListTile(
                                leading: Icon(
                                  (f['pinned'] as int? ?? 0) == 1
                                      ? Icons.push_pin
                                      : Icons.folder_outlined,
                                ),
                                title: Text('${f['name']}'),
                                subtitle: Text(
                                  f['archived_at'] == null ? 'نشط' : 'مؤرشف',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'تثبيت',
                                      icon: const Icon(Icons.push_pin_outlined),
                                      onPressed: () => _run(() async {
                                        final current =
                                            (f['pinned'] as int? ?? 0) == 1;
                                        await _archiveRepo.setFolderPinned(
                                          f['folder_id']! as String,
                                          !current,
                                        );
                                        return 'تم تحديث التثبيت.';
                                      }),
                                    ),
                                    IconButton(
                                      tooltip: 'أرشفة',
                                      icon: const Icon(Icons.archive_outlined),
                                      onPressed: () => _run(() async {
                                        await _archiveRepo.archiveFolder(
                                          f['folder_id']! as String,
                                        );
                                        return 'تمت أرشفة المجلد.';
                                      }),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    FutureBuilder<List<Map<String, Object?>>>(
                      future: _trashFuture,
                      builder: (_, snap) {
                        final list = snap.data ?? const [];
                        if (list.isEmpty) {
                          return const Center(
                            child: Text('سلة المحذوفات فارغة.'),
                          );
                        }
                        return ListView(
                          children: [
                            for (final t in list)
                              ListTile(
                                leading: const Icon(Icons.restore_from_trash),
                                title: Text('${t['entity_type']} #${t['entity_id']}'),
                                subtitle: Text(
                                  'الحالة: ${t['status']} — السبب: ${t['deletion_reason']}',
                                ),
                                trailing: t['status'] == 'in_trash'
                                    ? TextButton(
                                        onPressed: () => _run(() async {
                                          await _archiveRepo.restoreFromTrash(
                                            t['trash_id']! as String,
                                          );
                                          return 'تمت الاستعادة بنجاح.';
                                        }),
                                        child: const Text('استعادة'),
                                      )
                                    : null,
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
          floatingActionButton: FloatingActionButton(
            onPressed: _busy ? null : _addFolder,
            child: const Icon(Icons.create_new_folder_outlined),
          ),
        ),
      );
}
