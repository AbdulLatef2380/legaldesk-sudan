/// العمليات الـ 12 المطلوبة في قسم 5.3 من نظام الأرشيف وإدارة الملفات.
enum DocumentOperationType {
  importDoc('import', 'استيراد'),
  createFolder('create_folder', 'إنشاء مجلد'),
  pin('pin', 'تثبيت'),
  archive('archive', 'أرشفة'),
  edit('edit', 'تحرير'),
  copy('copy', 'نسخ'),
  move('move', 'نقل'),
  share('share', 'مشاركة'),
  exportDoc('export', 'تصدير'),
  delete('delete', 'حذف'),
  restoreVersion('restore_version', 'استعادة النسخ'),
  globalSearch('global_search', 'بحث شامل');

  const DocumentOperationType(this.code, this.labelAr);
  final String code;
  final String labelAr;
}

/// قناة المشاركة المحلية (دون إنترنت / دون رفع سحابي).
enum DocumentShareChannel {
  localExport('local_export', 'تصدير محلي'),
  printCopy('print', 'نسخة مطبوعة'),
  handDelivery('hand_delivery', 'تسليم يدوي'),
  emailDraft('email_draft', 'مسودة بريد');

  const DocumentShareChannel(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static DocumentShareChannel fromCode(String? code) =>
      DocumentShareChannel.values.firstWhere(
        (e) => e.code == code,
        orElse: () => DocumentShareChannel.localExport,
      );
}

/// سياسة التعامل مع ارتباطات القضايا/الملفات عند حذف مجلد.
enum FolderLinkResolution {
  /// منع حذف المجلد إذا احتوى (أو احتوت مجلداته الفرعية) على مستند مرتبط بقضية/ملف.
  blockIfLinked,

  /// فصل المستندات عن المجلد مع الإبقاء عليها كاملة بكافة روابطها القضائية، ثم حذف المجلد منطقياً.
  detachKeepDocuments,
}

/// مستند مرتبط بقضية أو ملف قانوني يعيق الحذف الصامت للمجلد.
class FolderDeleteConflict {
  const FolderDeleteConflict({
    required this.folderId,
    required this.documentId,
    required this.documentName,
    required this.linkedEntityType,
    required this.linkedEntityId,
  });

  final String folderId;
  final String documentId;
  final String documentName;
  final String linkedEntityType;
  final String linkedEntityId;
}

/// نتيجة محاولة حذف مجلد (حذف منطقي آمن).
class FolderDeleteResult {
  const FolderDeleteResult({
    required this.deleted,
    required this.requiresWarning,
    this.trashId,
    this.detachedDocumentCount = 0,
    this.conflicts = const [],
    this.warningMessageAr,
  });

  final bool deleted;
  final bool requiresWarning;
  final String? trashId;
  final int detachedDocumentCount;
  final List<FolderDeleteConflict> conflicts;
  final String? warningMessageAr;
}

/// عنصر في سلة المحذوفات مع هوية الحاذف وموعد الحذف وسياسة الاستعادة.
class TrashEntry {
  const TrashEntry({
    required this.trashId,
    required this.entityType,
    required this.entityId,
    required this.deletedAt,
    required this.deletedBy,
    required this.deletionReason,
    required this.status,
    this.restoreUntil,
    this.displayName,
  });

  final String trashId;
  final String entityType; // 'document' | 'folder'
  final String entityId;
  final String deletedAt;
  final String deletedBy;
  final String deletionReason;
  final String status; // 'in_trash' | 'restored' | 'purged'
  final String? restoreUntil;
  final String? displayName;
}

/// سياسة سلة المحذوفات والحذف النهائي.
class TrashRetentionPolicy {
  const TrashRetentionPolicy({
    required this.policyKey,
    required this.retentionDays,
    required this.requireDoubleConfirm,
    required this.blockLinkedFolderDelete,
    required this.updatedBy,
    required this.updatedAt,
  });

  final String policyKey;
  final int retentionDays;
  final bool requireDoubleConfirm;
  final bool blockLinkedFolderDelete;
  final String updatedBy;
  final String updatedAt;
}

/// سجل مشاركة محلي لمستند (دون إنترنت).
class DocumentShareRecord {
  const DocumentShareRecord({
    required this.shareId,
    required this.documentId,
    required this.sharedTo,
    required this.shareChannel,
    required this.sharedBy,
    required this.sharedAt,
    this.purpose,
    this.notes,
  });

  final String shareId;
  final String documentId;
  final String sharedTo;
  final DocumentShareChannel shareChannel;
  final String sharedBy;
  final String sharedAt;
  final String? purpose;
  final String? notes;
}

/// نتيجة بحث شامل (مستند / مجلد / وسم).
class GlobalSearchHit {
  const GlobalSearchHit({
    required this.entityType,
    required this.entityId,
    required this.title,
    required this.matchedIn,
    this.subtitle,
    this.isTrashed = false,
  });

  final String entityType; // 'document' | 'folder'
  final String entityId;
  final String title;
  final String matchedIn;
  final String? subtitle;
  final bool isTrashed;
}
