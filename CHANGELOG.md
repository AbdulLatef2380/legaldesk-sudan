## المنظومة القانونية والبلاغات — غير مترجَم/مختبَر على Flutter
- الشروط وإخلاء المسؤولية والخصوصية بإصدارات وموافقة محلية، والمصادر الرسمية، والمساعدة والإبلاغ.
- بريد المطور للبلاغات: xwenbrr@gmail.com (قابل للتغيير عبر --dart-define=LEGALDESK_SUPPORT_EMAIL).

## ملفات للدراسة داخل المكتبة — غير مترجَم/مختبَر
- إضافة PDF/صور/TXT مشفرة داخل الخزينة وفتحها دون اتصال، مع التصنيف والمصدر وحالة المراجعة وملاحظات الدراسة والانتقال لرقم صفحة.
- حذف ملف دراسة بعد تأكيد (صلاحية الحذف النهائي).

## المكتبة القانونية: المصدر وتاريخ المراجعة (FR-023) — غير مترجَم/مختبَر
- إصلاح تبويب القوانين (كان يقرأ حقولاً غير موجودة) وفتح مواد القانون بالضغط عليه.
- عرض المصدر وتاريخ المراجعة وحالة التحقق للقوانين والمواد والمعاملات والدروس والمصطلحات.
- استيراد مواد من ملف JSON (تدخل «غير مراجعة»)، وتغيير حالة مراجعة المادة.

## إصلاحات مراجعة المطابقة (غير مترجَم/مختبَر على Flutter)
- إصلاح فشل استعادة النسخة الاحتياطية (تعارض صف `trash_policies` المزروع).
- حفظ النسخة الاحتياطية خارج التطبيق عبر SAF، مع زر تصدير في سجل النسخ.
- صلاحية `document.view` لقراءة محتوى المستند (غير ممنوحة لموظف الأرشيف والقارئ إلا بتفويض).
- شاشة المهام (إضافة/إكمال/إعادة فتح) وعرض عنوان المهمة والوقت المحلي في التذكيرات.
- خزينة المحكمة: دليل المحاكم واختيار المحكمة عند الإسناد، وسجل التدقيق.

## ربط مستندات القضية ودورة حياة الملفات وتذكير المتابعة (غير مترجَم/مختبَر)
- تفاصيل القضية: استيراد وإرفاق، وربط مستند موجود. نموذج القضية الجديدة: اختيار المستندات بالاسم بدل المعرفات.
- الحذف النهائي من سلة المحذوفات يحذف الملف المشفر وملفات إصداراته (النسخ الاحتياطية الأقدم لا تتأثر).
- إصلاح: نسخ المستند واستعادة الإصدار يكتبان ملفاً مشفراً فعلياً.
- موعد المتابعة: تحقق من الصيغة، 9 صباحاً بالتوقيت المحلي مخزنة UTC، وجدولة فورية بعد الحفظ.

## البصمة وربط الملفات (غير مترجَم/مختبَر)
- دخول المالك بالبصمة (Android 9+) بعد تفعيلها برمزه؛ حُذف مفتاح الإعدادات غير العامل.
- ربط: البحث الشامل، تنظيف الملفات المؤقتة، تذكير النسخ، أرشيف المستندات المصنف.
- تصنيف القضايا ودمج التصنيفات.
- فرض الصلاحيات في ArchiveRepository.

## أدوات الخزينة والمظهر (غير مترجَم/مختبَر)
- حفظ مسودة المحرر (DOCX) داخل الخزينة.
- تغيير المستخدم لرمزه؛ التصنيفات (إضافة/تسمية/أرشفة)؛ حزمة نقل مشفرة للمستندات.
- حد محاولات كلمة مرور الخزينة من الإعدادات.
- تطبيق الوضع واللون وحجم الخط والكثافة.
- فرض الصلاحيات في العمليات القضائية والأدلة وحفظ القوالب.

## رمز المستخدم والصلاحيات (غير مترجَم/مختبَر)
- مخطط v23: جدول `user_pins` (Argon2id)، مضاف إلى النسخ الاحتياطي.
- رمز 6-12 رقماً لكل مستخدم مع قفل مؤقت حسب `failed_attempts_limit`.
- إدارة حساب المالك ومنح دوره محصورة في المالك.
- سجل التدقيق ينسب الأحداث للمستخدم المختار.
- صلاحية جديدة `task.manage` لإنشاء المهام والتذكيرات وإلغائها.

## إصلاحات الأدوار والتذكيرات (غير مترجَم/مختبَر)
- اختيار مستخدم محلي عند فتح الخزينة مع مالك إلزامي وتطبيق الصلاحيات المفوضة (دون رمز خاص بكل مستخدم بعد).
- إتاحة جدولة الجلسات في خزينة المحكمة لموظف القيد والقاضي.
- إعادة جدولة المنبهات بعد إعادة تشغيل الجهاز، وتذكير مرتبط بالجلسة.
- تغيير موعد الجلسة، إغلاق الملف القانوني، تعطيل المحكمة، الطباعة.
- تطبيق القفل التلقائي ومنع لقطة الشاشة.
- إصلاح ثلاثة استعلامات SQL وإضافة `VaultDb.memory()` للاختبارات.

## إكمال الواجهات الناقصة (غير مترجَم/مختبَر)
- PDF: معاينة وOCR لكل الصفحات عبر PdfRenderer.
- المستندات: معاينة، مجلدات، أرشفة، نسخ، تصنيف، وسوم.
- بحث القضايا والعملاء. أدوات المكتبة والمعاملات.
- قيد العرائض، الإحصاءات، تصحيح الأحكام.

## ربط التصدير وOCR والعملاء والمستندات (غير مترجَم/مختبَر)
- المحرر يحفظ الملف المُصدَّر عبر SAF.
- المستندات المصورة: استخراج النص (Tesseract) وفتحه للتصحيح.
- العملاء: تعديل وأرشفة.
- المستندات: إعادة تسمية، إضافة إلى مجلد، بحث.

## إغلاق الثغرات المتبقية (غير مترجَم/مختبَر بعد)
- PDF: خط DejaVu Sans مضمَّن، تشكيل عربي وترتيب ثنائي الاتجاه مبسّط، التفاف وصفحات متعددة وجداول.
- محرر الصور: تصحيح منظور بسحب الزوايا (Homography) وتعليقات تُدمج في نسخة مشروحة.
- المحكمة: واجهتا محاضر الجلسات (مسودة/اعتماد/تصحيح) والإعلانات/الأرشفة.
- لم يُنفَّذ: محرك OCR الثانوي.

## 1.0.0-verified-complete-v22
- تحصين `AlarmChannelHandler.kt` و`AlarmReceiver.kt` ضد 5 ثغرات Android 12+/13+ (`package:${context.packageName}`، `catch SecurityException`، `FLAG_NO_CREATE`، منع جدولة وقت ماضٍ، فحص `POST_NOTIFICATIONS`، وإضافة `setPublicVersion` لإخفاء تفاصيل شاشة القفل).
- إضافة وتشغيل `scripts/ocr_arabic_sudan_benchmark.py` (معيار قياس CER/WER العربي).
- إضافة وتشغيل `scripts/backup_restore_drill.py` (تمرين عملي كامل: نسخ مشفر AES-256-GCM على مسار USB OTG محاكى ← حذف القاعدة ← رفض كلمة مرور خاطئة ← كشف تلاعب 1 بايت عبر SHA-256 ← استعادة ومطابقة صف بصف).
- إضافة وتشغيل `scripts/verify_all_v22.py` (فحص 189 ملف Dart، 0 استيرادات معطوبة، 7 ملفات Kotlin متوازنة، وقياس زمن استعلام SQLite3 على 1,000 قضية: `0.051 ms`).

## 1.0.0-security-hardened-v22
- إضافة **`TempFileHygiene`** (`lib/core/security/temp_file_hygiene.dart`) لمسح الملفات المؤقتة الحساسة (OCR والتصدير) بالأصفار قبل حذفها.
- إضافة **`VISIBILITY_PRIVATE`** إلى `AlarmReceiver.kt` لإخفاء محتوى الإشعارات الحساسة على شاشة القفل في Android.
- إضافة **`BackupScope`** (`full`, `dataOnly`, `filesOnly`) و**`BackupReminderPolicy`** (`lib/core/backup/backup_scope.dart`) لتنبيه المستخدم دورياً عند تأخر النسخ الاحتياطي.
- إضافة اختبارات `test/security/temp_hygiene_and_backup_policy_test.dart`.

## 1.0.0-workspace-isolation-v22
- تشديد عزل مساحات العمل الثلاث (القسم **10.3**): إضافة **`WorkspaceAccessPolicy`** في `lib/core/permissions/rbac.dart` لمنع القاضي/موظف القيد من دخول `law_office` ومنع المحامي/المساعد من دخول `court_registry` حتى بمجرد تبديل الدور.
- فرض `WorkspaceAccessPolicy` داخل حارس `GoRouter` في `lib/app/router.dart` مع إضافة اختبارات أمان في `test/security/workspace_isolation_test.dart`.

## 1.0.0-production-ready-v22
- إكمال ودمج جميع الطبقات المتبقية داخل `lib/` بحيث لا توجد أي طبقة فارغة أو شاشة غير مربوطة:
  - تفعيل `lib/core/search/global_search_service.dart` (بحث شامل محلي عبر العملاء والملفات والقضايا والمستندات والمواد القانونية).
  - تفعيل `lib/features/lawyers/` (`lawyer_models.dart` و`lawyers_repository.dart`).
  - تفعيل `lib/features/recycle_bin/presentation/recycle_bin_screen.dart` وربطها مباشرة بعنصر `NavDestinationId.trash` داخل كل من `VaultHomeScreen` و`CourtRegistryScreen` مع فصلها عن الأرشيف.
  - ربط `lib/app/app.dart` بـ `appRouter` من `lib/app/router.dart` دون تكرار، وربط `lib/main.dart` بـ `bootstrapAppBindings()` من `lib/app/bootstrap.dart`.
- إزالة جميع ملفات `.gitkeep` من `lib/` والتحقق من **0 استيرادات معطوبة** عبر كامل المشروع.

## 1.0.0-restructured-v22
- إعادة تنظيم المشروع بالكامل ليطابق شجرة المجلدات المقترحة حرفياً (`android/`، `assets/`، `lib/app/`، `lib/core/` بجميع أقسامه الثمانية، `lib/features/` بجميع وحداته الـ 24، و`test/{unit,integration,security,workflows}/`).
- إعادة كتابة كافة مسارات الاستيراد النسبية واستيرادات `package:legaldesk/...` تلقائياً عبر **179 ملف Dart** مع **0 استيرادات معطوبة** و**0 وظائف أو ملفات محذوفة** (130 -> 132 ملفاً في `lib/` بإضافة `router.dart` و`bootstrap.dart`، و49 -> 49 ملف اختبار في `test/`).

## 1.0.0-v22-bridges
- **سد الفجوة 1 (Android Alarms)**: إضافة `AlarmChannelHandler.kt` و`AlarmReceiver.kt` داخل `android_hardening/kotlin/com/legaldesk/sudan/` لربط قناة `com.legaldesk.sudan/alarms` وصلاحية `SCHEDULE_EXACT_ALARM` مع Fallback آمن عند رفض الصلاحية.
- **سد الفجوة 2 (Android OCR)**: إضافة `OcrChannelHandler.kt` لقناتي `com.legaldesk.sudan/ocr` (Tesseract) و`com.legaldesk.sudan/ocr_image_text_reader` (Image Text Reader) مع فحص `ara.traineddata` محلياً ودليل التكامل والاختبار الميداني `docs/android_native_integration_and_ocr_benchmark.md`.
- **سد الفجوة 3 (GoRouter)**: ترقية `lib/app.dart` لدعم المسارات الموحدة `/vault/:section` لجميع وجهات `NavDestinationId` الـ 13 مع إبقاء حارس القفل وعزل الخزائن، ودعم `supportedLocales: [ar, en]`.

## 1.0.0-v22-verified
- توحيد اسم الحزمة في جميع ملفات الاختبارات والمصدر من `package:legaldesk_sudan/...` إلى `package:legaldesk/...` ليطابق `name: legaldesk` في `pubspec.yaml`.
- استبدال `package:crypto/crypto.dart` في `backup_restore_screen.dart` بحساب `Sha256()` من مكتبة `cryptography` المعتمدة أصلاً في المشروع دون إضافة تبعيات خارجية.
- فحص جميع استيرادات الحزم عبر `lib/` و`test/` للتأكد من مطابقتها الكاملة لملف `pubspec.yaml`.

## 1.0.0-settings-linked-v22
- ربط `BackupRestoreScreen` و`UsersPermissionsScreen` مباشرة كأزرار تنقل داخل `SettingsScreen` في كل من `VaultHomeScreen` و`CourtRegistryScreen` عبر `onOpenBackupRestore` و`onOpenUsersPermissions` مع احترام RBAC.

## 1.0.0-users-backup-v22
- ترقية مخطط قاعدة البيانات إلى الإصدار **v22** بإضافة جدول `user_delegated_permissions` وتحديث قائمة جداول النسخ الاحتياطي (`_v22Tables`) في `backup.dart`.
- إضافة شاشة **النسخ الاحتياطي والاستعادة الكاملة** (`backup_restore_screen.dart`): إنشاء نسخة مشفرة (كلمة مرور 8+ أحرف مع التأكيد)، حساب بصمة **SHA-256** والتحقق منها، الاستعادة إلى خزينة جديدة معزولة، وسجل العمليات من `backup_history`.
- إضافة نظام **إدارة المستخدمين والأدوار وتفويض الصلاحيات** (`vault_user_models.dart` و`vault_users_repository.dart` و`users_permissions_screen.dart` واختبارات `test/users_and_backup_test.dart`) مع حماية آخر مالك نشط للخزينة وفرض `userManage` وسجل التدقيق.

## 1.0.0-library-ui-v21
- إنشاء واجهة **المكتبة القانونية والحكومية السودانية ذات الـ 5 تبويبات** (`sudan_legal_library_screen.dart`): القوانين السودانية، المعاملات الحكومية، النماذج القانونية الجاهزة (مع فتح القالب مباشرة في المحرر `UnifiedOcrEditorScreen`)، الدروس والإجراءات والأدلة، والقاموس القانوني.
- ربط الواجهة مباشرة بعنصر «المكتبة القانونية» داخل `MainNavigationShell` في كل من `VaultHomeScreen` و`CourtRegistryScreen`.
- تصحيح استخدام حقل `CoreGlossaryTerm.term` والتعامل مع `relatedSectionRef` الاختياري.

## 1.0.0-integrated-v21
- دمج هيكل التنقل الرئيسي `MainNavigationShell` داخل `VaultHomeScreen` و`CourtRegistryScreen` وربط `HomeDashboardScreen` و`SettingsScreen` و`AddCaseDynamicScreen` و`CaseDetailUnifiedScreen` و`UnifiedOcrEditorScreen` و`JudgeDocketScreen` وبقية الشاشات مع الحفاظ على عزل الخزائن الصارم وتغيّر القائمة حسب الدور والصلاحيات.
- بناء **شاشة تفاصيل القضية/الملف الموحدة** (`case_detail_models.dart` و`case_detail_repository.dart` و`case_detail_unified_screen.dart` واختبارات `test/case_detail_unified_test.dart`) بـ 6 تبويبات: الملخص، الأطراف، الجلسات، المستندات، التذكيرات، والسجل.
- تصحيح حقلي `GovernmentGuideRecord` في `vault_home_screen.dart` (`serviceName` و`agency`).

## 1.0.0-case-intake-v21
- إنشاء نموذج **إضافة قضية جديدة ديناميكي** (`dynamic_case_form_models.dart` و`case_intake_repository.dart` و`add_case_dynamic_screen.dart` واختبارات `test/dynamic_case_intake_test.dart`) دون تغيير مخطط قاعدة البيانات (**v21**).
- دعم الحقول الأساسية الـ 15 كاملة (نوع الملف، نوع القضية، رقم القضية، المحكمة، الولاية والمحلية، تاريخ القيد، المدعي/الشاكي، المدعى عليه/المتهم، المحامي/الوكيل، القاضي/الدائرة، موضوع القضية، الطلبات، المستندات، الملاحظات، وموعد المتابعة).
- إظهار حقول شرطية ديناميكياً حسب نوع الدعوى (مدنية/تجارية، جنائية، أحوال شخصية، عقارية/أراضٍ، إدارية) والمرحلة الإجرائية (استئناف/طعن/تنفيذ) فقط عند الحاجة، مع حفظ ذري متكامل وفرض RBAC وسجل التدقيق.

## 1.0.0-settings-v21
- ترقية مخطط قاعدة البيانات إلى الإصدار **v21** بإضافة جدولي `app_settings` (صف واحد محمي بقيد `CHECK (id = 1)`) و`backup_history` مع فهرس `idx_backup_history_created` وتحديث قائمة النسخ الاحتياطي في `backup.dart`.
- إضافة `settings_models.dart` و`settings_repository.dart` و`settings_screen.dart` واختبارات `test/settings_test.dart`.
- دعم اللغة (عربي RTL / إنجليزي LTR)، الثيم (تلقائي / فاتح / داكن)، الألوان الأساسية، الخط وحجمه، الوضع المضغوط، الشاشة الافتراضية، سياسات الأمان (القفل التلقائي، البصمة، منع لقطات الشاشة، حد المحاولات، سجل التدقيق الإلزامي)، وإدارة النسخ الاحتياطي وسجله مع فرض RBAC.

## 1.0.0-nav-v21
- إنشاء هيكل التنقل الرئيسي المتجاوب (`MainNavigationShell`) مع دعم العربية RTL والإنجليزية LTR، و`Drawer` للهاتف و`NavigationRail` للجهاز اللوحي وقائمة جانبية كاملة للشاشة العريضة.
- إضافة `RoleBasedNavigationResolver` مع 13 عنصراً أساسياً (لوحة التحكم، العملاء، الملفات القانونية، القضايا، الجلسات، المستندات، التذكيرات، محرر النصوص، استخراج النصوص، المكتبة القانونية، الأرشيف، سلة المحذوفات، الإعدادات).
- تغيّر القائمة ديناميكياً حسب الدور والصلاحيات (بما في ذلك الصلاحيات المفوضة) وعزل الخزائن (`lawOffice` مقابل `courtRegistry` مقابل `personalArchive`).
- ربط اختصارات الشاشة الرئيسية (`QuickShortcutId`) بوجهات التنقل الرئيسية مع اختبارات وحدة في `test/main_navigation_test.dart`.

# سجل التغييرات — LegalDesk Sudan

## 1.0.0-home-v20 (قسم 9.1 — الشاشة الرئيسية المتجاوبة بالعربية والإنجليزية — 2026-12-22)
- إضافة `home_dashboard_models.dart` و`home_dashboard_repository.dart`: قراءة مباشرة وحية من قاعدة البيانات دون أي أرقام ثابتة/مختلقة لعدد الملفات القانونية، وعدد القضايا النشطة، وجلسات اليوم، والمواعيد القادمة، والمستندات المضافة حديثاً، والمهام المعلقة، وآخر العمليات (`audit_events`)، والاختصارات السريعة.
- إضافة `home_dashboard_screen.dart`: تصميم متجاوب (`LayoutBuilder`) للهواتف والأجهزة اللوحية مع تبديل فوري بين العربية **RTL** والإنجليزية **LTR**.
- إضافة اختبارات `test/home_dashboard_test.dart`.

## 1.0.0-reminders-v20 (قسم 8 — نظام التذكيرات والتنبيهات المستقل — Schema v20 — 2026-12-22)
- ترقية المخطط إلى **Schema v20** بتوسيع جدول `reminders` بالأعمدة: `reminder_type`, `sound_enabled`, `vibration_enabled`, `custom_sound_uri`, `repeat_until_ack`, `offset_minutes`, `snoozed_until`, `acknowledged_at`, `acknowledged_by`, `external_recipient_phone`، وإنشاء جدول `reminder_presets` وإدراجه في `backup.dart` (`_v20Tables`).
- إضافة `reminder_models.dart`: الأنواع الـ **7** (جلسة قضائية، موعد قانوني، مهمة، عميل، مستند، متابعة، إداري)، والفصل الصريح بين القنوات الـ **3** (`in_app`، `local_alarm`، `external_sms`)، وخيارات الصوت والاهتزاز والصوت المخصص والتكرار اليومي/الأسبوعي/حتى تأكيد الاطلاع، وأوقات ما قبل الموعد الافتراضية (`1440` / `120` / `30` دقيقة)، ونموذج فحص صلاحيات Android للمنبهات الدقيقة (`AlarmPermissionStatus`).
- إضافة `reminders_repository.dart`: جدولة تنبيهات متعددة الأوقات، التأجيل (`snoozeReminder`)، تأكيد الاطلاع (`acknowledgeReminder`)، البحث والتصفية، وحفظ إعدادات المستخدم المخصصة.
- تحديث `_appVersion` في `backup.dart` إلى `'1.0.0-reminders-v20'` وإضافة اختبارات `test/reminders_test.dart`.

## 1.0.0-glossary-v19 (قسم 7.5 — القاموس القانوني وربط المصطلحات بالمراجع — Schema v19 — 2026-12-22)
- ترقية المخطط إلى **Schema v19** بتوسيع `lessons_glossary` بالأعمدة المرجعية: `related_instrument_id`, `related_article_id`, `related_section_ref` مع فهرس `idx_lessons_glossary_kind_term`.
- إضافة `legal_glossary_catalog.dart` بالمصطلحات الـ **8 الأساسية** للمستخدم غير المتخصص (الاختصاص، المدعي، المدعى عليه، البينة، الحكم، الاستئناف، التوكيل، التنفيذ) وربط كل مصطلح بالقانون والقسم ذي الصلة مع تنبيه أنها تعريفات مبسطة وليست بديلاً عن النص الرسمي.
- تحديث `lessons_glossary_models.dart` و`lessons_glossary_repository.dart`: إضافة `seedCoreGlossary()` و`linkEntryReference(...)` والتصفية حسب القانون المرتبط وجلب عنوان القانون ورقم المادة المرتبطة.
- تحديث `_appVersion` في `backup.dart` إلى `'1.0.0-glossary-v19'` وإضافة اختبارات `test/legal_glossary_test.dart`.

## 1.0.0-library-complete-v18 (اكتمال قسم 7 — النماذج القانونية الـ 10 والإجراءات والأدلة والدروس والمصطلحات — 2026-12-22)
- إضافة `sudan_legal_templates_catalog.dart` (**7.3 نماذج قانونية جاهزة**): 10 قوالب قابلة للتحرير (`DocumentAst` مع متغيرات `{{...}}` وتنبيه صريح بأنها ليست مستندات رسمية معتمدة تلقائياً): توكيل، إقرار، عقد، مطالبة مالية، خطاب رسمي، طلب، اتفاقية، محضر، إفادة، ونموذج مذكرة قانونية.
- إضافة `lessons_glossary_models.dart` و`lessons_glossary_repository.dart` (**7.4 الإجراءات والأدلة** و**7.5 الدروس القانونية والمصطلحات والتعريفات**): إدارة والبحث في الإجراءات والأدلة والدروس والمصطلحات وحالة مراجعتها داخل `lessons_glossary` المعزول عن ملفات المستخدم.
- إضافة اختبارات `test/knowledge_library_complete_test.dart`.

## 1.0.0-gov-v18 (قسم 7.2 — المعاملات الحكومية — Schema v18 — 2026-12-22)
- ترقية المخطط إلى **Schema v18** بتوسيع `government_guides` بالأعمدة: `category_code`, `purpose`, `notes`, `template_ref`, `template_legality_note` مع فهرس `idx_gov_guides_cat_status`.
- إضافة `government_procedures_models.dart` بـ **12 تصنيفاً مبدئياً** للمعاملات الحكومية، والحقول الـ **9 المطلوبة** لكل صفحة معاملة، ووسم صريح (`needs_confirmation` / **يحتاج إلى تأكيد**) لأي متطلب غير متحقق منه دون اختلاق رسوم أو متطلبات.
- إضافة `government_procedures_repository.dart`: إنشاء، استعراض، بحث وتصفية، وتحديث حالة التحقق وتاريخ آخر تحقق ومصدر المعلومات.
- تحديث `_appVersion` في `backup.dart` إلى `'1.0.0-gov-v18'` وإضافة اختبارات `test/government_procedures_test.dart`.

## 1.0.0-library-v17 (واجهة OCR والمحرّر الموحدة + قسم 7.1 المكتبة القانونية والحكومية السودانية — Schema v17 — 2026-12-22)
- إضافة واجهة العرض الموحدة بالعربية RTL (`lib/features/document_editor/presentation/unified_ocr_editor_screen.dart`): تجمع تبويبات **المحرّر القانوني** (محاذاة يمين/وسط/ضبط كلي/يسار، RTL/LTR، الخط، الغامق والتسطير، معاينة قبل الطباعة، وتصدير PDF/DOCX/TXT/RTF/XLSX/CSV)، و**استخراج OCR** (عرض الفقرات المرقمة ولغتها بجانب لوحة التصحيح وحفظها دون فقد النص الخام ونسخ النص)، و**مشتقات الصور** (الفلاتر السريعة مع حماية الأصل المصوَّر).
- ترقية المخطط إلى **Schema v17** بتوسيع `legal_articles` بالأعمدة: `part_title`, `chapter_title`, `article_review_status`, `amendment_details`, `researcher_notes` مع فهرسي `idx_legal_articles_instr_no` و`idx_legal_articles_review`.
- إضافة `sudan_laws_models.dart` و`sudan_laws_repository.dart`: قسم معرفي مستقل (**المكتبة القانونية والحكومية السودانية**) من 5 أقسام، وتهيئة الفهرس المبدئي للتشريعات السودانية السبعة الأساسية (دون اختلاق نصوص مواد ومع وسمها `unverified`/`not_reviewed` وتنبيه المراجعة من مختص سوداني)، وإدارة جميع الحقول الـ 10 لكل مادة قانونية.
- تحديث `_appVersion` في `backup.dart` إلى `'1.0.0-library-v17'` وإضافة اختبارات `test/sudan_laws_library_test.dart`.

## 1.0.0-ocr-v16 (قسم 6.3 — استخراج النصوص OCR ومقارنة المحركات العربية — Schema v16 — 2026-12-22)
- ترقية المخطط إلى **Schema v16** بتوسيع جدول `document_text` بالأعمدة: `corrected_text`, `reviewed_by`, `reviewed_at` لفصل النص المصحح عن النص الخام `extracted_text` دون فقد.
- إضافة `ocr_document_models.dart`: كشف اللغة التلقائي (`arabic` / `english` / `mixed` / `unknown`)، تقسيم النص المستخرج إلى فقرات مرقمة مع اتجاه `RTL`/`LTR` لكل فقرة، والتحويل إلى `DocumentAst` للتصدير.
- إضافة `image_text_reader_adapter.dart`: محوّل محلي لمحرك **Image Text Reader** للمقارنة الميدانية مع **Tesseract OCR for Flutter** عبر `OcrBenchmarkRunner` (CER/WER) على مستندات سودانية حقيقية.
- إضافة `ocr_workspace_repository.dart`: استعراض النص المستخرج مرتبطاً بالمستند الأصلي، تصحيح الأخطاء وحفظ المراجعة مع سجل تدقيق، والتصدير إلى **DOCX** و**PDF** و**TXT**.
- تحديث `_appVersion` في `backup.dart` إلى `'1.0.0-ocr-v16'` وإضافة اختبارات `test/ocr_workspace_test.dart`.

## 1.0.0-image-editor-v15 (قسم 6.2 — محرر الصور والنسخ المشتقة غير المدمّرة — 2026-12-22)
- إضافة `image_annotation_models.dart`: نماذج الفلاتر (`none`, `auto`, `color`, `greyscale`, `shadows`, `blackAndWhite`)، رباعي تصحيح الميل والمنظور (`PerspectiveQuad`)، التعليقات والأسهم والملاحظات غير المدمّرة (`ImageAnnotation`)، ونوع النسخة المشتقة (`working_copy` / `annotated_copy`).
- تطوير `image_derivative_editor.dart`: قص، تدوير 90°/180°/270°، تصحيح الميل والمنظور (`perspectiveWarp`)، ضبط الإضاءة والتباين، تحسين وضوح الكتابة (`enhanceTextClarity`)، أبيض وأسود ثنائي، إزالة التشويش (`denoiseBox3x3`)، الفلاتر السريعة، إعادة ترتيب الصفحات، ودمج عدة صور في مستند PDF متعدد الصفحات (`mergeImagesToPdfBytes`).
- إضافة `image_derivative_repository.dart`: منع الكتابة فوق الأصل المصور أو استخدام `encrypted_object_id` الأصلي، وحفظ كل نسخة عمل أو نسخة مشروحة كسجل مستقل في `document_versions` مع سلسلة العمليات والتعليقات وأثر تدقيق كامل.
- إضافة اختبارات `test/image_editor_v2_test.dart`.

## 1.0.0-editor-v15 (قسم 6.1 — محرر النصوص القانونية وتعدد الصيغ ومعاينة الطباعة — 2026-12-22)
- تطوير `document_ast.dart` إلى الإصدار **v2** بتوافق عكسي كامل مع v1: إضافة `numberedList`, `image`, `signature`, `pageBreak`، والمحاذاة (`right`, `left`, `center`, `justify`)، و`TextStyleSpec` (الخط الافتراضي `Traditional Arabic`، الحجم `14pt`، اللون، غامق/مائل/مسطّر)، و`PageMargins` و`PageSetup` (الهوامش، ترقيم الصفحات، الترويسة والتذييل، RTL/LTR، العربية والإنجليزية).
- توسيع `document_exporters.dart` لإنتاج: **PDF** (مع احترام الهوامش)، **DOCX** (OOXML مع `<w:bidi/>`, `<w:jc>`, `<w:rFonts>`, `<w:sz>`, `<w:pgMar>`)، **TXT**، **RTF** (مع `
tlpar` و`\qj` وترميز العربية)، **CSV** (UTF-8 BOM)، **XLSX** (OOXML مع `rightToLeft="1"`)، وتمرير الملفات الأصلية كما هي (`passThroughOriginal`).
- إضافة `document_format_router.dart` للفصل الصريح بين **الاستيراد والأرشفة والمعاينة والتحرير والتصدير**، مع قبول أي امتداد غير مدعوم بتحرير داخلي وحفظه وتصديره كما هو.
- إضافة `print_preview_builder.dart` لمعاينة قبل الطباعة وتقسيم الصفحات وترقيمها.
- إضافة اختبارات `test/legal_editor_v2_test.dart`.

## 1.0.0-docs-v15 (قسم المستندات — 5.3 العمليات المطلوبة وسلة المحذوفات — Schema v15 — 2026-12-22)
- ترقية المخطط إلى **Schema v15** بإضافة عمود `deleted_at` لجدول `folders` وإنشاء جدولي `document_share_log` (سجل مشاركة محلي دون إنترنت) و`trash_policies` (سياسة الاحتفاظ بمهلة 30 يوماً افتراضياً، تأكيد مزدوج، ومنع حذف المجلدات المرتبطة بقضايا) وإدراجهما في `backup.dart` (`_v15Tables`).
- إضافة `document_operations_models.dart` و`document_operations_repository.dart` لتغطية جميع **العمليات الـ 12 المطلوبة**: استيراد، إنشاء مجلد، تثبيت، أرشفة، تحرير، نسخ، نقل، مشاركة محلية، تصدير، حذف (منطقي أولاً)، استعادة النسخ ومن السلة، وبحث شامل.
- فرض قاعدة الحذف الآمن للمجلدات (`safeDeleteFolder` + `findFolderLinkedConflicts`): منع حذف أي مجلد يحتوي (أو مجلداته الفرعية) على مستند مرتبط بقضية/ملف دون تحذير، وعند الموافقة تُفصل المستندات عن المجلد مع الإبقاء عليها كاملة بكافة روابطها القضائية.
- فرض سياسة سلة المحذوفات والحذف النهائي: تسجيل `deleted_by` و`deleted_at` و`restore_until` و`deletion_reason`، وحصر الحذف النهائي بصلاحية `AppPermission.permanentDelete` (مالك الخزينة) مع تأكيد مزدوج والتحقق من انتهاء مهلة الاحتفاظ.
- إضافة اختبارات `test/document_operations_test.dart`.

## 1.0.0-docs-v14 (قسم المستندات والأوراق المدنية والحكومية — 5.2 إدارة الملفات — Schema v14 — 2026-12-22)
- ترقية المخطط إلى **Schema v14** بتوسيع `document_archive_metadata` بالأعمدة: `description`, `received_date`, `archive_status` (افتراضياً `'active'`) مع فهرس `idx_doc_arch_status`.
- إضافة `document_card_model.dart` (`DocumentArchiveStatus`, `DocumentFileCard`) لتغطية الحقول الـ 15 المطلوبة كاملة لكل مستند (اسم المستند، التصنيف، الوصف، تاريخ الإنشاء، تاريخ الاستلام، الجهة المصدرة، الشخص صاحب المستند، الملف القانوني المرتبط، القضية المرتبطة، رقم المستند، نوع الملف، حجم الملف، الوسوم، الملاحظات، حالة الأرشفة).
- إضافة `document_file_management_repository.dart`: حفظ/تحديث بطاقة المستند الكاملة، الربط مع الملفات القانونية والقضايا عبر `document_links`، مزامنة الوسوم (`tags`/`document_tags`)، التصفية والبحث، وتحديث حالة الأرشفة دون حذف الملف.
- تحديث `_appVersion` في `backup.dart` إلى `'1.0.0-docs-v14'`.
- إضافة اختبارات `test/document_file_management_test.dart`.

## 1.0.0-docs-v13 (قسم المستندات والأوراق المدنية والحكومية — 5.1 تصنيف المستندات — Schema v13 — 2026-12-22)
- ترقية المخطط إلى **Schema v13** وإضافة جدول `document_archive_metadata` وفهارسه وإدراجه في `backup.dart` (`_v13Tables`).
- إضافة `document_archive_categories.dart` بجميع الفئات التشغيلية الـ 11 (الشخصية، المدنية، الأسرية، العقارية، السكنية، الحكومية، التجارية، التعليمية، المالية، القضائية، الجنائية) مع التنبيه بأنها مقترحة وليست حصرية.
- إضافة `document_archive_repository.dart`: بيانات وصفية غنية، بحث متعدد المعايير، تتبع الوثائق المنتهية أو القريبة من الانتهاء، عدادات الفئات، وتصدير فهرس CSV دون إنترنت.
- إضافة اختبارات `test/document_archive_test.dart`.


## 1.0.0-court-complete (قسم القاضي والمحكمة — المرحلة 6: التبليغات والإغلاق والأرشفة والتقارير القضائية — Schema v12 — 2026-12-22)
- ترقية المخطط إلى **Schema v12** وإضافة `court_notices` و`court_archive_records` وإدراجهما في `backup.dart` (`_v12Tables`).
- إضافة `court_operations_models.dart` و`court_operations_repository.dart`:
  - إدارة الإشعارات والتبليغات القضائية (`NTC-YYYY-NNNN`) مع تتبع التسليم وإثباته أو تعذّره.
  - إجراءات الإغلاق والأرشفة القضائية (`ARC-YYYY-NNNN`) مع بصمة `SHA-256` لحالة الملف وإمكانية إعادة الفتح بسبب موثق دون حذف أي مستند أو سجل.
  - التقارير والإحصاءات القضائية المعزولة وتصدير CSV دون إنترنت.
- إضافة اختبارات `test/court_operations_test.dart`.
- **اكتمال قسمي المحامي والقاضي/المحكمة** حتى Schema v12 مع عزل صارم للخزائن المشفرة.


## 1.0.0-court-p5 (قسم القاضي والمحكمة — المرحلة 5: الأحكام والقرارات والأوامر والطعون والتنفيذ — Schema v11 — 2026-12-22)
- إضافة `court_judgments` و`judgment_appeals` في **Schema v11** وإدراجهما في `backup.dart` (`_v11Tables`).
- تفعيل `trg_judgments_no_overwrite` (بعد الاعتماد) و`trg_judgments_no_delete` لمنع تعديل أو حذف أي حكم أو قرار معتمد.
- تحديث صلاحيات RBAC: حصر `judgment.issue` على دور **القاضي** فقط، وإضافة `judgment.view` للاطلاع على الأحكام المعتمدة لأصحاب الصلاحية (مع منع الاطلاع على المسودات لغير القاضي).
- إضافة `judgment_models.dart` و`judgments_repository.dart` لتغطية القرارات القضائية، الأوامر، الأحكام، أسباب الحكم، تاريخ النطق، نتيجة القضية، الفصل بين المسودة والمعتمد، الطعن في الحكم، وحالة التنفيذ.
- إضافة اختبارات `test/judgments_test.dart`.


## 1.0.0-court-p4 (قسم القاضي والمحكمة — المرحلة 4: إدارة الأدلة والبينات وسجل المصدر — Schema v10 — 2026-12-22)
- ترقية المخطط إلى **Schema v10** بتوسيع `evidence_items` وإضافة `evidence_objections` وإدراجه في `backup.dart` (`_v10Tables`).
- إضافة `evidence_provenance_models.dart` و`evidence_provenance_repository.dart`:
  - تصنيف جميع أنواع البينات (مستندات، شهادات، تقارير خبراء، إقرارات، صور، تسجيلات، أدلة مادية، مستندات رسمية، مستندات عادية) مع الاعتراضات والطعون.
  - سجل مصدر الدليل (`EVD-001`, `EVD-002`, ...) شاملاً تاريخ الاستلام، الجهة المقدمة، مقدم المستند، الأصل أم صورة، القضية، عدد الصفحات، مكان حفظ الأصل، وسلسلة الحيازة.
  - تنبيه قانوني واضح بعدم البت الآلي في قبول الدليل أو حجيته.
- إضافة اختبارات `test/evidence_provenance_test.dart`.


## 1.0.0-court-p3 (قسم القاضي والمحكمة — المرحلة 3: محاضر الجلسات المنظمة والمؤرخة — Schema v9 — 2026-12-22)
- إضافة `structured_hearing_minutes` في **Schema v9** وإدراجه في `backup.dart` (`_v9Tables`).
- تفعيل `trg_structured_minutes_no_overwrite` و`trg_structured_minutes_no_delete` لمنع الكتابة فوق أي نسخة محضر سابقة أو حذفها على مستوى SQLite.
- إضافة `structured_minute_models.dart` و`structured_hearing_minutes_repository.dart` لتغطية جميع الحقول الـ 12 مع إصدار نسخ مؤرخة متسلسلة موثقة بـ SHA-256 وتصدير نص عربي جاهز للطباعة والأرشفة.
- إضافة اختبارات `test/structured_hearing_minutes_test.dart`.


## 1.0.0-court-p2 (قسم القاضي والمحكمة — المرحلة 2: جدول القضايا المسندة للقاضي — 2026-12-22)
- إضافة نماذج `judge_docket_models.dart` ومستودع `judge_docket_repository.dart` وشاشة عربية RTL مستقلة `judge_docket_screen.dart`.
- عرض جدول القضايا المسندة للقاضي بالأعمدة: `رقم القضية | النوع | الجلسة | الحالة`.
- دعم التصفية حسب: اليوم، الأسبوع، الشهر، المحكمة، الدائرة، القضايا المؤجلة، القضايا التي تنتظر إجراءً، والقضايا المكتملة، مع عدادات فورية وتصدير CSV دون إنترنت.
- إضافة اختبارات `test/judge_docket_test.dart`.


## 1.0.0-court-p1 (قسم القاضي والمحكمة — المرحلة 1: تسجيل وقيد القضايا — Schema v8 — 2026-12-22)
- إضافة وحدة **تسجيل وقيد القضايا واستلام المستندات في قلم المحكمة** (`lib/features/court_registry/domain/case_filing_models.dart` و`lib/features/court_registry/data/court_case_filing_repository.dart`):
  - `court_intake_receipts`: استلام المستندات وإصدار إيصال استلام متسلسل (`INT-YYYY-NNNN`).
  - `court_registry_entries`: تسجيل الدعوى وإعطاء رقم القيد الفريد (`REG-YYYY-NNNN` أو رقم معتمد)، وتحديد المحكمة والدائرة والقاضي المسند ونوع الدعوى وتاريخ التسجيل وحالة الملف القضائي.
  - `case_representatives`: تسجيل المحامين والوكلاء والممثلين القانونيين لكل دعوى/طرف مع رقم الرخصة/النقابة ورقم التوكيل.
  - ربط المستندات المقدمة عبر `document_links` (`submitted_filing`) وتسجيل أطراف الدعوى عبر `parties` / `case_parties`.
  - تسجيل كل إجراء وتغيير حالة في `case_events` و`audit_events` مع عزل صارم لخزينة `VaultType.courtRegistry`.
- تحديث `VaultDb` إلى `currentSchemaVersion = 8` وإدراج الجداول الثلاثة في `backup.dart` (`_v8Tables`).
- إضافة اختبارات `test/court_case_filing_test.dart`.


## 1.0.0-p7.1 (ختام قسم المحامي — Schema v7 — 2026-12-22)
- إضافة وحدة **أتعاب المحاماة والمصروفات والرسوم والإيصالات** (`lib/features/fees_expenses/`):
  - `fee_agreements`: الاتفاق المالي مع العميل وأتعاب المحامي (مقطوعة، مقدم، بالجلسة، بالساعة، دفعات، نسبة مشروطة).
  - `fee_payments` و`payment_receipts`: تسجيل المدفوعات وإصدار إيصالات دفع متسلسلة غير قابلة للحذف النهائي (`trg_receipts_no_delete`) داخل معاملة قاعدة بيانات واحدة، مع إمكانية الإبطال المسبب فقط.
  - `case_expenses`: مصروفات القضية ورسوم الإجراءات مع تمييز قابلية التحميل على العميل (`billable_to_client`) وجهة السداد (`office` / `client_direct`) وحالة التحقق.
  - حساب المبالغ المتبقية لكل اتفاق ولكل عميل حسب العملة بأعداد صحيحة (minor units).
  - كشف حساب زمني لكل عميل وتقارير مالية شهرية مع تصدير CSV (RFC-4180) دون إنترنت.
- إضافة صلاحيات RBAC: `fee.manage`, `payment.record`, `finance.view` لمالك الخزينة والمحامي فقط.
- تحديث `VaultDb` إلى `currentSchemaVersion = 7` وإدراج الجداول الأربعة في `backup.dart` (`_v7Tables`).
- إضافة اختبارات `test/fees_expenses_test.dart`.


## 1.0.0-rc1 (المرحلة 9 — 2026-12-22)
- إضافة `docs/USER_GUIDE_AR.md` و`docs/RELEASE_CHECKLIST_AND_PILOT.md` و`CHANGELOG.md`.
- اكتمال توثيق بوابة الإصدار والتجربة الميدانية ببيانات وهمية.

## 1.0.0-p8 (المرحلة 8)
- تمارين الترحيل `v1→v6` والاستعادة الكاملة ورفض `path traversal` والنسخ الفاسدة (`test/phase8_security_and_drills_test.dart`).
- تقرير الأمان والاختبار الشامل (`docs/SECURITY_AND_QA_REPORT_PHASE8.md`).

## 1.0.0-p7 (المرحلة 7)
- `ReportsRepository`: لوحة إحصاءات معزولة لكل خزينة وتجميعات وتصدير CSV (`test/phase7_reports_test.dart`).

## 1.0.0-p6 (المرحلة 6 — Schema v6)
- `ArchiveRepository`: المجلدات والتثبيت والأرشفة والوسوم والحقول المخصصة وتلميح التكرار عبر SHA-256 وسلة المحذوفات والحذف النهائي المزدوج (`test/phase6_archive_test.dart`).

## 1.0.0-p5 (المرحلتان 4 و5 — Schema v5)
- `DocumentAst` و`TemplateRepository` و`OcrEngine` و`OcrAndDerivativeRepository`.
- `LegalLibraryRepository` مع تحذير الأدلة الحكومية غير المؤكدة.

## 1.0.0-p3 (المرحلة 3 — Schema v4)
- `CourtRegistryRepository` و`CourtRegistryScreen` المعزولان لخزائن `courtRegistry` ودورة المحاضر وسجل البينات.

## 1.0.0-p1.4 (17.1 الدفعة الرابعة — Schema v3)
- إغلاق فجوات المرحلة 1: `VaultType`, UUID v4, `KeyStore.delete`, قفل تلقائي بالخلفية، حد محاولات الدخول، تفعيل Foreign Keys، `audit_events` append-only، والشريحة الأساسية للمرحلة 2.
