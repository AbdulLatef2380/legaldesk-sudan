/// سجل محكمة قابل للإدارة من المستخدم أو المؤسسة (دون تثبيت أسماء محاكم جامدة داخل الكود).
class CourtEntry {
  const CourtEntry({
    required this.courtId,
    required this.name,
    required this.level,
    required this.courtType,
    this.stateName,
    this.localityName,
    this.active = true,
    this.sourceNote,
    required this.createdAt,
  });

  final String courtId;
  final String name;
  final String level;
  final String courtType;
  final String? stateName;
  final String? localityName;
  final bool active;
  final String? sourceNote;
  final String createdAt;
}

/// بيانات الاختصاص والمحكمة المرتبطة بقضية محددة.
/// تشمل الاختصاص النوعي والمكاني والقيمي (عند انطباقه)، والدائرة، والقاضي، ورقم الدعوى وتاريخ القيد.
class CaseJurisdictionProfile {
  const CaseJurisdictionProfile({
    required this.caseId,
    this.courtId,
    this.courtName,
    this.courtLevel,
    this.stateName,
    this.localityName,
    this.subjectJurisdiction,
    this.territorialJurisdiction,
    this.pecuniaryJurisdiction,
    this.judicialCircuit,
    this.assignedJudge,
    this.externalCaseNumber,
    this.filingDate,
  });

  final String caseId;
  final String? courtId;
  final String? courtName;
  final String? courtLevel;
  final String? stateName;
  final String? localityName;
  final String? subjectJurisdiction;
  final String? territorialJurisdiction;
  final String? pecuniaryJurisdiction;
  final String? judicialCircuit;
  final String? assignedJudge;
  final String? externalCaseNumber;
  final String? filingDate;
}

/// تصنيف عام مرن لإدارة درجات/أنواع المحاكم في الواجهة دون إلزامية أو تثبيت رسمي.
class CourtTaxonomyItem {
  const CourtTaxonomyItem({
    required this.categoryId,
    required this.categoryType,
    required this.labelAr,
    required this.active,
  });

  final String categoryId;
  final String categoryType;
  final String labelAr;
  final bool active;
}
