import 'package:drift/drift.dart';
import '../database/db.dart';

class VaultSearchHit {
  const VaultSearchHit({
    required this.entityType,
    required this.entityId,
    required this.title,
    this.subtitle,
  });

  final String entityType; // client | matter | court_case | document | legal_article
  final String entityId;
  final String title;
  final String? subtitle;
}

/// خدمة بحث شامل محلية داخل الخزينة الحالية فقط (دون تسرب بين الخزائن أو استرجاع مستندات محذوفة).
class GlobalSearchService {
  const GlobalSearchService(this._db);

  final VaultDb _db;

  Future<List<VaultSearchHit>> search(String rawQuery, {int limitPerType = 10}) async {
    final q = rawQuery.trim();
    if (q.isEmpty) return const [];
    final like = '%$q%';
    final hits = <VaultSearchHit>[];

    // 1) العملاء
    final clients = await _db.customSelect(
      'SELECT client_id, full_name, client_kind FROM clients '
      "WHERE full_name LIKE ? AND ${_db.clientScope('clients')} LIMIT ?",
      variables: [Variable.withString(like), Variable.withInt(limitPerType)],
    ).get();
    for (final r in clients) {
      hits.add(VaultSearchHit(
        entityType: 'client',
        entityId: r.data['client_id'] as String,
        title: r.data['full_name'] as String,
        subtitle: r.data['client_kind'] as String?,
      ));
    }

    // 2) الملفات القانونية
    final matters = await _db.customSelect(
      'SELECT id, title, domain_code FROM matters '
      'WHERE (title LIKE ? OR subject LIKE ?) AND ${_db.matterScope('matters')} LIMIT ?',
      variables: [
        Variable.withString(like),
        Variable.withString(like),
        Variable.withInt(limitPerType),
      ],
    ).get();
    for (final r in matters) {
      hits.add(VaultSearchHit(
        entityType: 'matter',
        entityId: '${r.data['id']}',
        title: r.data['title'] as String,
        subtitle: r.data['domain_code'] as String?,
      ));
    }

    // 3) القضايا
    final cases = await _db.customSelect(
      'SELECT case_id, subject, external_case_number, status_code FROM court_cases '
      'WHERE (subject LIKE ? OR external_case_number LIKE ?) AND ${_db.caseScope('court_cases')} LIMIT ?',
      variables: [
        Variable.withString(like),
        Variable.withString(like),
        Variable.withInt(limitPerType),
      ],
    ).get();
    for (final r in cases) {
      hits.add(VaultSearchHit(
        entityType: 'court_case',
        entityId: r.data['case_id'] as String,
        title: (r.data['subject'] as String?) ??
            (r.data['external_case_number'] as String?) ??
            (r.data['case_id'] as String),
        subtitle: r.data['status_code'] as String?,
      ));
    }

    // 4) المستندات (غير المحذوفة منطقياً فقط)
    final docs = await _db.customSelect(
      'SELECT document_id, original_name, mime_type FROM documents '
      'WHERE deleted_at IS NULL AND (original_name LIKE ? OR safe_name LIKE ?) '
      'AND ${_db.documentScope('documents')} LIMIT ?',
      variables: [
        Variable.withString(like),
        Variable.withString(like),
        Variable.withInt(limitPerType),
      ],
    ).get();
    for (final r in docs) {
      hits.add(VaultSearchHit(
        entityType: 'document',
        entityId: r.data['document_id'] as String,
        title: r.data['original_name'] as String,
        subtitle: r.data['mime_type'] as String?,
      ));
    }

    // 5) المواد القانونية
    final articles = await _db.customSelect(
      'SELECT article_id, article_no, heading FROM legal_articles '
      'WHERE article_no LIKE ? OR heading LIKE ? OR body LIKE ? LIMIT ?',
      variables: [
        Variable.withString(like),
        Variable.withString(like),
        Variable.withString(like),
        Variable.withInt(limitPerType),
      ],
    ).get();
    for (final r in articles) {
      hits.add(VaultSearchHit(
        entityType: 'legal_article',
        entityId: r.data['article_id'] as String,
        title: 'مادة ${r.data['article_no']}',
        subtitle: r.data['heading'] as String?,
      ));
    }

    return hits;
  }
}
