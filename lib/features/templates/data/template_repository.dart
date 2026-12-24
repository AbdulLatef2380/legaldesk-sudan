import '../../../core/permissions/rbac.dart';
import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/security/ids.dart';
import '../../document_editor/domain/document_ast.dart';

class TemplateRecord {
  const TemplateRecord({
    required this.templateId,
    required this.title,
    required this.category,
    required this.version,
    required this.disclaimer,
    this.lastReviewedAt,
    required this.reviewStatus,
    required this.ast,
  });

  final String templateId;
  final String title;
  final String category;
  final int version;
  final String disclaimer;
  final String? lastReviewedAt;
  final String reviewStatus;
  final DocumentAst ast;

  static TemplateRecord fromRow(Map<String, Object?> r) => TemplateRecord(
        templateId: r['template_id']! as String,
        title: r['title']! as String,
        category: r['category']! as String,
        version: r['version']! as int,
        disclaimer: r['disclaimer']! as String,
        lastReviewedAt: r['last_reviewed_at'] as String?,
        reviewStatus: r['review_status']! as String,
        ast: DocumentAst.fromJsonString(r['ast_json']! as String),
      );
}

/// مستودع القوالب الداخلية: لا يظهر أي قالب كصيغة رسمية معتمدة دون مراجعة وتاريخ.
class TemplateRepository {
  TemplateRepository(this._db, this._guard, {this.actorId = 'local'});

  final PermissionGuard _guard;

  final VaultDb _db;
  final String actorId;

  static const String defaultDraftDisclaimer =
      'مسودة/قالب غير معتمد — يحتاج تخصيصاً ومراجعة مختص قبل الاستخدام.';

  Future<String> saveTemplate({
    required String title,
    required String category,
    required DocumentAst ast,
    int version = 1,
    String disclaimer = defaultDraftDisclaimer,
    String reviewStatus = 'not_reviewed',
    String? lastReviewedAt,
  }) async {
    _guard.requireAny(const [
      AppPermission.caseManage,
      AppPermission.hearingMinuteDraft,
    ]);
    if (title.trim().isEmpty || category.trim().isEmpty) {
      throw const ValidationError('عنوان القالب وتصنيفه مطلوبان.');
    }
    final id = newUuidV4();
    final now = nowUtcIso();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO document_templates(template_id, title, category, version, disclaimer, '
        'last_reviewed_at, review_status, ast_json, created_at, updated_at) '
        'VALUES (?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(id),
          Variable.withString(title.trim()),
          Variable.withString(category.trim()),
          Variable.withInt(version),
          Variable.withString(disclaimer),
          Variable<String>(lastReviewedAt),
          Variable.withString(reviewStatus),
          Variable.withString(ast.toJsonString()),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'template.save',
        entityType: 'document_template',
        entityId: id,
        actorId: actorId,
      );
    });
    return id;
  }

  Future<List<TemplateRecord>> list({String? category}) async {
    final rows = category == null
        ? await _db
            .customSelect('SELECT * FROM document_templates ORDER BY title ASC')
            .get()
        : await _db
            .customSelect(
              'SELECT * FROM document_templates WHERE category = ? ORDER BY title ASC',
              variables: [Variable.withString(category)],
            )
            .get();
    return rows.map((r) => TemplateRecord.fromRow(r.data)).toList();
  }
}
