import '../../documents/data/document_operations_repository.dart';

/// الحذف النهائي لا يتم إلا بعد إعادة المصادقة.
class PermanentlyDelete {
  const PermanentlyDelete(this._repo, this._reauth);

  final DocumentOperationsRepository _repo;
  final Future<bool> Function() _reauth;

  /// false إذا أُلغيت المصادقة أو فشلت.
  Future<bool> call({required String trashId, required String reason}) async {
    if (!await _reauth()) return false;
    await _repo.permanentlyDeleteFromTrash(
        trashId: trashId, confirmedTwice: true, reason: reason);
    return true;
  }
}
