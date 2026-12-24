import '../../document_editor/domain/document_ast.dart';

/// اللغة المكتشفة داخل النص المستخرج أو داخل فقرة بعينها.
enum OcrDetectedLanguage {
  arabic('ara', 'العربية', 'rtl'),
  english('eng', 'الإنجليزية', 'ltr'),
  mixed('ara+eng', 'عربي / إنجليزي', 'rtl'),
  unknown('unknown', 'غير محددة', 'rtl');

  const OcrDetectedLanguage(this.code, this.labelAr, this.direction);
  final String code;
  final String labelAr;
  final String direction;
}

/// فقرة مرقَّمة ناتجة عن تقسيم النص المستخرج (لعرضها بجانب الصورة الأصلية كما في واجهة التحرير).
class OcrParagraph {
  const OcrParagraph({
    required this.index,
    required this.text,
    required this.detectedLanguage,
  });

  final int index;
  final String text;
  final OcrDetectedLanguage detectedLanguage;

  String get direction => detectedLanguage.direction;
}

/// وثيقة نص مستخرج مرتبطة بالمستند الأصلي، مع فصل النص الخام عن النص المصحح.
class OcrTextDocument {
  const OcrTextDocument({
    required this.textId,
    required this.sourceDocumentId,
    required this.pageNo,
    required this.languageCode,
    required this.detectedLanguage,
    required this.rawText,
    required this.engine,
    required this.engineVersion,
    required this.reviewStatus,
    required this.createdAt,
    required this.paragraphs,
    this.sourceVersionId,
    this.correctedText,
    this.confidence,
    this.reviewedBy,
    this.reviewedAt,
  });

  final String textId;
  final String sourceDocumentId;
  final String? sourceVersionId;
  final int pageNo;
  final String languageCode;
  final OcrDetectedLanguage detectedLanguage;
  final String rawText;
  final String? correctedText;
  final String engine;
  final String engineVersion;
  final double? confidence;
  final String reviewStatus; // 'ocr_unreviewed' | 'reviewed_corrected'
  final String createdAt;
  final String? reviewedBy;
  final String? reviewedAt;
  final List<OcrParagraph> paragraphs;

  /// النص الفعلي للعرض والنسخ والتصدير (المصحح إن وُجد، وإلا الخام).
  String get effectiveText =>
      (correctedText != null && correctedText!.trim().isNotEmpty)
          ? correctedText!
          : rawText;

  bool get isReviewed => reviewStatus == 'reviewed_corrected';
}

/// معالج نص OCR: التعرف على اللغة العربية/الإنجليزية وتقسيم الفقرات والتحويل إلى DocumentAst للتصدير.
class OcrTextProcessor {
  static final _arabicRegex = RegExp(r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]');
  static final _latinRegex = RegExp(r'[A-Za-z]');

  /// التعرف التلقائي على لغة النص (عربي / إنجليزي / مختلط).
  static OcrDetectedLanguage detectLanguage(String text) {
    final arCount = _arabicRegex.allMatches(text).length;
    final enCount = _latinRegex.allMatches(text).length;
    if (arCount == 0 && enCount == 0) return OcrDetectedLanguage.unknown;
    if (arCount > 0 && enCount == 0) return OcrDetectedLanguage.arabic;
    if (enCount > 0 && arCount == 0) return OcrDetectedLanguage.english;
    final ratio = arCount / (arCount + enCount);
    if (ratio >= 0.85) return OcrDetectedLanguage.arabic;
    if (ratio <= 0.15) return OcrDetectedLanguage.english;
    return OcrDetectedLanguage.mixed;
  }

  /// تقسيم النص المستخرج إلى فقرات مرقمة مع كشف لغة واتجاه كل فقرة.
  static List<OcrParagraph> splitIntoParagraphs(String text) {
    final normalized = text.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) return const [];

    final rawChunks = normalized.split(RegExp(r'\n\s*\n+'));
    final chunks = rawChunks.length > 1
        ? rawChunks
        : normalized.split('\n');

    final paragraphs = <OcrParagraph>[];
    var idx = 1;
    for (final c in chunks) {
      final clean = c.trim();
      if (clean.isEmpty) continue;
      paragraphs.add(
        OcrParagraph(
          index: idx++,
          text: clean,
          detectedLanguage: detectLanguage(clean),
        ),
      );
    }
    return paragraphs;
  }

  /// ينظف شوائب OCR الشكلية دون تغيير الكلمات أو الأرقام.
  static String cleanArabic(String text) {
    const letter = r'[\u0621-\u063A\u0641-\u064A]';
    return text
        .replaceAll(RegExp(r'[\u200E\u200F\u202A-\u202E\u2066-\u2069\r]'), '')
        // التطويل داخل الكلمة فقط؛ يبقى في «هـ» و«174ـ».
        .replaceAll(RegExp('(?<=$letter)\u0640+(?=$letter)'), '')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r' *\n *'), '\n')
        .replaceAll(RegExp(r' +(?=[،؛؟:!,;])'), '')
        .replaceAll(RegExp('(?<=$letter),'), '،')
        .replaceAll(RegExp('(?<=$letter);'), '؛')
        .replaceAll(RegExp('(?<=$letter) ?\\?'), '؟')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  /// دمج أسطر OCR المقطوعة في فقرات: السطر الفارغ أو علامة نهاية الجملة
  /// في آخر السطر تبدأ فقرة جديدة.
  static String reflowLines(String text) {
    final out = <String>[];
    var current = '';
    void flush() {
      if (current.isNotEmpty) out.add(current);
      current = '';
    }

    for (final line in text.split('\n')) {
      final t = line.trim();
      if (t.isEmpty) {
        flush();
        continue;
      }
      current = current.isEmpty ? t : '$current $t';
      if (RegExp(r'[.:!?؟؛]$').hasMatch(t)) flush();
    }
    flush();
    return out.join('\n\n');
  }

  /// تحويل نص OCR (الخام أو المصحح) إلى DocumentAst لتصديره إلى DOCX أو PDF أو TXT.
  static DocumentAst toDocumentAst(
    OcrTextDocument doc, {
    String? title,
    String? header,
  }) {
    final effectiveParagraphs = splitIntoParagraphs(doc.effectiveText);
    return DocumentAst(
      title: title ?? 'نص مستخرج (صفحة ${doc.pageNo})',
      direction: doc.detectedLanguage.direction,
      locale: doc.detectedLanguage == OcrDetectedLanguage.english ? 'en' : 'ar',
      header: header ??
          'مستخرج عبر ${doc.engine} (${doc.isReviewed ? 'تمت المراجعة والتصحيح' : 'غير مراجع'})',
      footer: 'مرتبط بالمستند الأصلي: ${doc.sourceDocumentId}',
      blocks: [
        for (final p in effectiveParagraphs)
          DocumentBlock(
            kind: BlockKind.paragraph,
            text: p.text,
            direction: p.direction,
            align: p.direction == 'rtl'
                ? TextAlignMode.justify
                : TextAlignMode.left,
          ),
      ],
    );
  }
}
