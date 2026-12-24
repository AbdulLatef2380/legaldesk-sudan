/// أدوار أطراف الدعوى القضائية ومسمياتها القانونية التي تتغير ديناميكياً حسب نوع الدعوى.
enum CasePartyRole {
  claimant('claimant', 'المدعي', 'رافع الدعوى'),
  defendant('defendant', 'المدعى عليه', 'الطرف المقابل'),
  lawyerAgent('lawyer_agent', 'المحامي أو الوكيل', 'من يمثل الطرف'),
  complainant('complainant', 'الشاكي', 'صاحب الشكوى الجنائية'),
  victim('victim', 'المجني عليه', 'الشخص المتضرر'),
  accused('accused', 'المتهم', 'الشخص المنسوب إليه الفعل'),
  witness('witness', 'الشاهد', 'من يدلي بالمعلومات'),
  expert('expert', 'الخبير', 'الشخص صاحب الرأي الفني');

  const CasePartyRole(this.code, this.legalTermAr, this.descriptionAr);
  final String code;
  final String legalTermAr;
  final String descriptionAr;

  static CasePartyRole fromCode(String? code) =>
      CasePartyRole.values.firstWhere(
        (r) => r.code == code,
        orElse: () => CasePartyRole.claimant,
      );
}

/// تمثيل دور طرف مخصص حسب مجال الدعوى (`civil`, `criminal`, `personal_status`, `administrative`, `real_estate`).
class DomainPartyRoleOption {
  const DomainPartyRoleOption({
    required this.role,
    required this.displayLabelAr,
  });

  final CasePartyRole role;
  final String displayLabelAr;
}

class PartyRoleCatalog {
  const PartyRoleCatalog._();

  static List<DomainPartyRoleOption> rolesForDomain(String domainCode) {
    switch (domainCode) {
      case 'criminal':
        return const [
          DomainPartyRoleOption(
            role: CasePartyRole.complainant,
            displayLabelAr: 'الشاكي (صاحب الشكوى الجنائية)',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.victim,
            displayLabelAr: 'المجني عليه (الشخص المتضرر)',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.accused,
            displayLabelAr: 'المتهم (الشخص المنسوب إليه الفعل)',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.lawyerAgent,
            displayLabelAr: 'المحامي أو الوكيل (الدفاع/التمثيل)',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.witness,
            displayLabelAr: 'الشاهد',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.expert,
            displayLabelAr: 'الخبير',
          ),
        ];
      case 'personal_status':
        return const [
          DomainPartyRoleOption(
            role: CasePartyRole.claimant,
            displayLabelAr: 'المدعي / مقدم الطلب',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.defendant,
            displayLabelAr: 'المدعى عليه / الطرف المقابل',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.lawyerAgent,
            displayLabelAr: 'المحامي أو الوكيل',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.witness,
            displayLabelAr: 'الشاهد',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.expert,
            displayLabelAr: 'الخبير',
          ),
        ];
      case 'administrative':
        return const [
          DomainPartyRoleOption(
            role: CasePartyRole.claimant,
            displayLabelAr: 'الطاعن / المدعي',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.defendant,
            displayLabelAr: 'الجهة الإدارية المدعى عليها',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.lawyerAgent,
            displayLabelAr: 'المحامي أو الوكيل',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.witness,
            displayLabelAr: 'الشاهد',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.expert,
            displayLabelAr: 'الخبير',
          ),
        ];
      case 'civil':
      case 'real_estate':
        return const [
          DomainPartyRoleOption(
            role: CasePartyRole.claimant,
            displayLabelAr: 'المدعي (رافع الدعوى)',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.defendant,
            displayLabelAr: 'المدعى عليه (الطرف المقابل)',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.lawyerAgent,
            displayLabelAr: 'المحامي أو الوكيل',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.witness,
            displayLabelAr: 'الشاهد',
          ),
          DomainPartyRoleOption(
            role: CasePartyRole.expert,
            displayLabelAr: 'الخبير',
          ),
        ];
      default:
        return [
          for (final r in CasePartyRole.values)
            DomainPartyRoleOption(
              role: r,
              displayLabelAr: '${r.legalTermAr} (${r.descriptionAr})',
            ),
        ];
    }
  }

  static String labelForRoleInDomain(String domainCode, String roleCode) {
    final options = rolesForDomain(domainCode);
    for (final o in options) {
      if (o.role.code == roleCode) return o.displayLabelAr;
    }
    return CasePartyRole.fromCode(roleCode).legalTermAr;
  }
}

class CasePartyRecordView {
  const CasePartyRecordView({
    required this.caseId,
    required this.partyId,
    required this.displayName,
    required this.personOrOrg,
    required this.roleCode,
    required this.localizedRoleLabel,
  });

  final String caseId;
  final String partyId;
  final String displayName;
  final String personOrOrg;
  final String roleCode;
  final String localizedRoleLabel;
}
