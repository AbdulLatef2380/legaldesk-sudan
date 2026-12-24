import '../../../core/design/app_expansion_tile.dart';
import '../../library/library_screen.dart';
import '../../../core/security/reauth_gate.dart';
import '../../../core/backup/auto_backup.dart';
import '../../../app/router.dart';
import '../../../core/appearance/appearance.dart';
import '../../settings/domain/settings_models.dart';
import '../../vault_tools/more_tools_screen.dart';
import 'package:legaldesk/features/court_cases/case_labels.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/widgets/area_icon.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import '../../document_editor/domain/draft_store.dart';
import '../../vault_tools/categories.dart';
import '../../vault_tools/vault_tools.dart';
import '../../../core/security/session_guard.dart';
import 'screens/records_search_screen.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import '../../../core/backup/backup.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/storage/saf_service.dart';
import '../../../core/storage/vault.dart';
import '../../court_cases/detail/data/case_detail_repository.dart';
import '../../documents/data/document_classification_repository.dart';
import '../../documents/data/document_repository.dart';
import '../../audit/audit_log_screen.dart';
import '../../reports/presentation/csv_export_screen.dart';
import '../../court_cases/detail/presentation/case_detail_unified_screen.dart';
import '../../court_cases/intake/data/case_intake_repository.dart';
import '../../court_cases/intake/presentation/add_case_dynamic_screen.dart';
import '../../hearings/data/case_repository.dart';
import '../../hearings/data/reminder_repository.dart';
import '../../../core/notifications/alarm_service.dart';
import '../../hearings/domain/models.dart';
import '../../document_editor/domain/document_ast.dart';
import '../../document_editor/presentation/unified_ocr_editor_screen.dart';
import '../../dashboard/data/home_dashboard_repository.dart';
import '../../dashboard/presentation/workspace_screen.dart';
import '../navigation/domain/main_sections.dart';
import '../../../core/widgets/pane_app_bar.dart';
import 'screens/tasks_screen.dart';
import '../../government_services/data/government_procedures_repository.dart';
import '../../legal_library/data/library_files_repository.dart';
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
import 'screens/administrative_cases_screen.dart';
import 'screens/case_parties_screen.dart';
import 'screens/civil_cases_screen.dart';
import 'screens/courts_jurisdiction_screen.dart';
import 'screens/criminal_cases_screen.dart';
import 'screens/legal_drafts_editor_screen.dart';
import 'screens/personal_status_screen.dart';
import 'screens/real_estate_screen.dart';
import '../../dashboard/presentation/customizable_dashboard_screen.dart';
import 'screens/archive_trash_screen.dart';
import 'screens/clients_management_screen.dart';
import 'screens/documents_saf_screen.dart';
import 'screens/fees_expenses_screen.dart';
import 'screens/hearings_timeline_screen.dart';
import 'screens/lawyers_directory_screen.dart';
import 'screens/matters_workflow_screen.dart';
import 'screens/reminders_screen.dart';

class OpenVault {
  OpenVault({
    required this.meta,
    required this.session,
    required this.db,
    required this.guard,
    required this.userId,
  });

  final VaultMeta meta;
  final VaultSession session;
  final VaultDb db;
  /// صلاحيات المستخدم المختار (الدور + الصلاحيات المفوضة).
  final PermissionGuard guard;
  final String userId;

  AppRole get role => guard.role;
}

Directory backupDir(Directory vaults) =>
    Directory('${vaults.parent.path}/backups');

Future<String?> askDialog(
  BuildContext context,
  String title, {
  bool hide = false,
}) {
  var value = '';
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(
        obscureText: hide,
        enableSuggestions: !hide,
        autocorrect: !hide,
        onChanged: (x) => value = x,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(d),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(d, value),
          child: const Text('موافق'),
        ),
      ],
    ),
  );
}

/// شاشة خزينة مكتب المحاماة المدمجة بالكامل داخل هيكل التنقل الرئيسي `MainNavigationShell`.
class VaultHomeScreen extends StatefulWidget {
  const VaultHomeScreen({
    super.key,
    required this.open,
    this.initialDestination,
  });
  final OpenVault open;
  final NavDestinationId? initialDestination;

  @override
  State<VaultHomeScreen> createState() => _VaultHomeScreenState();
}

class _VaultHomeScreenState extends State<VaultHomeScreen>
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
  late final CaseRepository _caseRepo = CaseRepository(widget.open.db, _guard);
  late final CaseIntakeRepository _intakeRepo =
      CaseIntakeRepository(widget.open.db, _guard);
  late final CaseDetailRepository _detailRepo =
      CaseDetailRepository(widget.open.db);
  late final SudanLawsRepository _lawsRepo =
      SudanLawsRepository(widget.open.db, _guard);
  late final GovernmentProceduresRepository _govRepo =
      GovernmentProceduresRepository(widget.open.db, _guard);
  late final LessonsGlossaryRepository _lessonsRepo =
      LessonsGlossaryRepository(widget.open.db, _guard);

  late final LibraryFilesRepository _libraryFiles =
      LibraryFilesRepository(widget.open.db, widget.open.session, _guard);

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

  Future<void> _createBackup() async {
    // كلمة مرور النسخ المحفوظة تغني عن طلبها كل مرة.
    final saved = await ProviderScope.containerOf(context, listen: false)
        .read(serviceProvider)
        .keys
        .read(AutoBackup.passwordKey(widget.open.session.id));
    if (!mounted) return;
    final p = saved ?? await askDialog(
      context,
      'كلمة مرور النسخة الاحتياطية (8 أحرف على الأقل)',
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
      final file = 'vault-backup-${DateTime.now().millisecondsSinceEpoch}.ldb';
      await File('${dir.path}/$file').writeAsBytes(res.bytes, flush: true);
      await _settingsRepo.recordBackupEvent(
        fileName: file,
        sizeBytes: res.bytes.length,
        notes: 'نسخة مشفرة محلية',
      );
      final exported = await exportBackupFile(File('${dir.path}/$file'));
      msg = 'تم حفظ النسخة الاحتياطية: $file. ${backupExportMessage(exported)}';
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

  Future<void> _openCaseDetail(String caseId, bool isArabic) {
    return Navigator.of(context).push<void>(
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
        ),
      ),
    );
  }

  /// يسجل تذكيرات القضية الجديدة لدى Android فوراً دون انتظار فتح الخزينة.
  Future<void> _scheduleDueReminders() async {
    try {
      await ReminderRepository(widget.open.db, const MethodChannelAlarmService(),
              guard: _guard)
          .rescheduleAll();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('حُفظت القضية لكن تعذرت جدولة التنبيه؛ سيعاد عند فتح الخزينة.')));
    }
  }

  Future<void> _openNewCaseForm(bool isArabic) async {
    final matters =
        await widget.open.db.customSelect("SELECT id, title FROM matters WHERE ${widget.open.db.matterScope('matters')} ORDER BY id DESC").get();
    if (!mounted) return;
    int? matterId;
    if (matters.isNotEmpty) {
      // 0 = بلا ملف؛ null = أُغلق الحوار.
      final choice = await showDialog<int>(
        context: context,
        builder: (d) => SimpleDialog(title: const Text('الملف القانوني'), children: [
          SimpleDialogOption(
              onPressed: () => Navigator.pop(d, 0), child: const Text('بدون ملف')),
          for (final m in matters)
            SimpleDialogOption(
                onPressed: () => Navigator.pop(d, m.read<int>('id')),
                child: Text(m.read<String>('title'))),
        ]),
      );
      if (choice == null || !mounted) return;
      if (choice != 0) matterId = choice;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AddCaseDynamicScreen(
          repository: _intakeRepo,
          initialArabic: isArabic,
          initialMatterId: matterId,
          loadDocuments: _guard.can(AppPermission.documentImport)
              ? () async => [
                    for (final d in await DocumentRepository(
                            widget.open.db, widget.open.session, _guard)
                        .list())
                      (d.documentId, d.originalName),
                  ]
              : null,
          onCaseCreated: (caseId) async {
            await _scheduleDueReminders();
            await _setCaseCategory(caseId);
            if (!mounted) return;
            Navigator.of(context).pop();
            _openCaseDetail(caseId, isArabic);
          },
        ),
      ),
    );
  }

  late final CategoriesRepository _categoriesRepo =
      CategoriesRepository(widget.open.db, _guard);

  Future<void> _setCaseCategory(String caseId) async {
    final id = await pickCategory(context, _categoriesRepo);
    if (id != null) await _categoriesRepo.assignToCase(caseId, id);
  }

  void _openCaseTools(bool ar) {
    final o = widget.open;
    String t(String a, String e) => ar ? a : e;
    final search = (
      t('بحث القضايا والعملاء', 'Search cases and clients'),
      AppIcons.search,
      () => RecordsSearchScreen(
          open: o, onOpenCase: (id) => _openCaseDetail(id, ar)),
    );
    final types = <(String, IconData, Widget Function())>[
      (t('جنائية', 'Criminal'), AppIcons.folderOpen, () => CriminalCasesScreen(open: o)),
      (t('مدنية', 'Civil'), AppIcons.handshakeOutlined, () => CivilCasesScreen(open: o)),
      (t('أحوال شخصية', 'Personal status'), AppIcons.familyRestroom, () => PersonalStatusScreen(open: o)),
      (t('إدارية', 'Administrative'), AppIcons.accountBalance, () => AdministrativeCasesScreen(open: o)),
      (t('عقارات', 'Real estate'), AppIcons.homeWorkOutlined, () => RealEstateScreen(open: o)),
    ];
    final groups = <(String, List<(String, Widget Function())>)>[
      (
        t('الأشخاص والاختصاص', 'People and courts'),
        [
          (t('الأطراف', 'Parties'), () => CasePartiesScreen(open: o)),
          (t('المحامون', 'Lawyers'), () => LawyersDirectoryScreen(
                open: o,
                onOpenCase: (id) => _openCaseDetail(id, ar),
              )),
          (t('الاختصاص', 'Jurisdiction'), () => CourtsJurisdictionScreen(open: o)),
        ],
      ),
      (
        t('العمل اليومي', 'Daily work'),
        [
          (t('المسودات', 'Drafts'), () => _templates()),
          (t('الأتعاب والمصروفات', 'Fees & Expenses'), () => FeesExpensesScreen(open: o)),
          (t('لوحة مخصصة', 'Dashboard'), () => CustomizableDashboardScreen(open: o)),
        ],
      ),
      (
        t('التقارير والمزيد', 'Reports and more'),
        [
          (t('تصدير ملخص التقارير وفهرس الأرشيف', 'CSV export'), () => CsvExportScreen(open: o)),
          (t('سجل التدقيق', 'Audit log'), () => AuditLogScreen(db: o.db)),
          (t('أدوات إضافية', 'More tools'), () => MoreToolsScreen(open: o)),
        ],
      ),
    ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) {
        void open(Widget Function() build) {
          Navigator.pop(sheet);
          Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => build()));
        }

        return Directionality(
          textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
          child: SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(16),
              children: [
                OutlinedButton.icon(
                  onPressed: () => open(search.$3),
                  icon: Icon(search.$2),
                  label: Text(search.$1),
                ),
                const SizedBox(height: 16),
                Text(t('أنواع القضايا', 'Case types'),
                    style: Theme.of(sheet).textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (label, icon, build) in types)
                      ActionChip(
                        avatar: Icon(icon),
                        label: Text(label),
                        onPressed: () => open(build),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                // الأدوات مطوية في ثلاث مجموعات بدل قائمة طويلة.
                for (final (title, entries) in groups)
                  AppExpansionTile(
                    title: Text(title),
                    children: [
                      for (final (label, build) in entries)
                        ListTile(
                          title: Text(label),
                          trailing: const Icon(AppIcons.chevronRight),
                          onTap: () => open(build),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// ما ينتظر التنفيذ عند فتح الشاشة التالية، من قائمة «إنشاء».
  DocumentsAction? _pendingDocumentsAction;
  NavDestinationId? _pendingCreate;

  bool _takeCreate(NavDestinationId id) {
    if (_pendingCreate != id) return false;
    _pendingCreate = null;
    return true;
  }

  Widget _editor(bool isArabic) {
    final title = isArabic ? 'مسودة قانونية جديدة' : 'New Legal Draft';
    return UnifiedOcrEditorScreen(
      guard: widget.open.guard,
      onSaveToVault: saveDraftToVault(widget.open),
      open: widget.open,
      draftStore: VaultDraftStore(widget.open.session, widget.open.userId),
      initialDocumentTitle: title,
      initialAst: DocumentAst(title: title, blocks: const []),
    );
  }

  bool _canOpen(NavDestinationId id) => RoleBasedNavigationResolver.canAccess(
        id,
        guard: _guard,
        vaultType: widget.open.meta.type,
      );

  List<CreateAction> _createActions() {
    final isArabic = appAppearance.value?.language != AppLanguage.english;
    Future<NavDestinationId?> open(NavDestinationId id) async {
      _pendingCreate = id;
      return id;
    }

    return [
      if (_canOpen(NavDestinationId.cases) && _guard.can(AppPermission.caseManage))
        CreateAction(
          labelAr: 'قضية جديدة',
          labelEn: 'New case',
          icon: AppIcons.folderOpen,
          sections: const {MainSection.cases},
          run: () async {
            await _openNewCaseForm(isArabic);
            return null;
          },
        ),
      if (_guard.can(AppPermission.documentImport))
        CreateAction(
          labelAr: 'مستند',
          labelEn: 'Document',
          icon: AppIcons.noteAddOutlined,
          sections: const {MainSection.documents, MainSection.library},
          run: () async {
            _pendingDocumentsAction = DocumentsAction.add;
            return NavDestinationId.documents;
          },
        ),
      if (_canOpen(NavDestinationId.editor))
        CreateAction(
          labelAr: 'مذكرة',
          labelEn: 'Memo',
          icon: AppIcons.editDocument,
          sections: const {MainSection.documents},
          run: () async {
            await Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => _editor(isArabic)));
            return null;
          },
        ),
      if (_canOpen(NavDestinationId.hearings) && _guard.can(AppPermission.caseManage))
        CreateAction(
          labelAr: 'جلسة',
          labelEn: 'Hearing',
          icon: AppIcons.eventAvailable,
          sections: const {MainSection.cases},
          run: () => open(NavDestinationId.hearings),
        ),
      if (_guard.can(AppPermission.documentImport))
        CreateAction(
          labelAr: 'مسح ورقة',
          labelEn: 'Scan paper',
          icon: AppIcons.documentScannerOutlined,
          sections: const {MainSection.documents},
          run: () async {
            _pendingDocumentsAction = DocumentsAction.scan;
            return NavDestinationId.documents;
          },
        ),
      // إضافات تخص التبويب المعروض.
      if (_canOpen(NavDestinationId.clients) && _guard.can(AppPermission.clientCreate))
        CreateAction(
          labelAr: 'عميل جديد',
          labelEn: 'New client',
          icon: AppIcons.personAddAlt1,
          paneId: NavDestinationId.clients.code,
          run: () => open(NavDestinationId.clients),
        ),
      if (_canOpen(NavDestinationId.matters) && _guard.can(AppPermission.matterCreate))
        CreateAction(
          labelAr: 'ملف قانوني داخلي',
          labelEn: 'Internal matter file',
          icon: AppIcons.createNewFolderOutlined,
          paneId: NavDestinationId.matters.code,
          run: () => open(NavDestinationId.matters),
        ),
    ];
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

  /// النماذج الجاهزة للجميع، وتحرير المسودات لمن يدير القضايا.
  Widget _templates() => LegalDraftsEditorScreen(
        open: widget.open,
        canDraft: _guard.can(AppPermission.caseManage),
        onOpenTemplate: _openTemplate,
      );

  List<ShellPane> _libraryPanes() => [
        ShellPane(
            id: 'templates',
            section: MainSection.library,
            labelAr: 'القوالب',
            labelEn: 'Templates',
            requires: NavDestinationId.legalLibrary,
            builder: (_, __) => _templates(),
          ),
        for (final (id, ar, en, kind) in const [
          ('my_templates', 'قوالبي القانونية', 'My templates', LibraryKind.templates),
          ('my_documents', 'مستنداتي', 'My documents', LibraryKind.documents),
          ('images', 'الصور والعناصر', 'Images', LibraryKind.images),
          ('signatures', 'التواقيع والأختام', 'Signatures', LibraryKind.signatures),
          ('papers', 'الأوراق والخلفيات', 'Papers', LibraryKind.papers),
          ('scans', 'المسوح الضوئية', 'Scans', LibraryKind.scans),
        ])
          ShellPane(
            id: id,
            section: MainSection.library,
            labelAr: ar,
            labelEn: en,
            requires: kind == LibraryKind.templates
                ? NavDestinationId.legalLibrary
                : NavDestinationId.documents,
            builder: (_, __) => LibraryScreen(
                key: ValueKey(id),
                open: widget.open,
                kind: kind,
                onOpenTemplate:
                    _guard.can(AppPermission.caseManage) ? _openTemplate : null),
          ),
      ];

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: MainNavigationShell(
        createActions: _createActions(),
        extraPanes: _libraryPanes(),
        paneAction: (pane, isArabic) => pane == NavDestinationId.cases.code &&
                _guard.can(AppPermission.caseManage)
            ? IconButton(
                tooltip: isArabic ? 'أنواع القضايا والأدوات' : 'Case types and tools',
                icon: const Icon(AppIcons.tune),
                onPressed: () => _openCaseTools(isArabic),
              )
            : null,
        appBarActions: [
          if (_guard.can(AppPermission.caseManage) ||
              _guard.can(AppPermission.documentImport))
            searchButton(context, widget.open),
          changePinButton(context, widget.open),
        ],
        vaultName: widget.open.meta.name,
        vaultType: widget.open.meta.type,
        guard: _guard,
        initialDestination: widget.initialDestination ??
            parseNavDestination(appAppearance.value?.defaultHomeSection),
        initialArabic: appAppearance.value?.language != AppLanguage.english,
        onLockVault: () => Navigator.of(context).popUntil((r) => r.isFirst),
        destinationBuilder: (context, destination, isArabic, navigateTo) {
          switch (destination) {
            case NavDestinationId.dashboard:
              return WorkspaceScreen(
                repository: _homeRepo,
                isArabic: isArabic,
                showCases: _canOpen(NavDestinationId.cases),
                onOpenCase: (id) => _openCaseDetail(id, isArabic),
                onOpenReminders: () => navigateTo(NavDestinationId.reminders),
                onOpenDocuments: () => navigateTo(NavDestinationId.documents),
                onOpenTasks: _guard.can(AppPermission.taskManage)
                    ? () => Navigator.of(context).push<void>(MaterialPageRoute(
                        builder: (_) => TasksScreen(open: widget.open)))
                    : null,
              );
            case NavDestinationId.clients:
              return ClientsManagementScreen(
                  open: widget.open,
                  createOnOpen: _takeCreate(NavDestinationId.clients));
            case NavDestinationId.matters:
              return MattersWorkflowScreen(
                  open: widget.open,
                  createOnOpen: _takeCreate(NavDestinationId.matters));
            case NavDestinationId.cases:
              return _CasesDirectoryView(
                caseRepo: _caseRepo,
                isArabic: isArabic,
                canCreate: _guard.can(AppPermission.caseManage),
                onAddCase: () => _openNewCaseForm(isArabic),
                onOpenCase: (id) => _openCaseDetail(id, isArabic),
                categories: _categoriesRepo,
                onSetCategory: _setCaseCategory,
              );
            case NavDestinationId.hearings:
              return HearingsTimelineScreen(
                  open: widget.open,
                  createOnOpen: _takeCreate(NavDestinationId.hearings));
            case NavDestinationId.documents:
              final action = _pendingDocumentsAction;
              _pendingDocumentsAction = null;
              return DocumentsSafScreen(open: widget.open, initialAction: action);
            case NavDestinationId.reminders:
              return RemindersScreen(open: widget.open);
            case NavDestinationId.ocr:
              // الاستخراج يبدأ من مستند: من قائمته «استخراج النص (OCR)».
              return DocumentsSafScreen(open: widget.open);
            case NavDestinationId.editor:
              return _editor(isArabic);
            case NavDestinationId.legalLibrary:
              return SudanLegalLibraryScreen(
                lawsRepository: _lawsRepo,
                proceduresRepository: _govRepo,
                lessonsGlossaryRepository: _lessonsRepo,
                filesRepository: _libraryFiles,
                initialArabic: isArabic,
                canSeedCatalog: _guard.can(AppPermission.caseManage) ||
                    _guard.role == AppRole.vaultOwner,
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
                onCreateBackup: _createBackup,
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
          }
        },
      ),
    );
  }
}

class _CasesDirectoryView extends StatefulWidget {
  const _CasesDirectoryView({
    required this.caseRepo,
    required this.isArabic,
    required this.canCreate,
    required this.onAddCase,
    required this.onOpenCase,
    required this.categories,
    required this.onSetCategory,
  });

  final CategoriesRepository categories;
  final Future<void> Function(String caseId) onSetCategory;

  final CaseRepository caseRepo;
  final bool isArabic;
  final bool canCreate;
  final VoidCallback onAddCase;
  final void Function(String caseId) onOpenCase;

  @override
  State<_CasesDirectoryView> createState() => _CasesDirectoryViewState();
}

class _CasesDirectoryViewState extends State<_CasesDirectoryView> {
  late Future<List<CourtCaseRecord>> _future = widget.caseRepo.listCases();
  Map<String, String> _names = const {};

  @override
  void initState() {
    super.initState();
    _loadNames();
  }

  Future<void> _loadNames() async {
    final names = await widget.categories.namesByCase();
    if (mounted) setState(() => _names = names);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: widget.canCreate && !ShellScope.createProvided(context)
          ? FloatingActionButton.extended(
              onPressed: widget.onAddCase,
              icon: const Icon(AppIcons.add),
              label: Text(widget.isArabic ? 'إضافة قضية' : 'New Case'),
            )
          : null,
      body: FutureBuilder<List<CourtCaseRecord>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final cases = snap.data ?? const [];
          if (cases.isEmpty) {
            return EmptyState(
              art: Art.caseFile,
              title: widget.isArabic
                  ? 'لا توجد قضايا مسجلة بعد.'
                  : 'No cases recorded yet.',
              hint: widget.canCreate
                  ? (widget.isArabic
                      ? 'أضف أول قضية من زر «إنشاء».'
                      : 'Add your first case with “Create”.')
                  : null,
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              setState(() {
 _future = widget.caseRepo.listCases();
 });
            },
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: cases.length,
              itemBuilder: (_, i) {
                final c = cases[i];
                final status = caseStatusLabel(c.statusCode, widget.isArabic);
                return SpineCard(
                  area: c.statusCode == 'in_hearing'
                      ? Area.urgent
                      : (c.statusCode == 'closed' || c.statusCode == 'archived'
                          ? Area.system
                          : Area.work),
                  child: ListTile(
                    title: Text(c.subject ?? c.externalCaseNumber ?? c.caseId),
                    subtitle: Text([
                      caseDomainLabel(c.domainCode, widget.isArabic),
                      status,
                      if (_names[c.caseId] != null) _names[c.caseId]!,
                    ].join(widget.isArabic ? '، ' : ', ')),
                    onLongPress: widget.canCreate
                        ? () async {
                            await widget.onSetCategory(c.caseId);
                            await _loadNames();
                          }
                        : null,
                    trailing: const Icon(AppIcons.chevronRight),
                    onTap: () => widget.onOpenCase(c.caseId),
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
