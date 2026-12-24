import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/features/document_editor/domain/document_ast.dart';
import 'package:legaldesk/features/document_editor/domain/studio_document.dart';

void main() {
  const p = DocumentBlock(kind: BlockKind.paragraph, text: 'أ');

  test('الصفحات: إضافة ونسخ عنصر وترتيب وحذف مع تراجع وإعادة', () {
    final d = StudioDocument(const DocumentAst(title: 't', blocks: [p]));
    d.addPage();
    d.copyToPage(0, 1);
    expect(d.pages.map((e) => e.length), [1, 1]);
    d.removePage(0);
    expect(d.pages.length, 1);
    d.undo();
    expect(d.pages.length, 2);
    d.redo();
    expect(d.pages.length, 1);
  });
}
