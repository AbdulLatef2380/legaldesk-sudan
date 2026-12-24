import '../navigation/domain/main_sections.dart';
import '../../templates/presentation/ready_templates_tab.dart';
import '../../../core/security/reauth_gate.dart';
import '../../../core/backup/auto_backup.dart';
import '../../../app/router.dart';
import '../../../core/appearance/appearance.dart';
import '../../settings/domain/settings_models.dart';
import '../../vault_tools/more_tools_screen.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import '../../document_editor/domain/draft_store.dart';
import '../../vault_tools/vault_tools.dart';
import '../../../core/security/session_guard.dart';
import '../../court_registry/data/court_case_filing_repository.dart';
import '../../court_registry/presentation/court_filing_screen.dart';
import 'screens/records_search_screen.dart';
import '../../../core/storage/saf_service.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import '../../../core/backup/backup.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../court_cases/detail/data/case_detail_repository.dart';
import '../../documents/data/document_classification_repository.dart';
import '../../documents/data/document_repository.dart';
import '../../court_cases/detail/presentation/case_detail_unified_screen.dart';
import '../../hearings/data/case_repository.dart';
import '../../court_registry/data/court_registry_repository.dart';
import '../../court_registry/data/judgments_repository.dart';
import '../../court_registry/data/court_operations_repository.dart';
import '../../court_registry/data/structured_hearing_minutes_repository.dart';
import '../../court_registry/presentation/hearing_minutes_screen.dart';
import '../../court_registry/presentation/notices_archive_screen.dart';
import '../../evidence/data/evidence_provenance_repository.dart';
import '../../judges/data/judge_docket_repository.dart';
import '../../judges/presentation/judge_docket_screen.dart';
import '../../document_editor/domain/document_ast.dart';
import '../../document_editor/presentation/unified_ocr_editor_screen.dart';
import '../../dashboard/data/home_dashboard_repository.dart';
import '../../dashboard/presentation/home_dashboard_screen.dart';
import '../../government_services/data/government_procedures_repository.dart';
import '../../legal_library/data/lessons_glossary_repository.dart';
import '../../legal_library/data/sudan_laws_repository.dart';
import '../../legal_library/presentation/sudan_legal_library_screen.dart';
import '../navigation/domain/navigation_models.dart';
import '../navigation/presentation/main_navigation_shell.dart';
import '../../settings/data/settings_repository.dart';
import '../../settings/presentation/settings_screen.dart';
import '../../settings/presentation/backup_restore_screen.dart';
import '../../settings/presentation/export_backup.dart';
import '../../documents/data/document_operations_repository.dart';
import '../../recycle_bin/presentation/recycle_bin_screen.dart';
import '../../authentication/users/data/vault_users_repository.dart';
import '../../authentication/users/presentation/users_permissions_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app.dart' show serviceProvider;
import 'screens/archive_trash_screen.dart';
import 'screens/documents_saf_screen.dart';
import 'screens/hearings_timeline_screen.dart';
import 'screens/reminders_screen.dart';
import 'vault_home_screen.dart';
import 'screens/courts_jurisdiction_screen.dart';
import '../../court_cases/courts_jurisdiction/data/courts_jurisdiction_repository.dart';
import '../../audit/audit_log_screen.dart';

/// شاشة بيئة المحكمة التجريبية (معزولة تماماً عن بيانات المحامي)
/// مدمجة داخل هيكل التنقل الرئيسي `MainNavigationShell`.
class CourtRegistryScreen extends StatefulWidget {
  const CourtRegistryScreen({
    super.key,
    required this.open,
    this.initialDestination,
  });
  final OpenVault open;
  final NavDestinationId? initialDestination;

  @override
  State<CourtRegistryScreen> createState() => _CourtRegistryScreenState();
}

class _CourtRegistryScreenState extends State<CourtRegistryScreen>
    with WidgetsBindingObserver {
  late final PermissionGuard _guard = widget.open.guard;
  late final HomeDashboardRepository _homeRepo =
      HomeDashboardRepository(widget.open.db);
  late final SettingsRepository _settingsRepo =
      SettingsRepository(widget.open.db, _guard);
  late final DocumentOperationsRepository _docOpsRepo =
      DocumentOperationsRepository(widget.open.db, _guard,
          session: widget.open.session);
  late final VaultUsersRepository _usersRepo =
      VaultUsersRepository(widget.open.db, _guard);
  late final CourtRegistryRepository _registryRepo =
      CourtRegistryRepository(widget.open.db, widget.open.session, _guard);
  late final JudgeDocketRepository _docketRepo =
      JudgeDocketRepository(widget.open.db, widget.open.session);
  late final CaseDetailRepository _detailRepo =
      CaseDetailRepository(widget.open.db);
  late final CaseRepository _caseRepo = CaseRepository(widget.open.db, _guard);
  late final EvidenceProvenanceRepository _evidenceRepo =
      EvidenceProvenanceRepository(widget.open.db, widget.open.session, _guard);
  late final JudgmentsRepository _judgmentsRepo =
      JudgmentsRepository(widget.open.db, widget.open.session, _guard);
  late final SudanLawsRepository _lawsRepo =
      SudanLawsRepository(widget.open.db, _guard);
  late final GovernmentProceduresRepository _govRepo =
      GovernmentProceduresRepository(widget.open.db, _guard);
  late final LessonsGlossaryRepository _lessonsRepo =
      LessonsGlossaryRepository(widget.open.db, _guard);

  late final StructuredHearingMinutesRepository _minutesRepo =
      StructuredHearingMinutesRepository(widget.open.db, widget.open.session, _guard);
  late final CourtOperationsRepository _courtOpsRepo =
      CourtOperationsRepository(widget.open.db, widget.open.session, _guard);

  bool _busy = false;

  late final SessionGuard _sessionGuard = SessionGuard(
    loadPolicy: () async {
      final s = await _settingsRepo.loadSettings();
      return (
        autoLockMinutes: s.autoLockMinutes,
        screenshotProtection: s.screenshotProtection,
      );
    },
    isBusy: () => _busy || MethodChannelSafService.busy,
    onLock: () {
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    },
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionGuard.start();
  }

  @override
  void dispose() {
    _sessionGuard.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (ReauthGate.lockEnabled &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) &&
        !MethodChannelSafService.busy &&
        !_busy &&
        mounted) {
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  Future<void> _backup() async {
    // كلمة مرور النسخ المحفوظة تغني عن طلبها كل مرة.
    final saved = await ProviderScope.containerOf(context, listen: false)
        .read(serviceProvider)
        .keys
        .read(AutoBackup.passwordKey(widget.open.session.id));
    if (!mounted) return;
    final p = saved ?? await askDialog(
      context,
      'كلمة مرور النسخة (8 أحرف على الأقل)',
      hide: true,
    );
    if (p == null) return;
    setState(() => _busy = true);
    String? msg;
    try {
      _guard.require(AppPermission.backupCreate);
      final o = widget.open;
      final res = await createBackup(o.session, o.db, p);
      final dir = await backupDir(o.session.dir.parent).create(recursive: true);
      final file = 'court-backup-${DateTime.now().millisecondsSinceEpoch}.ldb';
      await File('${dir.path}/$file').writeAsBytes(res.bytes, flush: true);
      await _settingsRepo.recordBackupEvent(
        fileName: file,
        sizeBytes: res.bytes.length,
        notes: 'نسخة سجل المحكمة التجريبي',
      );
      final exported = await exportBackupFile(File('${dir.path}/$file'));
      msg = 'حُفظت نسخة السجل التجريبي: $file. ${backupExportMessage(exported)}';
    } on AppError catch (e) {
      msg = e.messageAr;
    } catch (_) {
      msg = 'فشل إنشاء النسخة الاحتياطية';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && msg != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  void _openCaseDetail(String caseId, bool isArabic) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CaseDetailUnifiedScreen(
          repository: _detailRepo,
          caseId: caseId,
          initialArabic: isArabic,
          documentRepository: _guard.can(AppPermission.documentImport)
              ? DocumentRepository(widget.open.db, widget.open.session, _guard,
                  actorId: widget.open.userId)
              : null,
          documentLinks: _guard.can(AppPermission.documentImport)
              ? DocumentClassificationRepository(widget.open.db, _guard,
                  actorId: widget.open.userId)
              : null,
          evidenceRepository: _evidenceRepo,
          judgmentsRepository: _judgmentsRepo,
          canIssueJudgments: _guard.can(AppPermission.judgmentIssue),
          courtActions: (context, bundle) => [
            (
              label: 'محاضر الجلسات',
              icon: AppIcons.historyEduOutlined,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => HearingMinutesScreen(
                  repository: _minutesRepo,
                  guard: _guard,
                  caseId: caseId,
                  caseNumber: bundle.caseNumber ?? '',
                  hearings: bundle.hearings,
                ),
              )),
            ),
            (
              label: 'الإعلانات والأرشفة',
              icon: AppIcons.markEmailReadOutlined,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => NoticesArchiveScreen(
                  repository: _courtOpsRepo,
                  caseId: caseId,
                  canManageNotices: _guard.can(AppPermission.courtRegistryCreate) ||
                      _guard.can(AppPermission.judgmentIssue),
                  canArchive: _guard.can(AppPermission.judgmentIssue) ||
                      _guard.role == AppRole.archivist,
                ),
              )),
            ),
          ],
        ),
      ),
    );
  }

  /// نموذج تسجيل قيد قضية محلي تجريبي جديد — كانت خزينة سجل المحكمة
  /// بلا أي نقطة دخول لإنشاء قضية (`CourtRegistryRepository.registerLocalCase`
  /// لم يكن مستدعى من أي واجهة مستخدم إطلاقاً).
  Future<void> _registerNewCaseDialog(bool isArabic) async {
    String t(String ar, String en) => isArabic ? ar : en;
    final refCtrl = TextEditingController();
    final subjectCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    const domains = <(String, String)>[
      ('civil', 'مدنية'),
      ('criminal', 'جنائية'),
      ('personal_status', 'أحوال شخصية'),
      ('administrative', 'إدارية'),
      ('real_estate', 'عقارات'),
      ('other', 'أخرى'),
    ];
    var domain = domains.first.$1;

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (_, setModalState) => AlertDialog(
          title: Text(t('قيد قضية جديدة (تجريبي)', 'New local case registration')),
          content: SingleChildScrollView(
            child: Column(spacing: 12, 
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: refCtrl,
                  decoration: InputDecoration(
                    labelText: t('رقم القيد المحلي التجريبي', 'Local registry ref.'),
                  ),
                ),
                DropdownButtonFormField<String>(icon: const Icon(AppIcons.expandMore), 
                  value: domain,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: t('النوع / الاختصاص', 'Domain')),
                  items: [
                    for (final e in domains)
                      DropdownMenuItem(value: e.$1, child: Text(e.$2)),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => domain = v);
                  },
                ),
                TextField(
                  controller: subjectCtrl,
                  decoration: InputDecoration(labelText: t('الموضوع (اختياري)', 'Subject')),
                ),
                TextField(
                  controller: notesCtrl,
                  decoration: InputDecoration(labelText: t('ملاحظات (اختياري)', 'Notes')),
                  maxLines: 2,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('تسجيل', 'Register'))),
          ],
        ),
      ),
    );

    if (ok != true) {
      refCtrl.dispose();
      subjectCtrl.dispose();
      notesCtrl.dispose();
      return;
    }

    setState(() => _busy = true);
    String? msg;
    String? newCaseId;
    try {
      newCaseId = await _registryRepo.registerLocalCase(
        localRegistryRef: refCtrl.text,
        domainCode: domain,
        subject: subjectCtrl.text.trim().isEmpty ? null : subjectCtrl.text.trim(),
        notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
      );
      msg = t('تم تسجيل القيد التجريبي.', 'Case registered.');
    } on AppError catch (e) {
      msg = e.messageAr;
    } catch (_) {
      msg = t('فشل تسجيل القيد.', 'Failed to register case.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    refCtrl.dispose();
    subjectCtrl.dispose();
    notesCtrl.dispose();
    if (!mounted) return;
    if (msg != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
    if (newCaseId != null) {
      _openCaseDetail(newCaseId, isArabic);
    }
  }

  void _openTemplate(String title, DocumentAst ast) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UnifiedOcrEditorScreen(
          guard: widget.open.guard,
          onSaveToVault: saveDraftToVault(widget.open),
          open: widget.open,
          draftStore: VaultDraftStore(widget.open.session, widget.open.userId),
          initialDocumentTitle: title,
          initialAst: ast,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: MainNavigationShell(
        extraPanes: [
          ShellPane(
            id: 'templates',
            section: MainSection.library,
            labelAr: 'القوالب',
            labelEn: 'Templates',
            requires: NavDestinationId.legalLibrary,
            builder: (_, __) => ReadyTemplatesTab(onOpen: _openTemplate),
          ),
        ],
        appBarActions: [
          if (_guard.can(AppPermission.caseManage) ||
              _guard.can(AppPermission.documentImport))
            searchButton(context, widget.open),
          IconButton(
            tooltip: 'أدوات إضافية',
            icon: const Icon(AppIcons.listAltOutlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => MoreToolsScreen(open: widget.open))),
          ),
          changePinButton(context, widget.open),
        ],
        vaultName: '${widget.open.meta.name} (تجريبي)',
        vaultType: widget.open.meta.type,
        guard: _guard,
        initialDestination: widget.initialDestination ??
            parseNavDestination(appAppearance.value?.defaultHomeSection),
        initialArabic: appAppearance.value?.language != AppLanguage.english,
        onLockVault: () => Navigator.of(context).popUntil((r) => r.isFirst),
        destinationBuilder: (context, destination, isArabic, navigateTo) {
          switch (destination) {
            case NavDestinationId.dashboard:
              return HomeDashboardScreen(
                repository: _homeRepo,
                initialArabic: isArabic,
                onShortcutSelected: (s) =>
                    navigateTo(RoleBasedNavigationResolver.mapShortcut(s)),
              );
            case NavDestinationId.cases:
              return Stack(
                children: [
                  JudgeDocketScreen(
                    repository: _docketRepo,
                    guard: _guard,
                    onOpenCase: (caseId) => _openCaseDetail(caseId, isArabic),
                  ),
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: FloatingActionButton.extended(
                      heroTag: 'court_tools',
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => CourtFilingScreen(
                          filing: CourtCaseFilingRepository(
                              widget.open.db, widget.open.session, _guard),
                          operations: _courtOpsRepo,
                          loadDocuments: () async => [
                            for (final d in await DocumentRepository(
                                    widget.open.db, widget.open.session, _guard)
                                .list())
                              (d.documentId, d.originalName),
                          ],
                          canRegister: _guard.can(AppPermission.courtRegistryCreate),
                          loadCourts: () async => [
                            for (final c in await CourtsJurisdictionRepository(
                                    widget.open.db, _guard)
                                .listCourts())
                              (c.courtId, c.name),
                          ],
                          onOpenCourts: _guard.can(AppPermission.courtRegistryCreate) ||
                                  _guard.can(AppPermission.caseManage)
                              ? () => Navigator.of(context).push(MaterialPageRoute(
                                    builder: (_) =>
                                        CourtsJurisdictionScreen(open: widget.open),
                                  ))
                              : null,
                          onOpenAudit: _guard.role == AppRole.vaultOwner ||
                                  _guard.role == AppRole.judge
                              ? () => Navigator.of(context).push(MaterialPageRoute(
                                    builder: (_) => AuditLogScreen(db: widget.open.db),
                                  ))
                              : null,
                          onSearch: () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => RecordsSearchScreen(
                              open: widget.open,
                              includeClients: false,
                              onOpenCase: (id) => _openCaseDetail(id, isArabic),
                            ),
                          )),
                        ),
                      )),
                      icon: const Icon(AppIcons.inventory2Outlined),
                      label: const Text('القيد والإحصاءات'),
                    ),
                  ),
                  if (_guard.can(AppPermission.courtRegistryCreate))
                    Positioned(
                      left: 16,
                      bottom: 16,
                      child: FloatingActionButton.extended(
                        heroTag: 'register_local_case',
                        onPressed: _busy ? null : () => _registerNewCaseDialog(isArabic),
                        icon: const Icon(AppIcons.add),
                        label: Text(
                          isArabic ? 'قيد قضية جديدة' : 'New case',
                        ),
                      ),
                    ),
                ],
              );
            case NavDestinationId.hearings:
              return HearingsTimelineScreen(open: widget.open);
            case NavDestinationId.documents:
              return DocumentsSafScreen(open: widget.open);
            case NavDestinationId.reminders:
              return RemindersScreen(open: widget.open);
            case NavDestinationId.ocr:
              // الاستخراج يبدأ من مستند: من قائمته «استخراج النص (OCR)».
              return DocumentsSafScreen(open: widget.open);
            case NavDestinationId.editor:
              return UnifiedOcrEditorScreen(
                guard: widget.open.guard,
                onSaveToVault: saveDraftToVault(widget.open),
                open: widget.open,
 draftStore: VaultDraftStore(widget.open.session, widget.open.userId),
                initialDocumentTitle:
                    isArabic ? 'مسودة محضر/حكم تجريبي' : 'Draft Minute / Order',
                initialAst: DocumentAst(
                  title: isArabic ? 'مسودة محضر/حكم تجريبي' : 'Draft',
                  blocks: const [],
                ),
              );
            case NavDestinationId.archive:
              return ArchiveTrashScreen(open: widget.open);
            case NavDestinationId.trash:
              return RecycleBinScreen(
                repository: _docOpsRepo,
                guard: _guard,
                initialArabic: isArabic,
              );
            case NavDestinationId.settings:
              return SettingsScreen(
                repository: _settingsRepo,
                guard: _guard,
                securityTiles: securityToolTiles(context, widget.open),
                dataTiles: dataToolTiles(context, widget.open),
                aboutTiles: aboutToolTiles(context),
                backupTiles: autoBackupTiles(context, widget.open),
                onCreateBackup: _backup,
                onOpenUsersPermissions: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => UsersPermissionsScreen(
                        repository: _usersRepo,
                        guard: _guard,
                        initialArabic: isArabic,
                      ),
                    ),
                  );
                },
                onOpenBackupRestore: () {
                  final svc = ProviderScope.containerOf(context).read(serviceProvider);
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => BackupRestoreScreen(
                        session: widget.open.session,
                        db: widget.open.db,
                        service: svc,
                        settingsRepository: _settingsRepo,
                        guard: _guard,
                        backupDirectory: backupDir(widget.open.session.dir.parent),
                        initialArabic: isArabic,
                      ),
                    ),
                  );
                },
              );
            case NavDestinationId.clients:
            case NavDestinationId.matters:
              // عزل صارم: لا تُعرض بيانات المكتب داخل سجل المحكمة.
              return Center(
                child: Text(
                  isArabic
                      ? 'هذا القسم غير متاح داخل خزينة سجل المحكمة.'
                      : 'This section is not available in Court Registry vault.',
                ),
              );
            case NavDestinationId.legalLibrary:
              return SudanLegalLibraryScreen(
                lawsRepository: _lawsRepo,
                proceduresRepository: _govRepo,
                lessonsGlossaryRepository: _lessonsRepo,
                initialArabic: isArabic,
                canSeedCatalog: _guard.role == AppRole.vaultOwner ||
                    _guard.role == AppRole.judge,
              );
          }
        },
      ),
    );
  }
}
