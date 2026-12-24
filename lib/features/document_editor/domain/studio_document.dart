import 'document_ast.dart';

extension StudioBlock on DocumentBlock {
  DocumentBlock edit({
    String? text,
    List<String>? items,
    List<List<String>>? rows,
    TextAlignMode? align,
    TextStyleSpec? style,
    String? caption,
    double? widthPt,
    (double, double)? position,
    bool inFlow = false,
  }) =>
      DocumentBlock(
        kind: kind,
        text: text ?? this.text,
        level: level,
        items: items ?? this.items,
        rows: rows ?? this.rows,
        direction: direction,
        align: align ?? this.align,
        style: style ?? this.style,
        assetRef: assetRef,
        caption: caption ?? this.caption,
        isAuthorizedSignature: isAuthorizedSignature,
        imageData: imageData,
        widthPt: widthPt ?? this.widthPt,
        xPt: inFlow ? null : position?.$1 ?? xPt,
        yPt: inFlow ? null : position?.$2 ?? yPt,
      );
}

const _break = DocumentBlock(kind: BlockKind.pageBreak);

/// حالة الاستوديو: المستند وسجل التراجع. الصفحة هنا هي ما بين فاصلين يدويين،
/// وقد تمتد على أكثر من ورقة إذا طال محتواها.
class StudioDocument {
  StudioDocument(this.ast);

  DocumentAst ast;
  final _undo = <DocumentAst>[];
  final _redo = <DocumentAst>[];
  static const _limit = 100;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void undo() {
    if (!canUndo) return;
    _redo.add(ast);
    ast = _undo.removeLast();
  }

  void redo() {
    if (!canRedo) return;
    _undo.add(ast);
    ast = _redo.removeLast();
  }

  void _commit(List<DocumentBlock> blocks, {String? header, String? footer, PageSetup? setup}) {
    _undo.add(ast);
    if (_undo.length > _limit) _undo.removeAt(0);
    _redo.clear();
    ast = DocumentAst(
      title: ast.title,
      direction: ast.direction,
      locale: ast.locale,
      header: header ?? ast.header,
      footer: footer ?? ast.footer,
      pageSetup: setup ?? ast.pageSetup,
      blocks: blocks,
    );
  }

  List<DocumentBlock> get _copy => [...ast.blocks];

  void add(DocumentBlock b) => _commit(_copy..add(b));
  void replace(int i, DocumentBlock b) => _commit(_copy..[i] = b);
  void remove(int i) => _commit(_copy..removeAt(i));

  /// يعيد الموضع الجديد للعنصر.
  int move(int i, int delta) {
    final to = i + delta;
    if (to < 0 || to >= ast.blocks.length) return i;
    final list = _copy;
    list.insert(to, list.removeAt(i));
    _commit(list);
    return to;
  }

  void setHeaderFooter(String header, String footer, bool numbers) {
    final s = ast.pageSetup;
    _commit(
      _copy,
      header: header,
      footer: footer,
      setup: PageSetup(
        margins: s.margins,
        showPageNumbers: numbers,
        pageNumberPrefix: s.pageNumberPrefix,
        pageWidthPt: s.pageWidthPt,
        pageHeightPt: s.pageHeightPt,
        linesPerPage: s.linesPerPage,
      ),
    );
  }

  List<List<DocumentBlock>> get pages {
    final out = <List<DocumentBlock>>[[]];
    for (final b in ast.blocks) {
      b.kind == BlockKind.pageBreak ? out.add([]) : out.last.add(b);
    }
    return out;
  }

  void _setPages(List<List<DocumentBlock>> p) => _commit([
        for (var i = 0; i < p.length; i++) ...[if (i > 0) _break, ...p[i]],
      ]);

  void addPage() => _setPages(pages..add([]));
  void duplicatePage(int i) => _setPages(pages..insert(i + 1, [...pages[i]]));

  void removePage(int i) {
    if (pages.length > 1) _setPages(pages..removeAt(i));
  }

  void movePage(int from, int to) {
    final p = pages;
    if (to < 0 || to >= p.length) return;
    p.insert(to, p.removeAt(from));
    _setPages(p);
  }

  void copyToPage(int block, int page) =>
      _setPages(pages..[page].add(ast.blocks[block]));
}
