import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/features/settings/data/settings_repository.dart';
import 'package:legaldesk/features/settings/domain/settings_models.dart';

void main() {
  test('حفظ وتحميل الإعدادات وتحديث اللغة والثيم مع فرض سجل التدقيق', () async {
    final db = VaultDb.memory();
    addTearDown(db.close);
    final repo = SettingsRepository(
      db,
      const PermissionGuard(role: AppRole.vaultOwner),
    );

    final initial = await repo.loadSettings();
    expect(initial.language, AppLanguage.arabic);
    expect(initial.auditLoggingEnabled, isTrue);

    final updated = await repo.saveSettings(
      initial.copyWith(
        language: AppLanguage.english,
        themePreference: AppThemePreference.dark,
        primaryColorHex: '#1E3A8A',
        fontScale: 1.2,
        autoLockMinutes: 10,
        auditLoggingEnabled: false, // لا يجب تعطيل التدقيق بصمت
      ),
      actorId: 'owner-1',
    );
    expect(updated.language, AppLanguage.english);
    expect(updated.themePreference, AppThemePreference.dark);
    expect(updated.auditLoggingEnabled, isTrue);

    final auditCount = await db.count('audit_events');
    expect(auditCount, greaterThanOrEqualTo(1));
  });

  test('منع المراجع (viewer) من تعديل سياسات الأمان أو تسجيل نسخة احتياطية', () async {
    final db = VaultDb.memory();
    addTearDown(db.close);
    final repo = SettingsRepository(
      db,
      const PermissionGuard(role: AppRole.viewer),
    );
    final current = await repo.loadSettings();

    expect(
      () => repo.saveSettings(current.copyWith(autoLockMinutes: 60)),
      throwsA(isA<PermissionDeniedError>()),
    );
    expect(
      () => repo.recordBackupEvent(fileName: 'b1.ldb', sizeBytes: 100),
      throwsA(isA<PermissionDeniedError>()),
    );
  });

  test('التحقق من حدود قيم الأمان والخط والنسخ الاحتياطي', () {
    expect(
      () => const AppSettingsModel(fontScale: 2.5).validate(),
      throwsA(isA<ValidationError>()),
    );
    expect(
      () => const AppSettingsModel(autoLockMinutes: 0).validate(),
      throwsA(isA<ValidationError>()),
    );
    expect(
      () => const AppSettingsModel(failedAttemptsLimit: 1).validate(),
      throwsA(isA<ValidationError>()),
    );
    expect(
      () => const AppSettingsModel(primaryColorHex: 'blue').validate(),
      throwsA(isA<ValidationError>()),
    );
  });

  test('تسجيل وعرض سجل النسخ الاحتياطي لمالك الخزينة', () async {
    final db = VaultDb.memory();
    addTearDown(db.close);
    final repo = SettingsRepository(
      db,
      const PermissionGuard(role: AppRole.vaultOwner),
    );

    final entry = await repo.recordBackupEvent(
      fileName: 'vault-2026-12-23.ldb',
      sizeBytes: 4096,
      sha256: 'abc123',
      status: BackupEntryStatus.verified,
      actorId: 'owner-1',
    );
    expect(entry.status, BackupEntryStatus.verified);

    final history = await repo.listBackupHistory();
    expect(history.length, 1);
    expect(history.first.fileName, 'vault-2026-12-23.ldb');
  });
}
