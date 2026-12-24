import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/export/pdf_unicode_writer.dart';
import '../../../core/platform/device_service.dart';
import '../../document_editor/domain/document_ast.dart';
import '../data/external_actions.dart';
import '../domain/legal_documents.dart';
import 'report_screen.dart';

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
              Text(s.body, style: const TextStyle(height: 1.7)),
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

  @override
  Widget build(BuildContext context) => rtlPage(Scaffold(
        appBar: AppBar(title: const Text('المصادر القانونية الرسمية')),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          const Text('$kSourcesWarning\nالروابط تُفتح خارج التطبيق وتحتاج إلى اتصال بالإنترنت.'),
          for (final s in kSources)
            Card(
              child: ListTile(
                title: Text(s.name),
                subtitle: Text('${s.body}\n${s.note}\n${s.url}\nآخر تحقق من الرابط: ${s.verified}'),
                trailing: IconButton(
                  tooltip: 'نسخ الرابط',
                  icon: const Icon(AppIcons.copy),
                  onPressed: () => _copy(context, s.url, 'نُسخ الرابط.'),
                ),
                onTap: () async {
                  if (!await actions.openUrl(s.url) && context.mounted) {
                    await _copy(context, s.url, 'تعذر فتح المتصفح؛ نُسخ الرابط.');
                  }
                },
              ),
            ),
        ]),
      ));
}
