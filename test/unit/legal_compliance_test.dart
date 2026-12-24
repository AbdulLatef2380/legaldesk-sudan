import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/features/legal/data/consent_store.dart';
import 'package:legaldesk/features/legal/data/external_actions.dart';
import 'package:legaldesk/features/legal/data/report_builder.dart';
import 'package:legaldesk/features/legal/domain/legal_documents.dart';
import 'package:legaldesk/features/legal/presentation/consent_gate.dart';
import 'package:legaldesk/features/legal/presentation/legal_screens.dart';

class _Offline extends ExternalActions {
  const _Offline();
  @override
  Future<bool> openUrl(String url) async => false;
}

class _MemStore extends ConsentStore {
  _MemStore() : super(File('unused'));
  bool accepted = false;
  @override
  Future<List<ConsentRecord>> history() async => const [];
  @override
  Future<bool> isCurrent() async => accepted;
  @override
  Future<void> accept({DateTime? now}) async => accepted = true;
}

Widget _gate(ConsentStore store, {bool existing = false}) => ProviderScope(
      overrides: [consentStoreProvider.overrideWithValue(store)],
      child: MaterialApp(
        home: ConsentGate(
          hasExistingData: () async => existing,
          child: const Text('HOME'),
        ),
      ),
    );

void main() {
  test('consent persists and a version bump requires consent again', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/c.json');
    expect(await ConsentStore(file).isCurrent(), isFalse);
    await ConsentStore(file).accept();
    expect(await ConsentStore(file).isCurrent(), isTrue);
    final updated = ConsentStore(file, termsVersion: '2.0');
    expect(await updated.isCurrent(), isFalse);
    await updated.accept();
    expect((await updated.history()).length, 2);
    await file.writeAsString('broken');
    expect(await updated.isCurrent(), isFalse);
  });

  testWidgets('checkboxes start unchecked and accept needs both', (t) async {
    await t.pumpWidget(_gate(_MemStore()));
    await t.pumpAndSettle();
    FilledButton button() => t.widget(find.byKey(const Key('consent_accept')));
    expect(button().onPressed, isNull);
    expect(find.byKey(const Key('consent_postpone')), findsNothing);
    await t.tap(find.byKey(const Key('consent_terms')));
    await t.pump();
    expect(button().onPressed, isNull);
    await t.tap(find.byKey(const Key('consent_privacy')));
    await t.pump();
    await t.tap(find.byKey(const Key('consent_accept')));
    await t.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('users with existing vaults can postpone', (t) async {
    final store = _MemStore();
    await t.pumpWidget(_gate(store, existing: true));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('consent_postpone')));
    await t.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
    expect(store.accepted, isFalse);
  });

  test('report removes sensitive patterns', () {
    final report = buildReport(
      type: ReportType.technical,
      description: 'هاتف 0912345678 و ٠٩١٢٣٤٥٦٧٨ بريد a.b@mail.com',
      steps: 'فتح /storage/emulated/0/secret.txt ثم عقد.pdf',
      appVersion: '1.0.0',
      log: 'password=hunter2 key: ${'ab' * 20}',
    );
    for (final leak in [
      '0912345678', '٠٩١٢٣٤٥٦٧٨', 'a.b@mail.com', 'emulated', 'عقد.pdf', 'hunter2', 'abababab',
    ]) {
      expect(report, isNot(contains(leak)));
    }
    expect(report, contains('1.0.0'));
  });

  test('developer support email is configured', () {
    expect(kSupportEmail, 'xwenbrr@gmail.com');
  });

  test('sources are unique https links with a verification date', () {
    expect(kSources.length, 8);
    expect(kSources.map((s) => s.url).toSet().length, 8);
    for (final s in kSources) {
      expect(Uri.parse(s.url).scheme, 'https');
      expect(DateTime.tryParse(s.verified), isNotNull);
    }
  });

  testWidgets('a link that cannot open is copied instead', (t) async {
    t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    await t.pumpWidget(const MaterialApp(home: SourcesScreen(actions: _Offline())));
    await t.tap(find.text(kSources.first.name).last);
    await t.pumpAndSettle();
    expect(find.text('تعذر فتح المتصفح؛ نُسخ الرابط.'), findsOneWidget);
  });
}
