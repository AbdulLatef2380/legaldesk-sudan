# تقرير الأمان والاختبار الشامل — المرحلة 8 (LegalDesk Sudan)

**تاريخ المراجعة:** 22 ديسمبر 2026  
**النطاق:** المراحل 1 إلى 8 (مخطط `v6` — 35 جدولاً)  
**حالة التشغيل الفعلي:** فحص ساكن كامل داخل بيئة التوليد؛ **يتطلب تشغيل `flutter analyze && flutter test && flutter build apk --debug` محلياً على Dart >= 3.10**.

## 1) مراجعة نموذج التهديدات والتشفير
| التهديد | الضابط المطبق | الحالة في الكود |
|---|---|---|
| سرقة الجهاز أو استخراج ملفات التطبيق | sqlcipher v4 لقاعدة البيانات + AES-256-GCM لكل ملف `.enc` + مفتاح مغلف بـ Argon2id داخل Android Keystore | مطبق (`vault.dart`, `db.dart`) |
| نقل أو إعادة تسمية ملف مشفر بين خزائن | AAD يربط كل ملف بمعرف الخزينة واسمه + فحص SHA-256 للأصل عند القراءة | مطبق (`vault.dart`, `document_repository.dart`) |
| هجوم Path Traversal على أسماء الملفات الداخلية | تعبير نمطي `^[\w-]+$` يرفض أي مسار مثل `../escape` | مطبق ومختبر في `phase8_security_and_drills_test.dart` |
| تخمين كلمة المرور (Brute Force) | قفل مؤقت متدرج بعد `maxFailedAttempts` | مطبق (`vault.dart`) — *انظر القيد رقم 3* |
| العبث بسجل التدقيق أو محاضر الجلسات | SQLite Triggers تمنع `UPDATE`/`DELETE` على `audit_events` و`DELETE` على `hearing_minutes` | مطبق ومُعاد إنشاؤه بعد الاستعادة (`db.dart`, `backup.dart`) |
| تسريب بيانات بين خزينة المحامي والمحكمة | خزائن منفصلة + `CourtRegistryRepository` يرفض `lawOffice` + توجيه `GoRouter` لشاشات منفصلة | مطبق ومختبر في `court_registry_test.dart` |
| فشل الاستعادة وبقاء خزينة يتيمة | تحقق مسبق من الغلاف والبصمة + `deleteVault` يحذف المجلد ومفتاح `KeyStore` | مطبق ومختبر في `backup_test.dart` و`phase8` |
| اتصالات شبكة غير مصرح بها / تحليلات | 0 حزم سحابية/تحليلية/HTTP في `pubspec.yaml` و`lib/` | متحقق بالفحص الساكن |

## 2) جرد حزم الاختبار (Stages 1–8)
- `test/vault_test.dart` — القفل، حد المحاولات، العزل، العبث، حذف الخزينة.
- `test/db_test.dart` — تشفير DB وWAL وrollback journal، `PRAGMA foreign_keys = ON`، ترحيل `v1→v2→v3`، `audit_events` append-only.
- `test/backup_test.dart` — النسخ `v2`، معاينة الغلاف، بصمة الأرشيف، منع بقاء مفاتيح يتيمة.
- `test/mvp_workflow_test.dart` — عميل ← ملف ← دعوى ← جلسة وتأجيل ← مهمة ← مستند أصلي مع SHA-256 + RBAC.
- `test/court_registry_test.dart` — عزل المحكمة، مسودة/اعتماد/تصحيح المحضر، سجل البينات وسلسلة الحيازة، نسخ `v4`.
- `test/phase4_editor_ocr_test.dart` — JSON AST، التصدير النصي RTL، وسم OCR غير المراجع، النسخ المشتقة.
- `test/phase5_legal_library_test.dart` — سجل المصادر، البحث المحلي، تحذير الأدلة الحكومية غير المؤكدة.
- `test/phase6_archive_test.dart` — المجلدات والنقل والأرشفة، الوسوم، الحقول المخصصة، تلميح التكرار، الاستعادة والحذف النهائي المزدوج.
- `test/phase7_reports_test.dart` — مطابقة الإحصاءات مع SQL، عدم التسريب بين الخزائن، تصدير CSV.
- `test/phase8_security_and_drills_test.dart` — ترحيل `v1→v6`، رفض path traversal والنسخ الفاسدة، تمرين استعادة كامل.

## 3) القيود المعروفة (Known Limitations) قبل بوابة المرحلة 9
1. **عدم توفر Flutter/Dart SDK في بيئة التوليد**: يلزم التشغيل الفعلي لـ `flutter analyze && flutter test && flutter build apk --debug` على جهاز مطور.
2. **التصدير الخارجي (SAF / USB OTG) وحفظ النسخة الاحتياطية خارج التطبيق**: تحفظ النسخ حالياً في مجلد التطبيق الداخلي فقط؛ يجب إضافة منتقي المجلدات قبل الاستخدام الميداني.
3. **عداد المحاولات الفاشلة محفوظ في الذاكرة**: يُصفَّر عند إعادة تشغيل التطبيق؛ يُوصى بحفظه في مخزن محمي دائم.
4. **مسح المفاتيح من الذاكرة (Zeroization)**: Dart GC لا يضمن المسح الفيزيائي الفوري للبايتات عند القفل.
5. **النسخة الاحتياطية تحمل كاملة في الذاكرة**: مناسبة للأحجام الصغيرة والمتوسطة فقط؛ يُوصى ببث متدفق (streaming) للخزائن الكبيرة.
6. **OCR الفعلي (`ara.traineddata`) وتصدير PDF/DOCX الثنائي**: ما زالا بانتظار Benchmark ميداني على جهاز Android فعلي.
7. **إعدادات AndroidManifest**: يجب ضبط `android:allowBackup="false"` وعدم إضافة إذن `INTERNET` في نسخة الإنتاج.
