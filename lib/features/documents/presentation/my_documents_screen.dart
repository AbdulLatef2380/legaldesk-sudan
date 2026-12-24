import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';

import '../../../core/icons/app_icons.dart';
import '../../../core/widgets/pane_app_bar.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/platform/device_service.dart';
import '../../../core/security/reauth_gate.dart';
import '../../image_editor/presentation/image_derivative_editor_screen.dart';
import '../../../core/platform/pdf_render_service.dart';
import '../../workspaces/presentation/vault_home_screen.dart';
import '../data/document_repository.dart';
import '../domain/document_record.dart';
import 'document_preview_screen.dart';

const _field = 'doc_description';

/// يوحّد الكتابة العربية للبحث: يزيل التشكيل والتطويل ويوحّد الألف والياء والتاء المربوطة.
String normalizeForSearch(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه');

/// «مستنداتي»: شبكة صور مصغرة مع وصف لكل ورقة وبحث في الاسم والوصف.
class MyDocumentsScreen extends StatefulWidget {
  const MyDocumentsScreen({super.key, required this.open, this.imagesOnly = false});
  final OpenVault open;

  /// تبويب «الصور» في المكتبة.
  final bool imagesOnly;

  @override
  State<MyDocumentsScreen> createState() => _MyDocumentsScreenState();
}

class _MyDocumentsScreenState extends State<MyDocumentsScreen> {
  late final _repo = DocumentRepository(
      widget.open.db, widget.open.session, widget.open.guard,
      actorId: widget.open.userId);
  final _thumbs = <String, Future<Uint8List?>>{};
  List<DocumentRecord>? _docs;
  Map<String, String> _notes = {};
  Map<String, String> _content = {}; // نص OCR بعد التوحيد
  String _query = '';
  late String _type = widget.imagesOnly ? 'image/' : ''; // بداية mimeType، وفارغة تعني الكل

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final docs = await _repo.list();
    final rows = await widget.open.db.customSelect(
      "SELECT entity_id, value_text FROM custom_field_values WHERE entity_type = 'document' AND field_id = ?",
      variables: [Variable.withString(_field)],
    ).get();
    final texts = await widget.open.db
        .customSelect('SELECT document_id, extracted_text FROM document_text')
        .get();
    final content = <String, String>{};
    for (final r in texts) {
      final id = r.read<String>('document_id');
      content[id] = '${content[id] ?? ''} ${normalizeForSearch(r.read<String>('extracted_text'))}';
    }
    if (!mounted) return;
    setState(() {
      _content = content;
      _docs = docs;
      _notes = {for (final r in rows) r.read<String>('entity_id'): r.readNullable<String>('value_text') ?? ''};
    });
  }

  /// صورة مصغرة للصور ولأول صفحة من PDF؛ null لغيرهما أو عند التعذر.
  Future<Uint8List?> _thumb(DocumentRecord d) async {
    try {
      final isPdf = d.mimeType == 'application/pdf';
      if (!isPdf && !d.mimeType.startsWith('image/')) return null;
      final bytes = Uint8List.fromList(await _repo.readVerifiedOriginal(d.documentId));
      return isPdf ? await const PdfRenderService().renderPage(bytes, 0) : bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> _describe(DocumentRecord d) async {
    final text = await askDialog(context, 'وصف الورقة');
    if (text == null || !mounted) return;
    widget.open.guard.require(AppPermission.documentImport);
    final now = DateTime.now().toUtc().toIso8601String();
    await widget.open.db.customStatement(
        'INSERT OR IGNORE INTO custom_field_definitions(field_id, entity_type, field_key, label_ar, field_type, active, created_at) '
        "VALUES (?, 'document', ?, 'الوصف', 'text', 1, ?)",
        [_field, _field, now]);
    await widget.open.db.customStatement(
        'INSERT OR REPLACE INTO custom_field_values(entity_type, entity_id, field_id, value_text, updated_at) '
        "VALUES ('document', ?, ?, ?, ?)",
        [d.documentId, _field, text.trim(), now]);
    await _load();
  }

  Future<void> _openDoc(DocumentRecord d) async {
    final Uint8List bytes;
    try {
      bytes = Uint8List.fromList(await _repo.readVerifiedOriginal(d.documentId));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تعذّر فتح المستند.')));
      }
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => DocumentPreviewScreen(
              name: d.originalName,
              mimeType: d.mimeType,
              bytes: bytes,
              actions: [
                if (d.mimeType.startsWith('image/'))
                  TextButton(onPressed: () => _edit(d, bytes), child: const Text('تعديل')),
                if (d.mimeType == 'application/pdf')
                  TextButton(onPressed: () => _print(d, bytes), child: const Text('طباعة')),
              ],
            )));
  }

  Future<void> _edit(DocumentRecord d, Uint8List bytes) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ImageDerivativeEditorScreen(
              open: widget.open,
              documentId: d.documentId,
              originalName: d.originalName,
              initialBytes: bytes,
            )));
    if (mounted) await _load();
  }

  /// الطباعة تصدير: تتطلب الصلاحية وإعادة التحقق وتُسجَّل في التدقيق.
  Future<void> _print(DocumentRecord d, Uint8List bytes) async {
    widget.open.guard.require(AppPermission.documentExport);
    if (!await ReauthGate.confirm()) return;
    await const DeviceService().printPdf(bytes, d.originalName);
    await widget.open.db.logAudit(
        action: 'document.print',
        entityType: 'document',
        entityId: d.documentId,
        actorId: widget.open.userId);
  }

  @override
  Widget build(BuildContext context) {
    final q = normalizeForSearch(_query);
    final docs = _docs
        ?.where((d) =>
            d.mimeType.startsWith(_type) &&
            d.classification != 'signature' &&
            (normalizeForSearch('${d.originalName} ${_notes[d.documentId] ?? ''}').contains(q) ||
                (_content[d.documentId]?.contains(q) ?? false)))
        .toList();
    return Scaffold(
      appBar: PaneAppBar(title: Text(widget.imagesOnly ? 'الصور' : 'مستنداتي')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: const InputDecoration(
                prefixIcon: Icon(AppIcons.search), hintText: 'ابحث في الاسم أو الوصف أو النص'),
            onChanged: (v) => setState(() => _query = v.trim()),
          ),
        ),
        if (!widget.imagesOnly)
        Wrap(spacing: 8, children: [
          for (final (type, label) in const [('', 'الكل'), ('image/', 'صور'), ('application/pdf', 'PDF')])
            ChoiceChip(
                label: Text(label),
                selected: _type == type,
                onSelected: (_) => setState(() => _type = type)),
        ]),
        Expanded(
          child: docs == null
              ? const Center(child: CircularProgressIndicator())
              : docs.isEmpty
                  ? Center(
                      child: Text(_query.isEmpty && (widget.imagesOnly || _type.isEmpty)
                          ? 'لا توجد أوراق بعد.\nأضف أول ورقة من زر «إنشاء».'
                          : 'لا توجد نتائج. جرّب كلمة أخرى أو اختر «الكل».',
                          textAlign: TextAlign.center))
                  : GridView.builder(
                      padding: const EdgeInsets.all(12),
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          childAspectRatio: 0.68,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12),
                      itemCount: docs.length,
                      itemBuilder: (_, i) => _card(docs[i]),
                    ),
        ),
      ]),
    );
  }

  Widget _card(DocumentRecord d) {
    var note = _notes[d.documentId] ?? '';
    // إن وُجدت الكلمة داخل نص الورقة، اعرض مقطعاً حولها.
    final q = normalizeForSearch(_query);
    final text = _content[d.documentId] ?? '';
    final at = q.isEmpty ? -1 : text.indexOf(q);
    if (at >= 0) {
      final from = at > 20 ? at - 20 : 0;
      final to = at + q.length + 30 < text.length ? at + q.length + 30 : text.length;
      note = '…${text.substring(from, to).replaceAll('\n', ' ').trim()}…';
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: InkWell(
            onTap: () => _openDoc(d),
            child: FutureBuilder<Uint8List?>(
              future: _thumbs[d.documentId] ??= _thumb(d),
              builder: (_, snap) => snap.data == null
                  ? const Center(child: Icon(AppIcons.editDocument, size: 40))
                  : Image.memory(snap.data!, fit: BoxFit.cover, cacheWidth: 400),
            ),
          ),
        ),
        ListTile(
          dense: true,
          title: Text(d.originalName, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(note.isEmpty ? 'المس لإضافة وصف' : note,
              maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: () => _describe(d),
        ),
      ]),
    );
  }
}
