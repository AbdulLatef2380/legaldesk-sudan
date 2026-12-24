import '../../features/document_editor/domain/document_ast.dart';

/// صفحة واحدة جاهزة للمعاينة قبل الطباعة مع ترقيم الصفحات والترويسة والتذييل والهوامش.
class PreviewPage {
  const PreviewPage({
    required this.pageNumber,
    required this.totalPages,
    required this.blocks,
    required this.header,
    required this.footer,
    required this.pageNumberLabel,
    required this.margins,
  });

  final int pageNumber;
  final int totalPages;
  final List<DocumentBlock> blocks;
  final String? header;
  final String? footer;
  final String? pageNumberLabel;
  final PageMargins margins;
}

/// نتيجة المعاينة قبل الطباعة لمستند `DocumentAst`.
class PrintPreviewDocument {
  const PrintPreviewDocument({
    required this.title,
    required this.direction,
    required this.pages,
  });

  final String title;
  final String direction;
  final List<PreviewPage> pages;
}

/// بانٍ خفيف لمعاينة الطباعة وتقسيم الصفحات وترقيمها دون إنترنت.
class PrintPreviewBuilder {
  static int _estimateLines(DocumentBlock b) {
    switch (b.kind) {
      case BlockKind.heading:
        return 2;
      case BlockKind.paragraph:
        final chars = b.text.length;
        return (chars / 75).ceil().clamp(1, 30) + 1;
      case BlockKind.bulletList:
      case BlockKind.numberedList:
        return b.items.length + 1;
      case BlockKind.table:
        return b.rows.length + 1;
      case BlockKind.image:
      case BlockKind.signature:
        return 4;
      case BlockKind.pageBreak:
        return 0;
    }
  }

  static PrintPreviewDocument build(DocumentAst ast) {
    final setup = ast.pageSetup;
    final limit = setup.linesPerPage.clamp(5, 100);
    final rawPages = <List<DocumentBlock>>[];
    var current = <DocumentBlock>[];
    var usedLines = ast.title.isNotEmpty ? 2 : 0;

    for (final b in ast.blocks) {
      if (b.kind == BlockKind.pageBreak) {
        rawPages.add(current);
        current = <DocumentBlock>[];
        usedLines = 0;
        continue;
      }
      final needed = _estimateLines(b);
      if (current.isNotEmpty && usedLines + needed > limit) {
        rawPages.add(current);
        current = <DocumentBlock>[];
        usedLines = 0;
      }
      current.add(b);
      usedLines += needed;
    }
    if (current.isNotEmpty || rawPages.isEmpty) {
      rawPages.add(current);
    }

    final total = rawPages.length;
    final pages = <PreviewPage>[];
    for (var i = 0; i < total; i++) {
      final numLabel = setup.showPageNumbers
          ? '${setup.pageNumberPrefix}${i + 1} / $total'
          : null;
      pages.add(
        PreviewPage(
          pageNumber: i + 1,
          totalPages: total,
          blocks: rawPages[i],
          header: ast.header,
          footer: ast.footer,
          pageNumberLabel: numLabel,
          margins: setup.margins,
        ),
      );
    }

    return PrintPreviewDocument(
      title: ast.title,
      direction: ast.direction,
      pages: pages,
    );
  }
}
