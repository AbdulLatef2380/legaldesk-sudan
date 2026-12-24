# دليل الربط الأصلي في Android واختبار OCR العربي السوداني

## 1. صلاحيات `AndroidManifest.xml` (المنبهات الدقيقة والإشعارات)
أضف السطور التالية داخل `android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" />
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />
<uses-permission android:name="android.permission.VIBRATE" />

<application ...>
    <receiver
        android:name="com.legaldesk.sudan.AlarmReceiver"
        android:exported="false" />
</application>
```

## 2. تسجيل المعالجات داخل `MainActivity.kt`
```kotlin
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        AlarmChannelHandler(this).register(messenger)
        OcrChannelHandler(
            context = this,
            tesseractBackend = null,       // يُمرَّر تنفيذ Tesseract المحلي بعد البناء
            imageTextReaderBackend = null, // يُمرَّر تنفيذ Image Text Reader المحلي للمقارنة
        ).register(messenger)
    }
}
```

## 3. تهيئة نموذج اللغة العربية لـ Tesseract
ضع الملفين التاليين محلياً (دون أي تنزيل من الإنترنت وقت التشغيل):
- `assets/tessdata/ara.traineddata`
- `assets/tessdata/eng.traineddata`

وسجلهما في `pubspec.yaml` تحت `flutter -> assets`.

## 4. معيار اختيار محرك OCR النهائي (على أجهزة حقيقية)
لا يُعتمد أي محرك إلا بعد تشغيل `OcrBenchmark` على مجموعة مستندات سودانية حقيقية تغطي:
- خطابات حكومية مطبوعة مع **أختام دائرية ومستطيلة**
- صور هاتف بإضاءة منخفضة أو ميل خفيف
- نصوص مختلطة (عربي + إنجليزي + أرقام)
- مقارنة **CER** (معدل خطأ الحروف) و**WER** (معدل خطأ الكلمات) وزمن المعالجة بالملي ثانية.

| المحرك | قناة MethodChannel | الحالة قبل الاختبار الميداني |
|---|---|---|
| Tesseract OCR for Flutter | `com.legaldesk.sudan/ocr` | يحتاج دمج مكتبة أصلية + `ara.traineddata` واختبار CER/WER |
| Image Text Reader | `com.legaldesk.sudan/ocr_image_text_reader` | يحتاج دمج مكتبة أصلية واختبار مقارنة على نفس العينات |
