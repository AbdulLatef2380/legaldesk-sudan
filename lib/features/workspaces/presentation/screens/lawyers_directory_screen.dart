import 'package:legaldesk/features/court_cases/case_labels.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../hearings/data/case_repository.dart';
import '../../../hearings/domain/models.dart';
import '../../../lawyers/data/lawyers_repository.dart';
import '../../../lawyers/domain/lawyer_models.dart';
import '../vault_home_screen.dart';

/// دليل المحامين والوكلاء داخل الخزينة النشطة، مع عدد القضايا الفعّالة لكل محامٍ
/// وإمكانية فتح قائمة القضايا التي يمثلها (ومن ثم تفاصيل أي قضية منها).
///
/// يربط `LawyersRepository` (كان بلا أي واجهة مستخدم) بخزينة مكتب المحاماة.
class LawyersDirectoryScreen extends StatefulWidget {
  const LawyersDirectoryScreen({
    super.key,
    required this.open,
    required this.onOpenCase,
  });

  final OpenVault open;
  final void Function(String caseId) onOpenCase;

  @override
  State<LawyersDirectoryScreen> createState() => _LawyersDirectoryScreenState();
}

class _LawyersDirectoryScreenState extends State<LawyersDirectoryScreen> {
  late final PermissionGuard _guard = widget.open.guard;
  late final LawyersRepository _lawyersRepo = LawyersRepository(widget.open.db);
  late final CaseRepository _caseRepo = CaseRepository(widget.open.db, _guard);

  late Future<List<LawyerProfileRecord>> _lawyersFuture = _lawyersRepo.listLawyers();
  late Future<List<CourtCaseRecord>> _allCasesFuture = _caseRepo.listCases();

  Future<void> _showCasesFor(LawyerProfileRecord lawyer) async {
    final caseIds = await _lawyersRepo.listCasesRepresentedBy(lawyer.displayName);
    if (!mounted) return;
    final allCases = await _allCasesFuture;
    final byId = {for (final c in allCases) c.caseId: c};

    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('قضايا ${lawyer.displayName}'),
        content: SizedBox(
          width: 360,
          child: caseIds.isEmpty
              ? const Text('لا توجد قضايا مرتبطة بهذا المحامي بعد.')
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final caseId in caseIds)
                        ListTile(
                          leading: const Icon(AppIcons.gavelOutlined),
                          title: Text(
                            byId[caseId]?.subject ??
                                byId[caseId]?.externalCaseNumber ??
                                caseId,
                          ),
                          subtitle: byId[caseId] != null
                              ? Text('${caseDomainLabel(byId[caseId]!.domainCode, true)}، ${caseStatusLabel(byId[caseId]!.statusCode, true)}')
                              : null,
                          onTap: () {
                            Navigator.pop(d);
                            widget.onOpenCase(caseId);
                          },
                        ),
                    ],
                  ),
                ),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('دليل المحامين والوكلاء')),
      body: FutureBuilder<List<LawyerProfileRecord>>(
        future: _lawyersFuture,
        builder: (_, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final list = snap.data ?? const <LawyerProfileRecord>[];
          if (list.isEmpty) {
            return const Center(
              child: Text(
                'لا يوجد محامون مسجلون كمستخدمين في هذه الخزينة بعد.\n'
                'أضِف مستخدماً بدور "محامٍ" من الإعدادات ← المستخدمون والصلاحيات.',
                textAlign: TextAlign.center,
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              setState(() {
                _lawyersFuture = _lawyersRepo.listLawyers();
                _allCasesFuture = _caseRepo.listCases();
              });
            },
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: list.length,
              itemBuilder: (_, i) {
                final l = list[i];
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      child: Text(
                        l.displayName.isNotEmpty ? l.displayName[0] : '?',
                      ),
                    ),
                    title: Text(l.displayName),
                    subtitle: Text(
                      '${l.roleCode == 'vault_owner' ? 'صاحب الخزينة' : 'محامٍ'}'
                      '${l.isActive ? '' : ' • غير نشط'} • '
                      'القضايا الفعّالة: ${l.activeCasesCount}',
                    ),
                    trailing: const Icon(AppIcons.chevronRight),
                    onTap: () => _showCasesFor(l),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
