import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/external_actions.dart';
import '../data/report_builder.dart';
import 'legal_screens.dart';

class ReportScreen extends StatefulWidget {
  const ReportScreen({
    super.key,
    this.actions = const ExternalActions(),
    this.supportEmail = kSupportEmail,
  });
  final ExternalActions actions;
  final String supportEmail;

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  ReportType _type = ReportType.technical;
  final _description = TextEditingController();
  final _steps = TextEditingController();
  final _version = TextEditingController();
  final _log = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.actions.appVersion().then((v) {
      if (mounted && _version.text.isEmpty) _version.text = v;
    });
  }

  @override
  void dispose() {
    for (final c in [_description, _steps, _version, _log]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _report => buildReport(
        type: _type,
        description: _description.text,
        steps: _steps.text,
        appVersion: _version.text,
        log: _log.text,
      );

  /// يعرض النص المنقّى كاملاً قبل أن يغادر التطبيق.
  Future<void> _preview() async {
    if (_description.text.trim().isEmpty) {
      return showNote(context, 'اكتب وصف المشكلة أولاً.');
    }
    final text = _report;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => rtlPage(AlertDialog(
        title: const Text('راجع البلاغ قبل مشاركته'),
        content: SingleChildScrollView(child: SelectableText(text)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('تعديل')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'copy'), child: const Text('نسخ')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'share'), child: const Text('مشاركة')),
          if (widget.supportEmail.isNotEmpty)
            TextButton(onPressed: () => Navigator.pop(ctx, 'mail'), child: const Text('بريد')),
        ],
      )),
    );
    if (choice == null) return;
    var message = 'نُسخ البلاغ. لم يُرسل شيء بعد.';
    if (choice == 'copy') {
      await Clipboard.setData(ClipboardData(text: text));
    } else {
      final ok = choice == 'mail'
          ? await widget.actions.composeEmail(
              widget.supportEmail, 'بلاغ LegalDesk: ${_type.labelAr}', text)
          : await widget.actions.shareText(text);
      if (ok) {
        message = 'فُتح تطبيق المشاركة. أكمل الإرسال منه؛ لا يستطيع LegalDesk تأكيد الوصول.';
      } else {
        await Clipboard.setData(ClipboardData(text: text));
        message = 'تعذر فتح تطبيق للإرسال؛ نُسخ البلاغ.';
      }
    }
    if (mounted) showNote(context, message);
  }

  Widget _field(TextEditingController c, String label, {int lines = 1}) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
          controller: c,
          minLines: lines,
          maxLines: lines == 1 ? 1 : 8,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) => rtlPage(Scaffold(
        appBar: AppBar(title: const Text('المساعدة والإبلاغ')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text(widget.supportEmail.isEmpty
              ? 'لا توجد قناة دعم مضبوطة في هذه النسخة. انسخ البلاغ أو شاركه مع من زوّدك بالتطبيق.'
              : 'للتواصل مع المطور: ${widget.supportEmail}\nالبريد يُفتح في تطبيقك، وأنت من يرسله.'),
          const Text('لا ترفق ملفات قضايا أو مستندات سرية، ولا تكتب أسماء العملاء.'),
          const SizedBox(height: 12),
          DropdownButtonFormField<ReportType>(icon: const Icon(AppIcons.expandMore), 
            value: _type,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'نوع البلاغ'),
            items: [
              for (final t in ReportType.values)
                DropdownMenuItem(value: t, child: Text(t.labelAr)),
            ],
            onChanged: (v) => setState(() => _type = v ?? _type),
          ),
          _field(_description, 'وصف المشكلة', lines: 3),
          _field(_steps, 'خطوات إعادة حدوثها', lines: 3),
          _field(_version, 'إصدار التطبيق'),
          _field(_log, 'سجل تقني (اختياري، الصقه هنا)', lines: 2),
          const SizedBox(height: 16),
          FilledButton(onPressed: _preview, child: const Text('معاينة البلاغ')),
        ]),
      ));
}
