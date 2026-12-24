import 'dart:typed_data';
import '../../features/document_editor/domain/document_ast.dart';
import 'document_exporters.dart';

/// صيغ التصدير المطلوبة في القسم 6.1 بالإضافة إلى تمرير الملف الأصلي كما هو.
enum DocumentExportFormat {
  pdf('pdf', 'المستند النهائي والطباعة'),
  docx('docx', 'التحرير في برامج معالجة النصوص'),
  txt('txt', 'النصوص البسيطة'),
  rtf('rtf', 'نصوص منسقة'),
  xlsx('xlsx', 'الجداول'),
  csv('csv', 'البيانات الجدولية'),
  jpg('jpg', 'الصور والصفحات المصورة'),
  png('png', 'الصور والصفحات المصورة'),
  original('original', 'النسخة الأصلية كما هي');

  const DocumentExportFormat(this.extension, this.usageAr);
  final String extension;
  final String usageAr;
}

/// فصل واضح بين: الاستيراد، الأرشفة، المعاينة، التحرير، التصدير لكل امتداد ملف.
class FileCapabilityProfile {
  const FileCapabilityProfile({
    required this.extension,
    required this.canImport,
    required this.canArchive,
    required this.canPreview,
    required this.canEditInternally,
    required this.supportedExports,
    required this.passThroughOnly,
    required this.noteAr,
  });

  final String extension;
  final bool canImport;
  final bool canArchive;
  final bool canPreview;
  final bool canEditInternally;
  final List<DocumentExportFormat> supportedExports;
  final bool passThroughOnly;
  final String noteAr;
}

/// موجّه الصيغ والمحرر:
/// - يضمن قبول استيراد وأرشفة وتصدير أي امتداد كما هو دون فقد.
/// - يمنع ادعاء القدرة على تحرير كل صيغة ثنائية داخل محرر واحد.
class DocumentFormatRouter {
  static String _normalizeExt(String filenameOrExt) {
    final trimmed = filenameOrExt.trim().toLowerCase();
    final dot = trimmed.lastIndexOf('.');
    return dot >= 0 ? trimmed.substring(dot + 1) : trimmed;
  }

  static FileCapabilityProfile profileFor(String filenameOrExt) {
    final ext = _normalizeExt(filenameOrExt);
    switch (ext) {
      case 'legaldraft':
      case 'json':
        return FileCapabilityProfile(
          extension: ext,
          canImport: true,
          canArchive: true,
          canPreview: true,
          canEditInternally: true,
          supportedExports: const [
            DocumentExportFormat.pdf,
            DocumentExportFormat.docx,
            DocumentExportFormat.txt,
            DocumentExportFormat.rtf,
            DocumentExportFormat.xlsx,
            DocumentExportFormat.csv,
            DocumentExportFormat.jpg,
            DocumentExportFormat.png,
          ],
          passThroughOnly: false,
          noteAr: 'مستند محرر داخلي يدعم التحرير الكامل والتصدير لجميع الصيغ.',
        );
      case 'txt':
      case 'md':
      case 'rtf':
        return FileCapabilityProfile(
          extension: ext,
          canImport: true,
          canArchive: true,
          canPreview: true,
          canEditInternally: true,
          supportedExports: const [
            DocumentExportFormat.pdf,
            DocumentExportFormat.docx,
            DocumentExportFormat.txt,
            DocumentExportFormat.rtf,
          ],
          passThroughOnly: false,
          noteAr: 'ملف نصي يمكن استيراده وتحريره وتصديره بالصيغ النصية والطباعية.',
        );
      case 'csv':
      case 'xlsx':
        return FileCapabilityProfile(
          extension: ext,
          canImport: true,
          canArchive: true,
          canPreview: true,
          canEditInternally: false,
          supportedExports: const [
            DocumentExportFormat.xlsx,
            DocumentExportFormat.csv,
            DocumentExportFormat.original,
          ],
          passThroughOnly: false,
          noteAr: 'بيانات جدولية تُحفظ وتُصدَّر كجداول دون تغيير أصلها.',
        );
      case 'jpg':
      case 'jpeg':
      case 'png':
        return FileCapabilityProfile(
          extension: ext,
          canImport: true,
          canArchive: true,
          canPreview: true,
          canEditInternally: false,
          supportedExports: const [
            DocumentExportFormat.jpg,
            DocumentExportFormat.png,
            DocumentExportFormat.pdf,
            DocumentExportFormat.original,
          ],
          passThroughOnly: false,
          noteAr: 'صورة: يُحفظ الأصل ويُحرَّر فقط عبر نسخ مشتقة غير مدمّرة.',
        );
      case 'pdf':
      case 'docx':
        return FileCapabilityProfile(
          extension: ext,
          canImport: true,
          canArchive: true,
          canPreview: true,
          canEditInternally: false,
          supportedExports: const [
            DocumentExportFormat.original,
            DocumentExportFormat.pdf,
          ],
          passThroughOnly: false,
          noteAr:
              'يُحفظ المستند الأصلي وتُفصل معاينته وأرشفته عن التحرير الداخلي لتفادي إفساد التنسيق.',
        );
      default:
        return FileCapabilityProfile(
          extension: ext.isEmpty ? 'unknown' : ext,
          canImport: true,
          canArchive: true,
          canPreview: false,
          canEditInternally: false,
          supportedExports: const [DocumentExportFormat.original],
          passThroughOnly: true,
          noteAr:
              'لا يوجد محرر داخلي متخصص لهذا الامتداد؛ يدعم النظام استيراده وحفظ نسخته الأصلية وتصديرها كما هي.',
        );
    }
  }

  /// تصدير DocumentAst إلى أي صيغة نصية/جدولية/طباعية مدعومة برمجياً دون إنترنت.
  /// (تصدير JPG/PNG يتم في طبقة العرض الرسومي في Flutter على الجهاز.)
  static Uint8List exportAst(DocumentAst ast, DocumentExportFormat format) {
    switch (format) {
      case DocumentExportFormat.pdf:
        return DocumentExporters.exportAstToPdfBytes(ast);
      case DocumentExportFormat.docx:
        return DocumentExporters.exportAstToDocxBytes(ast);
      case DocumentExportFormat.txt:
        return DocumentExporters.exportAstToTxtBytes(ast);
      case DocumentExportFormat.rtf:
        return DocumentExporters.exportAstToRtfBytes(ast);
      case DocumentExportFormat.csv:
        return DocumentExporters.exportAstToCsvBytes(ast);
      case DocumentExportFormat.xlsx:
        return DocumentExporters.exportAstToXlsxBytes(ast);
      case DocumentExportFormat.jpg:
      case DocumentExportFormat.png:
        throw UnsupportedError(
          'تصدير ${format.extension.toUpperCase()} يتم عبر طبقة الرسم في Flutter على الجهاز (RepaintBoundary / image_derivative_editor).',
        );
      case DocumentExportFormat.original:
        // لا يوجد "أصل" منفصل لمستند أُنشئ داخل المحرر (DocumentAst): نسخته
        // المحفوظة هي الصيغة الوحيدة. تصدير "كما هي" للملفات المستوردة فعلياً
        // (PDF/DOCX/صور) يمر عبر طبقة تخزين المستندات (bytes الأصل المحفوظة
        // كما استوردت)، وليس عبر هذا المحوّل. لا تعيد نص عادي موسوماً خطأً
        // بأنه "الأصل" — ذلك يضلل المستخدم بشأن محتوى الملف الذي حصل عليه.
        throw UnsupportedError(
          'لا يوجد تصدير "أصلي" لمستند محرَّر داخلياً؛ اختر صيغة محددة '
          '(PDF/DOCX/TXT/RTF/...). تصدير "كما هي" للملفات المستوردة يُقرأ '
          'مباشرة من المخزن الأصلي عبر طبقة المستندات.',
        );
    }
  }
}
