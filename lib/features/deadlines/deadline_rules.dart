class DeadlineRule {
  const DeadlineRule(this.name, this.days, this.basis, this.dateLabel);
  final String name;
  final int days; // الأيام المضافة إلى تاريخ البداية
  final String basis;
  final String dateLabel;

  /// آخر يوم. لا يُمدَّد تلقائياً بسبب العطلات لأن قاعدتها لم تُتحقق.
  DateTime lastDay(DateTime start) =>
      DateTime(start.year, start.month, start.day + days);
}

const _civilDate = 'تاريخ الإعلان بالحكم، أو النطق به إن حضرت أو أُعلنت بالجلسة';

const deadlineRules = <DeadlineRule>[
  DeadlineRule('استئناف مدني', 15,
      'قانون الإجراءات المدنية 1983، المادتان 174 و159: 15 يوماً تُحسب من اليوم التالي.', _civilDate),
  DeadlineRule('نقض مدني', 15,
      'قانون الإجراءات المدنية 1983: 15 يوماً وفق المادة 159. ليست كل الأحكام قابلة للنقض.', _civilDate),
  DeadlineRule('استئناف أو نقض جنائي', 14,
      'قانون الإجراءات الجنائية 1991، المادة 184: لا تتجاوز 15 يوماً من إعلان التدبير. حُسب يوم الإعلان ضمنها احتياطاً.',
      'تاريخ إعلان التدبير القضائي'),
  DeadlineRule('استئناف قرار تأديبي لمحامٍ', 15,
      'قانون المحاماة 1983: 15 يوماً من النطق بالقرار الحضوري.', 'تاريخ النطق بالقرار'),
];
