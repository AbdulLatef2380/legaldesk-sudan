# LegalDesk Sudan

تطبيق Flutter لإدارة ملفات العمل القانوني والوثائق محليًا على Android، مع واجهة عربية ودعم العمل دون اتصال. يضم المشروع كذلك سجلًا قضائيًا تجريبيًا وأرشيفًا شخصيًا معزولين عن خزائن مكتب المحاماة.

> **تنبيه:** التطبيق أداة محلية لإدارة الملفات والعمل الداخلي. ليس نظامًا حكوميًا أو منصة رسمية لقيد الدعاوى، ولا يقرر صحة الإجراءات أو حجية الأدلة أو صحة النماذج القانونية. المواد القانونية ومخرجات OCR تحتاج إلى مراجعة المختص والمصدر الرسمي.

## ما يتضمنه التطبيق

- خزائن محلية منفصلة لمكتب المحاماة، وسجل المحكمة التجريبي، والأرشيف الشخصي.
- إدارة العملاء والملفات والقضايا والجلسات والمهام والمستندات والمصروفات.
- حفظ محلي مشفّر، وقفل تلقائي للخزينة، وسجل تدقيق غير قابل للتعديل من واجهة التطبيق.
- استيراد المستندات مع بصمة SHA-256، وإنشاء نسخ مشتقة عند التحرير.
- OCR محلي للعربية والإنجليزية باستخدام بيانات Tesseract المضمّنة.
- نسخ احتياطي مشفّر واستعادة إلى خزينة منفصلة، مع تذكيرات محلية.

تعمل الخزائن على الجهاز ولا يوجد خادم خارجي لاستعادة كلمات المرور. احتفظ بكلمة مرور الخزينة وكلمة مرور النسخ الاحتياطي في مكان آمن؛ فقدانهما قد يمنع الوصول إلى البيانات. راجع [دليل المستخدم](docs/USER_GUIDE_AR.md) قبل إدخال بيانات حقيقية.

## المتطلبات

- Flutter stable مع Dart 3.10 أو أحدث.
- Java 17 وAndroid SDK للبناء على Android.
- يتضمن المستودع بيانات Tesseract العربية والإنجليزية في `assets/tessdata/`. يحاول `scripts/add_native_deps.sh` تنزيلها إذا كانت مفقودة.

## التشغيل والفحوص المحلية

من جذر المستودع:

```bash
flutter pub get
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter test
flutter run
```

لبناء APK تجريبي:

```bash
flutter build apk --debug
```

تشغّل فحوص Python المساعدة بهذه الأوامر:

```bash
python3 -m pip install -r requirements-ci.txt
python3 scripts/verify_all_v22.py
python3 scripts/ocr_arabic_sudan_benchmark.py
python3 scripts/backup_restore_drill.py
```

## البناء في GitHub Actions

يعمل سير [Flutter CI](.github/workflows/build.yml) عند كل دفع أو طلب دمج، ويمكن تشغيله يدويًا من تبويب **Actions**. ينفّذ تحليل Flutter والاختبارات وفحوص Python، ثم يبني APK تجريبيًا. يحفظ ملف APK كعنصر بناء باسم `legaldesk-debug-apk` لمدة 14 يومًا.

هذا APK موقّع بمفتاح debug للاختبار، وليس إصدارًا موقّعًا للتوزيع أو النشر في المتاجر.

## بناء إصدار Android موقّع

يشغّل سير [Android Release](.github/workflows/android-release.yml) عند دفع وسم إصدار يبدأ بـ `v`، أو يدويًا من تبويب **Actions**. قبل تشغيله، أضف الأسرار التالية في **Settings → Secrets and variables → Actions**:

- `ANDROID_KEYSTORE_BASE64`: محتوى ملف keystore مشفّرًا بصيغة Base64.
- `ANDROID_KEYSTORE_PASSWORD`: كلمة مرور ملف keystore.
- `ANDROID_KEY_ALIAS`: اسم المفتاح داخل keystore.
- `ANDROID_KEY_PASSWORD`: كلمة مرور المفتاح.

يمكن إنشاء القيمة الأولى محليًا على Linux باستخدام `base64 -w0 legaldesk-release.jks`. لا ترفع ملف keystore أو `android/key.properties` إلى GitHub. ينشئ السير الملفات مؤقتًا أثناء التشغيل، ثم يبني APK وAAB موقّعين ويرفعهما كعناصر بناء؛ لا ينشرهما تلقائيًا كإصدار GitHub.

## وثائق المشروع

- [دليل المستخدم](docs/USER_GUIDE_AR.md)
- [المعمارية والتبعيات والتراخيص](docs/ARCHITECTURE_AND_LICENSES.md)
- [قائمة فحص الإصدار والتجربة الميدانية](docs/RELEASE_CHECKLIST_AND_PILOT.md)
- [تقرير الأمان وضمان الجودة](docs/SECURITY_AND_QA_REPORT_PHASE8.md)
- [ملاحظات المراجعة القانونية](docs/LEGAL_REVIEW_NOTES_AR.md)
