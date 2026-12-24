import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/consent_store.dart';
import '../domain/legal_documents.dart';
import 'legal_screens.dart';

/// null يعني عدم تفعيل البوابة (الاختبارات القائمة)؛ يفعّلها main.dart.
final consentStoreProvider = Provider<ConsentStore?>((_) => null);

class ConsentGate extends ConsumerStatefulWidget {
  const ConsentGate({super.key, required this.child, required this.hasExistingData});
  final Widget child;

  /// من لديه خزائن قائمة يمكنه التأجيل حتى لا يُحجب عن بياناته.
  final Future<bool> Function() hasExistingData;

  @override
  ConsumerState<ConsentGate> createState() => _ConsentGateState();
}

class _ConsentGateState extends ConsumerState<ConsentGate> {
  bool? _passed;
  bool _canPostpone = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final store = ref.read(consentStoreProvider);
    if (store == null) return;
    final passed = await store.isCurrent();
    var postpone = false;
    if (!passed) {
      postpone = (await store.history()).isNotEmpty;
      try {
        postpone = postpone || await widget.hasExistingData();
      } catch (_) {
        postpone = true;
      }
    }
    if (mounted) {
      setState(() {
        _passed = passed;
        _canPostpone = postpone;
      });
    }
  }

  Future<void> _accept() async {
    try {
      await ref.read(consentStoreProvider)!.accept();
      if (mounted) setState(() => _passed = true);
    } catch (_) {
      if (mounted) showNote(context, 'تعذر حفظ الموافقة. تحقق من مساحة التخزين وأعد المحاولة.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(consentStoreProvider) == null) return widget.child;
    if (_passed == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_passed!) return widget.child;
    return rtlPage(Scaffold(
      appBar: AppBar(title: const Text('الشروط والخصوصية')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ConsentForm(
          onAccept: _accept,
          onPostpone:
              _canPostpone ? () => setState(() => _passed = true) : null,
        ),
      ]),
    ));
  }
}

/// نص الموافقة وخاناتها، مشترك بين البوابة وترحيب أول تشغيل.
class ConsentForm extends StatefulWidget {
  const ConsentForm(
      {super.key, required this.onAccept, this.onPostpone, this.busy = false});
  final VoidCallback onAccept;
  final VoidCallback? onPostpone;
  final bool busy;

  @override
  State<ConsentForm> createState() => _ConsentFormState();
}

class _ConsentFormState extends State<ConsentForm> {
  bool _terms = false;
  bool _privacy = false;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('التطبيق أداة مساعدة وليس جهة رسمية ولا بديلاً عن المحامي. اقرأ الوثائق ثم وافق.'),
          for (final doc in kLegalDocuments)
            ListTile(
              title: Text(doc.title),
              trailing: const Icon(AppIcons.openInNew),
              onTap: () => openPage(context, LegalDocumentScreen(doc)),
            ),
          CheckboxListTile(
            key: const Key('consent_terms'),
            value: _terms,
            onChanged: (v) => setState(() => _terms = v ?? false),
            title: const Text('قرأت شروط الاستخدام وإخلاء المسؤولية وأوافق عليها'),
          ),
          CheckboxListTile(
            key: const Key('consent_privacy'),
            value: _privacy,
            onChanged: (v) => setState(() => _privacy = v ?? false),
            title: const Text('قرأت سياسة الخصوصية وأوافق عليها'),
          ),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('consent_accept'),
            onPressed: _terms && _privacy && !widget.busy ? widget.onAccept : null,
            child: Text(widget.busy ? 'جارٍ تجهيز مساحتك...' : 'موافقة ومتابعة'),
          ),
          if (widget.onPostpone != null)
            TextButton(
              key: const Key('consent_postpone'),
              onPressed: widget.onPostpone,
              child: const Text('متابعة إلى بياناتي دون موافقة الآن'),
            ),
        ],
      );
}
