#!/usr/bin/env bash
# ملاحظة: لم يعد هذا السكربت ضرورياً للتشغيل اليدوي.
#
# تبعية Tesseract4Android ومستودع JitPack وملف proguard-rules.pro أصبحت جزءاً
# دائماً من المستودع مباشرة:
#   - android/build.gradle.kts            (مستودع JitPack ضمن allprojects.repositories)
#   - android/app/build.gradle.kts        (implementation("cz.adaptech.tesseract4android:tesseract4android:4.8.0"))
#   - android/app/proguard-rules.pro      (نسخة من android/hardening/proguard-rules.pro)
#
# يبقى هذا السكربت فقط لتنزيل بيانات تدريب Tesseract العربية/الإنجليزية إن لم
# تُنزَّل بعد (scripts/setup_android_and_verify.sh يقوم بهذا أيضاً تلقائياً).
set -euo pipefail
cd "$(dirname "$0")/.."

for l in ara eng; do
  dest="assets/tessdata/$l.traineddata"
  if [ ! -f "$dest" ]; then
    curl -fsSL --retry 3 -o "$dest" \
      "https://raw.githubusercontent.com/tesseract-ocr/tessdata_fast/4.1.0/$l.traineddata"
  else
    echo "موجود مسبقاً: $dest"
  fi
done
