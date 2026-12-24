import '../../document_editor/domain/document_ast.dart';

/// أنواع المذكرات والطلبات والمحررات القانونية (13 نوعاً).
/// كل قالب يُولَّد كمسودة أولية قابلة للتحرير والمراجعة من محامٍ سوداني،
/// وليس نموذجاً نهائياً صالحاً لكل الحالات.
enum LegalDraftType {
  statementOfClaim('statement_of_claim', 'عريضة الدعوى'),
  legalMemos('legal_memos', 'المذكرات القانونية'),
  repliesRejoinders('replies_rejoinders', 'الردود والتعقيبات'),
  applicationsPetitions('applications_petitions', 'الطلبات'),
  appeals('appeals', 'الاستئنافات'),
  objectionsCassation('objections_cassation', 'الطعون'),
  legalWarnings('legal_warnings', 'الإنذارات'),
  notices('notices', 'الإخطارات'),
  contractsAgreements('contracts_agreements', 'العقود والاتفاقيات'),
  powersOfAttorney('powers_of_attorney', 'الوكالات'),
  declarationsAcknowledgments('declarations_acknowledgments', 'الإقرارات'),
  settlementMinutes('settlement_minutes', 'محاضر التسوية'),
  officialLetters('official_letters', 'الخطابات الرسمية');

  const LegalDraftType(this.code, this.labelAr);
  final String code;
  final String labelAr;
}

class LegalDraftCatalog {
  const LegalDraftCatalog._();

  static const String starterDisclaimerAr =
      'قالب أولي قابل للتحرير — ليس صيغة نهائية صالحة لكل الحالات؛ '
      'يجب تخصيصه ومراجعته من محامٍ سوداني مختص قبل الاستخدام.';

  /// يولّد هيكل `DocumentAst` أولي قابل للتحرير بمتغيرات `{{...}}` دون اختلاق مواد قانونية.
  static DocumentAst buildStarterDraft(LegalDraftType type) {
    return DocumentAst(
      title: '${type.labelAr} (مسودة أولية)',
      direction: 'rtl',
      header: 'لدى/إلى: {{recipient_or_court}} — التاريخ: {{draft_date}}',
      footer: starterDisclaimerAr,
      blocks: [
        DocumentBlock(
          kind: BlockKind.heading,
          level: 1,
          text: type.labelAr,
        ),
        const DocumentBlock(
          kind: BlockKind.paragraph,
          text: 'الأطراف / المعنيون: {{party_first}} — {{party_second}}',
        ),
        const DocumentBlock(
          kind: BlockKind.paragraph,
          text: 'رقم الملف أو الدعوى (إن وُجد): {{case_or_matter_ref}}',
        ),
        const DocumentBlock(
          kind: BlockKind.heading,
          level: 2,
          text: 'ملخص الوقائع / الموضوع',
        ),
        const DocumentBlock(
          kind: BlockKind.paragraph,
          text: '{{facts_summary}}',
        ),
        const DocumentBlock(
          kind: BlockKind.heading,
          level: 2,
          text: 'الأساس والأسانيد (يُراجع ويُستكمل من المختص)',
        ),
        const DocumentBlock(
          kind: BlockKind.bulletList,
          items: [
            '{{legal_ground_1}}',
            '{{supporting_document_1}}',
          ],
        ),
        const DocumentBlock(
          kind: BlockKind.heading,
          level: 2,
          text: 'الطلبات / البنود الختامية',
        ),
        const DocumentBlock(
          kind: BlockKind.paragraph,
          text: '{{closing_requests}}',
        ),
        const DocumentBlock(
          kind: BlockKind.paragraph,
          text: 'مقدم المحرر / التوقيع: {{author_name}}',
        ),
      ],
    );
  }
}
