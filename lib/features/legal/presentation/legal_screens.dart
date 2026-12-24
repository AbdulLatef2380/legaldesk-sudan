import 'package:legaldesk/core/design/typography.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/export/pdf_unicode_writer.dart';
import '../../../core/platform/device_service.dart';
import '../../document_editor/domain/document_ast.dart';
import '../data/external_actions.dart';
import '../domain/legal_documents.dart';
import 'report_screen.dart';
import '../../deadlines/deadline_screen.dart';

Widget rtlPage(Widget child) =>
    Directionality(textDirection: TextDirection.rtl, child: child);

void showNote(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

void openPage(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

/// المدخل الموحّد: من قائمة الخزائن ومن الإعدادات.
class LegalHubScreen extends StatelessWidget {
  const LegalHubScreen({super.key});

  @override
  Widget build(BuildContext context) => rtlPage(Scaffold(
        appBar: AppBar(title: const Text('القانونية والمساعدة')),
        body: ListView(children: [
          for (final doc in kLegalDocuments)
            ListTile(
              leading: const Icon(AppIcons.articleOutlined),
              title: Text(doc.title),
              subtitle: Text('الإصدار ${doc.version}'),
              onTap: () => openPage(context, LegalDocumentScreen(doc)),
            ),
          ListTile(
            leading: const Icon(AppIcons.folderOpen),
            title: const Text('حاسبة مواعيد الطعن'),
            onTap: () => openPage(context, const DeadlineScreen()),
          ),
          ListTile(
            leading: const Icon(AppIcons.public),
            title: const Text('المصادر القانونية الرسمية'),
            onTap: () => openPage(context, const SourcesScreen()),
          ),
          ListTile(
            leading: const Icon(AppIcons.reportProblemOutlined),
            title: const Text('المساعدة والإبلاغ'),
            onTap: () => openPage(context, const ReportScreen()),
          ),
        ]),
      ));
}

class LegalDocumentScreen extends StatelessWidget {
  const LegalDocumentScreen(this.document, {super.key});
  final LegalDocument document;

  Future<void> _print(BuildContext context) async {
    final font = PdfFont.instance;
    if (font == null) return showNote(context, 'خط الطباعة غير محمَّل.');
    final w = UnicodePdfWriter(font, const PageSetup())..newPage();
    w.paragraph(document.title, size: 16, bold: true);
    w.paragraph('الإصدار ${document.version} — $kLegalDocsDate', size: 10);
    for (final s in document.sections) {
      w.paragraph(s.heading, size: 13, bold: true);
      w.paragraph(s.body, size: 11);
    }
    try {
      await const DeviceService().printPdf(w.build(), document.id);
    } catch (_) {
      if (context.mounted) showNote(context, 'تعذرت الطباعة على هذا الجهاز.');
    }
  }

  @override
  Widget build(BuildContext context) => rtlPage(Scaffold(
        appBar: AppBar(title: Text(document.title), actions: [
          IconButton(
            tooltip: 'طباعة',
            icon: const Icon(AppIcons.printOutlined),
            onPressed: () => _print(context),
          ),
          IconButton(
            tooltip: 'مشاركة',
            icon: const Icon(AppIcons.shareOutlined),
            onPressed: () async {
              final ok = await const ExternalActions().shareText(document.toPlainText());
              if (!ok && context.mounted) showNote(context, 'تعذرت المشاركة.');
            },
          ),
        ]),
        body: SelectionArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text('الإصدار ${document.version} — $kLegalDocsDate'),
            for (final s in document.sections) ...[
              const SizedBox(height: 16),
              Text(s.heading, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(s.body, style: AppType.legal(context)),
            ],
          ]),
        ),
      ));
}

class SourcesScreen extends StatelessWidget {
  const SourcesScreen({super.key, this.actions = const ExternalActions()});
  final ExternalActions actions;

  Future<void> _copy(BuildContext context, String url, String message) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) showNote(context, message);
  }

  Future<void> _open(BuildContext context, String url) async {
    if (!await actions.openUrl(url) && context.mounted) {
      await _copy(context, url, 'تعذر فتح المتصفح؛ نُسخ الرابط.');
    }
  }

  /// متى يلجأ المستخدم إلى هذا المصدر.
  static const _useFor = <String, String>{
    'وزارة العدل السودانية': 'ابدأ من هنا للوصول إلى أقسام الوزارة وإعلاناتها.',
    'بوابة قوانين السودان': 'للبحث عن نص قانون وقراءته. قارن النص بالتعديلات اللاحقة قبل الاستشهاد به.',
    'مركز التحميل والجريدة الرسمية': 'للتأكد من نشر قانون أو تعديل، ومعرفة تاريخ نفاذه.',
    'مركز الوثائق والمستندات': 'للاطلاع على اللوائح والقرارات المكمّلة للقوانين.',
    'قوانين صدرت بعد الطبعة التاسعة': 'للبحث عن التشريعات الأحدث من المجموعة المطبوعة.',
    'السلطة القضائية السودانية': 'لأخبار المحاكم ومنشورات السلطة القضائية.',
    'مجلة الأحكام القضائية': 'للبحث عن سوابق قضائية تدعم المذكرات.',
    'WIPO Lex – تشريعات السودان': 'لقوانين حق المؤلف والعلامات وبراءات الاختراع.',
  };

  Widget _link(BuildContext context, OfficialSource s) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return InkWell(
      onTap: () => _open(context, s.url),
      onLongPress: () => _copy(context, s.url, 'نُسخ الرابط.'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.name,
              style: theme.textTheme.titleMedium?.copyWith(
                  color: color,
                  decoration: TextDecoration.underline,
                  decorationColor: color)),
          const SizedBox(height: 4),
          Text('${_useFor[s.name] ?? ''}\n${s.note}',
              style: const TextStyle(height: 1.7)),
          Text('${Uri.parse(s.url).host} · آخر تحقق: ${s.verified}',
              style: theme.textTheme.bodySmall),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<OfficialSource>>{};
    for (final s in kSources) {
      final key = s.body.startsWith('المنظمة') ? 'مصادر دولية' : s.body;
      groups.putIfAbsent(key, () => []).add(s);
    }
    return rtlPage(Scaffold(
      appBar: AppBar(title: const Text('المصادر القانونية الرسمية')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('اضغط اسم المصدر لفتحه في المتصفح، واضغط مطولاً لنسخ رابطه.'),
        for (final g in groups.entries) ...[
          const SizedBox(height: 20),
          Text(g.key, style: Theme.of(context).textTheme.titleLarge),
          const Divider(),
          for (final s in g.value) _link(context, s),
        ],
        const Divider(),
        Text(kSourcesWarning, style: Theme.of(context).textTheme.bodySmall),
      ]),
    ));
  }
}
