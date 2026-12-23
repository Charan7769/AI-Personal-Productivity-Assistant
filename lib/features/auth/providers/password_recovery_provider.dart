import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/auth_repository.dart';
import '../services/auth_service.dart';

enum PasswordRecoveryStatus {
  waitingForLink,
  ready,
  updating,
  completed,
  invalid,
  recoverableError,
}

class PasswordRecoveryController extends StateNotifier<PasswordRecoveryStatus> {
  PasswordRecoveryController(this._ref)
    : super(PasswordRecoveryStatus.waitingForLink) {
    _subscription = _ref
        .read(authRepositoryProvider)
        .passwordRecoveryEvents()
        .listen(_handleEvent, onError: _handleStreamError);
  }

  final Ref _ref;
  late final StreamSubscription<PasswordRecoveryEvent> _subscription;
  int _generation = 0;
  String? _recoveryUserId;

  bool get hasRecoverySession => _recoveryUserId != null;

  void _handleEvent(PasswordRecoveryEvent event) {
    switch (event.type) {
      case PasswordRecoveryEventType.recoverySessionReady:
        final userId = event.userId;
        if (userId == null) {
          _invalidate();
          return;
        }
        _generation++;
        _recoveryUserId = userId;
        state = PasswordRecoveryStatus.ready;
      case PasswordRecoveryEventType.invalidLink:
        _invalidate();
      case PasswordRecoveryEventType.recoverableStreamError:
        if (state == PasswordRecoveryStatus.ready ||
            state == PasswordRecoveryStatus.waitingForLink) {
          state = PasswordRecoveryStatus.recoverableError;
        }
      case PasswordRecoveryEventType.sessionEnded:
        _invalidate();
      case PasswordRecoveryEventType.sessionChanged:
        if (_recoveryUserId != null && event.userId != _recoveryUserId) {
          _invalidate();
        }
    }
  }

  void _handleStreamError(Object error, StackTrace stackTrace) {
    _handleEvent(passwordRecoveryEventFromAuthStreamError(error));
  }

  void _invalidate() {
    _generation++;
    _recoveryUserId = null;
    state = PasswordRecoveryStatus.invalid;
  }

  Future<void> updatePassword(String password) async {
    final recoveryUserId = _recoveryUserId;
    final previousState = state;
    if ((state != PasswordRecoveryStatus.ready &&
            state != PasswordRecoveryStatus.recoverableError) ||
        recoveryUserId == null) {
      throw StateError('A valid password recovery session is required.');
    }

    final generation = _generation;
    state = PasswordRecoveryStatus.updating;
    try {
      await _ref
          .read(authRepositoryProvider)
          .updatePassword(password, expectedUserId: recoveryUserId);
      if (_generation == generation &&
          state == PasswordRecoveryStatus.updating) {
        state = PasswordRecoveryStatus.completed;
      }
    } catch (error, stackTrace) {
      if (_generation == generation &&
          state == PasswordRecoveryStatus.updating) {
        if (error is PasswordRecoverySessionChangedException) {
          _invalidate();
        } else {
          state = previousState;
        }
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}

final passwordRecoveryControllerProvider =
    StateNotifierProvider<PasswordRecoveryController, PasswordRecoveryStatus>(
      (ref) => PasswordRecoveryController(ref),
    );
