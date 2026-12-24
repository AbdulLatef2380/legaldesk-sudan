#!/usr/bin/env bash
# يشغَّل من جذر المستودع على جهاز به Flutter/Dart SDK فعلي (غير متوفر في بيئة
# المراجعة الآلية التي أنتجت هذا الملف؛ راجع docs/NOTES.md لمعرفة القيود).
#
# اعتباراً من نسخة android/ الحالية، هيكل Gradle الكامل (settings.gradle.kts،
# build.gradle.kts، gradle-wrapper، AndroidManifest.xml الفعلي في
# android/app/src/main/، الأيقونات، والثيمات) موجود مسبقاً ومُولَّد يدوياً ليطابق
# تماماً ما كان `flutter create --platforms=android --org com.legaldesk
# --project-name legaldesk .` سينتجه، مع دمج ملفات Kotlin المخصصة
# (AlarmChannelHandler, OcrChannelHandler, TesseractBackend, ...) وتبعية
# Tesseract4Android مباشرة داخل android/app/build.gradle.kts.
#
# لذلك لم يعد هذا السكربت يشغّل `flutter create .` افتراضياً (قد يتعارض مع
# الملفات المخصصة الموجودة). إن كنت تريد فعلاً إعادة توليد الهيكل من الصفر
# (مثلاً بعد ترقية كبيرة لإصدار Flutter)، شغّل أولاً:
#   flutter create --platforms=android --org com.legaldesk --project-name legaldesk /tmp/scaffold_ref
# وقارن يدوياً قبل الاستبدال، فقط إن كنت تعرف ما تفعل.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -f android/app/build.gradle.kts ] || [ ! -f android/gradle/wrapper/gradle-wrapper.jar ]; then
  echo "خطأ: هيكل android/ غير مكتمل (build.gradle.kts أو gradle-wrapper.jar مفقود)." >&2
  echo "هذا غير متوقع — تحقق من أن النسخة الحالية من المستودع سليمة قبل المتابعة." >&2
  exit 1
fi

if [ ! -f android/local.properties ]; then
  echo "تنبيه: android/local.properties غير موجود." >&2
  echo "أنشئه من android/local.properties.example بمسارات SDK/Flutter الصحيحة على جهازك، أو شغّل 'flutter pub get' ليولّده Flutter تلقائياً." >&2
fi

# تنزيل بيانات تدريب Tesseract العربية/الإنجليزية إن لم تكن موجودة بعد
# (مطلوبة فعلياً على الجهاز وليست جزءاً من PoC وحده — راجع القسم 10.3 من PRD).
for l in ara eng; do
  dest="assets/tessdata/$l.traineddata"
  if [ ! -f "$dest" ]; then
    echo "تنزيل $dest ..."
    curl -fsSL --retry 3 -o "$dest" \
      "https://raw.githubusercontent.com/tesseract-ocr/tessdata_fast/4.1.0/$l.traineddata"
  fi
done

flutter pub get
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter test
flutter build apk --release
