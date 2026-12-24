import 'package:legaldesk/core/design/app_button.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../core/storage/saf_service.dart';
import '../../court_registry/presentation/dialogs.dart';
import '../../documents/presentation/document_preview_screen.dart';
import '../data/library_files_repository.dart';
import '../domain/sudan_laws_models.dart';

/// تبويب ملفات القوانين: إضافة وفتح ومراجعة وملاحظات دراسة.
class LibraryFilesTab extends StatefulWidget {
  const LibraryFilesTab({super.key, required this.repository, required this.query});
  final LibraryFilesRepository repository;
  final String query;

  @override
  State<LibraryFilesTab> createState() => _LibraryFilesTabState();
}

class _LibraryFilesTabState extends State<LibraryFilesTab> {
  late Future<List<LibraryFile>> _files = widget.repository.list(query: widget.query);

  void _reload() {
    if (!mounted) return;
    setState(() {
      _files = widget.repository.list(query: widget.query);
    });
  }

  @override
  void didUpdateWidget(LibraryFilesTab old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) _files = widget.repository.list(query: widget.query);
  }

  Future<T?> _pick<T>(String title, Iterable<T> values, String Function(T) label) =>
      showDialog<T>(
        context: context,
        builder: (d) => SimpleDialog(title: Text(title), children: [
          for (final v in values)
            SimpleDialogOption(onPressed: () => Navigator.pop(d, v), child: Text(label(v))),
        ]),
      );

  Future<void> _add() async {
    await guarded(context, () async {
      final picked = await const MethodChannelSafService().pickDocument();
      if (picked == null || !mounted) return;
      final category = await _pick<String>(
          'التصنيف', libraryFileCategories.keys, (k) => libraryFileCategories[k]!);
      if (category == null || !mounted) return;
      final v = await askForm(context, 'بيانات الملف',
          const {'title': 'العنوان *', 'publisher': 'المصدر *', 'url': 'رابط المصدر'},
          initial: {'title': picked.name});
      if (v == null) return;
      await widget.repository.add(
        category: category,
        fileName: picked.name,
        bytes: picked.bytes,
        title: v['title']!,
        publisher: v['publisher']!,
        url: v['url'],
      );
    });
    _reload();
  }

  Future<void> _notes(String id) async {
    await guarded(context, () async {
      final current = (await widget.repository.list()).firstWhere((f) => f.id == id);
      if (!mounted) return;
      final v = await askForm(context, 'ملاحظات الدراسة', const {'notes': 'الملاحظات'},
          initial: {'notes': current.notes});
      if (v != null) await widget.repository.saveNotes(id, v['notes']!);
    });
    _reload();
  }

  Future<void> _open(LibraryFile f) async {
    await guarded(context, () async {
      final bytes = await widget.repository.read(f.id);
      final mime = LibraryFilesRepository.mimeOf(f.title, bytes) ?? 'text/plain';
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => DocumentPreviewScreen(
          name: f.title,
          mimeType: mime,
          bytes: bytes,
          actions: [
            IconButton(
              tooltip: 'ملاحظات الدراسة',
              icon: const Icon(AppIcons.stickyNote2Outlined),
              onPressed: () => _notes(f.id),
            ),
          ],
        ),
      ));
    });
  }

  Future<void> _review(LibraryFile f) async {
    final status = await _pick('حالة المراجعة', LegalReviewStatus.values, (s) => s.labelAr);
    if (status == null || !mounted) return;
    await guarded(context, () => widget.repository.setStatus(f.id, status));
    _reload();
  }

  Future<void> _delete(LibraryFile f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('حذف الملف؟'),
        content: Text('سيُحذف «${f.title}» وملاحظاته نهائياً، ولا يمكن التراجع.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
          TextButton(
              style: AppButtonStyles.dangerText(d),
              onPressed: () => Navigator.pop(d, true),
              child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await guarded(context, () => widget.repository.delete(f.id));
    _reload();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<LibraryFile>>(
        future: _files,
        builder: (_, snap) => ListView(padding: const EdgeInsets.all(12), children: [
          FilledButton.icon(
              onPressed: _add, icon: const Icon(AppIcons.uploadFile), label: const Text('إضافة ملف')),
          if (snap.hasError) const ListTile(title: Text('تعذر التحميل.')),
          if (snap.data?.isEmpty ?? false)
            const ListTile(title: Text('لا توجد ملفات. أضف ملف PDF أو صورة أو نصاً من جهازك.')),
          for (final f in snap.data ?? const <LibraryFile>[])
            Card(
              child: ListTile(
                leading: const Icon(AppIcons.pictureAsPdfOutlined),
                title: Text(f.title),
                subtitle: Text(
                  '${f.category}\n'
                  'المصدر: ${f.publisher}${f.url == null ? '' : '\n${f.url}'}\n'
                  'تاريخ المراجعة: ${f.reviewedAt?.split('T').first ?? 'لم تُراجع'}\n'
                  'حالة التحقق: ${f.status.labelAr}'
                  '${f.notes.isEmpty ? '' : '\nملاحظات: ${f.notes}'}',
                ),
                onTap: () => _open(f),
                trailing: PopupMenuButton<String>(icon: const Icon(AppIcons.moreVert), 
                  onSelected: (v) => switch (v) {
                    'notes' => _notes(f.id),
                    'review' => _review(f),
                    _ => _delete(f),
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'notes', child: Text('ملاحظات الدراسة')),
                    PopupMenuItem(value: 'review', child: Text('حالة المراجعة')),
                    PopupMenuItem(value: 'delete', child: Text('حذف')),
                  ],
                ),
              ),
            ),
        ]),
      );
}
