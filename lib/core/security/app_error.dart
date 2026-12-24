/// أخطاء المجال الموحدة لمنع تسريب تفاصيل التشفير أو SQLite إلى الواجهة.
sealed class AppError implements Exception {
  const AppError(this.code, this.messageAr);
  final String code;
  final String messageAr;

  @override
  String toString() => '$code: $messageAr';
}

final class VaultLockedError extends AppError {
  const VaultLockedError()
      : super('vault_locked', 'الخزينة مقفلة. أعد إدخال كلمة المرور للمتابعة.');
}

final class AuthenticationFailedError extends AppError {
  const AuthenticationFailedError([String? message])
      : super('auth_failed', message ?? 'كلمة المرور غير صحيحة أو تعذر فك المفتاح.');
}

final class RateLimitedError extends AppError {
  const RateLimitedError(this.retryAfterSeconds)
      : super(
          'rate_limited',
          'محاولات خاطئة متكررة. انتظر $retryAfterSeconds ثانية قبل المحاولة مجدداً.',
        );
  final int retryAfterSeconds;
}

final class PermissionDeniedError extends AppError {
  const PermissionDeniedError(String action)
      : super('permission_denied', 'ليست لديك صلاحية لتنفيذ العملية: $action');
}

final class IntegrityError extends AppError {
  const IntegrityError([String? message])
      : super('integrity_error', message ?? 'فشل التحقق من سلامة البيانات أو البصمة الرقمية.');
}

final class ValidationError extends AppError {
  const ValidationError(String message) : super('validation_error', message);
}

final class NotFoundError extends AppError {
  const NotFoundError(String message) : super('not_found', message);
}
