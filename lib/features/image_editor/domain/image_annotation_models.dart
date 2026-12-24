import 'dart:convert';

/// نمط الفلتر السريع (مطابق لشاشة الماسح الضوئي: بدون / تلقائي / ألوان / رمادي / ظلال / أبيض وأسود).
enum ImageFilterPreset {
  none('none', 'بدون'),
  auto('auto', 'تلقائي'),
  color('color', 'ألوان'),
  greyscale('greyscale', 'رمادي'),
  shadows('shadows', 'إزالة الظلال'),
  blackAndWhite('bw', 'أبيض وأسود');

  const ImageFilterPreset(this.code, this.labelAr);
  final String code;
  final String labelAr;
}

/// نقطة مطبَّعة داخل أبعاد الصورة (0.0 إلى 1.0).
class NormalizedPoint {
  const NormalizedPoint(this.x, this.y);
  final double x;
  final double y;

  Map<String, Object?> toJson() => {'x': x, 'y': y};

  static NormalizedPoint fromJson(Map<String, dynamic> m) => NormalizedPoint(
        ((m['x'] as num?) ?? 0.0).toDouble(),
        ((m['y'] as num?) ?? 0.0).toDouble(),
      );
}

/// رباعي زوايا المستند لتصحيح الميل والمنظور (4 نقاط كما في واجهة القص والتدوير).
class PerspectiveQuad {
  const PerspectiveQuad({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
  });

  static const fullImage = PerspectiveQuad(
    topLeft: NormalizedPoint(0, 0),
    topRight: NormalizedPoint(1, 0),
    bottomRight: NormalizedPoint(1, 1),
    bottomLeft: NormalizedPoint(0, 1),
  );

  final NormalizedPoint topLeft;
  final NormalizedPoint topRight;
  final NormalizedPoint bottomRight;
  final NormalizedPoint bottomLeft;

  Map<String, Object?> toJson() => {
        'topLeft': topLeft.toJson(),
        'topRight': topRight.toJson(),
        'bottomRight': bottomRight.toJson(),
        'bottomLeft': bottomLeft.toJson(),
      };
}

/// نوع التعليق فوق الصورة (طبقة غير مدمّرة لا تعدّل الأصل المصور).
enum ImageAnnotationKind {
  text('text', 'كتابة'),
  erase('erase', 'محو'),
  stamp('stamp', 'تحريك التوقيع والختم'),
  note('note', 'ملاحظة'),
  arrow('arrow', 'سهم'),
  comment('comment', 'تعليق'),
  highlight('highlight', 'تظليل');

  const ImageAnnotationKind(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static ImageAnnotationKind fromCode(String? code) =>
      ImageAnnotationKind.values.firstWhere(
        (e) => e.code == code,
        orElse: () => ImageAnnotationKind.note,
      );
}

/// تعليق أو سهم أو ملاحظة كطبقة فوقية مستقلة عن البكسلات الأصلية.
class ImageAnnotation {
  const ImageAnnotation({
    required this.id,
    required this.kind,
    required this.start,
    this.end,
    required this.text,
    this.size = 0.03,
    this.colorHex = '#E53935',
    required this.createdBy,
    required this.createdAt,
  });

  final String id;
  final ImageAnnotationKind kind;
  final NormalizedPoint start;
  final NormalizedPoint? end;
  final String text;
  final String colorHex;
  final double size; // حجم الخط كنسبة من عرض الورقة
  final String createdBy;
  final String createdAt;

  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind.code,
        'start': start.toJson(),
        if (end != null) 'end': end!.toJson(),
        'text': text,
        'size': size,
        'colorHex': colorHex,
        'createdBy': createdBy,
        'createdAt': createdAt,
      };

  static ImageAnnotation fromJson(Map<String, dynamic> m) => ImageAnnotation(
        id: (m['id'] as String?) ?? '',
        kind: ImageAnnotationKind.fromCode(m['kind'] as String?),
        start: NormalizedPoint.fromJson(
          (m['start'] as Map<String, dynamic>?) ?? const {},
        ),
        end: m['end'] == null
            ? null
            : NormalizedPoint.fromJson(m['end'] as Map<String, dynamic>),
        text: (m['text'] as String?) ?? '',
        size: (m['size'] as num?)?.toDouble() ?? 0.03,
        colorHex: (m['colorHex'] as String?) ?? '#E53935',
        createdBy: (m['createdBy'] as String?) ?? 'local',
        createdAt: (m['createdAt'] as String?) ?? '',
      );
}

/// نوع النسخة المشتقة — يمنع اعتبار النسخة المعدَّلة أصلاً رسمياً.
enum ImageDerivativeKind {
  workingCopy('working_copy', 'نسخة عمل محسَّنة'),
  annotatedCopy('annotated_copy', 'نسخة مشروحة');

  const ImageDerivativeKind(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static ImageDerivativeKind fromCode(String? code) =>
      ImageDerivativeKind.values.firstWhere(
        (e) => e.code == code,
        orElse: () => ImageDerivativeKind.workingCopy,
      );
}

/// سجل نسخة مشتقة محفوظة في `document_versions` مع سلسلة الأصل كاملة.
class ImageDerivativeRecord {
  const ImageDerivativeRecord({
    required this.versionId,
    required this.sourceDocumentId,
    required this.derivativeKind,
    required this.sha256,
    required this.operationsApplied,
    required this.annotations,
    required this.createdAt,
    this.parentVersionId,
    this.note,
  });

  final String versionId;
  final String sourceDocumentId;
  final ImageDerivativeKind derivativeKind;
  final String sha256;
  final List<String> operationsApplied;
  final List<ImageAnnotation> annotations;
  final String createdAt;
  final String? parentVersionId;
  final String? note;

  String encodeMetadataJson() => jsonEncode({
        'derivativeKind': derivativeKind.code,
        'operations': operationsApplied,
        'annotations': [for (final a in annotations) a.toJson()],
        if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
      });
}
