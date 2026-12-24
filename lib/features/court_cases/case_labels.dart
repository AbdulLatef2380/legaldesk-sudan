/// تسميات مقروءة لرموز نوع القضية وحالتها؛ الرمز غير المعروف يُعرض كما هو.
String caseDomainLabel(String code, bool ar) => switch (code) {
      'criminal' => ar ? 'جنائية' : 'Criminal',
      'civil' => ar ? 'مدنية' : 'Civil',
      'personal_status' => ar ? 'أحوال شخصية' : 'Personal status',
      'administrative' => ar ? 'إدارية' : 'Administrative',
      'real_estate' => ar ? 'عقارية' : 'Real estate',
      'other' => ar ? 'أخرى' : 'Other',
      _ => code,
    };

String caseStatusLabel(String code, bool ar) => switch (code) {
      'active' => ar ? 'نشطة' : 'Active',
      'in_hearing' => ar ? 'قيد الجلسات' : 'In hearing',
      'decided' => ar ? 'صدر فيها حكم' : 'Decided',
      'closed' => ar ? 'مغلقة' : 'Closed',
      'archived' => ar ? 'مؤرشفة' : 'Archived',
      _ => code,
    };

String hearingStatusLabel(String code, bool ar) => switch (code) {
      'scheduled' => ar ? 'مجدولة' : 'Scheduled',
      'rescheduled' => ar ? 'أعيدت جدولتها' : 'Rescheduled',
      'adjourned' => ar ? 'مؤجلة' : 'Adjourned',
      'completed' => ar ? 'انعقدت' : 'Held',
      _ => code,
    };

String partyRoleLabel(String code, bool ar) => switch (code) {
      'claimant' => ar ? 'المدعي' : 'Claimant',
      'defendant' => ar ? 'المدعى عليه' : 'Defendant',
      'complainant' => ar ? 'الشاكي' : 'Complainant',
      'accused' => ar ? 'المتهم' : 'Accused',
      'victim' => ar ? 'المجني عليه' : 'Victim',
      'witness' => ar ? 'الشاهد' : 'Witness',
      'expert' => ar ? 'الخبير' : 'Expert',
      'lawyer_agent' => ar ? 'المحامي أو الوكيل' : 'Lawyer / agent',
      'intervenor' => ar ? 'متدخل' : 'Intervenor',
      'third_party' => ar ? 'طرف ثالث' : 'Third party',
      _ => code,
    };

const _auditSubjects = {
  'case': 'القضية', 'civil_case': 'قضية مدنية', 'criminal_case': 'قضية جنائية',
  'court_case': 'القضية', 'hearing': 'الجلسة', 'document': 'المستند',
  'reminder': 'التذكير', 'task': 'المهمة', 'matter': 'الملف القانوني',
  'evidence': 'الدليل', 'judgment': 'الحكم', 'court_registry': 'سجل المحكمة',
};

const _auditVerbs = {
  'create': 'إنشاء', 'create_dynamic': 'إنشاء', 'schedule': 'جدولة',
  'schedule_detailed': 'جدولة', 'reschedule': 'إعادة جدولة', 'import': 'استيراد',
  'export': 'تصدير', 'edit': 'تعديل', 'move': 'نقل', 'copy': 'نسخ',
  'share': 'مشاركة', 'archive': 'أرشفة', 'soft_delete': 'نقل إلى السلة',
  'close': 'إغلاق', 'assign': 'إسناد', 'cancel': 'إلغاء', 'register': 'تسجيل',
  'issue': 'إصدار', 'draft': 'مسودة', 'correct': 'تصحيح',
};

/// وصف عربي لعملية التدقيق؛ ما لا تغطيه القائمة يبقى برمزه كما سُجل.
String auditActionLabel(String action, bool ar) {
  final dot = action.indexOf('.');
  if (!ar || dot < 0) return action;
  final subject = _auditSubjects[action.substring(0, dot)];
  final verb = _auditVerbs[action.substring(dot + 1)];
  return subject == null || verb == null ? action : '$verb: $subject';
}
