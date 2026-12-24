import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/legal_library/data/lessons_glossary_repository.dart';
import 'package:legaldesk/features/legal_library/domain/lessons_glossary_models.dart';
import 'package:legaldesk/features/templates/domain/sudan_legal_templates_catalog.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('SudanLegalTemplatesCatalog provides all 10 editable non-official templates', () {
    expect(ReadyLegalTemplateKind.values.length, 10);
    expect(SudanLegalTemplatesCatalog.templates.length, 10);
    expect(
      SudanLegalTemplatesCatalog.templates.every((t) => t.isEditableDraft),
      isTrue,
    );

    final poa = SudanLegalTemplatesCatalog.byKind(ReadyLegalTemplateKind.poa)!;
    final filled = poa.instantiate({
      'principal_name': 'أحمد تجريبي',
      'principal_id': 'ID-001',
      'agent_name': 'المحامي محمد',
      'scope': 'خاص بالمراجعة',
      'date': '2026-12-22',
    });
    expect(filled.toPlainText(), contains('أحمد تجريبي'));
    expect(filled.toPlainText(), contains('ليست مستنداً رسمياً معتمداً تلقائياً'));
  });

  test('LessonsGlossaryRepository manages procedures, lessons & glossary cleanly', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('الدروس والمصطلحات', 'lg-pass-1'),
      'lg-pass-1',
    );
    final db = await VaultDb.open(session);
    const guard = PermissionGuard(role: AppRole.lawyer);
    final repo = LessonsGlossaryRepository(db, guard, actorId: 'lawyer_1');

    final g = await repo.addEntry(
      kind: KnowledgeEntryKind.procedureGuide,
      titleOrTerm: 'دليل تجهيز ملف الدعوى',
      bodyOrDefinition: 'خطوات استرشادية لترتيب المستندات والمذكرات قبل القيد.',
    );
    final l = await repo.addEntry(
      kind: KnowledgeEntryKind.lesson,
      titleOrTerm: 'الفرق بين الأصل والصورة',
      bodyOrDefinition: 'شرح تعليمي مبسط لحفظ الأصل المصوَّر وإنشاء نسخ عمل مشتقة.',
    );
    final t = await repo.addEntry(
      kind: KnowledgeEntryKind.glossary,
      titleOrTerm: 'التوكيل',
      bodyOrDefinition: 'تفويض قانوني يُمنح لوكيل للقيام بأعمال محددة نيابة عن الموكِّل.',
    );

    expect(
      (await repo.searchEntries(kind: KnowledgeEntryKind.procedureGuide)).single.entryId,
      g.entryId,
    );
    expect(
      (await repo.searchEntries(kind: KnowledgeEntryKind.lesson)).single.entryId,
      l.entryId,
    );
    expect(
      (await repo.searchEntries(kind: KnowledgeEntryKind.glossary, queryText: 'تفويض')).single.entryId,
      t.entryId,
    );

    await db.close();
    session.lock();
  });
}
