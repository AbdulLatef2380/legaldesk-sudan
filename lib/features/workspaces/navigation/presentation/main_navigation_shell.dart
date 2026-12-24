import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../../core/storage/vault.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/area_icon.dart';
import '../../../../core/widgets/pane_app_bar.dart';
import '../../../../core/widgets/theme_toggle.dart';
import '../domain/navigation_models.dart';
import 'destination_style.dart';

/// هيكل التنقل الرئيسي المتجاوب (هاتف: Drawer / تابلت: Rail / شاشة عريضة: Sidebar)
/// مع قائمة رئيسية تتغير ديناميكياً حسب الدور والصلاحيات ونوع الخزينة.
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
  });

  final List<Widget> appBarActions;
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
  late List<NavMenuItem> _items = RoleBasedNavigationResolver.resolve(
    guard: widget.guard,
    vaultType: widget.vaultType,
  );
  late NavDestinationId _selected = _safeInitial(widget.initialDestination);

  @override
  void didUpdateWidget(covariant MainNavigationShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.guard.role != widget.guard.role ||
        oldWidget.guard.delegatedPermissions !=
            widget.guard.delegatedPermissions ||
        oldWidget.vaultType != widget.vaultType) {
      _items = RoleBasedNavigationResolver.resolve(
        guard: widget.guard,
        vaultType: widget.vaultType,
      );
      if (!_items.any((e) => e.id == _selected)) {
        _selected = RoleBasedNavigationResolver.defaultDestination(
          guard: widget.guard,
          vaultType: widget.vaultType,
        );
      }
    }
  }

  NavDestinationId _safeInitial(NavDestinationId? requested) {
    if (requested != null &&
        RoleBasedNavigationResolver.canAccess(
          requested,
          guard: widget.guard,
          vaultType: widget.vaultType,
        )) {
      return requested;
    }
    return RoleBasedNavigationResolver.defaultDestination(
      guard: widget.guard,
      vaultType: widget.vaultType,
    );
  }

  void _navigateTo(NavDestinationId target) {
    if (!RoleBasedNavigationResolver.canAccess(
      target,
      guard: widget.guard,
      vaultType: widget.vaultType,
    )) {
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
    setState(() => _selected = target);
  }

  final _scaffoldKey = GlobalKey<ScaffoldState>();

  /// أهم أربع وجهات للشريط السفلي في الهاتف، مما يسمح به دور المستخدم.
  List<NavDestinationId> get _primary => const [
        NavDestinationId.dashboard,
        NavDestinationId.cases,
        NavDestinationId.hearings,
        NavDestinationId.documents,
        NavDestinationId.legalLibrary,
        NavDestinationId.reminders,
      ].where((id) => _items.any((e) => e.id == id)).take(4).toList();

  @override
  Widget build(BuildContext context) {
    final selectedIndex = _items.indexWhere((e) => e.id == _selected);
    final safeIndex = selectedIndex >= 0 ? selectedIndex : 0;

    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 960;
          final isMedium = constraints.maxWidth >= 600 && !isWide;

          final content = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // يُخفى الشرح عندما تكون الشاشة قصيرة (الوضع الأفقي).
              if (constraints.maxHeight >= 520) _buildIntro(),
              Expanded(
                child: ShellScope(
                  child: Builder(
                    builder: (context) => widget.destinationBuilder(
                      context,
                      _selected,
                      _isArabic,
                      _navigateTo,
                    ),
                  ),
                ),
              ),
            ],
          );

          if (isWide) {
            return Scaffold(
              body: Row(
                children: [
                  SizedBox(
                    width: 264,
                    child: Material(
                      color: context.palette.surface,
                      child: SafeArea(
                        child: _buildSidebarContent(closeDrawerOnTap: false),
                      ),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: Scaffold(
                      appBar: _buildAppBar(narrow: false, showMenuButton: false),
                      body: content,
                    ),
                  ),
                ],
              ),
            );
          }

          if (isMedium) {
            return Scaffold(
              appBar: _buildAppBar(narrow: false, showMenuButton: false),
              body: Row(
                children: [
                  // ثلاثة عشر عنصراً لا تتسع لكل ارتفاع؛ الشريط قابل للتمرير.
                  LayoutBuilder(
                    builder: (context, box) => SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: box.maxHeight),
                        child: IntrinsicHeight(
                          child: NavigationRail(
                            selectedIndex: safeIndex,
                            onDestinationSelected: (idx) => _navigateTo(_items[idx].id),
                            labelType: NavigationRailLabelType.all,
                            destinations: [
                              for (final item in _items)
                                NavigationRailDestination(
                                  icon: Icon(item.id.icon),
                                  selectedIcon: Icon(
                                    item.id.icon,
                                    color: context.palette.of(item.id.area),
                                  ),
                                  label: Text(item.label(_isArabic)),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: content),
                ],
              ),
            );
          }

          final primary = _primary;
          final barIndex = primary.indexOf(_selected);
          return Scaffold(
            key: _scaffoldKey,
            appBar: _buildAppBar(narrow: true, showMenuButton: true),
            drawer: Drawer(
              child: SafeArea(
                child: _buildSidebarContent(closeDrawerOnTap: true),
              ),
            ),
            body: content,
            bottomNavigationBar: NavigationBar(
              selectedIndex: barIndex >= 0 ? barIndex : primary.length,
              onDestinationSelected: (i) => i < primary.length
                  ? _navigateTo(primary[i])
                  : _scaffoldKey.currentState?.openDrawer(),
              destinations: [
                for (final id in primary)
                  NavigationDestination(
                    icon: Icon(id.icon),
                    selectedIcon: Icon(id.icon, color: context.palette.of(id.area)),
                    label: id.label(_isArabic),
                  ),
                NavigationDestination(
                  icon: const Icon(AppIcons.menu),
                  label: _isArabic ? 'المزيد' : 'More',
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildIntro() => Builder(
        builder: (context) => Container(
          color: context.palette.surface,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              AreaIcon(_selected.icon, area: _selected.area, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _selected.description(_isArabic),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      );

  Widget _languageButton() => TextButton.icon(
        onPressed: () => setState(() => _isArabic = !_isArabic),
        icon: const Icon(AppIcons.language, size: 18),
        label: Text(_isArabic ? 'EN' : 'عربي'),
      );

  PreferredSizeWidget _buildAppBar({
    required bool narrow,
    required bool showMenuButton,
  }) =>
      AppBar(
        automaticallyImplyLeading: showMenuButton,
        titleSpacing: showMenuButton ? 0 : null,
        title: Text(_selected.label(_isArabic)),
        actions: [
          ...widget.appBarActions,
          // في الهاتف تنتقل اللغة والدور إلى القائمة الجانبية.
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

  Widget _buildSidebarContent({required bool closeDrawerOnTap}) {
    return Builder(
      builder: (context) {
        final p = context.palette;
        final theme = Theme.of(context);
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const AreaIcon(AppIcons.balance, area: Area.overview, size: 44),
                  const SizedBox(width: 12),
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
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                children: [
                  for (final group in NavGroup.values)
                    if (_items.any((e) => e.group == group)) ...[
                      Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(12, 14, 12, 4),
                        child: Text(group.label(_isArabic), style: theme.textTheme.bodySmall),
                      ),
                      for (final item in _items.where((e) => e.group == group))
                        ListTile(
                          dense: true,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          selectedTileColor: p.tint(item.id.area),
                          selectedColor: p.ink,
                          leading: Icon(item.id.icon, color: p.of(item.id.area)),
                          title: Text(
                            item.label(_isArabic),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: item.id == _selected
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
                          ),
                          selected: item.id == _selected,
                          onTap: () {
                            _navigateTo(item.id);
                            if (closeDrawerOnTap) {
                              _scaffoldKey.currentState?.closeDrawer();
                            }
                          },
                        ),
                    ],
                ],
              ),
            ),
            if (closeDrawerOnTap) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(8),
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
