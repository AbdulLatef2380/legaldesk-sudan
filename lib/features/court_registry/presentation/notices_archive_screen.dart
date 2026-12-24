import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../data/court_operations_repository.dart';
import '../domain/court_operations_models.dart';
import 'dialogs.dart';

/// إعلانات المحكمة وسجل أرشفة قضية واحدة.
class NoticesArchiveScreen extends StatefulWidget {
  const NoticesArchiveScreen({
    super.key,
    required this.repository,
    required this.caseId,
    required this.canManageNotices,
    required this.canArchive,
  });
  final CourtOperationsRepository repository;
  final String caseId;
  final bool canManageNotices;
  final bool canArchive;

  @override
  State<NoticesArchiveScreen> createState() => _NoticesArchiveScreenState();
}

class _NoticesArchiveScreenState extends State<NoticesArchiveScreen> {
  late Future<(List<CourtNoticeRecord>, List<CourtArchiveRecord>)> _future = _load();

  Future<(List<CourtNoticeRecord>, List<CourtArchiveRecord>)> _load() async => (
        await widget.repository.listNoticesForCase(widget.caseId),
        (await widget.repository.listArchivedCases())
            .where((a) => a.caseId == widget.caseId)
            .toList(),
      );

  Future<void> _run(Future<void> Function() action) async {
    await guarded(context, action);
    if (mounted) setState(() {
      _future = _load();
    });
  }

  Future<T?> _pick<T>(String title, List<T> values, String Function(T) label) => showDialog<T>(
        context: context,
        builder: (d) => SimpleDialog(title: Text(title), children: [
          for (final v in values)
            SimpleDialogOption(onPressed: () => Navigator.pop(d, v), child: Text(label(v))),
        ]),
      );

  Future<void> _issue() async {
    final type = await _pick('نوع الإعلان', CourtNoticeType.values, (e) => e.labelAr);
    if (type == null || !mounted) return;
    final method = await _pick('طريقة التبليغ', NoticeDeliveryMethod.values, (e) => e.labelAr);
    if (method == null || !mounted) return;
    final v = await askForm(context, 'إعلان جديد',
        {'name': 'اسم المبلَّغ *', 'role': 'صفته', 'date': 'الموعد المحدد', 'notes': 'ملاحظات'});
    if (v == null) return;
    await _run(() => widget.repository.issueNotice(
          caseId: widget.caseId,
          recipientName: v['name']!,
          recipientRole: v['role'],
          scheduledDateUtc: v['date'],
          notes: v['notes'],
          noticeType: type,
          deliveryMethod: method,
        ));
  }

  Future<void> _served(CourtNoticeRecord n) async {
    final v = await askForm(context, 'إثبات التبليغ', {'proof': 'رقم محضر التبليغ / الإثبات *'});
    if (v != null) {
      await _run(() => widget.repository.markNoticeServed(noticeId: n.noticeId, proofRef: v['proof']!));
    }
  }

  Future<void> _failed(CourtNoticeRecord n) async {
    final v = await askForm(context, 'تعذّر التبليغ', {'reason': 'السبب *'});
    if (v != null) {
      await _run(() =>
          widget.repository.markNoticeFailed(noticeId: n.noticeId, failureReason: v['reason']!));
    }
  }

  Future<void> _archive() async {
    final reason = await _pick('سبب الإغلاق', CaseClosureReason.values, (e) => e.labelAr);
    if (reason == null || !mounted) return;
    final v = await askForm(
        context, 'إغلاق وأرشفة', {'location': 'موقع الحفظ', 'note': 'ملاحظة الاستبقاء'});
    if (v == null) return;
    await _run(() => widget.repository.closeAndArchiveCase(
        caseId: widget.caseId,
        closureReason: reason,
        storageLocation: v['location'],
        retentionNote: v['note']));
  }

  Future<void> _reopen() async {
    final v = await askForm(context, 'إعادة فتح الملف', {'reason': 'السبب *'});
    if (v != null) {
      await _run(() =>
          widget.repository.reopenArchivedCase(caseId: widget.caseId, reason: v['reason']!));
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('الإعلانات والأرشفة')),
          body: FutureBuilder<(List<CourtNoticeRecord>, List<CourtArchiveRecord>)>(
            future: _future,
            builder: (context, snap) {
              if (snap.hasError) return const Center(child: Text('تعذر تحميل السجلات.'));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final (notices, archives) = snap.data!;
              return ListView(padding: const EdgeInsets.all(12), children: [
                if (widget.canManageNotices)
                  FilledButton.icon(
                      onPressed: _issue, icon: const Icon(AppIcons.add), label: const Text('إعلان جديد')),
                if (notices.isEmpty) const ListTile(title: Text('لا توجد إعلانات.')),
                for (final n in notices)
                  Card(
                    child: ListTile(
                      title: Text('${n.noticeNo} — ${n.recipientName}'),
                      subtitle: Text([
                        n.noticeType.labelAr,
                        n.status.labelAr,
                        if (n.proofRef != null) 'الإثبات: ${n.proofRef}',
                        if (n.failureReason != null) 'السبب: ${n.failureReason}',
                      ].join(' • ')),
                      trailing: widget.canManageNotices &&
                              (n.status == CourtNoticeStatus.issued ||
                                  n.status == CourtNoticeStatus.inTransit)
                          ? PopupMenuButton<bool>(icon: const Icon(AppIcons.moreVert), 
                              onSelected: (ok) => ok ? _served(n) : _failed(n),
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: true, child: Text('تم التبليغ')),
                                PopupMenuItem(value: false, child: Text('تعذّر التبليغ')),
                              ],
                            )
                          : null,
                    ),
                  ),
                const Divider(),
                // المستودع يسمح بسجل أرشفة واحد لكل قضية.
                if (widget.canArchive && archives.isEmpty)
                  OutlinedButton.icon(
                      onPressed: _archive,
                      icon: const Icon(AppIcons.archiveOutlined),
                      label: const Text('إغلاق وأرشفة القضية')),
                for (final a in archives)
                  Card(
                    child: ListTile(
                      title: Text('${a.archiveNo} — ${a.closureReason.labelAr}'),
                      subtitle: Text(a.status == 'archived'
                          ? 'مؤرشف • ${a.storageLocation ?? ''}'
                          : 'أعيد فتحه: ${a.reopenReason ?? ''}'),
                      trailing: widget.canArchive && a.status == 'archived'
                          ? TextButton(onPressed: _reopen, child: const Text('إعادة فتح'))
                          : null,
                    ),
                  ),
              ]);
            },
          ),
        ),
      );
}
