import 'package:flutter/material.dart';
import '../../../core/icons/app_icons.dart';
import '../../document_editor/domain/document_ast.dart';
import '../../legal_library/presentation/library_content_views.dart';
import '../domain/sudan_legal_templates_catalog.dart';

/// النماذج القانونية الجاهزة مع بحث بالاسم أو النوع.
class ReadyTemplatesTab extends StatefulWidget {
  const ReadyTemplatesTab({super.key, this.onOpen});
  final void Function(String title, DocumentAst ast)? onOpen;

  @override
  State<ReadyTemplatesTab> createState() => _ReadyTemplatesTabState();
}

class _ReadyTemplatesTabState extends State<ReadyTemplatesTab> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim();
    final matches = [...fullTemplates, ...SudanLegalTemplatesCatalog.templates]
        .where((t) => t.titleAr.contains(q) || t.kind.labelAr.contains(q));
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        TextFormField(
          initialValue: _query,
          decoration: const InputDecoration(
            prefixIcon: Icon(AppIcons.search),
            hintText: 'ابحث في النماذج...',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
        const SizedBox(height: 8),
        for (final tpl in matches)
          Card(
            child: ListTile(
              leading: const Icon(AppIcons.articleOutlined),
              title: Text(tpl.titleAr),
              subtitle: Text(tpl.kind.labelAr),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => TemplateFillScreen(tpl, onOpen: widget.onOpen),
              )),
            ),
          ),
      ],
    );
  }
}
