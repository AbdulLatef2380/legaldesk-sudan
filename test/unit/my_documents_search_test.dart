import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/features/documents/presentation/my_documents_screen.dart';

void main() {
  test('normalizeForSearch ignores hamza, ta marbuta and diacritics', () {
    expect(normalizeForSearch('إِفَادَة'), normalizeForSearch('افاده'));
    expect(normalizeForSearch('دعوى'), 'دعوي');
  });
}
