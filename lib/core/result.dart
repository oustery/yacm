/// Sealed result type used by every cloud provider call.
sealed class Result<T> {
  const Result();

  R when<R>({
    required R Function(T value) success,
    required R Function(Failure<T> failure) failure,
  }) {
    final self = this;
    if (self is Success<T>) {
      return success(self.value);
    }
    if (self is Failure<T>) {
      return failure(self);
    }
    throw StateError('Unknown result subclass: $runtimeType');
  }

  bool get isSuccess => this is Success<T>;

  T? get successOrNull =>
      this is Success<T> ? (this as Success<T>).value : null;

  Failure<T>? get failureOrNull =>
      this is Failure<T> ? this as Failure<T> : null;
}

class Success<T> extends Result<T> {
  const Success(this.value);

  final T value;
}

class Failure<T> extends Result<T> {
  const Failure(
    this.message, {
    this.statusCode,
    this.cause,
    this.gone = false,
    this.needsPassword = false,
  });

  final String message;

  /// HTTP / API status code, when known.
  final int? statusCode;

  /// Original exception, when any.
  final Object? cause;

  /// The resource disappeared (HTTP 400/404/410 or MEGA -9): skip silently
  /// until the listing cache expires.
  final bool gone;

  /// The share is password protected: show the password dialog.
  final bool needsPassword;
}
