import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import '../../core/database/db.dart';
import '../../core/permissions/rbac.dart';
import '../../core/security/app_error.dart';
import '../../core/security/ids.dart';

/// تصنيفات قابلة للإضافة وإعادة التسمية والأرشفة (FR-019). لا حذف متلف.
class CategoriesRepository {
  CategoriesRepository(this._db, this._guard);
  final VaultDb _db;
  final PermissionGuard _guard;

  static const String type = 'custom';

  void _require() =>
      _guard.requireAny(const [AppPermission.userManage, AppPermission.caseManage]);

  Future<List<({String id, String name, bool active})>> list() async =>
      (await _db.customSelect(
        'SELECT category_id, name, active FROM legal_categories '
        'WHERE category_type = ? ORDER BY active DESC, name',
        variables: [Variable.withString(type)],
      ).get())
          .map((r) => (
                id: r.data['category_id'] as String,
                name: r.data['name'] as String,
                active: (r.data['active'] as int) == 1,
              ))
          .toList();

  Future<String> _clean(String name, [String? exceptId]) async {
    final n = name.trim();
    if (n.isEmpty) throw const ValidationError('اسم التصنيف مطلوب.');
    if ((await list()).any((c) => c.name == n && c.id != exceptId)) {
      throw const ValidationError('يوجد تصنيف بهذا الاسم.');
    }
    return n;
  }

  Future<void> add(String name) async {
    _require();
    final clean = await _clean(name);
    final id = newUuidV4();
    await _db.transaction(() async {
      await _db.customStatement(
        'INSERT INTO legal_categories(category_id, parent_id, category_type, name, active) '
        'VALUES (?,NULL,?,?,1)',
        [id, type, clean],
      );
      await _db.logAudit(action: 'category.create', entityType: 'category', entityId: id);
    });
  }

  static const String _field = 'case_category';

  /// ربط قضية بتصنيف عبر جدولي الحقول المخصصة (دون ترقية المخطط).
  Future<void> assignToCase(String caseId, String categoryId) async {
    _guard.require(AppPermission.caseManage);
    await _db.transaction(() async {
      await _db.customStatement(
        'INSERT OR IGNORE INTO custom_field_definitions'
        '(field_id, entity_type, field_key, label_ar, field_type, active, created_at) '
        "VALUES (?, 'court_case', 'category', 'التصنيف', 'category', 1, ?)",
        [_field, nowUtcIso()],
      );
      await _db.customStatement(
        'INSERT OR REPLACE INTO custom_field_values'
        '(entity_type, entity_id, field_id, value_text, updated_at) '
        "VALUES ('court_case', ?, ?, ?, ?)",
        [caseId, _field, categoryId, nowUtcIso()],
      );
      await _db.logAudit(action: 'category.assign', entityType: 'court_case', entityId: caseId);
    });
  }

  Future<Map<String, String>> namesByCase() async => {
        for (final r in await _db.customSelect(
          'SELECT v.entity_id, c.name FROM custom_field_values v '
          'JOIN legal_categories c ON c.category_id = v.value_text '
          'WHERE v.field_id = ?',
          variables: [Variable.withString(_field)],
        ).get())
          r.data['entity_id'] as String: r.data['name'] as String,
      };

  /// ينقل قضايا تصنيف إلى آخر ثم يؤرشف الأول.
  Future<void> merge(String fromId, String intoId) async {
    _require();
    if (fromId == intoId) throw const ValidationError('اختر تصنيفاً آخر.');
    await _db.transaction(() async {
      await _db.customStatement(
        'UPDATE custom_field_values SET value_text = ? WHERE field_id = ? AND value_text = ?',
        [intoId, _field, fromId],
      );
      await update(fromId, active: false);
      await _db.logAudit(action: 'category.merge', entityType: 'category', entityId: fromId);
    });
  }

  Future<void> update(String id, {String? name, bool? active}) async {
    _require();
    final clean = name == null ? null : await _clean(name, id);
    await _db.transaction(() async {
      await _db.customStatement(
        'UPDATE legal_categories SET name = COALESCE(?, name), active = COALESCE(?, active) '
        'WHERE category_id = ? AND category_type = ?',
        [clean, active == null ? null : (active ? 1 : 0), id, type],
      );
      await _db.logAudit(action: 'category.update', entityType: 'category', entityId: id);
    });
  }
}

class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key, required this.repository, required this.ask});
  final CategoriesRepository repository;
  final Future<String?> Function(String title) ask;

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  late var _future = widget.repository.list();

  Future<void> _run(Future<void> Function() op) async {
    try {
      await op();
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
    }
    if (mounted) {
      setState(() {
        _future = widget.repository.list();
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('التصنيفات')),
        floatingActionButton: FloatingActionButton(
          onPressed: () async {
            final name = await widget.ask('اسم التصنيف');
            if (name != null) await _run(() => widget.repository.add(name));
          },
          child: const Icon(AppIcons.add),
        ),
        body: FutureBuilder(
          future: _future,
          builder: (_, snap) => ListView(
            children: [
              for (final c in snap.data ?? const <({String id, String name, bool active})>[])
                ListTile(
                  title: Text(c.name),
                  subtitle: c.active ? null : const Text('مؤرشف'),
                  onTap: () async {
                    final name = await widget.ask('الاسم الجديد لـ ${c.name}');
                    if (name != null) {
                      await _run(() => widget.repository.update(c.id, name: name));
                    }
                  },
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'دمج في تصنيف آخر',
                        icon: const Icon(AppIcons.merge),
                        onPressed: () async {
                          final into = await pickCategory(context, widget.repository);
                          if (into != null) {
                            await _run(() => widget.repository.merge(c.id, into));
                          }
                        },
                      ),
                      IconButton(
                        tooltip: c.active ? 'أرشفة' : 'استعادة',
                        icon: Icon(
                            c.active ? AppIcons.archiveOutlined : AppIcons.unarchiveOutlined),
                        onPressed: () => _run(
                            () => widget.repository.update(c.id, active: !c.active)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
}

/// يعيد معرّف تصنيف نشط، أو null عند الإلغاء أو عدم وجود تصنيفات.
Future<String?> pickCategory(BuildContext context, CategoriesRepository repo) async {
  final active = (await repo.list()).where((c) => c.active).toList();
  if (active.isEmpty || !context.mounted) return null;
  return showDialog<String>(
    context: context,
    builder: (d) => SimpleDialog(
      title: const Text('التصنيف'),
      children: [
        for (final c in active)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(d, c.id),
            child: Text(c.name),
          ),
      ],
    ),
  );
}
