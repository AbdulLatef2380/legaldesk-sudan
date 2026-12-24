import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../domain/lawyer_models.dart';

/// مستودع المحامين والوكلاء داخل الخزينة الحالية (مربوط بجدولي `local_users` و`case_parties`).
class LawyersRepository {
  const LawyersRepository(this._db);

  final VaultDb _db;

  Future<List<LawyerProfileRecord>> listLawyers() async {
    final rows = await _db.customSelect(
      '''
SELECT u.user_id, u.display_name, u.role_code, u.status,
       COUNT(cp.case_id) AS active_cases_count
FROM local_users u
LEFT JOIN case_parties cp ON cp.represented_by = u.display_name
WHERE u.role_code IN ('lawyer', 'vault_owner')
GROUP BY u.user_id, u.display_name, u.role_code, u.status
ORDER BY u.display_name ASC
''',
    ).get();

    return rows.map((r) {
      final d = r.data;
      return LawyerProfileRecord(
        userId: d['user_id'] as String,
        displayName: d['display_name'] as String,
        roleCode: d['role_code'] as String,
        isActive: (d['status'] as String?) == 'active',
        activeCasesCount: (d['active_cases_count'] as int?) ?? 0,
      );
    }).toList();
  }

  Future<List<String>> listCasesRepresentedBy(String lawyerName) async {
    final rows = await _db.customSelect(
      'SELECT DISTINCT case_id FROM case_parties WHERE represented_by = ?',
      variables: [Variable.withString(lawyerName.trim())],
    ).get();
    return rows.map((r) => r.data['case_id'] as String).toList();
  }
}
