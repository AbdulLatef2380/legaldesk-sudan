import 'package:drift/drift.dart';
import '../../../core/appearance/appearance.dart';
import '../../../core/database/db.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../domain/settings_models.dart';

/// مستودع الإعدادات والتخصيص والأمان وسجل النسخ الاحتياطي المحلي (Schema v21).
class SettingsRepository {
  SettingsRepository(this._db, this._guard);

  final VaultDb _db;
  final PermissionGuard _guard;

  static const String defaultEncryptionProfile = 'AES-256-GCM+Argon2id-19MiB-2it';

  Future<AppSettingsModel> loadSettings() async {
    final rows = await _db
        .customSelect('SELECT * FROM app_settings WHERE id = 1')
        .get();
    if (rows.isEmpty) {
      final now = nowUtcIso();
      await _db.customInsert(
        'INSERT OR IGNORE INTO app_settings(id, updated_at, updated_by) VALUES (1, ?, ?)',
        variables: [Variable.withString(now), Variable.withString('system')],
      );
      return AppSettingsModel(updatedAt: now, updatedBy: 'system');
    }
    return AppSettingsModel.fromRow(rows.first.data);
  }

  /// حفظ الإعدادات داخل معاملة ذرية مع فرض RBAC لتغييرات الأمان والنسخ الاحتياطي.
  Future<AppSettingsModel> saveSettings(
    AppSettingsModel next, {
    String actorId = 'local',
  }) async {
    next.validate();
    final current = await loadSettings();

    final securityChanged =
        next.autoLockMinutes != current.autoLockMinutes ||
        next.requireBiometric != current.requireBiometric ||
        next.screenshotProtection != current.screenshotProtection ||
        next.failedAttemptsLimit != current.failedAttemptsLimit ||
        next.auditLoggingEnabled != current.auditLoggingEnabled;

    if (securityChanged &&
        !_guard.can(AppPermission.userManage) &&
        _guard.role != AppRole.vaultOwner &&
        _guard.role != AppRole.lawyer) {
      _guard.require(AppPermission.userManage);
    }

    final backupPolicyChanged =
        next.autoBackupEnabled != current.autoBackupEnabled ||
        next.autoBackupIntervalDays != current.autoBackupIntervalDays ||
        next.backupRetentionCount != current.backupRetentionCount ||
        next.backupVerifyAfterCreate != current.backupVerifyAfterCreate;

    if (backupPolicyChanged) {
      _guard.require(AppPermission.backupCreate);
    }

    final now = nowUtcIso();
    // سجل التدقيق إلزامي لحماية النزاهة؛ لا يُسمح بتعطيله بصمت.
    final enforcedAudit = true;

    final saved = await _db.transaction(() async {
      await _db.customStatement(
        '''
INSERT INTO app_settings(
  id, language_code, theme_mode, primary_color_hex, font_family, font_scale,
  compact_mode, default_home_section, auto_lock_minutes, require_biometric,
  screenshot_protection, failed_attempts_limit, audit_logging_enabled,
  auto_backup_enabled, auto_backup_interval_days, backup_retention_count,
  backup_verify_after_create, updated_at, updated_by
) VALUES (1,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
ON CONFLICT(id) DO UPDATE SET
  language_code = excluded.language_code,
  theme_mode = excluded.theme_mode,
  primary_color_hex = excluded.primary_color_hex,
  font_family = excluded.font_family,
  font_scale = excluded.font_scale,
  compact_mode = excluded.compact_mode,
  default_home_section = excluded.default_home_section,
  auto_lock_minutes = excluded.auto_lock_minutes,
  require_biometric = excluded.require_biometric,
  screenshot_protection = excluded.screenshot_protection,
  failed_attempts_limit = excluded.failed_attempts_limit,
  audit_logging_enabled = excluded.audit_logging_enabled,
  auto_backup_enabled = excluded.auto_backup_enabled,
  auto_backup_interval_days = excluded.auto_backup_interval_days,
  backup_retention_count = excluded.backup_retention_count,
  backup_verify_after_create = excluded.backup_verify_after_create,
  updated_at = excluded.updated_at,
  updated_by = excluded.updated_by
''',
        [
          next.language.code,
          next.themePreference.code,
          next.primaryColorHex,
          next.fontFamily,
          next.fontScale,
          next.compactMode ? 1 : 0,
          next.defaultHomeSection,
          next.autoLockMinutes,
          next.requireBiometric ? 1 : 0,
          next.screenshotProtection ? 1 : 0,
          next.failedAttemptsLimit,
          enforcedAudit ? 1 : 0,
          next.autoBackupEnabled ? 1 : 0,
          next.autoBackupIntervalDays,
          next.backupRetentionCount,
          next.backupVerifyAfterCreate ? 1 : 0,
          now,
          actorId,
        ],
      );

      await _db.logAudit(
        action: securityChanged
            ? 'settings.security_update'
            : backupPolicyChanged
                ? 'settings.backup_policy_update'
                : 'settings.update',
        entityType: 'app_settings',
        entityId: '1',
        actorId: actorId,
      );

      return next.copyWith(
        auditLoggingEnabled: enforcedAudit,
        updatedAt: now,
        updatedBy: actorId,
      );
    });
    appAppearance.value = saved;
    return saved;
  }

  Future<List<BackupHistoryEntry>> listBackupHistory({int limit = 25}) async {
    final rows = await _db.customSelect(
      'SELECT * FROM backup_history ORDER BY created_at DESC LIMIT ?',
      variables: [Variable.withInt(limit)],
    ).get();
    return rows.map((r) => BackupHistoryEntry.fromRow(r.data)).toList();
  }

  Future<BackupHistoryEntry> recordBackupEvent({
    required String fileName,
    required int sizeBytes,
    String? sha256,
    int schemaVersion = VaultDb.currentSchemaVersion,
    String encryptionProfile = defaultEncryptionProfile,
    BackupEntryStatus status = BackupEntryStatus.created,
    String? notes,
    String actorId = 'local',
  }) async {
    _guard.require(AppPermission.backupCreate);
    final id = newUuidV4();
    final now = nowUtcIso();

    return _db.transaction(() async {
      await _db.customInsert(
        '''
INSERT INTO backup_history(
  backup_id, file_name, size_bytes, sha256, schema_version,
  encryption_profile, status, notes, created_by, created_at
) VALUES (?,?,?,?,?,?,?,?,?,?)
''',
        variables: [
          Variable.withString(id),
          Variable.withString(fileName),
          Variable.withInt(sizeBytes),
          Variable<String>(sha256),
          Variable.withInt(schemaVersion),
          Variable.withString(encryptionProfile),
          Variable.withString(status.code),
          Variable<String>(notes),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'backup.${status.code}',
        entityType: 'backup_history',
        entityId: id,
        actorId: actorId,
      );
      return BackupHistoryEntry(
        backupId: id,
        fileName: fileName,
        sizeBytes: sizeBytes,
        sha256: sha256,
        schemaVersion: schemaVersion,
        encryptionProfile: encryptionProfile,
        status: status,
        notes: notes,
        createdBy: actorId,
        createdAt: now,
      );
    });
  }
}
