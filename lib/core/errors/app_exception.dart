/// Typed domain and storage exceptions so UI and callers never handle raw SQL errors.
sealed class AppException implements Exception {
  const AppException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => '$runtimeType: $message';
}

final class ValidationException extends AppException {
  const ValidationException(super.message, {super.cause});
}

final class AccountingInvariantException extends AppException {
  const AccountingInvariantException(super.message, {super.cause});
}

final class ImmutableRecordException extends AppException {
  const ImmutableRecordException(super.message, {super.cause});
}

final class DuplicateOperationException extends AppException {
  const DuplicateOperationException(super.message, {super.cause});
}

final class WorkspaceIsolationException extends AppException {
  const WorkspaceIsolationException(super.message, {super.cause});
}

final class DatabaseSecurityException extends AppException {
  const DatabaseSecurityException(super.message, {super.cause});
}

final class BackupRestoreException extends AppException {
  const BackupRestoreException(super.message, {super.cause});
}

final class NotFoundException extends AppException {
  const NotFoundException(super.message, {super.cause});
}
