import 'dart:io';
import 'dart:typed_data';
import '../../../core/storage/saf_service.dart';

/// ينسخ ملف النسخة المشفرة إلى مكان يختاره المستخدم خارج التطبيق (SAF / USB OTG).
/// يعيد false إذا ألغى المستخدم أو تعذر الحفظ؛ النسخة الداخلية تبقى في الحالتين.
Future<bool> exportBackupFile(
  File file, {
  SafService saf = const MethodChannelSafService(),
}) async {
  try {
    if (saf is MethodChannelSafService) {
      return await saf.saveExportPath(file.uri.pathSegments.last, file.path);
    }
    return await saf.saveExportFile(
      fileName: file.uri.pathSegments.last,
      mimeType: 'application/octet-stream',
      bytes: Uint8List.fromList(await file.readAsBytes()),
    );
  } catch (_) {
    return false;
  }
}

String backupExportMessage(bool exported) => exported
    ? 'حُفظت النسخة خارج التطبيق.'
    : 'تنبيه: النسخة داخل التطبيق فقط، وتضيع بحذفه أو فقدان الجهاز.';
