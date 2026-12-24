import 'document_archive_categories.dart';

/// حالة الأرشفة للمستند داخل نظام إدارة الملفات (5.2).
enum DocumentArchiveStatus {
  active('active', 'نشط'),
  pinned('pinned', 'مثبَّت'),
  archived('archived', 'مؤرشف');

  const DocumentArchiveStatus(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static DocumentArchiveStatus fromCode(String? code) =>
      DocumentArchiveStatus.values.firstWhere(
        (e) => e.code == code,
        orElse: () => DocumentArchiveStatus.active,
      );
}

/// بطاقة المستند الكاملة في نظام إدارة الملفات — تغطي الحقول الـ 15 المطلوبة:
/// 1) اسم المستند. 2) التصنيف. 3) الوصف. 4) تاريخ الإنشاء. 5) تاريخ الاستلام.
/// 6) الجهة المصدرة. 7) الشخص صاحب المستند. 8) الملف القانوني المرتبط.
/// 9) القضية المرتبطة. 10) رقم المستند. 11) نوع الملف. 12) حجم الملف.
/// 13) الوسوم. 14) الملاحظات. 15) حالة الأرشفة.
class DocumentFileCard {
  const DocumentFileCard({
    required this.documentId,
    required this.documentName,
    required this.safeName,
    required this.primaryCategory,
    required this.createdAtUtc,
    required this.mimeType,
    required this.sizeBytes,
    required this.sha256,
    required this.archiveStatus,
    this.subCategory,
    this.description,
    this.receivedDate,
    this.issuingAuthority,
    this.holderName,
    this.linkedMatterId,
    this.linkedCaseId,
    this.docNumber,
    this.tags = const [],
    this.notes,
  });

  final String documentId;
  final String documentName; // 1) اسم المستند
  final String safeName;
  final DocumentPrimaryCategory primaryCategory; // 2) التصنيف
  final String? subCategory;
  final String? description; // 3) وصف
  final String createdAtUtc; // 4) تاريخ الإنشاء
  final String? receivedDate; // 5) تاريخ الاستلام
  final String? issuingAuthority; // 6) الجهة المصدرة
  final String? holderName; // 7) الشخص صاحب المستند
  final String? linkedMatterId; // 8) الملف القانوني المرتبط
  final String? linkedCaseId; // 9) القضية المرتبطة
  final String? docNumber; // 10) رقم المستند
  final String mimeType; // 11) نوع الملف
  final int sizeBytes; // 12) حجم الملف
  final List<String> tags; // 13) الوسوم
  final String? notes; // 14) الملاحظات
  final DocumentArchiveStatus archiveStatus; // 15) حالة الأرشفة
  final String sha256;
}
