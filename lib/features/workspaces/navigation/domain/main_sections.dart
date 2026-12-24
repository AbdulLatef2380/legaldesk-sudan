import 'navigation_models.dart';

/// الوجهات الأربع في شريط التنقل السفلي.
enum MainSection {
  workspace('مساحة العمل', 'Workspace'),
  cases('القضايا', 'Cases'),
  documents('المستندات', 'Documents'),
  library('المكتبة', 'Library');

  const MainSection(this.labelAr, this.labelEn);
  final String labelAr;
  final String labelEn;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;
}

/// الوجهات التي يعرضها كل قسم في صف التبويبات أعلاه، بالترتيب.
const Map<MainSection, List<NavDestinationId>> kSectionDestinations = {
  MainSection.workspace: [NavDestinationId.dashboard],
  MainSection.cases: [
    NavDestinationId.cases,
    NavDestinationId.hearings,
    NavDestinationId.clients,
    NavDestinationId.matters,
  ],
  MainSection.documents: [NavDestinationId.documents, NavDestinationId.editor],
  MainSection.library: [NavDestinationId.legalLibrary],
};

/// وجهات ثانوية تُفتح من القائمة الجانبية، خارج الأقسام الأربعة.
const List<NavDestinationId> kSecondaryDestinations = [
  NavDestinationId.reminders,
  NavDestinationId.archive,
  NavDestinationId.trash,
  NavDestinationId.settings,
];
