sealed class RegistrationResult<T> {
  const RegistrationResult();
}

final class RegistrationAuthenticated<T> extends RegistrationResult<T> {
  const RegistrationAuthenticated(this.user);

  final T user;
}

final class RegistrationPendingEmailConfirmation<T>
    extends RegistrationResult<T> {
  const RegistrationPendingEmailConfirmation();
}
