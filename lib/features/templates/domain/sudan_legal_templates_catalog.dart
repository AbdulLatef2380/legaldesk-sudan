import '../../document_editor/domain/document_ast.dart';

/// فئات النماذج القانونية الجاهزة الـ 10 (قسم 7.3).
/// جميع النماذج قوالب قابلة للتحرير وليست مستندات رسمية معتمدة تلقائياً.
enum ReadyLegalTemplateKind {
  poa('poa', 'نموذج توكيل'),
  declaration('declaration', 'نموذج إقرار'),
  contract('contract', 'نموذج عقد'),
  financialClaim('financial_claim', 'نموذج مطالبة مالية'),
  officialLetter('official_letter', 'نموذج خطاب رسمي'),
  petitionRequest('petition_request', 'نموذج طلب'),
  agreement('agreement', 'نموذج اتفاقية'),
  minutes('minutes', 'نموذج محضر'),
  statementAffidavit('statement_affidavit', 'نموذج إفادة'),
  legalMemoranda('legal_memoranda', 'نماذج للمذكرات القانونية');

  const ReadyLegalTemplateKind(this.code, this.labelAr);
  final String code;
  final String labelAr;
}

/// تعريف قالب قانوني قابل للتحرير (مع متغيرات `{{...}}` وتنبيه عدم الاعتماد التلقائي).
class ReadyLegalTemplate {
  const ReadyLegalTemplate({
    required this.templateId,
    required this.kind,
    required this.titleAr,
    required this.placeholders,
    required this.ast,
    this.isEditableDraft = true,
    this.disclaimerAr =
        'قالب استرشادي قابل للتحرير — ليس مستنداً رسمياً معتمداً تلقائياً ويجب مراجعته من مختص قبل التوقيع أو التقديم.',
  });

  final String templateId;
  final ReadyLegalTemplateKind kind;
  final String titleAr;
  final List<String> placeholders;
  final DocumentAst ast;
  final bool isEditableDraft;
  final String disclaimerAr;

  /// تعبئة المتغيرات لإنتاج مسودة قابلة للتحرير والتصدير دون تعديل القالب الأصلي.
  DocumentAst instantiate(Map<String, String> values) => ast.fill(values);
}

/// فهرس النماذج القانونية الجاهزة الـ 10 (قسم 7.3).
class SudanLegalTemplatesCatalog {
  static DocumentAst _makeAst({
    required String title,
    required String header,
    required List<DocumentBlock> blocks,
  }) =>
      DocumentAst(
        title: title,
        direction: 'rtl',
        locale: 'ar',
        header: header,
        footer:
            'مسودة استرشادية قابلة للتحرير — ليست مستنداً رسمياً معتمداً تلقائياً',
        blocks: blocks,
      );

  static final List<ReadyLegalTemplate> templates = [
    ReadyLegalTemplate(
      templateId: 'tpl_poa',
      kind: ReadyLegalTemplateKind.poa,
      titleAr: 'نموذج توكيل خاص / عام (قابل للتحرير)',
      placeholders: ['principal_name', 'principal_id', 'agent_name', 'scope', 'date'],
      ast: _makeAst(
        title: 'توكيل {{scope}}',
        header: 'نموذج قابل للتحرير — يُراجع قبل التوثيق',
        blocks: const [
          DocumentBlock(
            kind: BlockKind.paragraph,
            align: TextAlignMode.justify,
            text:
                'أنا الموقع أدناه {{principal_name}} (رقم الهوية/المرجع: {{principal_id}})، أوكل بموجب هذا {{agent_name}} للقيام بـ {{scope}} وفقاً للضوابط القانونية السارية.',
          ),
          DocumentBlock(
            kind: BlockKind.paragraph,
            align: TextAlignMode.right,
            text: 'حرر في: {{date}}',
          ),
          DocumentBlock(
            kind: BlockKind.signature,
            caption: 'توقيع الموكِّل (بعد المراجعة القانونية)',
            align: TextAlignMode.left,
          ),
        ],
      ),
    ),
    ReadyLegalTemplate(
      templateId: 'tpl_declaration',
      kind: ReadyLegalTemplateKind.declaration,
      titleAr: 'نموذج إقرار (قابل للتحرير)',
      placeholders: ['declarant_name', 'subject', 'statement_body', 'date'],
      ast: _makeAst(
        title: 'إقرار — {{subject}}',
        header: 'نموذج إقرار استرشادي',
        blocks: const [
          DocumentBlock(
            kind: BlockKind.paragraph,
            align: TextAlignMode.justify,
            text: 'أقر أنا {{declarant_name}} بكامل أهليتي القانونية بما يلي:',
          ),
          DocumentBlock(
            kind: BlockKind.paragraph,
            align: TextAlignMode.justify,
            text: '{{statement_body}}',
          ),
          DocumentBlock(
            kind: BlockKind.paragraph,
            text: 'التاريخ: {{date}}',
          ),
          DocumentBlock(kind: BlockKind.signature, caption: 'توقيع المقرّ'),
        ],
      ),
    ),
    ReadyLegalTemplate(
      templateId: 'tpl_contract',
      kind: ReadyLegalTemplateKind.contract,
      titleAr: 'نموذج عقد (قابل للتحرير)',
      placeholders: ['party_a', 'party_b', 'contract_subject', 'terms', 'date'],
      ast: _makeAst(
        title: 'عقد {{contract_subject}}',
        header: 'نموذج عقد قابل للتعديل',
        blocks: const [
          DocumentBlock(
            kind: BlockKind.paragraph,
            align: TextAlignMode.justify,
            text: 'تم إبرام هذا العقد بتاريخ {{date}} بين كل من: الطرف الأول ({{party_a}}) والطرف الثاني ({{party_b}}).',
          ),
          DocumentBlock(kind: BlockKind.heading, text: 'الشروط والالتزامات:'),
          DocumentBlock(kind: BlockKind.paragraph, align: TextAlignMode.justify, text: '{{terms}}'),
          DocumentBlock(
            kind: BlockKind.table,
            rows: [
              ['توقيع الطرف الأول', 'توقيع الطرف الثاني'],
              ['{{party_a}}', '{{party_b}}'],
            ],
          ),
        ],
      ),
    ),
    ReadyLegalTemplate(
      templateId: 'tpl_financial_claim',
      kind: ReadyLegalTemplateKind.financialClaim,
      titleAr: 'نموذج مطالبة مالية (قابل للتحرير)',
      placeholders: ['claimant', 'debtor', 'amount', 'currency', 'basis', 'date'],
      ast: _makeAst(
        title: 'مطالبة مالية',
        header: 'مسودة إخطار / مطالبة مالية',
        blocks: const [
          DocumentBlock(
            kind: BlockKind.paragraph,
            align: TextAlignMode.justify,
            text:
                'السيد/ة: {{debtor}}، بتاريخ {{date}} نطالبكم نيابة عن {{claimant}} بسداد مبلغ وقدره {{amount}} {{currency}} استناداً إلى: {{basis}}.',
          ),
          DocumentBlock(kind: BlockKind.signature, caption: 'مقدِّم المطالبة'),
        ],
      ),
    ),
    ReadyLegalTemplate(
      templateId: 'tpl_official_letter',
      kind: ReadyLegalTemplateKind.officialLetter,
      titleAr: 'نموذج خطاب رسمي (قابل للتحرير)',
      placeholders: ['recipient_authority', 'subject', 'body', 'sender', 'date'],
      ast: _makeAst(
        title: 'الموضوع: {{subject}}',
        header: 'إلى: {{recipient_authority}}',
        blocks: const [
          DocumentBlock(kind: BlockKind.paragraph, text: 'التاريخ: {{date}}'),
          DocumentBlock(kind: BlockKind.paragraph, align: TextAlignMode.justify, text: '{{body}}'),
          DocumentBlock(kind: BlockKind.paragraph, text: 'وتفضلوا بقبول فائق الاحترام.'),
          DocumentBlock(kind: BlockKind.signature, caption: '{{sender}}'),
        ],
      ),
    ),
    ReadyLegalTemplate(
      templateId: 'tpl_petition_request',
      kind: ReadyLegalTemplateKind.petitionRequest,
      titleAr: 'نموذج طلب (قابل للتحرير)',
      placeholders: ['authority', 'applicant', 'request_title', 'grounds', 'date'],
      ast: _makeAst(
        title: 'طلب: {{request_title}}',
        header: 'مقدم إلى: {{authority}}',
        blocks: const [
          DocumentBlock(
            kind: BlockKind.paragraph,
            align: TextAlignMode.justify,
            text: 'مقدمه: {{applicant}} — التاريخ: {{date}}. ألتمس من سيادتكم النظر في الطلب الموضح أدناه للأسباب التالية: {{grounds}}.',
          ),
          DocumentBlock(kind: BlockKind.signature, caption: 'توقيع مقدم الطلب'),
        ],
      ),
    ),
    ReadyLegalTemplate(
      templateId: 'tpl_agreement',
      kind: ReadyLegalTemplateKind.agreement,
      titleAr: 'نموذج اتفاقية (قابل للتحرير)',
      placeholders: ['title', 'parties', 'clauses', 'date'],
      ast: _makeAst(
        title: 'اتفاقية {{title}}',
        header: 'نموذج اتفاقية قابل للتحرير',
        blocks: const [
          DocumentBlock(kind: BlockKind.paragraph, text: 'التاريخ: {{date}} — الأطراف: {{parties}}'),
          DocumentBlock(kind: BlockKind.paragraph, align: TextAlignMode.justify, text: '{{clauses}}'),
        ],
      ),
    ),
    ReadyLegalTemplate(
      templateId: 'tpl_minutes',
      kind: ReadyLegalTemplateKind.minutes,
      titleAr: 'نموذج محضر (قابل للتحرير)',
      placeholders: ['meeting_title', 'date', 'attendees', 'summary', 'decisions'],
      ast: _makeAst(
        title: 'محضر: {{meeting_title}}',
        header: 'التاريخ: {{date}}',
        blocks: const [
          DocumentBlock(kind: BlockKind.paragraph, text: 'الحاضرون: {{attendees}}'),
          DocumentBlock(kind: BlockKind.heading, text: 'ملخص ما جرى:'),
          DocumentBlock(kind: BlockKind.paragraph, align: TextAlignMode.justify, text: '{{summary}}'),
          DocumentBlock(kind: BlockKind.heading, text: 'القرارات والتوصيات:'),
          DocumentBlock(kind: BlockKind.paragraph, align: TextAlignMode.justify, text: '{{decisions}}'),
        ],
      ),
    ),
    ReadyLegalTemplate(
      templateId: 'tpl_statement',
      kind: ReadyLegalTemplateKind.statementAffidavit,
      titleAr: 'نموذج إفادة (قابل للتحرير)',
      placeholders: ['issuer', 'person_name', 'statement', 'date'],
      ast: _makeAst(
        title: 'إفادة',
        header: 'الجهة / المصدِر: {{issuer}}',
        blocks: const [
          DocumentBlock(
            kind: BlockKind.paragraph,
            align: TextAlignMode.justify,
            text: 'تفيد {{issuer}} بتاريخ {{date}} بشأن {{person_name}} بما يلي: {{statement}}.',
          ),
          DocumentBlock(kind: BlockKind.signature, caption: 'التوقيع والاعتماد'),
        ],
      ),
    ),
    ReadyLegalTemplate(
      templateId: 'tpl_legal_memoranda',
      kind: ReadyLegalTemplateKind.legalMemoranda,
      titleAr: 'نموذج مذكرة قانونية (قابل للتحرير)',
      placeholders: ['court_name', 'case_no', 'subject', 'facts', 'arguments', 'requests'],
      ast: _makeAst(
        title: 'مذكرة قانونية — {{subject}}',
        header: 'لدى {{court_name}} — رقم القضية: {{case_no}}',
        blocks: const [
          DocumentBlock(kind: BlockKind.heading, text: 'أولاً: الوقائع'),
          DocumentBlock(kind: BlockKind.paragraph, align: TextAlignMode.justify, text: '{{facts}}'),
          DocumentBlock(kind: BlockKind.heading, text: 'ثانياً: الأسانيد القانونية'),
          DocumentBlock(kind: BlockKind.paragraph, align: TextAlignMode.justify, text: '{{arguments}}'),
          DocumentBlock(kind: BlockKind.heading, text: 'ثالثاً: الطلبات'),
          DocumentBlock(kind: BlockKind.paragraph, align: TextAlignMode.justify, text: '{{requests}}'),
        ],
      ),
    ),
  ];

  static ReadyLegalTemplate? byKind(ReadyLegalTemplateKind kind) {
    for (final t in templates) {
      if (t.kind == kind) return t;
    }
    return null;
  }
}
