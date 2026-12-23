import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_routes.dart';
import '../../providers/password_recovery_provider.dart';
import '../validation/password_recovery_validation.dart';

bool hasInvalidPasswordRecoveryLink(Uri uri) {
  final parameters = <String, String>{...uri.queryParameters};
  if (uri.fragment.isNotEmpty) {
    parameters.addAll(Uri(query: uri.fragment).queryParameters);
  }

  if (parameters.containsKey('error') ||
      parameters.containsKey('error_code') ||
      parameters.containsKey('error_description')) {
    return true;
  }

  final hasAuthorizationCode = parameters['code']?.isNotEmpty ?? false;
  return !hasAuthorizationCode;
}

class NewPasswordScreen extends ConsumerStatefulWidget {
  const NewPasswordScreen({super.key, required this.isInvalidLink});

  final bool isInvalidLink;

  @override
  ConsumerState<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends ConsumerState<NewPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmationController = TextEditingController();
  bool _isPasswordVisible = false;
  bool _isConfirmationVisible = false;
  String? _errorMessage;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _errorMessage = null);
    try {
      await ref
          .read(passwordRecoveryControllerProvider.notifier)
          .updatePassword(_passwordController.text);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'We could not update your password. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final recoveryStatus = ref.watch(passwordRecoveryControllerProvider);
    final hasRecoverySession = ref
        .read(passwordRecoveryControllerProvider.notifier)
        .hasRecoverySession;
    final recoveryResolved =
        recoveryStatus == PasswordRecoveryStatus.ready ||
        recoveryStatus == PasswordRecoveryStatus.updating ||
        recoveryStatus == PasswordRecoveryStatus.completed ||
        (recoveryStatus == PasswordRecoveryStatus.recoverableError &&
            hasRecoverySession);
    final isInvalid =
        recoveryStatus == PasswordRecoveryStatus.invalid ||
        (widget.isInvalidLink && !recoveryResolved);
    final isUpdating = recoveryStatus == PasswordRecoveryStatus.updating;

    return Scaffold(
      appBar: AppBar(title: const Text('Choose a new password')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: _buildContent(
                context,
                recoveryStatus,
                isInvalid,
                isUpdating,
                hasRecoverySession,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    PasswordRecoveryStatus recoveryStatus,
    bool isInvalid,
    bool isUpdating,
    bool hasRecoverySession,
  ) {
    if (recoveryStatus == PasswordRecoveryStatus.completed) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.check_circle_outline, size: 52),
          const SizedBox(height: 16),
          Text(
            'Password updated',
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          const Text(
            'Your password has been changed successfully.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => context.go(AppRoutes.dashboard),
            child: const Text('Continue to app'),
          ),
        ],
      );
    }

    if (isInvalid) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.link_off_outlined, size: 48),
          const SizedBox(height: 16),
          Text(
            'Recovery link unavailable',
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          const Text(
            'This password reset link is invalid, expired, or incomplete. '
            'Request a new link to continue.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => context.go(AppRoutes.forgotPassword),
            child: const Text('Request a new link'),
          ),
          TextButton(
            onPressed: () => context.go(AppRoutes.login),
            child: const Text('Back to sign in'),
          ),
        ],
      );
    }

    if (recoveryStatus == PasswordRecoveryStatus.waitingForLink) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 20),
          Text('Verifying your password reset link...'),
        ],
      );
    }

    if (recoveryStatus == PasswordRecoveryStatus.recoverableError &&
        !hasRecoverySession) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.cloud_off_outlined, size: 48),
          const SizedBox(height: 16),
          Text(
            'Unable to verify right now',
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          const Text(
            'A temporary issue prevented us from checking this recovery link. '
            'Try opening the email link again or request a new one.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => context.go(AppRoutes.forgotPassword),
            child: const Text('Request a new link'),
          ),
          TextButton(
            onPressed: () => context.go(AppRoutes.login),
            child: const Text('Back to sign in'),
          ),
        ],
      );
    }

    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Set a new password',
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          const Text(
            'Choose a password with at least 8 characters.',
            textAlign: TextAlign.center,
          ),
          if (recoveryStatus == PasswordRecoveryStatus.recoverableError) ...[
            const SizedBox(height: 12),
            const Text(
              'A temporary authentication issue occurred. Your recovery '
              'session will be checked again before the password changes.',
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 24),
          TextFormField(
            controller: _passwordController,
            enabled: !isUpdating,
            obscureText: !_isPasswordVisible,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(
              labelText: 'New password',
              suffixIcon: IconButton(
                tooltip: _isPasswordVisible ? 'Hide password' : 'Show password',
                onPressed: isUpdating
                    ? null
                    : () => setState(
                        () => _isPasswordVisible = !_isPasswordVisible,
                      ),
                icon: Icon(
                  _isPasswordVisible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
              ),
            ),
            validator: PasswordRecoveryValidation.validatePassword,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _confirmationController,
            enabled: !isUpdating,
            obscureText: !_isConfirmationVisible,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.newPassword],
            onFieldSubmitted: isUpdating ? null : (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'Confirm new password',
              suffixIcon: IconButton(
                tooltip: _isConfirmationVisible
                    ? 'Hide password'
                    : 'Show password',
                onPressed: isUpdating
                    ? null
                    : () => setState(
                        () => _isConfirmationVisible = !_isConfirmationVisible,
                      ),
                icon: Icon(
                  _isConfirmationVisible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
              ),
            ),
            validator: (value) =>
                PasswordRecoveryValidation.validateConfirmation(
                  value,
                  _passwordController.text,
                ),
          ),
          if (_errorMessage != null) ...[
            const SizedBox(height: 16),
            Text(
              _errorMessage!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: isUpdating ? null : _submit,
            child: isUpdating
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Update password'),
          ),
        ],
      ),
    );
  }
}
