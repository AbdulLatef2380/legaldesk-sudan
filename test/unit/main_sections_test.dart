import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/features/workspaces/navigation/domain/main_sections.dart';
import 'package:legaldesk/features/workspaces/navigation/domain/navigation_models.dart';

void main() {
  test('أربعة أقسام رئيسية بالترتيب المعتمد', () {
    expect(MainSection.values.map((s) => s.labelAr).toList(),
        ['مساحة العمل', 'القضايا', 'المستندات', 'المكتبة']);
  });

  test('كل وجهة لها مكان واحد فقط (عدا OCR الذي يبدأ من المستندات)', () {
    final placed = [
      for (final list in kSectionDestinations.values) ...list,
      ...kSecondaryDestinations,
    ];
    expect(placed.length, placed.toSet().length);
    expect(placed.toSet(), NavDestinationId.values.toSet()..remove(NavDestinationId.ocr));
  });
}
