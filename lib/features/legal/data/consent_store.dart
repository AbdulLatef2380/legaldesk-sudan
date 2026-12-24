import 'dart:convert';
import 'dart:io';
import '../domain/legal_documents.dart';

class ConsentRecord {
  const ConsentRecord(this.termsVersion, this.privacyVersion, this.acceptedAt);
  final String termsVersion;
  final String privacyVersion;
  final String acceptedAt;

  Map<String, Object?> toJson() => {
        'terms_version': termsVersion,
        'privacy_version': privacyVersion,
        'accepted_at': acceptedAt,
      };
}

/// سجل موافقة محلي، مستقل عن الخزائن وقواعد بياناتها.
class ConsentStore {
  ConsentStore(this.file,
      {this.termsVersion = kTermsVersion, this.privacyVersion = kPrivacyVersion});

  final File file;
  final String termsVersion;
  final String privacyVersion;

  Future<List<ConsentRecord>> history() async {
    try {
      if (!await file.exists()) return const [];
      final list = jsonDecode(await file.readAsString()) as List<dynamic>;
      return [
        for (final m in list.cast<Map<String, dynamic>>())
          ConsentRecord(m['terms_version'] as String, m['privacy_version'] as String,
              m['accepted_at'] as String),
      ];
    } catch (_) {
      // ملف تالف: تُطلب الموافقة من جديد دون المساس بأي بيانات أخرى.
      return const [];
    }
  }

  Future<bool> isCurrent() async {
    final h = await history();
    return h.isNotEmpty &&
        h.last.termsVersion == termsVersion &&
        h.last.privacyVersion == privacyVersion;
  }

  Future<void> accept({DateTime? now}) async {
    final all = [
      ...await history(),
      ConsentRecord(termsVersion, privacyVersion,
          (now ?? DateTime.now()).toUtc().toIso8601String()),
    ];
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode([for (final r in all) r.toJson()]), flush: true);
    await tmp.rename(file.path);
  }
}
