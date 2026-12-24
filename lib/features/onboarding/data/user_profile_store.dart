import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../core/storage/vault.dart';
import '../../legal/data/consent_store.dart';

/// اسم العرض الحالي للواجهة؛ فارغ يعني بلا تحية باسم.
final userDisplayName = ValueNotifier<String>('');

/// ملف المستخدم على مستوى الجهاز: اسم العرض فقط.
/// نوع العمل لا يُحفظ هنا، بل في بيانات كل خزينة.
class UserProfileStore {
  UserProfileStore(this.file);
  final File file;

  static const maxNameLength = 40;

  Future<String> loadName() async {
    try {
      final m = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return (m['display_name'] as String?)?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<void> saveName(String name) async {
    var clean = name.trim();
    if (clean.runes.length > maxNameLength) {
      clean = String.fromCharCodes(clean.runes.take(maxNameLength)).trim();
    }
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode({'display_name': clean}), flush: true);
    await tmp.rename(file.path);
    userDisplayName.value = clean;
  }

  /// المستخدم الجديد وحده: لا ملف مستخدم، ولا خزائن، ولا موافقة سابقة.
  Future<bool> isNewUser(VaultService vaults, ConsentStore? consent) async {
    if (await file.exists()) return false;
    if ((await vaults.listMeta()).isNotEmpty) return false;
    if (consent != null && (await consent.history()).isNotEmpty) return false;
    return true;
  }
}
