import 'package:flutter/material.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../../core/storage/vault.dart';
import '../domain/navigation_models.dart';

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

  IconData _iconFor(NavDestinationId id) => switch (id) {
        NavDestinationId.dashboard => Icons.dashboard_outlined,
        NavDestinationId.clients => Icons.people_outline,
        NavDestinationId.matters => Icons.folder_copy_outlined,
        NavDestinationId.cases => Icons.gavel_outlined,
        NavDestinationId.hearings => Icons.event_note_outlined,
        NavDestinationId.documents => Icons.description_outlined,
        NavDestinationId.reminders => Icons.alarm_outlined,
        NavDestinationId.editor => Icons.edit_document,
        NavDestinationId.ocr => Icons.document_scanner_outlined,
        NavDestinationId.legalLibrary => Icons.menu_book_outlined,
        NavDestinationId.archive => Icons.archive_outlined,
        NavDestinationId.trash => Icons.delete_outline,
        NavDestinationId.settings => Icons.settings_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final selectedIndex = _items.indexWhere((e) => e.id == _selected);
    final safeIndex = selectedIndex >= 0 ? selectedIndex : 0;
    final activeTitle = _selected.label(_isArabic);

    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 960;
          final isMedium = constraints.maxWidth >= 600 && !isWide;

          final content = widget.destinationBuilder(
            context,
            _selected,
            _isArabic,
            _navigateTo,
          );

          if (isWide) {
            return Scaffold(
              body: Row(
                children: [
                  SizedBox(
                    width: 270,
                    child: Material(
                      elevation: 1,
                      child: SafeArea(
                        child: _buildSidebarContent(closeDrawerOnTap: false),
                      ),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: Scaffold(
                      appBar: _buildAppBar(activeTitle, showMenuButton: false),
                      body: content,
                    ),
                  ),
                ],
              ),
            );
          }

          if (isMedium) {
            return Scaffold(
              appBar: _buildAppBar(activeTitle, showMenuButton: false),
              body: Row(
                children: [
                  NavigationRail(
                    selectedIndex: safeIndex,
                    onDestinationSelected: (idx) => _navigateTo(_items[idx].id),
                    labelType: NavigationRailLabelType.selected,
                    destinations: [
                      for (final item in _items)
                        NavigationRailDestination(
                          icon: Icon(_iconFor(item.id)),
                          label: Text(item.label(_isArabic)),
                        ),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: content),
                ],
              ),
            );
          }

          return Scaffold(
            appBar: _buildAppBar(activeTitle, showMenuButton: true),
            drawer: Drawer(
              child: SafeArea(
                child: _buildSidebarContent(closeDrawerOnTap: true),
              ),
            ),
            body: content,
          );
        },
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(
    String title, {
    required bool showMenuButton,
  }) =>
      AppBar(
        automaticallyImplyLeading: showMenuButton,
        title: Text(title),
        actions: [
          ...widget.appBarActions,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Chip(
              label: Text(
                widget.guard.role.labelAr,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
          TextButton.icon(
            onPressed: () => setState(() => _isArabic = !_isArabic),
            icon: const Icon(Icons.language, size: 18),
            label: Text(_isArabic ? 'EN' : 'عربي'),
          ),
          if (widget.onLockVault != null)
            IconButton(
              tooltip: _isArabic ? 'قفل الخزينة' : 'Lock Vault',
              onPressed: widget.onLockVault,
              icon: const Icon(Icons.lock_outline),
            ),
        ],
      );

  Widget _buildSidebarContent({required bool closeDrawerOnTap}) {
    final groups = NavGroup.values;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Icon(Icons.balance, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.vaultName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      '${widget.vaultType.labelAr} • ${widget.guard.role.labelAr}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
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
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              for (final group in groups) ...[
                if (_items.any((e) => e.group == group)) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text(
                      group.label(_isArabic),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey,
                      ),
                    ),
                  ),
                  for (final item in _items.where((e) => e.group == group))
                    ListTile(
                      leading: Icon(_iconFor(item.id)),
                      title: Text(item.label(_isArabic)),
                      selected: item.id == _selected,
                      onTap: () {
                        _navigateTo(item.id);
                        if (closeDrawerOnTap && Navigator.canPop(context)) {
                          Navigator.pop(context);
                        }
                      },
                    ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}
