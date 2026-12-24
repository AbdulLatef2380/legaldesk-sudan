import 'package:flutter/material.dart';
import '../../core/search/global_search_service.dart';
import '../../core/security/app_error.dart';
import '../documents/data/document_archive_repository.dart';
import '../documents/data/document_repository.dart';
import '../documents/domain/document_archive_categories.dart';
import '../documents/domain/document_record.dart';
import '../workspaces/presentation/vault_home_screen.dart';

class GlobalSearchScreen extends StatefulWidget {
  const GlobalSearchScreen({super.key, required this.service});
  final GlobalSearchService service;

  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  List<VaultSearchHit> _hits = const [];
  String _query = '';

  static const _labels = {
    'client': 'عميل',
    'matter': 'ملف',
    'court_case': 'قضية',
    'document': 'مستند',
    'legal_article': 'مادة قانونية',
  };

  Future<void> _search(String q) async {
    _query = q;
    final hits = await widget.service.search(q);
    // نتيجة استعلام أقدم لا تحل محل الأحدث.
    if (mounted && q == _query) setState(() => _hits = hits);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: TextField(
            autofocus: true,
            decoration: const InputDecoration(hintText: 'بحث في الخزينة'),
            onChanged: _search,
          ),
        ),
        body: ListView(
          children: [
            for (final h in _hits)
              ListTile(
                title: Text(h.title),
                subtitle: Text(_labels[h.entityType] ?? h.entityType),
              ),
          ],
        ),
      );
}

/// بطاقة أرشيف للمستند: التصنيف الرئيسي ورقم المستند وتاريخ الانتهاء.
class DocumentArchiveScreen extends StatefulWidget {
  const DocumentArchiveScreen({super.key, required this.open});
  final OpenVault open;

  @override
  State<DocumentArchiveScreen> createState() => _DocumentArchiveScreenState();
}

class _DocumentArchiveScreenState extends State<DocumentArchiveScreen> {
  late final _archive = DocumentArchiveRepository(
    widget.open.db,
    widget.open.guard,
    actorId: widget.open.userId,
  );
  late final _docs = DocumentRepository(
    widget.open.db,
    widget.open.session,
    widget.open.guard,
  );
  late final Future<List<DocumentRecord>> _future = _docs.list();

  Future<void> _edit(DocumentRecord doc) async {
    final current = await _archive.getMetadata(doc.documentId);
    if (!mounted) return;
    final category = await showDialog<DocumentPrimaryCategory>(
      context: context,
      builder: (d) => SimpleDialog(
        title: const Text('التصنيف الرئيسي'),
        children: [
          for (final c in DocumentPrimaryCategory.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(d, c),
              child: Text(c.labelAr),
            ),
        ],
      ),
    );
    if (category == null || !mounted) return;
    final number = await askDialog(
      context,
      'رقم المستند (الحالي: ${current?.docNumber ?? '-'})',
    );
    if (number == null || !mounted) return;
    final expiry = await askDialog(
      context,
      'تاريخ الانتهاء YYYY-MM-DD (الحالي: ${current?.expiryDate ?? '-'})',
    );
    if (expiry == null) return;
    String? keep(String typed, String? old) => typed.trim().isEmpty ? old : typed.trim();
    var message = 'حُفظت البطاقة.';
    try {
      final date = keep(expiry, current?.expiryDate);
      if (date != null && !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
        throw const ValidationError('صيغة التاريخ YYYY-MM-DD.');
      }
      // الحفظ يستبدل الصف كاملاً، لذلك تُمرَّر الحقول القائمة كما هي.
      await _archive.upsertMetadata(
        documentId: doc.documentId,
        primaryCategory: category,
        docNumber: keep(number, current?.docNumber),
        expiryDate: date,
        subCategory: current?.subCategory,
        issuingAuthority: current?.issuingAuthority,
        holderName: current?.holderName,
        issuedDate: current?.issuedDate,
        propertyRef: current?.propertyRef,
        letterSubject: current?.letterSubject,
        amountMinor: current?.amountMinor,
        currencyCode: current?.currencyCode,
        courtRef: current?.courtRef,
        caseNumberRef: current?.caseNumberRef,
        senderOrRecipient: current?.senderOrRecipient,
        extraFieldsJson: current?.extraFieldsJson,
        isOriginal: current?.isOriginal ?? true,
        notes: current?.notes,
      );
    } on AppError catch (e) {
      message = e.messageAr;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('أرشيف المستندات المصنف')),
        body: FutureBuilder<List<DocumentRecord>>(
          future: _future,
          builder: (_, snap) => ListView(
            children: [
              for (final doc in snap.data ?? const <DocumentRecord>[])
                ListTile(title: Text(doc.originalName), onTap: () => _edit(doc)),
            ],
          ),
        ),
      );
}
