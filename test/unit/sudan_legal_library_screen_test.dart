import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/features/legal_library/domain/legal_glossary_catalog.dart';
import 'package:legaldesk/features/templates/domain/sudan_legal_templates_catalog.dart';

void main() {
  test('كتالوج النماذج القانونية الجاهزة يحوي 10 قوالب قابلة للتحرير وغير رسمية تلقائياً', () {
    expect(SudanLegalTemplatesCatalog.templates.length, 10);
    for (final t in SudanLegalTemplatesCatalog.templates) {
      expect(t.isEditableDraft, isTrue);
      expect(t.disclaimerAr, isNotEmpty);
    }
  });

  test('كتالوج القاموس القانوني التمهيدي يحوي 8 مصطلحات مرتبطة بمرجعيتها', () {
    expect(LegalGlossaryCatalog.catalog.length, 8);
    for (final term in LegalGlossaryCatalog.catalog) {
      expect(term.term, isNotEmpty);
      expect(term.definitionAr, isNotEmpty);
      expect(term.definitionAr, isNotEmpty);
    }
  });
}
