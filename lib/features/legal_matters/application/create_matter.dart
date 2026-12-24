import '../../../core/database/db.dart';
import '../data/matter_repository.dart';

/// فتح ملف وإسناده في معاملة واحدة: إما ينجحان معاً أو لا يُحفظ شيء.
/// الصلاحية والتحقق من المدخلات يفرضهما المستودع.
class CreateMatter {
  const CreateMatter(this._db, this._matters);

  final VaultDb _db;
  final MatterRepository _matters;

  Future<int> call({
    required String title,
    String domainCode = 'other',
    String? subject,
    String? responsibleUserId,
  }) =>
      _db.transaction(() async {
        final id = await _matters.create(
            title: title, domainCode: domainCode, subject: subject);
        if (responsibleUserId != null) {
          await _matters.setResponsible(id, responsibleUserId);
        }
        return id;
      });
}
