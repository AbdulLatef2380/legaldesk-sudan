import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../../core/database/db.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../../core/security/ids.dart';
import '../domain/court_jurisdiction_models.dart';

/// مستودع إدارة المحاكم والاختصاص فوق جداول `courts` و`legal_categories` و`court_cases`.
/// لا يثبّت أسماء محاكم رسمية داخل الكود؛ بل يتيح للمستخدم/المؤسسة إدارة الهيكل
/// القضائي وتصنيفاته (درجات المحاكم وأنواعها) وربط بيانات الاختصاص بكل قضية.
class CourtsJurisdictionRepository {
  CourtsJurisdictionRepository(this._db, this._guard, {this.actorId = 'local'});

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  Future<String> createCourt({
    required String name,
    required String level,
    required String courtType,
    String? stateName,
    String? localityName,
    String? sourceNote,
  }) async {
    _guard.requireAny(const [
      AppPermission.caseManage,
      AppPermission.courtRegistryCreate,
    ]);
    if (name.trim().isEmpty ||
        level.trim().isEmpty ||
        courtType.trim().isEmpty) {
      throw const ValidationError('اسم المحكمة ودرجتها ونوعها حقول مطلوبة.');
    }

    final courtId = newUuidV4();
    final now = nowUtcIso();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO courts(court_id, name, level, court_type, state_name, locality_name, active, source_note, created_at) '
        'VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?)',
        variables: [
          Variable.withString(courtId),
          Variable.withString(name.trim()),
          Variable.withString(level.trim()),
          Variable.withString(courtType.trim()),
          Variable<String>(stateName?.trim()),
          Variable<String>(localityName?.trim()),
          Variable<String>(sourceNote?.trim()),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'court.create',
        entityType: 'court',
        entityId: courtId,
        actorId: actorId,
      );
    });
    return courtId;
  }

  Future<void> setCourtActive(String courtId, {required bool active}) async {
    _guard.requireAny(const [
      AppPermission.caseManage,
      AppPermission.courtRegistryCreate,
    ]);
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE courts SET active = ? WHERE court_id = ?',
        variables: [
          Variable.withInt(active ? 1 : 0),
          Variable.withString(courtId),
        ],
      );
      await _db.logAudit(
        action: active ? 'court.activate' : 'court.archive',
        entityType: 'court',
        entityId: courtId,
        actorId: actorId,
      );
    });
  }

  Future<List<CourtEntry>> listCourts({
    bool includeArchived = false,
    String? stateName,
    String? level,
  }) async {
    final clauses = <String>[];
    final vars = <Variable<Object>>[];
    if (!includeArchived) clauses.add('active = 1');
    if (stateName != null && stateName.trim().isNotEmpty) {
      clauses.add('state_name = ?');
      vars.add(Variable.withString(stateName.trim()));
    }
    if (level != null && level.trim().isNotEmpty) {
      clauses.add('level = ?');
      vars.add(Variable.withString(level.trim()));
    }
    final where = clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}';
    final rows = await _db
        .customSelect(
          'SELECT * FROM courts $where ORDER BY name ASC',
          variables: vars,
        )
        .get();
    return rows
        .map(
          (r) => CourtEntry(
            courtId: r.read<String>('court_id'),
            name: r.read<String>('name'),
            level: r.read<String>('level'),
            courtType: r.read<String>('court_type'),
            stateName: r.data['state_name'] as String?,
            localityName: r.data['locality_name'] as String?,
            active: r.read<int>('active') == 1,
            sourceNote: r.data['source_note'] as String?,
            createdAt: r.read<String>('created_at'),
          ),
        )
        .toList();
  }

  /// إضافة عنصر تصنيف قابل للتعديل (مثل `court_level` أو `court_type`).
  Future<String> addTaxonomyItem({
    required String categoryType,
    required String labelAr,
  }) async {
    _guard.require(AppPermission.caseManage);
    if (categoryType.trim().isEmpty || labelAr.trim().isEmpty) {
      throw const ValidationError('نوع التصنيف والاسم العربي مطلوبان.');
    }
    final id = newUuidV4();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO legal_categories(category_id, parent_id, category_type, name, active) '
        'VALUES (?, NULL, ?, ?, 1)',
        variables: [
          Variable.withString(id),
          Variable.withString(categoryType.trim()),
          Variable.withString(labelAr.trim()),
        ],
      );
      await _db.logAudit(
        action: 'court_taxonomy.create',
        entityType: 'legal_category',
        entityId: id,
        actorId: actorId,
      );
    });
    return id;
  }

  Future<List<CourtTaxonomyItem>> listTaxonomy(String categoryType) async {
    final rows = await _db
        .customSelect(
          'SELECT category_id, category_type, name, active FROM legal_categories '
          'WHERE category_type = ? ORDER BY name ASC',
          variables: [Variable.withString(categoryType)],
        )
        .get();
    return rows
        .map(
          (r) => CourtTaxonomyItem(
            categoryId: r.read<String>('category_id'),
            categoryType: r.read<String>('category_type'),
            labelAr: r.read<String>('name'),
            active: r.read<int>('active') == 1,
          ),
        )
        .toList();
  }

  /// ربط أو تحديث بيانات المحكمة والاختصاص لقضية مع الحفاظ على أي بيانات JSON سابقة في `notes`.
  Future<void> assignCaseJurisdiction({
    required String caseId,
    String? courtId,
    String? stateName,
    String? localityName,
    String? courtLevel,
    String? subjectJurisdiction,
    String? territorialJurisdiction,
    String? pecuniaryJurisdiction,
    String? judicialCircuit,
    String? assignedJudge,
    String? externalCaseNumber,
    String? filingDate,
  }) async {
    _guard.require(AppPermission.caseManage);
    final row = await _db
        .customSelect(
          'SELECT notes, external_case_number, filing_date FROM court_cases WHERE case_id = ?',
          variables: [Variable.withString(caseId)],
        )
        .getSingleOrNull();
    if (row == null) {
      throw const NotFoundError('القضية غير موجودة.');
    }

    Map<String, dynamic> notesMap = <String, dynamic>{};
    final rawNotes = row.data['notes'] as String?;
    if (rawNotes != null && rawNotes.startsWith('{')) {
      try {
        notesMap = Map<String, dynamic>.from(
          jsonDecode(rawNotes) as Map<String, dynamic>,
        );
      } catch (_) {}
    }

    notesMap['jurisdiction'] = <String, dynamic>{
      'state_name': stateName?.trim(),
      'locality_name': localityName?.trim(),
      'court_level': courtLevel?.trim(),
      'subject_jurisdiction': subjectJurisdiction?.trim(),
      'territorial_jurisdiction': territorialJurisdiction?.trim(),
      'pecuniary_jurisdiction': pecuniaryJurisdiction?.trim(),
      'judicial_circuit': judicialCircuit?.trim(),
      'assigned_judge': assignedJudge?.trim(),
    };

    final now = nowUtcIso();
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE court_cases SET court_id = ?, '
        'external_case_number = COALESCE(?, external_case_number), '
        'filing_date = COALESCE(?, filing_date), '
        'notes = ?, updated_at = ? WHERE case_id = ?',
        variables: [
          Variable<String>(courtId?.trim().isEmpty == true ? null : courtId?.trim()),
          Variable<String>(externalCaseNumber?.trim()),
          Variable<String>(filingDate?.trim()),
          Variable.withString(jsonEncode(notesMap)),
          Variable.withString(now),
          Variable.withString(caseId),
        ],
      );
      await _db.logAudit(
        action: 'court_case.assign_jurisdiction',
        entityType: 'court_case',
        entityId: caseId,
        actorId: actorId,
      );
    });
  }

  Future<CaseJurisdictionProfile?> getCaseJurisdiction(String caseId) async {
    final row = await _db
        .customSelect(
          'SELECT c.case_id, c.court_id, c.external_case_number, c.filing_date, c.notes, '
          'ct.name AS court_name, ct.level AS ct_level, ct.state_name AS ct_state, ct.locality_name AS ct_locality '
          'FROM court_cases c LEFT JOIN courts ct ON ct.court_id = c.court_id '
          'WHERE c.case_id = ?',
          variables: [Variable.withString(caseId)],
        )
        .getSingleOrNull();
    if (row == null) return null;

    Map<String, dynamic> j = const {};
    final rawNotes = row.data['notes'] as String?;
    if (rawNotes != null && rawNotes.startsWith('{')) {
      try {
        final decoded = jsonDecode(rawNotes) as Map<String, dynamic>;
        final sub = decoded['jurisdiction'];
        if (sub is Map<String, dynamic>) j = sub;
      } catch (_) {}
    }

    return CaseJurisdictionProfile(
      caseId: row.read<String>('case_id'),
      courtId: row.data['court_id'] as String?,
      courtName: row.data['court_name'] as String?,
      courtLevel: (j['court_level'] as String?) ?? (row.data['ct_level'] as String?),
      stateName: (j['state_name'] as String?) ?? (row.data['ct_state'] as String?),
      localityName:
          (j['locality_name'] as String?) ?? (row.data['ct_locality'] as String?),
      subjectJurisdiction: j['subject_jurisdiction'] as String?,
      territorialJurisdiction: j['territorial_jurisdiction'] as String?,
      pecuniaryJurisdiction: j['pecuniary_jurisdiction'] as String?,
      judicialCircuit: j['judicial_circuit'] as String?,
      assignedJudge: j['assigned_judge'] as String?,
      externalCaseNumber: row.data['external_case_number'] as String?,
      filingDate: row.data['filing_date'] as String?,
    );
  }
}
