import 'package:flutter/foundation.dart';
import '../../features/settings/domain/settings_models.dart';

/// مظهر الخزينة المفتوحة؛ null يعني المظهر الافتراضي (كل الخزائن مقفلة).
final ValueNotifier<AppSettingsModel?> appAppearance = ValueNotifier(null);
