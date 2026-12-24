import 'package:legaldesk/core/design/tokens.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../../../../core/format/display_format.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/area_icon.dart';
import '../../case_labels.dart';
import '../../intake/domain/dynamic_case_form_models.dart';
import '../domain/case_detail_models.dart';

Area caseStatusArea(String status) => switch (status) {
      'in_hearing' => Area.urgent,
      'closed' || 'archived' => Area.system,
      _ => Area.work,
    };

/// أقرب جلسة لم يحن موعدها بعد، إن وجدت.
CaseHearingDetail? nextHearing(List<CaseHearingDetail> hearings, DateTime now) {
  CaseHearingDetail? best;
  DateTime? bestAt;
  for (final h in hearings) {
    final at = DateTime.tryParse(h.scheduledAt);
    if (at == null || at.isBefore(now) || h.status == 'completed') continue;
    if (bestAt == null || at.isBefore(bestAt)) {
      best = h;
      bestAt = at;
    }
  }
  return best;
}

/// رأس ثابت فوق التبويبات: أي قضية هذه، وما حالتها، ومتى جلستها القادمة.
class CaseHeader extends StatelessWidget {
  const CaseHeader({super.key, required this.bundle, required this.arabic});
  final CaseDetailBundle bundle;
  final bool arabic;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final area = caseStatusArea(bundle.statusCode);
    final next = nextHearing(bundle.hearings, DateTime.now());

    Widget pill(String label, {Area? tone}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: tone == null ? p.muted : p.tint(tone),
            borderRadius: BorderRadius.circular(AppRadius.chip),
          ),
          child: Text(
            label,
            style: text.bodySmall?.copyWith(
              color: tone == null ? p.ink : p.of(tone),
              fontWeight: FontWeight.w700,
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: SpineCard(
        area: area,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                bundle.subject ?? bundle.caseNumber ?? bundle.caseId,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.titleMedium,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  pill(caseStatusLabel(bundle.statusCode, arabic), tone: area),
                  pill(caseDomainLabel(bundle.domainCode, arabic)),
                  if (bundle.caseNumber != null) pill(bundle.caseNumber!),
                ],
              ),
              if (next != null) ...[
                const SizedBox(height: 8),
                Text(
                  '${arabic ? 'الجلسة القادمة' : 'Next hearing'}: ${formatWhen(next.scheduledAt)}',
                  style: text.bodyMedium?.copyWith(color: p.urgent),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// سطر «تسمية / قيمة» يلتف في الشاشات الضيقة.
class DetailField extends StatelessWidget {
  const DetailField(this.label, this.value, {super.key});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            SelectableText(value, style: Theme.of(context).textTheme.bodyLarge),
          ],
        ),
      );
}

/// ملاحظات القضية مخزنة كبنية JSON عند الإدخال الديناميكي؛ تُعرض حقولاً مقروءة.
/// النص العادي يُعرض كما هو.
List<(String, String)> caseNoteFields(String? raw, bool arabic) {
  if (raw == null || raw.trim().isEmpty) return const [];
  Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    decoded = null;
  }
  if (decoded is! Map) return [(arabic ? 'ملاحظات' : 'Notes', raw)];

  const names = {
    'matter_type': ('نوع الملف', 'File type'),
    'stage': ('درجة التقاضي', 'Stage'),
    'state_name': ('الولاية', 'State'),
    'locality_name': ('المحلية', 'Locality'),
    'judge_or_circuit': ('القاضي أو الدائرة', 'Judge / circuit'),
    'relief_sought': ('الطلبات', 'Relief sought'),
    'lawyer_or_agent': ('المحامي أو الوكيل', 'Lawyer / agent'),
    'user_notes': ('ملاحظات', 'Notes'),
  };
  // تسميات الحقول الديناميكية من تعريفات نماذج الإدخال نفسها.
  final dynamicNames = <String, String>{
    for (final type in IntakeCaseType.values)
      for (final stage in IntakeStage.values)
        for (final f in DynamicCaseFormSchemaResolver.conditionalFieldsFor(caseType: type, stage: stage))
          f.key: f.label(arabic),
  };

  final out = <(String, String)>[];
  void add(String label, Object? value) {
    final v = value?.toString().trim() ?? '';
    if (v.isNotEmpty) out.add((label, v));
  }

  for (final e in decoded.entries) {
    final key = '${e.key}';
    final value = e.value;
    if (key == 'dynamic_fields' && value is Map) {
      for (final d in value.entries) {
        add(dynamicNames['${d.key}'] ?? '${d.key}', d.value);
      }
    } else if (key == 'matter_type') {
      final m = IntakeMatterType.values.where((t) => t.code == value);
      add(arabic ? names[key]!.$1 : names[key]!.$2,
          m.isEmpty ? value : m.first.label(arabic));
    } else if (key == 'stage') {
      final m = IntakeStage.values.where((t) => t.code == value);
      add(arabic ? names[key]!.$1 : names[key]!.$2,
          m.isEmpty ? value : m.first.label(arabic));
    } else {
      final n = names[key];
      add(n == null ? key : (arabic ? n.$1 : n.$2), value);
    }
  }
  return out;
}
