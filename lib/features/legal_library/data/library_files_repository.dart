import 'dart:convert';
import 'dart:typed_data';
import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/app_error.dart';
import '../../../core/security/ids.dart';
import '../../../core/storage/vault.dart';
import '../domain/sudan_laws_models.dart';

/// تصنيفات ملفات المكتبة (الرمز جزء من المعرّف فلا يُغيَّر).
const libraryFileCategories = <String, String>{
  'law': 'تشريعات',
  'gazette': 'الجريدة الرسمية',
  'judgment': 'أحكام وسوابق',
  'fiqh': 'فقه وشريعة',
  'reference': 'مراجع ودراسات',
  'form': 'نماذج',
  'lesson': 'دروس',
};

class LibraryFile {
  const LibraryFile(this.id, this.title, this.publisher, this.url, this.addedAt,
      this.status, this.reviewedAt, this.notes);
  final String id, title, publisher, addedAt, notes;
  final String? url, reviewedAt;
  final LegalReviewStatus status;
  String get category => libraryFileCategories[id.split('_')[1]] ?? 'أخرى';
}

/// ملفات المكتبة للدراسة دون اتصال: الملف مشفر داخل الخزينة، وبياناته في
/// `legal_sources`، فلا يلزم ترحيل لقاعدة البيانات.
class LibraryFilesRepository {
  LibraryFilesRepository(this._db, this._session, this._guard, {this.actorId = 'local'});

  final VaultDb _db;
  final VaultSession _session;
  final PermissionGuard _guard;
  final String actorId;

  static const maxBytes = 25 * 1024 * 1024;

  /// نوع الملف من محتواه لا من اسمه؛ null إن لم تمكن معاينته.
  static String? mimeOf(String name, List<int> b) {
    bool starts(List<int> m) =>
        b.length >= m.length && List.generate(m.length, (i) => b[i] == m[i]).every((x) => x);
    if (starts(const [0x25, 0x50, 0x44, 0x46])) return 'application/pdf';
    if (starts(const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
    if (starts(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
    if (name.toLowerCase().endsWith('.txt')) {
      try {
        utf8.decode(b);
        return 'text/plain';
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  Future<String> add({
    required String category,
    required String fileName,
    required Uint8List bytes,
    required String title,
    required String publisher,
    String? url,
  }) async {
    _guard.require(AppPermission.documentImport);
    if (!libraryFileCategories.containsKey(category)) {
      throw const ValidationError('تصنيف غير معروف.');
    }
    if (title.trim().isEmpty || publisher.trim().isEmpty) {
      throw const ValidationError('العنوان والمصدر مطلوبان.');
    }
    if (bytes.length > maxBytes) {
      throw const ValidationError('الملف أكبر من 25 ميغابايت.');
    }
    if (mimeOf(fileName, bytes) == null) {
      throw const ValidationError('المعاينة تدعم PDF وPNG وJPG وTXT فقط.');
    }
    final hash = await sha256Hex(bytes);
    final same = await _db.customSelect(
      "SELECT source_id FROM legal_sources WHERE source_file_sha256 = ? AND substr(source_id,1,8) = 'libfile_'",
      variables: [Variable.withString(hash)],
    ).get();
    if (same.isNotEmpty) throw const ValidationError('هذا الملف مضاف مسبقاً.');

    final id = 'libfile_${category}_${newUuidV4()}';
    await _session.put(id, bytes);
    try {
      await _db.transaction(() async {
        await _db.customInsert(
          'INSERT INTO legal_sources(source_id, official_title, publisher, source_url, '
          'retrieved_at, source_file_sha256) VALUES (?,?,?,?,?,?)',
          variables: [
            Variable.withString(id),
            Variable.withString(title.trim()),
            Variable.withString(publisher.trim()),
            Variable<String>((url ?? '').trim().isEmpty ? null : url!.trim()),
            Variable.withString(nowUtcIso()),
            Variable.withString(hash),
          ],
        );
        await _db.logAudit(
            action: 'library.file_add', entityType: 'legal_source', entityId: id, actorId: actorId);
      });
    } catch (_) {
      await _session.remove(id);
      rethrow;
    }
    return id;
  }

  Future<List<LibraryFile>> list({String query = ''}) async {
    final like = '%${query.trim()}%';
    final rows = await _db.customSelect(
      "SELECT * FROM legal_sources WHERE substr(source_id,1,8) = 'libfile_' "
      "AND (official_title LIKE ? OR publisher LIKE ? OR IFNULL(notes_about_amendments,'') LIKE ?) "
      'ORDER BY official_title',
      variables: List.generate(3, (_) => Variable.withString(like)),
    ).get();
    return [
      for (final r in rows)
        LibraryFile(
          r.data['source_id'] as String,
          r.data['official_title'] as String,
          r.data['publisher'] as String,
          r.data['source_url'] as String?,
          r.data['retrieved_at'] as String,
          LegalReviewStatus.fromCode(r.data['legal_review_status'] as String?),
          r.data['reviewed_at'] as String?,
          (r.data['notes_about_amendments'] as String?) ?? '',
        ),
    ];
  }

  /// فك التشفير مع التحقق من البصمة المسجلة عند الإضافة.
  Future<Uint8List> read(String id) async {
    final row = await _db.customSelect(
      'SELECT source_file_sha256 FROM legal_sources WHERE source_id = ?',
      variables: [Variable.withString(id)],
    ).getSingleOrNull();
    if (row == null || !await _session.exists(id)) {
      throw const NotFoundError('الملف غير موجود.');
    }
    final bytes = Uint8List.fromList(await _session.get(id));
    if (await sha256Hex(bytes) != row.data['source_file_sha256']) {
      throw const ValidationError('الملف لا يطابق بصمته الأصلية.');
    }
    return bytes;
  }

  /// حذف نهائي للملف وبياناته. يُرفض إن كان مصدراً مسجلاً لمادة أو معاملة أو درس.
  Future<void> delete(String id) async {
    _guard.require(AppPermission.permanentDelete);
    if (!id.startsWith('libfile_')) throw const ValidationError('ليس ملف دراسة.');
    await _db.transaction(() async {
      for (final table in const [
        'legal_instruments',
        'legal_content_versions',
        'government_guides',
        'lessons_glossary',
      ]) {
        final used = await _db.customSelect(
          'SELECT 1 FROM $table WHERE source_id = ? LIMIT 1',
          variables: [Variable.withString(id)],
        ).get();
        if (used.isNotEmpty) {
          throw const ValidationError('لا يمكن الحذف: الملف مسجل مصدراً لمحتوى في المكتبة.');
        }
      }
      await _db.customUpdate(
        'DELETE FROM legal_sources WHERE source_id = ?',
        variables: [Variable.withString(id)],
      );
      await _db.logAudit(
          action: 'library.file_delete', entityType: 'legal_source', entityId: id, actorId: actorId);
    });
    // بعد نجاح حذف السجل، فلا يبقى سجل يشير إلى ملف مفقود.
    await _session.remove(id);
  }

  Future<void> saveNotes(String id, String notes) async {
    _guard.require(AppPermission.documentImport);
    await _db.customUpdate(
      'UPDATE legal_sources SET notes_about_amendments = ? WHERE source_id = ?',
      variables: [Variable.withString(notes.trim()), Variable.withString(id)],
    );
  }

  Future<void> setStatus(String id, LegalReviewStatus status) async {
    _guard.require(AppPermission.documentImport);
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE legal_sources SET legal_review_status = ?, reviewed_at = ? WHERE source_id = ?',
        variables: [
          Variable.withString(status.code),
          Variable<String>(
              status == LegalReviewStatus.reviewedBySpecialist ? nowUtcIso() : null),
          Variable.withString(id),
        ],
      );
      await _db.logAudit(
          action: 'library.file_review',
          entityType: 'legal_source',
          entityId: id,
          actorId: actorId,
          reason: status.code);
    });
  }
}
