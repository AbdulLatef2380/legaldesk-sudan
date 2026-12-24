import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../core/export/document_format_router.dart';
import '../../core/permissions/rbac.dart';
import '../../core/storage/saf_service.dart';
import '../../core/storage/vault.dart';
import '../court_cases/courts_jurisdiction/data/courts_jurisdiction_repository.dart';
import '../court_registry/presentation/dialogs.dart';
import '../documents/data/document_archive_repository.dart';
import '../documents/data/document_file_management_repository.dart';
import '../documents/data/document_operations_repository.dart';
import '../documents/domain/document_archive_categories.dart';
import '../documents/domain/document_card_model.dart';
import '../documents/presentation/document_extras.dart';
import '../evidence/data/evidence_provenance_repository.dart';
import '../legal_library/data/lessons_glossary_repository.dart';
import '../legal_library/domain/lessons_glossary_models.dart';
import '../ocr/data/ocr_workspace_repository.dart';
import '../reminders/data/reminders_repository.dart';
import '../reminders/domain/reminder_models.dart';
import '../workspaces/presentation/vault_home_screen.dart';

/// واجهة للوظائف التي كانت مكتوبة في المستودعات دون مدخل من التطبيق.
class MoreToolsScreen extends StatelessWidget {
  const MoreToolsScreen({super.key, required this.open});
  final OpenVault open;

  void _say(BuildContext context, String message) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<String?> _pickRow(BuildContext context, String title, String sql) async {
    final rows = await open.db.customSelect(sql).get();
    if (!context.mounted) return null;
    if (rows.isEmpty) {
      _say(context, 'لا توجد سجلات للاختيار.');
      return null;
    }
    return choose<String>(context, title,
        [for (final r in rows) (r.read<String>('id'), r.read<String>('label'))]);
  }

  Future<String?> _pickCase(BuildContext context) => _pickRow(
      context,
      'اختر القضية',
      "SELECT case_id AS id, COALESCE(subject, external_case_number, case_id) AS label "
          "FROM court_cases WHERE ${open.db.caseScope('court_cases')} "
          'ORDER BY updated_at DESC');

  Future<String?> _pickDocument(BuildContext context) => _pickRow(
      context,
      'اختر المستند',
      'SELECT document_id AS id, original_name AS label FROM documents '
          "WHERE deleted_at IS NULL AND ${open.db.documentScope('documents')} "
          'ORDER BY imported_at DESC');

  Future<void> _jurisdiction(BuildContext context) async {
    open.guard.require(AppPermission.caseManage);
    final caseId = await _pickCase(context);
    if (caseId == null) return;
    final repo = CourtsJurisdictionRepository(open.db, open.guard, actorId: open.userId);
    final old = await repo.getCaseJurisdiction(caseId);
    final courts = await repo.listCourts();
    if (!context.mounted) return;
    final court = await choose<String>(context, 'المحكمة', [
      ('keep', 'إبقاء الحالية: ${old?.courtName ?? 'غير محددة'}'),
      for (final c in courts) (c.courtId, c.name),
    ]);
    if (court == null || !context.mounted) return;
    final v = await askForm(context, 'الاختصاص', const {
      'state': 'الولاية',
      'locality': 'المحلية',
      'level': 'درجة المحكمة',
      'subject': 'الاختصاص النوعي',
      'territorial': 'الاختصاص المكاني',
      'pecuniary': 'الاختصاص القيمي',
      'circuit': 'الدائرة',
      'judge': 'القاضي',
      'number': 'رقم القضية',
    }, initial: {
      'state': old?.stateName ?? '',
      'locality': old?.localityName ?? '',
      'level': old?.courtLevel ?? '',
      'subject': old?.subjectJurisdiction ?? '',
      'territorial': old?.territorialJurisdiction ?? '',
      'pecuniary': old?.pecuniaryJurisdiction ?? '',
      'circuit': old?.judicialCircuit ?? '',
      'judge': old?.assignedJudge ?? '',
      'number': old?.externalCaseNumber ?? '',
    });
    if (v == null) return;
    final number = v['number']!.trim();
    await repo.assignCaseJurisdiction(
      caseId: caseId,
      courtId: court == 'keep' ? old?.courtId : court,
      stateName: v['state'],
      localityName: v['locality'],
      courtLevel: v['level'],
      subjectJurisdiction: v['subject'],
      territorialJurisdiction: v['territorial'],
      pecuniaryJurisdiction: v['pecuniary'],
      judicialCircuit: v['circuit'],
      assignedJudge: v['judge'],
      externalCaseNumber: number.isEmpty ? null : number,
    );
    if (context.mounted) _say(context, 'حُفظ الاختصاص.');
  }

  Future<void> _taxonomy(BuildContext context) async {
    final v = await askForm(context, 'تصنيف قضائي جديد',
        const {'type': 'نوع التصنيف', 'label': 'الاسم بالعربية'});
    if (v == null) return;
    await CourtsJurisdictionRepository(open.db, open.guard, actorId: open.userId)
        .addTaxonomyItem(categoryType: v['type']!, labelAr: v['label']!);
    if (context.mounted) _say(context, 'أضيف التصنيف.');
  }

  LessonsGlossaryRepository get _lessons =>
      LessonsGlossaryRepository(open.db, open.guard, actorId: open.userId);

  Future<void> _addEntry(BuildContext context) async {
    final kind = await choose<KnowledgeEntryKind>(context, 'النوع',
        [for (final k in KnowledgeEntryKind.values) (k, k.labelAr)]);
    if (kind == null || !context.mounted) return;
    final v = await askForm(context, kind.labelAr,
        const {'title': 'العنوان أو المصطلح', 'body': 'المحتوى أو التعريف'});
    if (v == null) return;
    await _lessons.addEntry(
        kind: kind, titleOrTerm: v['title']!, bodyOrDefinition: v['body']!);
    if (context.mounted) _say(context, 'أضيف، وحالته «لم يُراجَع».');
  }

  Future<void> _reviewEntry(BuildContext context) async {
    open.guard.require(AppPermission.documentImport);
    final entries = await _lessons.searchEntries();
    if (!context.mounted) return;
    if (entries.isEmpty) return _say(context, 'لا توجد دروس أو مصطلحات.');
    final id = await choose<String>(context, 'اختر المادة المراجَعة', [
      for (final e in entries) (e.entryId, '${e.titleOrTerm} (${e.reviewStatus})')
    ]);
    if (id == null || !context.mounted) return;
    final status = await choose<String>(context, 'حالة المراجعة', const [
      ('not_reviewed', 'لم يُراجَع'),
      ('under_review', 'قيد المراجعة'),
      ('reviewed_by_specialist', 'راجعه مختص'),
    ]);
    if (status == null) return;
    await _lessons.updateReviewStatus(entryId: id, reviewStatus: status);
    if (context.mounted) _say(context, 'حُدّثت حالة المراجعة.');
  }

  Future<void> _preset(BuildContext context) async {
    final v = await askForm(context, 'قالب تنبيه', const {
      'name': 'اسم القالب',
      'offsets': 'دقائق التنبيه قبل الموعد، مفصولة بفاصلة',
    }, initial: const {'offsets': '1440,60'});
    if (v == null) return;
    final offsets = v['offsets']!
        .split(RegExp('[,،]'))
        .map((e) => int.tryParse(e.trim()))
        .toList();
    if (offsets.any((e) => e == null || e < 0)) {
      if (context.mounted) _say(context, 'أدخل أرقاماً صحيحة موجبة بالأرقام 0-9.');
      return;
    }
    await RemindersRepository(open.db, open.guard, actorId: open.userId).savePreset(
      nameAr: v['name']!,
      channel: ReminderChannel.localAlarm,
      offsetMinutesList: offsets.cast<int>(),
    );
    if (context.mounted) _say(context, 'حُفظ قالب التنبيه.');
  }

  Future<void> _expiring(BuildContext context) async {
    final before = DateTime.now().add(const Duration(days: 60));
    final items = await DocumentArchiveRepository(open.db, open.guard)
        .listExpiringDocuments(
            beforeDateUtc: before.toIso8601String().substring(0, 10));
    if (!context.mounted) return;
    if (items.isEmpty) {
      return _say(context, 'لا وثائق منتهية أو تنتهي خلال 60 يوماً.');
    }
    await choose<String>(context, 'منتهية أو تنتهي خلال 60 يوماً', [
      for (final d in items)
        (d.documentId, '${d.originalName} — ${d.metadata.expiryDate}')
    ]);
  }

  Future<void> _card(BuildContext context) async {
    open.guard.require(AppPermission.documentImport);
    final id = await _pickDocument(context);
    if (id == null) return;
    // الحفظ يستبدل البطاقة كلها، فنعبئها بالقيم الحالية أولاً.
    final rows = await open.db
        .customSelect("SELECT * FROM document_archive_metadata "
            "WHERE document_id = '${id.replaceAll("'", "''")}'")
        .get();
    final old = rows.isEmpty ? const <String, Object?>{} : rows.first.data;
    if (!context.mounted) return;
    final category = await choose<DocumentPrimaryCategory>(context, 'التصنيف', [
      for (final c in DocumentPrimaryCategory.values)
        (c, c.code == old['primary_category'] ? '${c.labelAr} (الحالي)' : c.labelAr)
    ]);
    if (category == null || !context.mounted) return;
    const fields = {
      'sub_category': 'التصنيف الفرعي',
      'description': 'الوصف',
      'received_date': 'تاريخ الاستلام (سنة-شهر-يوم)',
      'issuing_authority': 'الجهة المصدرة',
      'holder_name': 'صاحب المستند',
      'doc_number': 'رقم المستند',
      'notes': 'ملاحظات',
    };
    final v = await askForm(context, 'بطاقة المستند', fields,
        initial: {for (final k in fields.keys) k: (old[k] as String?) ?? ''});
    if (v == null) return;
    String? value(String k) => v[k]!.trim().isEmpty ? null : v[k]!.trim();
    await DocumentFileManagementRepository(open.db, open.guard, actorId: open.userId)
        .saveDocumentCard(
      documentId: id,
      primaryCategory: category,
      subCategory: value('sub_category'),
      description: value('description'),
      receivedDate: value('received_date'),
      issuingAuthority: value('issuing_authority'),
      holderName: value('holder_name'),
      docNumber: value('doc_number'),
      notes: value('notes'),
      archiveStatus: DocumentArchiveStatus.values.firstWhere(
          (s) => s.code == old['archive_status'],
          orElse: () => DocumentArchiveStatus.active),
    );
    if (context.mounted) _say(context, 'حُفظت بطاقة المستند.');
  }

  Future<void> _ocrExport(BuildContext context) async {
    open.guard.require(AppPermission.documentExport);
    final documentId = await _pickDocument(context);
    if (documentId == null) return;
    final repo = OcrWorkspaceRepository(open.db, open.guard, actorId: open.userId);
    final texts = await repo.listOcrForDocument(documentId);
    if (!context.mounted) return;
    if (texts.isEmpty) return _say(context, 'لا يوجد نص مستخرج لهذا المستند.');
    final textId = await choose<String>(context, 'النص', [
      for (var i = 0; i < texts.length; i++)
        (texts[i].textId, '${i + 1}: صفحة ${texts[i].pageNo}')
    ]);
    if (textId == null || !context.mounted) return;
    final format = await choose<DocumentExportFormat>(context, 'الصيغة', const [
      (DocumentExportFormat.docx, 'Word'),
      (DocumentExportFormat.pdf, 'PDF'),
      (DocumentExportFormat.txt, 'نص'),
    ]);
    if (format == null) return;
    final bytes = await repo.exportOcrText(textId: textId, format: format);
    await const MethodChannelSafService().saveExportFile(
      fileName: 'ocr-text.${format.extension}',
      mimeType: switch (format) {
        DocumentExportFormat.pdf => 'application/pdf',
        DocumentExportFormat.docx =>
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        _ => 'text/plain',
      },
      bytes: bytes,
    );
  }

  Future<void> _dossier(BuildContext context) async {
    open.guard.require(AppPermission.documentExport);
    final caseId = await _pickCase(context);
    if (caseId == null) return;
    final repo = EvidenceProvenanceRepository(open.db, open.session, open.guard,
        actorId: open.userId);
    final items = await repo.listByCase(caseId);
    if (!context.mounted) return;
    if (items.isEmpty) return _say(context, 'لا أدلة مسجلة في هذه القضية.');
    final id = await choose<String>(context, 'الدليل', [
      for (final e in items)
        (e.evidenceId, '${e.evidenceCode ?? ''} ${e.description}')
    ]);
    if (id == null) return;
    await const MethodChannelSafService().saveExportFile(
      fileName: 'evidence-dossier.txt',
      mimeType: 'text/plain',
      bytes: Uint8List.fromList(utf8.encode(await repo.exportDossierText(id))),
    );
  }

  Future<void> _trashPolicy(BuildContext context) async {
    open.guard.require(AppPermission.permanentDelete);
    final repo = DocumentOperationsRepository(open.db, open.guard,
        session: open.session, actorId: open.userId);
    final old = await repo.getTrashPolicy();
    if (!context.mounted) return;
    final v = await askForm(context, 'سياسة سلة المحذوفات',
        const {'days': 'مدة الاحتفاظ بالأيام'},
        initial: {'days': '${old.retentionDays}'});
    if (v == null) return;
    final days = int.tryParse(v['days']!.trim());
    if (days == null) {
      if (context.mounted) _say(context, 'أدخل عدد الأيام بالأرقام 0-9.');
      return;
    }
    await repo.updateTrashPolicy(
      retentionDays: days,
      requireDoubleConfirm: old.requireDoubleConfirm,
      blockLinkedFolderDelete: old.blockLinkedFolderDelete,
    );
    if (context.mounted) _say(context, 'حُفظت السياسة.');
  }

  @override
  Widget build(BuildContext context) {
    final can = open.guard.can;
    final tools = <(bool, String, Future<void> Function(BuildContext))>[
      (can(AppPermission.caseManage), 'ربط القضية بالاختصاص', _jurisdiction),
      (can(AppPermission.caseManage), 'إضافة تصنيف قضائي', _taxonomy),
      (can(AppPermission.documentImport), 'إضافة درس أو مصطلح', _addEntry),
      (can(AppPermission.documentImport), 'مراجعة الدروس والمصطلحات', _reviewEntry),
      (can(AppPermission.taskManage), 'قالب تنبيه جديد', _preset),
      (true, 'الوثائق المنتهية وقريبة الانتهاء', _expiring),
      (can(AppPermission.documentImport), 'بطاقة بيانات المستند', _card),
      (can(AppPermission.documentExport), 'تصدير نص مستخرج', _ocrExport),
      (
        can(AppPermission.documentExport) &&
            open.session.type == VaultType.courtRegistry,
        'تصدير ملف دليل',
        _dossier
      ),
      (can(AppPermission.permanentDelete), 'سياسة سلة المحذوفات', _trashPolicy),
    ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('أدوات إضافية')),
        body: ListView(children: [
          for (final (allowed, label, action) in tools)
            if (allowed)
              ListTile(
                title: Text(label),
                onTap: () => guarded(context, () => action(context)),
              ),
        ]),
      ),
    );
  }
}
