import 'dart:convert';
import '../../../core/storage/vault.dart';

/// مسودة استرجاع واحدة لكل مستخدم.
abstract class DraftStore {
  Future<void> save(String json);
  Future<String?> load();
  Future<void> clear();
}

/// تُحفظ المسودة مشفرة بمفتاح الخزينة مثل بقية ملفاتها.
class VaultDraftStore implements DraftStore {
  VaultDraftStore(this.session, String userId)
      : _name = 'editor_recovery_${userId.replaceAll(RegExp(r'[^\w-]'), '_')}';

  final VaultSession session;
  final String _name;

  /// تُنفَّذ الكتابة والحذف بالتتابع لأنهما يشتركان في ملف مؤقت واحد.
  static Future<void> _queue = Future.value();

  Future<void> _inOrder(Future<void> Function() op) {
    final next = _queue.then((_) => op());
    _queue = next.catchError((Object _) {});
    return next;
  }

  @override
  Future<void> save(String json) =>
      _inOrder(() => session.put(_name, utf8.encode(json)));

  @override
  Future<String?> load() async => await session.exists(_name)
      ? utf8.decode(await session.get(_name))
      : null;

  @override
  Future<void> clear() => _inOrder(() => session.remove(_name));
}
