import 'dart:convert';

/// التصنيف المبدئي لـ 12 فئة من المعاملات الحكومية (قسم 7.2).
enum GovernmentProcedureCategory {
  civilStatus('civil_status', 'الأحوال المدنية'),
  nationalId('national_id', 'الهوية والرقم الوطني'),
  birthDeathCerts('birth_death_certs', 'شهادات الميلاد والوفاة'),
  passports('passports', 'جوازات السفر'),
  landsRegistry('lands_registry', 'الأراضي والتسجيلات'),
  realEstateDocs('real_estate_docs', 'المستندات العقارية'),
  commercialRegistry('commercial_registry', 'السجل التجاري'),
  taxes('taxes', 'الضرائب'),
  licenses('licenses', 'التراخيص'),
  educationalDocs('educational_docs', 'المستندات التعليمية'),
  poaAttestations('poa_attestations', 'التوكيلات والتصديقات'),
  administrative('administrative', 'المعاملات الإدارية');

  const GovernmentProcedureCategory(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static GovernmentProcedureCategory fromCode(String? code) =>
      GovernmentProcedureCategory.values.firstWhere(
        (e) => e.code == code,
        orElse: () => GovernmentProcedureCategory.administrative,
      );
}

/// حالة التحقق من المعاملة أو المتطلب الحكومي (لا يُختلق أي رسم أو متطلب غير متحقق منه).
enum GovVerificationStatus {
  needsConfirmation('needs_confirmation', 'يحتاج إلى تأكيد'),
  unverified('unverified', 'غير متحقق منه'),
  verified('verified', 'تم التحقق من المصدر الرسمي');

  const GovVerificationStatus(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static GovVerificationStatus fromCode(String? code) =>
      GovVerificationStatus.values.firstWhere(
        (e) => e.code == code,
        orElse: () => GovVerificationStatus.needsConfirmation,
      );
}

/// عنصر مستند مطلوب أو متطلب مع وسم صريح ما إذا كان يحتاج إلى تأكيد رسمي.
class ProcedureRequirementItem {
  const ProcedureRequirementItem({
    required this.title,
    this.verificationStatus = GovVerificationStatus.needsConfirmation,
    this.note,
  });

  final String title;
  final GovVerificationStatus verificationStatus;
  final String? note;

  bool get needsConfirmation =>
      verificationStatus != GovVerificationStatus.verified;

  Map<String, Object?> toJson() => {
        'title': title,
        'status': verificationStatus.code,
        if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
      };

  static ProcedureRequirementItem fromJson(Object? raw) {
    if (raw is String) {
      return ProcedureRequirementItem(title: raw);
    }
    if (raw is Map<String, dynamic>) {
      return ProcedureRequirementItem(
        title: (raw['title'] as String?) ?? '',
        verificationStatus:
            GovVerificationStatus.fromCode(raw['status'] as String?),
        note: raw['note'] as String?,
      );
    }
    return ProcedureRequirementItem(title: '$raw');
  }
}

/// صفحة المعاملة الحكومية الكاملة بالحقول الـ 9 المطلوبة (قسم 7.2):
/// 1) اسم المعاملة. 2) الجهة المختصة. 3) الغرض من المعاملة.
/// 4) المستندات المطلوبة. 5) خطوات الإجراء. 6) الملاحظات.
/// 7) نموذج المستند عند توافره ومشروعية استخدامه. 8) تاريخ آخر تحقق. 9) مصدر المعلومات.
class GovernmentProcedureRecord {
  const GovernmentProcedureRecord({
    required this.guideId,
    required this.category,
    required this.procedureName,
    required this.competentAuthority,
    required this.requiredDocuments,
    required this.steps,
    required this.verificationStatus,
    required this.createdAt,
    this.purpose,
    this.notes,
    this.feesNote,
    this.templateRef,
    this.templateLegalityNote,
    this.lastVerifiedAt,
    this.sourceId,
    this.sourceTitle,
  });

  final String guideId;
  final GovernmentProcedureCategory category;
  final String procedureName; // 1) اسم المعاملة
  final String competentAuthority; // 2) الجهة المختصة
  final String? purpose; // 3) الغرض من المعاملة
  final List<ProcedureRequirementItem> requiredDocuments; // 4) المستندات المطلوبة
  final List<String> steps; // 5) خطوات الإجراء
  final String? notes; // 6) الملاحظات
  final String? feesNote;
  final String? templateRef; // 7) نموذج المستند عند توافره
  final String? templateLegalityNote; // 7) مشروعية استخدام النموذج
  final String? lastVerifiedAt; // 8) تاريخ آخر تحقق
  final String? sourceId; // 9) معرّف مصدر المعلومات
  final String? sourceTitle; // 9) مصدر المعلومات
  final GovVerificationStatus verificationStatus;
  final String createdAt;

  static String encodeRequirements(List<ProcedureRequirementItem> items) =>
      jsonEncode([for (final i in items) i.toJson()]);

  static List<ProcedureRequirementItem> decodeRequirements(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List<dynamic>) {
        return decoded.map(ProcedureRequirementItem.fromJson).toList();
      }
    } catch (_) {}
    return const [];
  }

  static String encodeSteps(List<String> steps) => jsonEncode(steps);

  static List<String> decodeSteps(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List<dynamic>) {
        return decoded.map((e) => '$e').toList();
      }
    } catch (_) {}
    return const [];
  }

  static const String integrityDisclaimerAr =
      'تنبيه: لا تتضمن البطاقات غير المتحققة أي رسوم أو متطلبات رسمية مفترضة؛ يجب التحقق من الجهة المختصة ومصدر المعلومات قبل الاعتماد.';
}
