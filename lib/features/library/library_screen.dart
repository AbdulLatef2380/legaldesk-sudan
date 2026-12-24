import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';

import '../../core/format/display_format.dart';
import '../../core/icons/app_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/illustrations.dart';
import '../../core/permissions/rbac.dart';
import '../../core/storage/saf_service.dart';
import '../document_editor/domain/document_ast.dart';
import '../documents/data/document_repository.dart';
import '../documents/presentation/document_preview_screen.dart';
import '../workspaces/presentation/vault_home_screen.dart';

enum LibraryKind { templates, documents, images, signatures, papers, scans }

class _Item {
  _Item(this.id, this.title, this.description, this.category, this.date, this.row);
  final String id, title, description, category, date;
  final Map<String, Object?> row;
}

/// قسم واحد من المكتبة: معاينة وتعديل بيانات وإعادة استخدام وبحث وتصفية.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.open, required this.kind, this.onOpenTemplate});
  final OpenVault open;
  final LibraryKind kind;
  final void Function(String title, DocumentAst ast)? onOpenTemplate;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  late final _repo = DocumentRepository(
      widget.open.db, widget.open.session, widget.open.guard,
      actorId: widget.open.userId);
  List<_Item>? _items;
  String _query = '';
  String? _category;
  bool _failed = false;

  bool get _isTemplates => widget.kind == LibraryKind.templates;
  bool get _canImport => const [LibraryKind.images, LibraryKind.papers, LibraryKind.scans]
      .contains(widget.kind);

  @override
  void initState() {
    super.initState();
    _load();
  }

  String get _sql {
    final db = widget.open.db;
    if (_isTemplates) {
      return 'SELECT t.*, t.template_id AS item_id, t.title AS base_title, t.updated_at AS date, '
          'm.title AS m_title, m.description AS m_desc, m.category AS m_cat '
          'FROM document_templates t LEFT JOIN library_meta m ON m.item_id = t.template_id '
          'ORDER BY t.updated_at DESC';
    }
    const special = "('signature','paper','scan')";
    final where = switch (widget.kind) {
      LibraryKind.signatures => "d.classification = 'signature'",
      LibraryKind.papers => "d.classification = 'paper'",
      LibraryKind.scans => "d.classification = 'scan'",
      LibraryKind.images => "d.classification NOT IN $special AND d.mime_type LIKE 'image/%'",
      _ => "d.classification NOT IN $special AND d.mime_type NOT LIKE 'image/%'",
    };
    return 'SELECT d.*, d.document_id AS item_id, d.original_name AS base_title, '
        'd.imported_at AS date, m.title AS m_title, m.description AS m_desc, '
        'm.category AS m_cat FROM documents d '
        'LEFT JOIN library_meta m ON m.item_id = d.document_id '
        'WHERE d.deleted_at IS NULL AND $where AND ${db.documentScope('d')} '
        'ORDER BY d.imported_at DESC';
  }

  Future<void> _load() async {
    try {
      if (!_isTemplates) widget.open.guard.require(AppPermission.documentView);
      final rows = await widget.open.db.customSelect(_sql).get();
      if (!mounted) return;
      setState(() => _items = [
            for (final r in rows.map((r) => r.data))
              _Item(
                r['item_id']! as String,
                (r['m_title'] ?? r['base_title'])! as String,
                (r['m_desc'] ?? '') as String,
                (r['m_cat'] ?? (_isTemplates ? r['category'] : '') ?? '') as String,
                r['date']! as String,
                r,
              )
          ]);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// ينفذ العملية ثم يعيد التحميل، ويعرض رسالة عند الفشل.
  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تعذّر تنفيذ العملية.')));
      }
    }
  }

  Future<void> _preview(_Item i) async {
    if (_isTemplates) return _reuse(i);
    final bytes = Uint8List.fromList(await _repo.readVerifiedOriginal(i.id));
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => DocumentPreviewScreen(
            name: i.title, mimeType: i.row['mime_type']! as String, bytes: bytes)));
  }

  /// القالب يفتح في المحرر، والملف تُنشأ منه نسخة جديدة.
  Future<void> _reuse(_Item i) async {
    if (_isTemplates) {
      widget.onOpenTemplate
          ?.call(i.title, DocumentAst.fromJsonString(i.row['ast_json']! as String));
      return;
    }
    await _repo.importOriginal(
      originalName: '${i.row['base_title']} (نسخة)',
      bytes: await _repo.readVerifiedOriginal(i.id),
      mimeType: i.row['mime_type']! as String,
      classification: i.row['classification']! as String,
      source: 'library_copy',
    );
  }

  Future<void> _edit(_Item i) async {
    widget.open.guard.require(
        _isTemplates ? AppPermission.caseManage : AppPermission.documentImport);
    final fields = [i.title, i.description, i.category]
        .map((v) => TextEditingController(text: v))
        .toList();
    const labels = ['الاسم', 'الوصف', 'التصنيف'];
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('تعديل البيانات'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (var n = 0; n < 3; n++)
              TextField(controller: fields[n], decoration: InputDecoration(labelText: labels[n])),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
        ],
      ),
    );
    final values = [for (final f in fields) f.text.trim()];
    if (ok != true || values[0].isEmpty) return;
    await widget.open.db.customInsert(
      'INSERT OR REPLACE INTO library_meta(item_id, title, description, category, updated_at) '
      'VALUES (?,?,?,?,?)',
      variables: [
        for (final v in [i.id, ...values, DateTime.now().toUtc().toIso8601String()])
          Variable.withString(v),
      ],
    );
    await widget.open.db.logAudit(
        action: 'library.edit',
        entityType: _isTemplates ? 'template' : 'document',
        entityId: i.id,
        actorId: widget.open.userId);
  }

  Future<void> _import() async {
    final picked = await const MethodChannelSafService().pickDocument();
    if (picked == null) return;
    if (widget.kind != LibraryKind.scans && !picked.mimeType.startsWith('image/')) {
      throw const FormatException('image required');
    }
    await _repo.importOriginal(
      originalName: picked.name,
      bytes: picked.bytes,
      mimeType: picked.mimeType,
      classification: switch (widget.kind) {
        LibraryKind.papers => 'paper',
        LibraryKind.scans => 'scan',
        _ => 'general',
      },
      source: 'library',
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Column(children: [
        const Expanded(
            child: EmptyState(
                art: Art.caseFile,
                area: Area.knowledge,
                title: 'تعذّر تحميل المكتبة.',
                hint: 'اضغط «إعادة المحاولة».')),
        FilledButton(
            onPressed: () {
              setState(() => _failed = false);
              _load();
            },
            child: const Text('إعادة المحاولة')),
        const SizedBox(height: 16),
      ]);
    }
    final items = _items;
    if (items == null) return const Center(child: CircularProgressIndicator());
    final categories = {for (final i in items) if (i.category.isNotEmpty) i.category};
    final selected = categories.contains(_category) ? _category : null;
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final i in items)
        if ((selected == null || i.category == selected) &&
            '${i.title} ${i.description} ${i.category}'.toLowerCase().contains(q))
          i
    ];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          decoration: const InputDecoration(labelText: 'بحث', prefixIcon: Icon(AppIcons.search)),
          onChanged: (v) => setState(() => _query = v),
        ),
      ),
      if (categories.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(spacing: 8, runSpacing: 4, children: [
          for (final c in categories)
            FilterChip(
              label: Text(c),
              selected: c == selected,
              onSelected: (on) => setState(() => _category = on ? c : null),
            ),
        ]),
        ),
      if (_canImport)
        TextButton.icon(
            onPressed: () => _run(_import),
            icon: const Icon(AppIcons.add),
            label: const Text('إضافة')),
      Expanded(
        child: shown.isEmpty
            ? EmptyState(
                art: Art.caseFile,
                area: Area.knowledge,
                title: items.isEmpty ? 'لا توجد عناصر بعد.' : 'لا توجد نتائج.',
                hint: items.isNotEmpty
                    ? 'غيّر كلمة البحث أو التصنيف.'
                    : _canImport
                        ? 'اضغط «إضافة» لاختيار ملف.'
                        : null)
            : ListView.separated(
                itemCount: shown.length,
                separatorBuilder: (_, __) => const Divider(),
                itemBuilder: (_, n) {
                  final i = shown[n];
                  return ListTile(
                    title: Text(i.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    isThreeLine: i.description.isNotEmpty || i.category.isNotEmpty,
                    subtitle: Text([
                      if (i.description.isNotEmpty) i.description,
                      if (i.category.isNotEmpty) i.category,
                      formatWhen(i.date),
                    ].join('\n'), maxLines: 3, overflow: TextOverflow.ellipsis),
                    onTap: () => _run(() => _preview(i)),
                    trailing: PopupMenuButton<Future<void> Function(_Item)>(
                      icon: const Icon(AppIcons.moreVert),
                      tooltip: 'خيارات',
                      onSelected: (action) => _run(() => action(i)),
                      itemBuilder: (_) => [
                        PopupMenuItem(value: _preview, child: const Text('معاينة')),
                        PopupMenuItem(value: _edit, child: const Text('تعديل')),
                        PopupMenuItem(value: _reuse, child: const Text('إعادة استخدام')),
                      ],
                    ),
                  );
                },
              ),
      ),
    ]);
  }
}
