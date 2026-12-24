import '../../../core/security/app_error.dart';

enum AppLanguage {
  arabic('ar', 'العربية', 'Arabic'),
  english('en', 'الإنجليزية', 'English');

  const AppLanguage(this.code, this.labelAr, this.labelEn);
  final String code;
  final String labelAr;
  final String labelEn;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;

  static AppLanguage fromCode(String code) =>
      code == 'en' ? AppLanguage.english : AppLanguage.arabic;
}

enum AppThemePreference {
  system('system', 'تلقائي (حسب النظام)', 'System Default'),
  light('light', 'فاتح', 'Light'),
  dark('dark', 'داكن', 'Dark');

  const AppThemePreference(this.code, this.labelAr, this.labelEn);
  final String code;
  final String labelAr;
  final String labelEn;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;

  static AppThemePreference fromCode(String code) => switch (code) {
        'light' => AppThemePreference.light,
        'dark' => AppThemePreference.dark,
        _ => AppThemePreference.system,
      };
}

enum BackupEntryStatus {
  created('created', 'تم الإنشاء', 'Created'),
  verified('verified', 'تم التحقق', 'Verified'),
  restored('restored', 'تمت الاستعادة', 'Restored'),
  failed('failed', 'فشلت', 'Failed');

  const BackupEntryStatus(this.code, this.labelAr, this.labelEn);
  final String code;
  final String labelAr;
  final String labelEn;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;

  static BackupEntryStatus fromCode(String code) => switch (code) {
        'verified' => BackupEntryStatus.verified,
        'restored' => BackupEntryStatus.restored,
        'failed' => BackupEntryStatus.failed,
        _ => BackupEntryStatus.created,
      };
}

class ThemeColorPreset {
  const ThemeColorPreset({
    required this.hex,
    required this.labelAr,
    required this.labelEn,
  });

  final String hex;
  final String labelAr;
  final String labelEn;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;

  static const List<ThemeColorPreset> defaults = [
    ThemeColorPreset(hex: '#334155', labelAr: 'رمادي جرافيت', labelEn: 'Graphite'),
    ThemeColorPreset(hex: '#1E3A8A', labelAr: 'أزرق قضائي', labelEn: 'Judicial Navy'),
    ThemeColorPreset(hex: '#1F6F54', labelAr: 'أخضر', labelEn: 'Green'),
    ThemeColorPreset(hex: '#7C2D12', labelAr: 'عنابي', labelEn: 'Maroon'),
  ];
}

/// نموذج إعدادات التطبيق الكاملة (اللغة، الثيم، التخصيص، الأمان، والنسخ الاحتياطي).
class AppSettingsModel {
  const AppSettingsModel({
    this.language = AppLanguage.arabic,
    this.themePreference = AppThemePreference.system,
    this.primaryColorHex = '#334155',
    this.fontFamily = 'Traditional Arabic',
    this.fontScale = 1.0,
    this.compactMode = false,
    this.defaultHomeSection = 'dashboard',
    this.autoLockMinutes = 5,
    this.requireBiometric = false,
    this.screenshotProtection = true,
    this.failedAttemptsLimit = 5,
    this.auditLoggingEnabled = true,
    this.autoBackupEnabled = false,
    this.autoBackupIntervalDays = 7,
    this.backupRetentionCount = 5,
    this.backupVerifyAfterCreate = true,
    this.updatedAt = '',
    this.updatedBy = 'local',
  });

  final AppLanguage language;
  final AppThemePreference themePreference;
  final String primaryColorHex;
  final String fontFamily;
  final double fontScale;
  final bool compactMode;
  final String defaultHomeSection;

  final int autoLockMinutes;
  final bool requireBiometric;
  final bool screenshotProtection;
  final int failedAttemptsLimit;
  final bool auditLoggingEnabled;

  final bool autoBackupEnabled;
  final int autoBackupIntervalDays;
  final int backupRetentionCount;
  final bool backupVerifyAfterCreate;

  final String updatedAt;
  final String updatedBy;

  /// الأخضر الافتراضي القديم (المخزَّن في قواعد البيانات السابقة) يصبح جرافيت.
  static String _accentFrom(String? hex) =>
      hex == null || hex == '#14532D' ? '#334155' : hex;

  static const List<String> supportedFonts = [
    'Traditional Arabic',
    'Cairo',
    'Amiri',
    'System',
  ];

  static final RegExp _hexPattern = RegExp(r'^#[0-9A-Fa-f]{6}$');

  void validate() {
    if (!_hexPattern.hasMatch(primaryColorHex)) {
      throw ValidationError('صيغة اللون الأساسي غير صالحة (يجب أن تكون #RRGGBB).');
    }
    if (fontScale < 0.8 || fontScale > 1.6) {
      throw ValidationError('مقياس الخط يجب أن يكون بين 0.8 و1.6.');
    }
    if (autoLockMinutes < 1 || autoLockMinutes > 120) {
      throw ValidationError('مهلة القفل التلقائي يجب أن تكون بين 1 و120 دقيقة.');
    }
    if (failedAttemptsLimit < 3 || failedAttemptsLimit > 20) {
      throw ValidationError('حد المحاولات الفاشلة يجب أن يكون بين 3 و20 محاولة.');
    }
    if (autoBackupIntervalDays < 1 || autoBackupIntervalDays > 90) {
      throw ValidationError('فترة النسخ الاحتياطي التلقائي يجب أن تكون بين 1 و90 يوماً.');
    }
    if (backupRetentionCount < 1 || backupRetentionCount > 30) {
      throw ValidationError('عدد النسخ الاحتياطية المحتفظ بها يجب أن يكون بين 1 و30.');
    }
  }

  AppSettingsModel copyWith({
    AppLanguage? language,
    AppThemePreference? themePreference,
    String? primaryColorHex,
    String? fontFamily,
    double? fontScale,
    bool? compactMode,
    String? defaultHomeSection,
    int? autoLockMinutes,
    bool? requireBiometric,
    bool? screenshotProtection,
    int? failedAttemptsLimit,
    bool? auditLoggingEnabled,
    bool? autoBackupEnabled,
    int? autoBackupIntervalDays,
    int? backupRetentionCount,
    bool? backupVerifyAfterCreate,
    String? updatedAt,
    String? updatedBy,
  }) =>
      AppSettingsModel(
        language: language ?? this.language,
        themePreference: themePreference ?? this.themePreference,
        primaryColorHex: primaryColorHex ?? this.primaryColorHex,
        fontFamily: fontFamily ?? this.fontFamily,
        fontScale: fontScale ?? this.fontScale,
        compactMode: compactMode ?? this.compactMode,
        defaultHomeSection: defaultHomeSection ?? this.defaultHomeSection,
        autoLockMinutes: autoLockMinutes ?? this.autoLockMinutes,
        requireBiometric: requireBiometric ?? this.requireBiometric,
        screenshotProtection: screenshotProtection ?? this.screenshotProtection,
        failedAttemptsLimit: failedAttemptsLimit ?? this.failedAttemptsLimit,
        auditLoggingEnabled: auditLoggingEnabled ?? this.auditLoggingEnabled,
        autoBackupEnabled: autoBackupEnabled ?? this.autoBackupEnabled,
        autoBackupIntervalDays:
            autoBackupIntervalDays ?? this.autoBackupIntervalDays,
        backupRetentionCount: backupRetentionCount ?? this.backupRetentionCount,
        backupVerifyAfterCreate:
            backupVerifyAfterCreate ?? this.backupVerifyAfterCreate,
        updatedAt: updatedAt ?? this.updatedAt,
        updatedBy: updatedBy ?? this.updatedBy,
      );

  factory AppSettingsModel.fromRow(Map<String, Object?> r) => AppSettingsModel(
        language: AppLanguage.fromCode((r['language_code'] as String?) ?? 'ar'),
        themePreference:
            AppThemePreference.fromCode((r['theme_mode'] as String?) ?? 'system'),
        primaryColorHex: _accentFrom(r['primary_color_hex'] as String?),
        fontFamily: (r['font_family'] as String?) ?? 'Traditional Arabic',
        fontScale: (r['font_scale'] as num?)?.toDouble() ?? 1.0,
        compactMode: ((r['compact_mode'] as int?) ?? 0) == 1,
        defaultHomeSection: (r['default_home_section'] as String?) ?? 'dashboard',
        autoLockMinutes: (r['auto_lock_minutes'] as int?) ?? 5,
        requireBiometric: ((r['require_biometric'] as int?) ?? 0) == 1,
        screenshotProtection: ((r['screenshot_protection'] as int?) ?? 1) == 1,
        failedAttemptsLimit: (r['failed_attempts_limit'] as int?) ?? 5,
        auditLoggingEnabled: ((r['audit_logging_enabled'] as int?) ?? 1) == 1,
        autoBackupEnabled: ((r['auto_backup_enabled'] as int?) ?? 0) == 1,
        autoBackupIntervalDays: (r['auto_backup_interval_days'] as int?) ?? 7,
        backupRetentionCount: (r['backup_retention_count'] as int?) ?? 5,
        backupVerifyAfterCreate:
            ((r['backup_verify_after_create'] as int?) ?? 1) == 1,
        updatedAt: (r['updated_at'] as String?) ?? '',
        updatedBy: (r['updated_by'] as String?) ?? 'local',
      );
}

class BackupHistoryEntry {
  const BackupHistoryEntry({
    required this.backupId,
    required this.fileName,
    required this.sizeBytes,
    this.sha256,
    required this.schemaVersion,
    required this.encryptionProfile,
    required this.status,
    this.notes,
    required this.createdBy,
    required this.createdAt,
  });

  final String backupId;
  final String fileName;
  final int sizeBytes;
  final String? sha256;
  final int schemaVersion;
  final String encryptionProfile;
  final BackupEntryStatus status;
  final String? notes;
  final String createdBy;
  final String createdAt;

  factory BackupHistoryEntry.fromRow(Map<String, Object?> r) =>
      BackupHistoryEntry(
        backupId: r['backup_id'] as String,
        fileName: r['file_name'] as String,
        sizeBytes: r['size_bytes'] as int,
        sha256: r['sha256'] as String?,
        schemaVersion: r['schema_version'] as int,
        encryptionProfile: r['encryption_profile'] as String,
        status: BackupEntryStatus.fromCode((r['status'] as String?) ?? 'created'),
        notes: r['notes'] as String?,
        createdBy: r['created_by'] as String,
        createdAt: r['created_at'] as String,
      );
}
