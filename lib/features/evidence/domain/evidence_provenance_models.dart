import '../../court_registry/domain/models.dart';

/// تصنيف الأدلة والبينات وفق الاحتياجات الإجرائية (المرجع التوجيهي: قانون الإثبات السوداني لسنة 1994).
/// هذا التصنيف وصفي وإداري فقط؛ لا يحل محل القواعد القانونية المتعلقة بقبول الدليل أو تقديره.
enum EvidenceCategory {
  documentary('documentary', 'بينات مستندية'),
  witnessTestimony('witness_testimony', 'شهادة شاهد'),
  expertReport('expert_report', 'تقرير خبير'),
  admission('admission', 'إقرار'),
  photograph('photograph', 'صورة'),
  recording('recording', 'تسجيل صوتي/مرئي'),
  physicalItem('physical_item', 'دليل مادي'),
  officialDocument('official_document', 'مستند رسمي'),
  ordinaryDocument('ordinary_document', 'مستند عادي'),
  other('other', 'أخرى');

  const EvidenceCategory(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static EvidenceCategory fromCode(String code) =>
      EvidenceCategory.values.firstWhere(
        (e) => e.code == code,
        orElse: () => EvidenceCategory.other,
      );
}

/// طبيعة المستند المقدم (أصل أم صورة).
enum OriginalOrCopyKind {
  original('original', 'أصل'),
  certifiedCopy('certified_copy', 'صورة رسمية/مصدَّقة'),
  ordinaryCopy('ordinary_copy', 'صورة عادية'),
  digitalOriginal('digital_original', 'أصل رقمي'),
  derivative('derivative', 'نسخة مشتقة/مستخرجة'),
  unknown('unknown', 'غير محدد');

  const OriginalOrCopyKind(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static OriginalOrCopyKind fromCode(String code) =>
      OriginalOrCopyKind.values.firstWhere(
        (e) => e.code == code,
        orElse: () => OriginalOrCopyKind.unknown,
      );
}

/// حالة الاعتراض أو الطعن في الدليل/المستند (وصفي فقط دون البت الآلي).
enum EvidenceObjectionStatus {
  raised('raised', 'مُثار/مسجَّل'),
  noted('noted', 'مثبت في المحضر'),
  deferred('deferred', 'مؤجل للفصل فيه'),
  ruledByCourt('ruled_by_court', 'فصلت فيه المحكمة');

  const EvidenceObjectionStatus(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static EvidenceObjectionStatus fromCode(String code) =>
      EvidenceObjectionStatus.values.firstWhere(
        (e) => e.code == code,
        orElse: () => EvidenceObjectionStatus.raised,
      );
}

/// سجل مصدر الدليل (سجل وصفي لضبط سلسلة الحيازة دون البت في القبول أو الحجية).
class EvidenceProvenanceRecord {
  const EvidenceProvenanceRecord({
    required this.evidenceId,
    required this.caseId,
    required this.description,
    required this.category,
    required this.receivedAt,
    required this.originalOrCopy,
    required this.custodyStatus,
    required this.createdAt,
    this.evidenceCode,
    this.submittedByEntity,
    this.receivedFrom,
    this.documentSubtype,
    this.pageCount,
    this.storageLocation,
    this.originalDocumentId,
    this.sha256,
    this.notes,
  });

  static const String nonAdjudicationDisclaimerAr =
      'سجل إداري وصفي لضبط مصدر الدليل وسلسلة حيازته فقط؛ '
      'لا يقرر قبول الدليل أو حجيته ولا يحل محل قانون الإثبات أو تقدير المحكمة.';

  final String evidenceId;
  final String? evidenceCode; // مثل EVD-002
  final String caseId;
  final String description;
  final EvidenceCategory category;
  final String? documentSubtype;
  final String receivedAt;
  final String? submittedByEntity;
  final String? receivedFrom;
  final OriginalOrCopyKind originalOrCopy;
  final int? pageCount;
  final String? storageLocation;
  final String? originalDocumentId;
  final String? sha256;
  final String custodyStatus;
  final String? notes;
  final String createdAt;

  factory EvidenceProvenanceRecord.fromRow(Map<String, Object?> r) =>
      EvidenceProvenanceRecord(
        evidenceId: r['evidence_id']! as String,
        evidenceCode: r['evidence_code'] as String?,
        caseId: r['case_id']! as String,
        description: r['description']! as String,
        category: EvidenceCategory.fromCode(r['evidence_type']! as String),
        documentSubtype: r['document_subtype'] as String?,
        receivedAt: r['received_at']! as String,
        submittedByEntity: r['submitted_by_entity'] as String?,
        receivedFrom: r['received_from'] as String?,
        originalOrCopy: OriginalOrCopyKind.fromCode(
          (r['original_or_copy'] as String?) ?? 'unknown',
        ),
        pageCount: r['page_count'] as int?,
        storageLocation: r['storage_location'] as String?,
        originalDocumentId: r['original_document_id'] as String?,
        sha256: r['sha256'] as String?,
        custodyStatus: (r['custody_status'] as String?) ?? 'received',
        notes: r['notes'] as String?,
        createdAt: r['created_at']! as String,
      );
}

/// سجل اعتراض أو طعن في مستند/دليل.
class EvidenceObjectionRecord {
  const EvidenceObjectionRecord({
    required this.objectionId,
    required this.evidenceId,
    required this.caseId,
    required this.raisedBy,
    required this.objectionType,
    required this.summary,
    required this.raisedAt,
    required this.status,
    required this.enteredBy,
    required this.createdAt,
    this.courtNote,
  });

  final String objectionId;
  final String evidenceId;
  final String caseId;
  final String raisedBy;
  final String objectionType; // مثل: عدم مطابقة الأصل / طعن بالتزوير / عدم الصلة / إنكار توقيع
  final String summary;
  final String raisedAt;
  final EvidenceObjectionStatus status;
  final String? courtNote;
  final String enteredBy;
  final String createdAt;

  factory EvidenceObjectionRecord.fromRow(Map<String, Object?> r) =>
      EvidenceObjectionRecord(
        objectionId: r['objection_id']! as String,
        evidenceId: r['evidence_id']! as String,
        caseId: r['case_id']! as String,
        raisedBy: r['raised_by']! as String,
        objectionType: r['objection_type']! as String,
        summary: r['summary']! as String,
        raisedAt: r['raised_at']! as String,
        status: EvidenceObjectionStatus.fromCode(r['status']! as String),
        courtNote: r['court_note'] as String?,
        enteredBy: r['entered_by']! as String,
        createdAt: r['created_at']! as String,
      );
}

/// ملف الدليل الكامل شاملاً سلسلة الحيازة والاعتراضات.
class EvidenceFullDossier {
  const EvidenceFullDossier({
    required this.item,
    required this.custodyChain,
    required this.objections,
  });

  final EvidenceProvenanceRecord item;
  final List<EvidenceCustodyEventRecord> custodyChain;
  final List<EvidenceObjectionRecord> objections;

  String renderPrintableArabic() {
    final buf = StringBuffer()
      ..writeln('بطاقة مصدر الدليل: ${item.evidenceCode ?? item.evidenceId}')
      ..writeln('تنبيه: ${EvidenceProvenanceRecord.nonAdjudicationDisclaimerAr}')
      ..writeln('القضية المرتبطة: ${item.caseId}')
      ..writeln('نوع الدليل: ${item.category.labelAr}'
          '${item.documentSubtype != null ? ' — ${item.documentSubtype}' : ''}')
      ..writeln('الوصف: ${item.description}')
      ..writeln('تاريخ الاستلام: ${item.receivedAt}')
      ..writeln('الجهة المقدمة: ${item.submittedByEntity ?? 'غير محددة'}')
      ..writeln('مقدم المستند: ${item.receivedFrom ?? 'غير محدد'}')
      ..writeln('الأصل أم صورة: ${item.originalOrCopy.labelAr}')
      ..writeln('عدد الصفحات: ${item.pageCount ?? 'غير محدد'}')
      ..writeln('مكان حفظ الأصل: ${item.storageLocation ?? 'غير محدد'}')
      ..writeln('حالة الحيازة: ${item.custodyStatus}');
    if (item.sha256 != null) {
      buf.writeln('البصمة الرقمية (SHA-256): ${item.sha256}');
    }
    buf.writeln('سجل انتقال الحيازة (${custodyChain.length}):');
    for (final ev in custodyChain) {
      buf.writeln(
        '- [${ev.transferredAt}] من: ${ev.fromHolder ?? 'مقدم الدليل'} ← إلى: ${ev.toHolder} (${ev.purpose})',
      );
    }
    buf.writeln('الاعتراضات والطعون المسجلة (${objections.length}):');
    for (final o in objections) {
      buf.writeln(
        '- [${o.raisedAt}] ${o.objectionType} — أُثير من: ${o.raisedBy} — الحالة: ${o.status.labelAr}: ${o.summary}',
      );
    }
    return buf.toString().trimRight();
  }
}
