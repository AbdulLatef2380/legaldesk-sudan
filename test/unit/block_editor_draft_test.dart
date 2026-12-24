import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/features/document_editor/domain/document_ast.dart';
import 'package:legaldesk/features/document_editor/presentation/block_editor.dart';

void main() {
  test('EditorDraft keeps lists, tables and signatures', () {
    const ast = DocumentAst(
      title: 'قالب',
      header: 'المحكمة',
      blocks: [
        DocumentBlock(kind: BlockKind.numberedList, items: ['أول', 'ثان']),
        DocumentBlock(kind: BlockKind.table, rows: [
          ['البند', 'المبلغ'],
        ]),
        DocumentBlock(
          kind: BlockKind.signature,
          caption: 'المحامي',
          isAuthorizedSignature: true,
        ),
      ],
    );
    final draft = EditorDraft(ast);
    final out = draft.toAst('قالب');
    draft.dispose();
    expect(out.header, 'المحكمة');
    expect(out.blocks[0].items, ['أول', 'ثان']);
    expect(out.blocks[1].rows.single, ['البند', 'المبلغ']);
    expect(out.blocks[2].caption, 'المحامي');
    expect(out.blocks[2].isAuthorizedSignature, isTrue);
  });
}
