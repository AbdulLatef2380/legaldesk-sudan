import 'package:legaldesk/core/design/tokens.dart';
import 'package:legaldesk/core/design/app_button.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/security/app_error.dart';
import '../data/case_intake_repository.dart';
import '../domain/dynamic_case_form_models.dart';

/// شاشة نموذج إضافة قضية جديدة الديناميكي (هاتف / تابلت، RTL/LTR).
class AddCaseDynamicScreen extends StatefulWidget {
  const AddCaseDynamicScreen({
    super.key,
    required this.repository,
    this.initialArabic = true,
    this.initialMatterId,
    this.onCaseCreated,
    this.loadDocuments,
  });

  /// المستندات المتاحة للإرفاق (المعرّف، الاسم)؛ null يخفي الاختيار.
  final Future<List<(String, String)>> Function()? loadDocuments;

  final CaseIntakeRepository repository;
  final bool initialArabic;
  final int? initialMatterId;
  final void Function(String caseId)? onCaseCreated;

  @override
  State<AddCaseDynamicScreen> createState() => _AddCaseDynamicScreenState();
}

class _AddCaseDynamicScreenState extends State<AddCaseDynamicScreen> {
  late bool _isArabic = widget.initialArabic;
  bool _saving = false;

  IntakeMatterType _matterType = IntakeMatterType.litigation;
  IntakeCaseType _caseType = IntakeCaseType.civil;
  IntakeStage _stage = IntakeStage.firstInstance;

  final _caseNoCtrl = TextEditingController();
  final _courtCtrl = TextEditingController();
  final _stateCtrl = TextEditingController();
  final _localityCtrl = TextEditingController();
  final _filingDateCtrl = TextEditingController(
    text: DateTime.now().toIso8601String().substring(0, 10),
  );
  final _claimantCtrl = TextEditingController();
  final _defendantCtrl = TextEditingController();
  final _lawyerCtrl = TextEditingController();
  final _judgeCtrl = TextEditingController();
  final _subjectCtrl = TextEditingController();
  final _reliefCtrl = TextEditingController();
  final Map<String, String> _attached = {};
  final _notesCtrl = TextEditingController();
  final _followUpCtrl = TextEditingController();

  final Map<String, TextEditingController> _dynamicCtrls = {};
  final Map<String, String> _dynamicValues = {};

  String _t(String ar, String en) => _isArabic ? ar : en;

  @override
  void dispose() {
    for (final c in [
      _caseNoCtrl,
      _courtCtrl,
      _stateCtrl,
      _localityCtrl,
      _filingDateCtrl,
      _claimantCtrl,
      _defendantCtrl,
      _lawyerCtrl,
      _judgeCtrl,
      _subjectCtrl,
      _reliefCtrl,
      _notesCtrl,
      _followUpCtrl,
      ..._dynamicCtrls.values,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctrlFor(String key) =>
      _dynamicCtrls.putIfAbsent(key, () => TextEditingController());

  Future<void> _pickDocuments() async {
    final docs = await widget.loadDocuments!();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setDialog) => AlertDialog(
          title: Text(_t('اختر المستندات', 'Select documents')),
          content: SizedBox(
            width: 420,
            child: docs.isEmpty
                ? Text(_t('لا توجد مستندات. استوردها من شاشة المستندات أو من تفاصيل القضية بعد الحفظ.',
                    'No documents yet.'))
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final (id, name) in docs)
                        CheckboxListTile(
                          value: _attached.containsKey(id),
                          title: Text(name),
                          onChanged: (v) => setDialog(() {
                            if (v == true) {
                              _attached[id] = name;
                            } else {
                              _attached.remove(id);
                            }
                          }),
                        ),
                    ],
                  ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(d),
              child: Text(_t('تم', 'Done')),
            ),
          ],
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _submit() async {
    final fields = DynamicCaseFormSchemaResolver.conditionalFieldsFor(
      caseType: _caseType,
      stage: _stage,
    );
    final dynamicMap = <String, String>{};
    for (final f in fields) {
      if (f.inputType == DynamicFieldInputType.dropdown) {
        final v = _dynamicValues[f.key] ?? '';
        if (v.isNotEmpty) dynamicMap[f.key] = v;
      } else {
        final v = _ctrlFor(f.key).text.trim();
        if (v.isNotEmpty) dynamicMap[f.key] = v;
      }
    }

    final draft = NewCaseIntakeDraft(
      matterType: _matterType,
      caseType: _caseType,
      stage: _stage,
      matterId: widget.initialMatterId,
      caseNumber: _caseNoCtrl.text.trim().isEmpty ? null : _caseNoCtrl.text.trim(),
      courtName: _courtCtrl.text,
      stateName: _stateCtrl.text,
      localityName: _localityCtrl.text,
      filingDate: _filingDateCtrl.text,
      claimantOrComplainant: _claimantCtrl.text,
      defendantOrAccused: _defendantCtrl.text,
      lawyerOrAgent: _lawyerCtrl.text,
      judgeOrCircuit: _judgeCtrl.text,
      subject: _subjectCtrl.text,
      reliefSought: _reliefCtrl.text,
      attachedDocumentIds: _attached.keys.toList(),
      notes: _notesCtrl.text,
      followUpDate:
          _followUpCtrl.text.trim().isEmpty ? null : _followUpCtrl.text.trim(),
      dynamicFields: dynamicMap,
    );

    setState(() => _saving = true);
    try {
      final caseId = await widget.repository.createCaseFromDraft(draft);
      if (!mounted) return;
      setState(() => _saving = false);
      widget.onCaseCreated?.call(caseId);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_t('تم حفظ القضية الجديدة بنجاح.', 'New case saved.')),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is AppError ? e.messageAr : e.toString())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final conditionalFields = DynamicCaseFormSchemaResolver.conditionalFieldsFor(
      caseType: _caseType,
      stage: _stage,
    );

    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_t('إضافة قضية جديدة', 'Add New Case')),
          actions: [
            TextButton.icon(
              onPressed: () => setState(() => _isArabic = !_isArabic),
              icon: const Icon(AppIcons.language, size: 20),
              label: Text(_isArabic ? 'EN' : 'عربي'),
            ),
            AppButton(
              loading: _saving,
              onPressed: _submit,
              icon: AppIcons.saveOutlined,
              label: _t('حفظ القضية', 'Save Case'),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _buildClassificationCard(),
            const SizedBox(height: 12),
            _buildPartiesCard(),
            const SizedBox(height: 12),
            _buildSubjectAndDocsCard(),
            const SizedBox(height: 12),
            if (conditionalFields.isNotEmpty)
              _buildConditionalFieldsCard(conditionalFields),
          ],
        ),
      ),
    );
  }

  Widget _buildClassificationCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(spacing: 12, 
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _t('التصنيف والمحكمة', 'Classification & Court'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const Divider(),
              DropdownButtonFormField<IntakeMatterType>(icon: const Icon(AppIcons.expandMore), 
                value: _matterType,
                decoration: InputDecoration(labelText: _t('نوع الملف', 'Matter Type')),
                items: [
                  for (final m in IntakeMatterType.values)
                    DropdownMenuItem(value: m, child: Text(m.label(_isArabic))),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _matterType = v);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<IntakeCaseType>(icon: const Icon(AppIcons.expandMore), 
                value: _caseType,
                decoration: InputDecoration(labelText: _t('نوع القضية', 'Case Type')),
                items: [
                  for (final c in IntakeCaseType.values)
                    DropdownMenuItem(value: c, child: Text(c.label(_isArabic))),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _caseType = v);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<IntakeStage>(icon: const Icon(AppIcons.expandMore), 
                value: _stage,
                decoration: InputDecoration(labelText: _t('المرحلة الإجرائية', 'Stage')),
                items: [
                  for (final s in IntakeStage.values)
                    DropdownMenuItem(value: s, child: Text(s.label(_isArabic))),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _stage = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _caseNoCtrl,
                decoration: InputDecoration(
                  labelText: _t('رقم القضية (إن وجد)', 'Case Number (optional)'),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _courtCtrl,
                decoration: InputDecoration(labelText: _t('المحكمة *', 'Court *')),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _stateCtrl,
                      decoration: InputDecoration(labelText: _t('الولاية', 'State')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _localityCtrl,
                      decoration: InputDecoration(labelText: _t('المحلية', 'Locality')),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _filingDateCtrl,
                decoration: InputDecoration(
                  labelText: _t('تاريخ القيد (YYYY-MM-DD) *', 'Filing Date *'),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _buildPartiesCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(spacing: 12, 
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _t('الأطراف والتمثيل القانوني', 'Parties & Representation'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const Divider(),
              TextField(
                controller: _claimantCtrl,
                decoration: InputDecoration(
                  labelText: _caseType.isCriminal
                      ? _t('الشاكي *', 'Complainant *')
                      : _t('المدعي *', 'Claimant *'),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _defendantCtrl,
                decoration: InputDecoration(
                  labelText: _caseType.isCriminal
                      ? _t('المتهم *', 'Accused *')
                      : _t('المدعى عليه *', 'Defendant *'),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _lawyerCtrl,
                decoration: InputDecoration(
                  labelText: _t('المحامي أو الوكيل', 'Lawyer / Agent'),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _judgeCtrl,
                decoration: InputDecoration(
                  labelText: _t(
                    'القاضي أو الدائرة (عند الاختصاص)',
                    'Judge / Circuit (if known)',
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _buildSubjectAndDocsCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _t('موضوع القضية والطلبات والمستندات', 'Subject, Claims & Docs'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const Divider(),
              TextField(
                controller: _subjectCtrl,
                decoration: InputDecoration(
                  labelText: _t('موضوع القضية *', 'Case Subject *'),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _reliefCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: _t('الطلبات', 'Relief Sought / Claims'),
                ),
              ),
              const SizedBox(height: 12),
              if (widget.loadDocuments != null) ...[
                OutlinedButton.icon(
                  onPressed: _pickDocuments,
                  icon: const Icon(AppIcons.attachFile),
                  label: Text(_t('إرفاق مستندات من الخزينة', 'Attach documents')),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final e in _attached.entries)
                      InputChip(
                        label: Text(e.value),
                        deleteIcon: const Icon(AppIcons.close, size: AppIconSize.sm),
                        onDeleted: () => setState(() => _attached.remove(e.key)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _notesCtrl,
                maxLines: 2,
                decoration: InputDecoration(labelText: _t('الملاحظات', 'Notes')),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _followUpCtrl,
                decoration: InputDecoration(
                  labelText: _t(
                    'موعد المتابعة (YYYY-MM-DD، اختياري)',
                    'Follow-up Date (optional)',
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _buildConditionalFieldsCard(List<DynamicFieldDescriptor> fields) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(spacing: 12, 
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _t(
                  'حقول خاصة بـ ${_caseType.labelAr} / ${_stage.labelAr}',
                  'Specific to ${_caseType.labelEn} / ${_stage.labelEn}',
                ),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const Divider(),
              for (final f in fields) ...[
                if (f.inputType == DynamicFieldInputType.dropdown)
                  DropdownButtonFormField<String>(icon: const Icon(AppIcons.expandMore), 
                    value: _dynamicValues[f.key],
                    decoration: InputDecoration(
                      labelText: '${f.label(_isArabic)}${f.required ? " *" : ""}',
                    ),
                    items: [
                      for (final opt in f.optionsAr)
                        DropdownMenuItem(value: opt, child: Text(opt)),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _dynamicValues[f.key] = v);
                    },
                  )
                else
                  TextField(
                    controller: _ctrlFor(f.key),
                    keyboardType: f.inputType == DynamicFieldInputType.number
                        ? TextInputType.number
                        : TextInputType.text,
                    decoration: InputDecoration(
                      labelText: '${f.label(_isArabic)}${f.required ? " *" : ""}',
                    ),
                  ),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      );
}
