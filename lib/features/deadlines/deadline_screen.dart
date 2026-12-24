import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../core/notifications/alarm_service.dart';
import 'deadline_rules.dart';

class DeadlineScreen extends StatefulWidget {
  const DeadlineScreen({super.key, this.alarms = const MethodChannelAlarmService()});
  final AlarmService alarms;
  @override
  State<DeadlineScreen> createState() => _DeadlineState();
}

class _DeadlineState extends State<DeadlineScreen> {
  DeadlineRule rule = deadlineRules.first;
  DateTime? start;

  String _fmt(DateTime d) =>
      '${const ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'][d.weekday - 1]} ${d.year}/${d.month}/${d.day}';

  void _note(String text, [SnackBarAction? action]) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text), action: action));

  Future<void> _remind(DateTime last) async {
    final base = DateTime.now().millisecondsSinceEpoch % 90000000 + 900000000;
    final ids = <int>[];
    try {
      for (final before in [3, 1]) {
        final at = DateTime(last.year, last.month, last.day - before, 9);
        if (!at.isAfter(DateTime.now())) continue;
        final r = await widget.alarms.scheduleReminder(
          alarmId: base + before,
          fireAtUtc: at.toUtc(),
          title: 'يقترب آخر يوم: ${rule.name}',
          body: 'آخر يوم ${_fmt(last)}',
        );
        if (r.scheduled) ids.add(base + before);
      }
    } catch (_) {
      // تُعرض رسالة الفشل أدناه.
    }
    if (!mounted) return;
    if (ids.isEmpty) return _note('لم يُضبط أي منبه. دوّن الموعد يدوياً.');
    _note(
      'ضُبط ${ids.length} منبه.',
      SnackBarAction(
        label: 'تراجع',
        onPressed: () {
          for (final id in ids) {
            widget.alarms.cancelReminder(id);
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final last = start == null ? null : rule.lastDay(start!);
    final small = Theme.of(context).textTheme.bodySmall;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('حاسبة مواعيد الطعن')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          DropdownButton<DeadlineRule>(icon: const Icon(AppIcons.expandMore), 
            isExpanded: true,
            value: rule,
            items: [
              for (final r in deadlineRules) DropdownMenuItem(value: r, child: Text(r.name)),
            ],
            onChanged: (r) => setState(() => rule = r!),
          ),
          Text(rule.basis, style: small),
          const SizedBox(height: 16),
          Text(rule.dateLabel),
          OutlinedButton(
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: start ?? DateTime.now(),
                firstDate: DateTime(2020),
                lastDate: DateTime(2040),
              );
              if (d != null && mounted) setState(() => start = d);
            },
            child: Text(start == null ? 'اختر التاريخ' : _fmt(start!)),
          ),
          if (last != null) ...[
            const SizedBox(height: 16),
            const Text('آخر يوم لتقديم الطعن'),
            Text(_fmt(last), style: Theme.of(context).textTheme.headlineSmall),
            if (last.isBefore(DateUtils.dateOnly(DateTime.now())))
              const Text('انقضى هذا التاريخ. راجع محامياً بشأن ما يمكن عمله.'),
            if (last.weekday == DateTime.friday || last.weekday == DateTime.saturday)
              const Text('يوافق عطلة نهاية الأسبوع: قدّم قبلها ولا تعتمد على التمديد.'),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => _remind(last),
              child: const Text('ذكّرني قبل 3 أيام ويوم'),
            ),
          ],
          const SizedBox(height: 24),
          Text('أداة مساعدة لا تغني عن مراجعة النص الساري وتعديلاته.', style: small),
        ]),
      ),
    );
  }
}
