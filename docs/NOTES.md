# LegalDesk Sudan — المرحلة 7 (التقارير والإحصاءات المعزولة)

## التشغيل والتحقق المحلي (يتطلب Dart >= 3.10 و Flutter)
```bash
flutter create --platforms=android --project-name legaldesk .
rm -f test/widget_test.dart
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```
- احفظ `pubspec.lock` واضبط `android:allowBackup="false"` في `AndroidManifest.xml`.

## ما أُنجز فوق المرحلة 6 (`legaldesk-phase6.zip`)
- **`ReportsRepository` (`lib/features/reports/data/reports_repository.dart`)**:
  - ملخص لوحة التحكم (`VaultDashboardSummary`) مرتبط بالخزينة النشطة فقط.
  - تجميعات حسب المجال (`mattersByDomain` مع تصفية اختيارية بالفترة الزمنية UTC)، وحسب حالة الدعوى (`casesByStatus`)، وحسب العميل (`mattersByClient`).
  - تصدير ملخص CSV متوافق مع RFC-4180 (`exportSummaryCsv`) دون أي اعتماد خارجي.
- **الاختبار الجديد (`test/phase7_reports_test.dart`)**: يتحقق من مطابقة أرقام التقارير لمصدر البيانات وعدم تسريب أي بيانات بين خزينتين منفصلتين (`خزينة أ` و`خزينة ب`).

## القيود المعروفة
- **لم يُشغَّل `flutter test` أو `flutter build` في هذه البيئة** لعدم توفر Flutter/Dart SDK؛ أُجري فحص ساكن كامل فقط ويلزم التشغيل المحلي على Dart 3.10 فأحدث.
