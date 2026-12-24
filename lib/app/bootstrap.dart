import 'package:flutter/widgets.dart';

/// تهيئة التطبيق المحلية قبل تشغيل الشاشة الأولى (دون أي اتصال خارجي).
void bootstrapAppBindings() {
  WidgetsFlutterBinding.ensureInitialized();
}
