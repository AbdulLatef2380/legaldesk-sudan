import 'package:legaldesk/core/design/tokens.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../../core/storage/vault.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/area_icon.dart';
import '../../../../core/widgets/pane_app_bar.dart';
import '../../../../core/widgets/theme_toggle.dart';
import '../domain/main_sections.dart';
import '../domain/navigation_models.dart';
import 'destination_style.dart';

/// تبويب إضافي داخل قسم لا يقابله [NavDestinationId] مستقل (القوالب، الصور...).
class ShellPane {
  const ShellPane({
    required this.id,
    required this.section,
    required this.labelAr,
    required this.labelEn,
    required this.requires,
    required this.builder,
  });

  final String id;
  final MainSection section;
  final String labelAr;
  final String labelEn;

  /// يظهر التبويب فقط لمن يملك الوصول إلى هذه الوجهة.
  final NavDestinationId requires;
  final Widget Function(BuildContext context, bool isArabic) builder;
}

/// إجراء في قائمة «إنشاء».
class CreateAction {
  const CreateAction({
    required this.labelAr,
    required this.labelEn,
    required this.icon,
    required this.run,
    this.sections = const {},
    this.paneId,
  });

  final String labelAr;
  final String labelEn;
  final IconData icon;

  /// الأقسام التي يتصدر فيها الإجراء القائمة.
  final Set<MainSection> sections;

  /// إن حُدد، لا يظهر الإجراء إلا داخل هذا التبويب.
  final String? paneId;

  /// ينفذ الإجراء ويعيد الوجهة التي ينبغي الانتقال إليها، أو null للبقاء.
  final Future<NavDestinationId?> Function() run;
}

/// هيكل التنقل الرئيسي: أربع وجهات (مساحة العمل، القضايا، المستندات، المكتبة)
/// وزر «إنشاء» سياقي. الهاتف: شريط سفلي، التابلت: Rail، الشاشة العريضة: Sidebar.
/// كل قسم وتبويب يُرشَّح حسب الدور والصلاحيات ونوع الخزينة.
class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({
    super.key,
    required this.vaultName,
    required this.vaultType,
    required this.guard,
    required this.destinationBuilder,
    this.initialDestination,
    this.initialArabic = true,
    this.onLockVault,
    this.appBarActions = const [],
    this.extraPanes = const [],
    this.createActions = const [],
    this.paneAction,
  });

  final List<Widget> appBarActions;
  final List<ShellPane> extraPanes;
  final List<CreateAction> createActions;

  /// زر اختياري يخص التبويب المعروض، يثبت في نهاية صف التبويبات.
  final Widget? Function(String paneId, bool isArabic)? paneAction;
  final String vaultName;
  final VaultType vaultType;
  final PermissionGuard guard;
  final Widget Function(
    BuildContext context,
    NavDestinationId destination,
    bool isArabic,
    void Function(NavDestinationId target) navigateTo,
  ) destinationBuilder;
  final NavDestinationId? initialDestination;
  final bool initialArabic;
  final VoidCallback? onLockVault;

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell> {
  late bool _isArabic = widget.initialArabic;

  /// معرف التبويب المعروض: رمز الوجهة أو معرف [ShellPane].
  late String _selected = _safeInitial(widget.initialDestination).code;

  /// يزداد بعد كل إنشاء ليعاد تحميل الشاشة المعروضة.
  int _epoch = 0;

  final _scaffoldKey = GlobalKey<ScaffoldState>();

  bool _can(NavDestinationId id) => RoleBasedNavigationResolver.canAccess(
        id,
        guard: widget.guard,
        vaultType: widget.vaultType,
      );

  NavDestinationId _safeInitial(NavDestinationId? requested) {
    // استخراج النص يبدأ من مستند.
    if (requested == NavDestinationId.ocr) requested = NavDestinationId.documents;
    if (requested != null && _can(requested)) return requested;
    return RoleBasedNavigationResolver.defaultDestination(
      guard: widget.guard,
      vaultType: widget.vaultType,
    );
  }

  List<String> _panesOf(MainSection section) => [
        for (final id in kSectionDestinations[section]!)
          if (_can(id)) id.code,
        for (final p in widget.extraPanes)
          if (p.section == section && _can(p.requires)) p.id,
      ];

  List<MainSection> get _sections => [
        for (final s in MainSection.values)
          if (_panesOf(s).isNotEmpty) s,
      ];

  NavDestinationId? _destinationOf(String pane) {
    for (final id in NavDestinationId.values) {
      if (id.code == pane) return id;
    }
    return null;
  }

  ShellPane? _extraOf(String pane) {
    for (final p in widget.extraPanes) {
      if (p.id == pane) return p;
    }
    return null;
  }

  /// القسم الذي ينتمي إليه التبويب المعروض؛ null للوجهات الثانوية.
  MainSection? get _section {
    for (final s in MainSection.values) {
      if (_panesOf(s).contains(_selected)) return s;
    }
    return null;
  }

  String _paneLabel(String pane) {
    final extra = _extraOf(pane);
    if (extra != null) return _isArabic ? extra.labelAr : extra.labelEn;
    final id = _destinationOf(pane)!;
    // داخل القسم تُسمى الوجهة بما يميزها عن اسم القسم.
    return switch (id) {
      NavDestinationId.cases => _isArabic ? 'السجل' : 'Register',
      NavDestinationId.editor => _isArabic ? 'المذكرات' : 'Memos',
      NavDestinationId.legalLibrary => _isArabic ? 'المراجع' : 'References',
      _ => id.label(_isArabic),
    };
  }

  String get _title =>
      _section?.label(_isArabic) ?? _destinationOf(_selected)!.label(_isArabic);

  void _select(String pane) => setState(() => _selected = pane);

  void _navigateTo(NavDestinationId target) {
    if (target == NavDestinationId.ocr) target = NavDestinationId.documents;
    if (!_can(target)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isArabic
                ? 'ليس لديك صلاحية الوصول إلى: ${target.labelAr}'
                : 'You do not have permission to access: ${target.labelEn}',
          ),
        ),
      );
      return;
    }
    _select(target.code);
  }

  void _openSection(MainSection section) => _select(_panesOf(section).first);

  // ───────────────────────── إنشاء ─────────────────────────

  List<CreateAction> get _visibleActions => [
        for (final a in widget.createActions)
          if (a.paneId == null || a.paneId == _selected) a,
      ];

  /// الشاشات التي لها زر إضافة خاص أو شريط أدوات سفلي لا يعلوها زر «إنشاء».
  bool get _showCreate =>
      _visibleActions.isNotEmpty &&
      _section != null &&
      _selected != NavDestinationId.editor.code;

  Future<void> _openCreateMenu() async {
    final section = _section;
    bool isHere(CreateAction a) =>
        a.paneId != null || a.sections.contains(section);
    final here = _visibleActions.where(isHere).toList();
    final rest = _visibleActions.where((a) => !isHere(a)).toList();

    final action = await showModalBottomSheet<CreateAction>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) {
        Widget tile(CreateAction a) => ListTile(
              leading: Icon(a.icon),
              title: Text(_isArabic ? a.labelAr : a.labelEn),
              onTap: () => Navigator.pop(sheet, a),
            );
        return Directionality(
          textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final a in here) tile(a),
                  if (here.isNotEmpty && rest.isNotEmpty) const Divider(),
                  for (final a in rest) tile(a),
                  const SizedBox(height: AppSpace.xs),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (action == null || !mounted) return;
    final target = await action.run();
    if (!mounted) return;
    setState(() {
      if (target != null && _can(target)) _selected = target.code;
      _epoch++;
    });
  }

  Widget _createButton({bool compact = false}) => compact
      ? FloatingActionButton(
          heroTag: 'shell_create',
          tooltip: _isArabic ? 'إنشاء' : 'Create',
          onPressed: _openCreateMenu,
          child: const Icon(AppIcons.add),
        )
      : FloatingActionButton.extended(
          heroTag: 'shell_create',
          onPressed: _openCreateMenu,
          icon: const Icon(AppIcons.add),
          label: Text(_isArabic ? 'إنشاء' : 'Create'),
        );

  // ───────────────────────── البناء ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final sections = _sections;
    final current = _section;

    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 960;
          final isMedium = constraints.maxWidth >= 600 && !isWide;
          final content = _buildContent(current);
          final drawer = Drawer(
            child: SafeArea(child: _buildMenu(closeDrawerOnTap: true)),
          );

          if (isWide) {
            return Scaffold(
              body: Row(
                children: [
                  SizedBox(
                    width: 264,
                    child: Material(
                      color: context.palette.surface,
                      child: SafeArea(child: _buildMenu(closeDrawerOnTap: false)),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: Scaffold(
                      appBar: _buildAppBar(narrow: false, showMenuButton: false),
                      body: content,
                      floatingActionButton: _showCreate ? _createButton() : null,
                    ),
                  ),
                ],
              ),
            );
          }

          if (isMedium) {
            final index = current == null ? null : sections.indexOf(current);
            return Scaffold(
              key: _scaffoldKey,
              appBar: _buildAppBar(narrow: false, showMenuButton: true),
              drawer: drawer,
              floatingActionButton: _showCreate ? _createButton() : null,
              body: Row(
                children: [
                  if (sections.length >= 2) ...[
                    NavigationRail(
                      selectedIndex: index,
                      onDestinationSelected: (i) => _openSection(sections[i]),
                      labelType: NavigationRailLabelType.all,
                      destinations: [
                        for (final s in sections)
                          NavigationRailDestination(
                            icon: Icon(_sectionIcon(s)),
                            label: Text(s.label(_isArabic)),
                          ),
                      ],
                    ),
                    const VerticalDivider(width: 1),
                  ],
                  Expanded(child: content),
                ],
              ),
            );
          }

          final barIndex = current == null ? -1 : sections.indexOf(current);
          return Scaffold(
            key: _scaffoldKey,
            appBar: _buildAppBar(narrow: true, showMenuButton: true),
            drawer: drawer,
            body: content,
            floatingActionButton: _showCreate ? _createButton() : null,
            bottomNavigationBar: sections.length < 2
                ? null
                : _SectionBar(
                    sections: sections,
                    // في الوجهات الثانوية لا يُظلل أي قسم.
                    selectedIndex: barIndex,
                    isArabic: _isArabic,
                    iconOf: _sectionIcon,
                    onSelected: (i) => _openSection(sections[i]),
                  ),
          );
        },
      ),
    );
  }

  static IconData _sectionIcon(MainSection s) => switch (s) {
        MainSection.workspace => AppIcons.dashboardOutlined,
        MainSection.cases => AppIcons.folderOpen,
        MainSection.documents => AppIcons.descriptionOutlined,
        MainSection.library => AppIcons.menuBookOutlined,
      };

  Widget _buildContent(MainSection? section) {
    final panes = section == null ? const <String>[] : _panesOf(section);
    final extra = _extraOf(_selected);
    final action = widget.paneAction?.call(_selected, _isArabic);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (panes.length > 1 || action != null)
          Builder(
            builder: (context) => Material(
              color: context.palette.surface,
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.sm,
                        vertical: AppSpace.xxs,
                      ),
                      child: Row(
                        children: [
                          if (panes.length > 1)
                            for (final pane in panes)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                    end: AppSpace.xs),
                                child: ChoiceChip(
                                  label: Text(_paneLabel(pane)),
                                  selected: pane == _selected,
                                  onSelected: (_) => _select(pane),
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                  if (action != null) action,
                ],
              ),
            ),
          ),
        Expanded(
          child: ShellScope(
            hasCreate: widget.createActions.isNotEmpty,
            child: KeyedSubtree(
              key: ValueKey('$_selected-$_epoch'),
              child: Builder(
                builder: (context) => extra != null
                    ? extra.builder(context, _isArabic)
                    : widget.destinationBuilder(
                        context,
                        _destinationOf(_selected)!,
                        _isArabic,
                        _navigateTo,
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _languageButton() => TextButton.icon(
        onPressed: () => setState(() => _isArabic = !_isArabic),
        icon: const Icon(AppIcons.language, size: 20),
        label: Text(_isArabic ? 'EN' : 'عربي'),
      );

  PreferredSizeWidget _buildAppBar({
    required bool narrow,
    required bool showMenuButton,
  }) =>
      AppBar(
        automaticallyImplyLeading: showMenuButton,
        titleSpacing: showMenuButton ? 0 : null,
        title: Text(_title),
        actions: [
          ...widget.appBarActions,
          // في الهاتف تنتقل اللغة إلى القائمة الجانبية.
          if (!narrow) _languageButton(),
          ThemeToggleButton(isArabic: _isArabic),
          if (widget.onLockVault != null)
            IconButton(
              tooltip: _isArabic ? 'قفل الخزينة' : 'Lock Vault',
              onPressed: widget.onLockVault,
              icon: const Icon(AppIcons.lockOutline),
            ),
        ],
      );

  /// القائمة الجانبية: الأقسام الأربعة ثم الوجهات الثانوية.
  Widget _buildMenu({required bool closeDrawerOnTap}) {
    return Builder(
      builder: (context) {
        final p = context.palette;
        final theme = Theme.of(context);
        final current = _section;

        Widget tile(IconData icon, String label, bool selected, VoidCallback onTap) =>
            ListTile(
              dense: true,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.control),
              ),
              selectedTileColor: p.muted,
              selectedColor: p.ink,
              leading: Icon(icon),
              title: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
              selected: selected,
              onTap: () {
                onTap();
                if (closeDrawerOnTap) _scaffoldKey.currentState?.closeDrawer();
              },
            );

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpace.md),
              child: Row(
                children: [
                  const AreaIcon(AppIcons.accountBalanceOutlined, area: Area.overview, size: 44),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.vaultName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          '${widget.vaultType.labelAr}، ${widget.guard.role.labelAr}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpace.xs),
                children: [
                  for (final s in _sections)
                    tile(_sectionIcon(s), s.label(_isArabic), s == current,
                        () => _openSection(s)),
                  const Divider(),
                  for (final id in kSecondaryDestinations)
                    if (_can(id))
                      tile(id.icon, id.label(_isArabic), _selected == id.code,
                          () => _navigateTo(id)),
                ],
              ),
            ),
            if (closeDrawerOnTap) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(AppSpace.xs),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: _languageButton(),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// الشريط السفلي. [NavigationBar] يشترط قسماً محدداً دائماً، لذلك يُخفى
/// مؤشره عندما تكون الوجهة المعروضة خارج الأقسام.
class _SectionBar extends StatelessWidget {
  const _SectionBar({
    required this.sections,
    required this.selectedIndex,
    required this.isArabic,
    required this.iconOf,
    required this.onSelected,
  });

  final List<MainSection> sections;
  final int selectedIndex;
  final bool isArabic;
  final IconData Function(MainSection) iconOf;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => NavigationBar(
        selectedIndex: selectedIndex < 0 ? 0 : selectedIndex,
        indicatorColor: selectedIndex < 0 ? Colors.transparent : null,
        onDestinationSelected: onSelected,
        destinations: [
          for (final s in sections)
            NavigationDestination(
              icon: Icon(iconOf(s)),
              label: s.label(isArabic),
            ),
        ],
      );
}
