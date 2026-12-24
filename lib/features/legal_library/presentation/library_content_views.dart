import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:legaldesk/core/design/typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../document_editor/domain/document_ast.dart';
import '../../templates/domain/sudan_legal_templates_catalog.dart';

const _note = 'محتوى استرشادي عام لم يراجعه مختص بعد؛ تحقق من القانون الساري والجهة المختصة.';

/// (العنوان، النص)
const libraryLessons = <(String, String)>[
  ('مصادر القانون السوداني', 'أبرز المصادر: الوثيقة الدستورية، ثم التشريعات الصادرة من السلطة المختصة، ثم اللوائح والأوامر، مع السوابق القضائية ومبادئ الشريعة والعرف فيما يقرره القانون.\n\nعند التعارض يُقدَّم التشريع الأعلى على الأدنى، وغالباً يُقدَّم النص الخاص على العام.\n\nمثال: لائحة تخالف القانون الذي صدرت بموجبه يمكن الطعن فيها.'),
  ('مراحل الدعوى المدنية', '1. إعداد العريضة وتحديد المحكمة المختصة.\n2. تقديم العريضة وسداد الرسوم والتصريح بها.\n3. إعلان المدعى عليه.\n4. رد المدعى عليه ودفوعه.\n5. تحديد نقاط النزاع.\n6. سماع البينات.\n7. المرافعة الختامية ثم الحكم.\n8. الاستئناف خلال الميعاد القانوني.\n9. التنفيذ.'),
  ('أساسيات البينات', 'من طرق الإثبات: الإقرار، وشهادة الشهود، والمستندات، والقرائن، واليمين، والخبرة.\n\nالأصل أن البينة على من ادعى واليمين على من أنكر.\n\nنصيحة عملية: رتّب المستندات بتاريخها، واربط كل واقعة بدليلها قبل كتابة العريضة.'),
  ('كتابة العرائض والمذكرات', 'ابدأ باسم المحكمة، ثم الأطراف وعناوينهم، ثم الوقائع مرقمة (واقعة واحدة في كل فقرة)، ثم السند القانوني، ثم الطلبات محددة، ثم التوقيع والمرفقات.\n\nتجنب العبارات الانفعالية، ولا تطلب ما لم تؤسسه في الوقائع.'),
];

const libraryGuides = <(String, String)>[
  ('استخراج جواز سفر', 'المطلوب غالباً: الرقم الوطني، والجواز القديم إن وجد.\n\nالخطوات:\n1. التأكد من صحة بيانات السجل المدني.\n2. التقديم لدى إدارة الجوازات.\n3. أخذ البصمة والصورة.\n4. سداد الرسوم واستلام الإيصال.\n5. استلام الجواز.'),
  ('الرقم الوطني', 'المطلوب غالباً: إثبات ميلاد أو تقدير عمر، وإثبات الجنسية، وشهود أو قريب من الدرجة الأولى.\n\nالخطوات: مراجعة السجل المدني، تعبئة البيانات، التصوير والبصمة، مراجعة البيانات قبل الاعتماد.'),
  ('توثيق توكيل', 'المطلوب غالباً: إثبات هوية الموكل، وبيانات الوكيل، وصيغة التوكيل، وشاهدان.\n\nالخطوات: حدد نطاق الوكالة بدقة، احضر أمام الموثق، وقّع أمامه، سدد الرسوم، واحتفظ بنسخة.'),
  ('تسجيل اسم عمل', 'المطلوب غالباً: إثبات الهوية، واسم مقترح، ونوع النشاط، وعنوان العمل.\n\nالخطوات: البحث عن الاسم لدى المسجل التجاري، تقديم الطلب، سداد الرسوم، استلام الشهادة، ثم التراخيص المحلية والضريبية.'),
];

const libraryTerms = <(String, String)>[
  ('اختصاص', 'سلطة المحكمة في نظر النزاع نوعاً ومكاناً وقيمةً.'),
  ('إخلال', 'عدم تنفيذ الالتزام أو تنفيذه على غير الوجه المتفق عليه.'),
  ('استئناف', 'طلب إعادة النظر في الحكم أمام محكمة أعلى.'),
  ('إعلان', 'إخطار الخصم رسمياً بالدعوى أو الإجراء.'),
  ('إقرار', 'اعتراف الشخص بحق لغيره على نفسه.'),
  ('إنذار', 'إخطار مكتوب يطالب بالتنفيذ قبل اتخاذ إجراء قانوني.'),
  ('بينة', 'ما يقدم لإثبات الواقعة أو نفيها.'),
  ('تحكيم', 'الفصل في النزاع بواسطة محكمين باتفاق الأطراف.'),
  ('تقادم', 'أثر مضي المدة القانونية على سماع الدعوى أو الحق.'),
  ('تنفيذ', 'إجبار المحكوم عليه على الوفاء بالحكم.'),
  ('حجز', 'وضع المال تحت يد القضاء لمنع التصرف فيه.'),
  ('حضانة', 'القيام بتربية الصغير ورعايته.'),
  ('دعوى', 'طلب يرفع للقضاء للمطالبة بحق.'),
  ('دفع', 'ما يرد به المدعى عليه لإبطال الدعوى أو تعطيلها.'),
  ('شطب الدعوى', 'إخراجها من السجل لسبب إجرائي.'),
  ('صلح', 'عقد يرفع النزاع بالتراضي.'),
  ('طعن', 'وسيلة قانونية للاعتراض على الحكم.'),
  ('عربون', 'مبلغ يدفع عند التعاقد ويحكمه الاتفاق والقانون.'),
  ('عريضة', 'المحرر الذي ترفع به الدعوى.'),
  ('فسخ', 'حل العقد لإخلال أحد طرفيه أو لسبب مقرر.'),
  ('كفالة', 'ضم ذمة الكفيل إلى ذمة المدين في المطالبة.'),
  ('نفقة', 'ما يلزم من طعام وكسوة وسكن وعلاج لمستحقه.'),
  ('وكالة', 'إقامة الغير مقام النفس في تصرف معلوم.'),
];

ReadyLegalTemplate _tpl(String id, ReadyLegalTemplateKind kind, String title,
        List<String> keys, String body) =>
    ReadyLegalTemplate(
      templateId: id,
      kind: kind,
      titleAr: title,
      placeholders: keys,
      ast: DocumentAst(title: title, direction: 'rtl', locale: 'ar', blocks: [
        for (final p in body.split('\n'))
          DocumentBlock(kind: BlockKind.paragraph, text: p),
      ]),
    );

final fullTemplates = <ReadyLegalTemplate>[
  _tpl('full_claim', ReadyLegalTemplateKind.petitionRequest, 'عريضة دعوى مطالبة مالية',
      ['court', 'plaintiff', 'defendant', 'amount', 'reason', 'due_date'],
      'لدى محكمة {{court}}\nالمدعي: {{plaintiff}}\nالمدعى عليه: {{defendant}}\nالوقائع:\n1. المدعى عليه مدين للمدعي بمبلغ {{amount}} وذلك عن {{reason}}.\n2. حل أجل السداد بتاريخ {{due_date}}.\n3. طالب المدعي بالسداد ولم يستجب المدعى عليه.\nالطلبات:\nأ. الحكم بإلزام المدعى عليه بسداد مبلغ {{amount}}.\nب. الرسوم والأتعاب.\nتوقيع المدعي: ..........\nالمرفقات: ..........'),
  _tpl('full_lease', ReadyLegalTemplateKind.contract, 'عقد إيجار عقار',
      ['landlord', 'tenant', 'property', 'rent', 'duration', 'start_date'],
      'عقد إيجار\nالطرف الأول (المؤجر): {{landlord}}\nالطرف الثاني (المستأجر): {{tenant}}\n1. أجّر الطرف الأول للثاني العقار: {{property}}.\n2. مدة العقد {{duration}} تبدأ من {{start_date}}.\n3. الأجرة {{rent}} تدفع مقدماً في أول كل شهر.\n4. يلتزم المستأجر بالمحافظة على العقار وعدم تأجيره من الباطن إلا بإذن مكتوب.\n5. يلتزم المؤجر بالإصلاحات الضرورية.\n6. يخضع العقد للقوانين السودانية السارية.\nالمؤجر: ..........   المستأجر: ..........\nالشاهدان: ..........   ..........'),
  _tpl('full_warning', ReadyLegalTemplateKind.officialLetter, 'إنذار قانوني بالسداد',
      ['sender', 'recipient', 'amount', 'reason', 'days', 'date'],
      'التاريخ: {{date}}\nمن: {{sender}}\nإلى: {{recipient}}\nالموضوع: إنذار بالسداد\nأنت مدين لنا بمبلغ {{amount}} عن {{reason}} ولم تقم بالسداد.\nعليه ننذرك بالسداد خلال {{days}} يوماً من استلام هذا الإنذار، وإلا سنتخذ الإجراءات القانونية دون إخطار آخر.\nالتوقيع: ..........'),
];

const _labels = {
  'court': 'المحكمة', 'plaintiff': 'المدعي', 'defendant': 'المدعى عليه', 'amount': 'المبلغ',
  'reason': 'سبب الدين', 'due_date': 'تاريخ الاستحقاق', 'landlord': 'المؤجر', 'tenant': 'المستأجر',
  'property': 'وصف العقار', 'rent': 'الأجرة', 'duration': 'المدة', 'start_date': 'تاريخ البداية',
  'sender': 'المرسل', 'recipient': 'المرسل إليه', 'days': 'المهلة بالأيام', 'date': 'التاريخ',
  'principal_name': 'اسم الموكل', 'principal_id': 'رقم هوية الموكل', 'agent_name': 'اسم الوكيل',
  'scope': 'نطاق الوكالة',
};

class ReadingScreen extends StatelessWidget {
  const ReadingScreen(this.title, this.body, {super.key});
  final String title, body;

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: Text(title)),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            SelectableText(body, style: AppType.legal(context)),
            const SizedBox(height: 24),
            Text(_note, style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      );
}

class TemplateFillScreen extends StatefulWidget {
  const TemplateFillScreen(this.tpl, {super.key, this.onOpen});
  final ReadyLegalTemplate tpl;
  final void Function(String, DocumentAst)? onOpen;

  @override
  State<TemplateFillScreen> createState() => _TemplateFillState();
}

class _TemplateFillState extends State<TemplateFillScreen> {
  final values = <String, String>{};

  DocumentAst get _filled => widget.tpl.instantiate({
        for (final k in widget.tpl.placeholders)
          k: (values[k]?.trim().isNotEmpty ?? false) ? values[k]!.trim() : '..........',
      });

  @override
  Widget build(BuildContext context) {
    final text = _filled.blocks.map((b) => b.text).join('\n');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(widget.tpl.titleAr), actions: [
          IconButton(
            tooltip: 'نسخ',
            icon: const Icon(AppIcons.copy),
            onPressed: () => Clipboard.setData(ClipboardData(text: text)),
          ),
        ]),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          for (final k in widget.tpl.placeholders)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(
                decoration: InputDecoration(
                    labelText: _labels[k] ?? k, border: const OutlineInputBorder()),
                onChanged: (v) => setState(() => values[k] = v),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText(text, style: AppType.legal(context)),
            ),
          ),
          Text(widget.tpl.disclaimerAr, style: Theme.of(context).textTheme.bodySmall),
          if (widget.onOpen != null)
            FilledButton(
              onPressed: () => widget.onOpen!(widget.tpl.titleAr, _filled),
              child: const Text('فتح في المحرر'),
            ),
        ]),
      ),
    );
  }
}
