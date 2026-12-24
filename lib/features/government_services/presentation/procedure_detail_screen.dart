import 'package:legaldesk/core/design/typography.dart';
import 'package:legaldesk/core/design/app_section.dart';
import 'package:flutter/material.dart';

import '../domain/government_procedures_models.dart';

/// صفحة المعاملة الحكومية (7.2) بحقولها التسعة.
class ProcedureDetailScreen extends StatelessWidget {
  const ProcedureDetailScreen({super.key, required this.procedure});

  final GovernmentProcedureRecord procedure;

  static String _or(String? v) =>
      (v == null || v.trim().isEmpty) ? 'غير مسجل — يحتاج إلى تأكيد' : v.trim();

  Widget _section(BuildContext context, String title, String body) => AppSection(
        title: title,
        child: SelectableText(body, style: AppType.legal(context)),
      );

  @override
  Widget build(BuildContext context) {
    final p = procedure;
    final docs = [
      for (final d in p.requiredDocuments)
        '• ${d.title}${d.needsConfirmation ? ' (يحتاج إلى تأكيد)' : ''}'
            '${d.note == null ? '' : ' — ${d.note}'}',
    ].join('\n');
    final steps = [
      for (var i = 0; i < p.steps.length; i++) '${i + 1}. ${p.steps[i]}',
    ].join('\n');

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(p.procedureName)),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            _section(context, 'حالة التحقق',
                '${p.verificationStatus.labelAr}\n${GovernmentProcedureRecord.integrityDisclaimerAr}'),
            _section(context, 'اسم المعاملة', p.procedureName),
            _section(context, 'الجهة المختصة', p.competentAuthority),
            _section(context, 'الغرض من المعاملة', _or(p.purpose)),
            _section(context, 'المستندات المطلوبة', _or(docs)),
            _section(context, 'خطوات الإجراء', _or(steps)),
            _section(context, 'الملاحظات', _or(p.notes)),
            _section(context, 'الرسوم', _or(p.feesNote)),
            _section(context, 'نموذج المستند',
                '${p.templateRef ?? 'لا يوجد'}\nمشروعية الاستخدام: ${_or(p.templateLegalityNote)}'),
            _section(context, 'تاريخ آخر تحقق',
                p.lastVerifiedAt?.split('T').first ?? 'لم تُراجع'),
            _section(context, 'مصدر المعلومات', _or(p.sourceTitle)),
          ],
        ),
      ),
    );
  }
}
