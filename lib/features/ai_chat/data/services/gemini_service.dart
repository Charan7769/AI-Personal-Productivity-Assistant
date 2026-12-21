import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

abstract interface class GeminiChatService {
  Future<String> sendMessage(String message);
}

class GeminiServiceException implements Exception {
  const GeminiServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

class GeminiService implements GeminiChatService {
  GeminiService({supabase.SupabaseClient? client})
    : _client = client ?? supabase.Supabase.instance.client;

  final supabase.SupabaseClient _client;

  @override
  Future<String> sendMessage(String message) async {
    final trimmedMessage = message.trim();
    if (trimmedMessage.isEmpty) {
      throw const GeminiServiceException(
        'Please enter a message before sending.',
      );
    }

    try {
      final response = await _client.functions.invoke(
        'gemini-chat',
        body: {'message': trimmedMessage},
      );
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw const GeminiServiceException(
          'The AI service returned an invalid response. Please try again.',
        );
      }

      final reply = data['reply'];
      if (reply is! String || reply.trim().isEmpty) {
        throw const GeminiServiceException(
          'The AI service returned an empty response. Please try again.',
        );
      }

      return reply.trim();
    } on supabase.FunctionException catch (error) {
      final diagnostic = _readFunctionErrorCode(error.details);
      if (kDebugMode) {
        debugPrint(
          '[GeminiService] function error; status=${error.status}; '
          'code=${diagnostic.recognizedCode ?? 'none'}; '
          'structuredCodePresent=${diagnostic.structuredCodePresent}',
        );
      }

      if (error.status == 401 || error.status == 403) {
        throw const GeminiServiceException(
          'Your session has expired. Please sign in again.',
        );
      }
      if (error.status == 429) {
        throw const GeminiServiceException(
          'The AI service is busy. Please wait a moment and try again.',
        );
      }
      final errorCode = diagnostic.recognizedCode;
      if (errorCode == 'AUTH_SERVICE_UNAVAILABLE') {
        throw GeminiServiceException(
          'Supabase could not verify your session right now '
          '(HTTP ${error.status}; $errorCode). Please try again.',
        );
      }
      if (errorCode == 'UPSTREAM_TIMEOUT') {
        throw GeminiServiceException(
          'The Gemini service timed out '
          '(HTTP ${error.status}; $errorCode). Please try again.',
        );
      }
      if (errorCode == 'UPSTREAM_UNAVAILABLE') {
        throw GeminiServiceException(
          'The Gemini service is temporarily unavailable '
          '(HTTP ${error.status}; $errorCode). Please try again.',
        );
      }

      throw GeminiServiceException(
        'The AI service could not complete your request '
        '(HTTP ${error.status}). Please try again.',
      );
    } on http.ClientException {
      throw const GeminiServiceException(
        'Unable to reach the AI service. Check your connection and try again.',
      );
    } on TimeoutException {
      throw const GeminiServiceException(
        'The AI service took too long to respond. Please try again.',
      );
    } on GeminiServiceException {
      rethrow;
    } catch (_) {
      throw const GeminiServiceException(
        'Unable to get a response. Please try again.',
      );
    }
  }

  ({String? recognizedCode, bool structuredCodePresent}) _readFunctionErrorCode(
    Object? details,
  ) {
    if (details is! Map) {
      return (recognizedCode: null, structuredCodePresent: false);
    }
    final error = details['error'];
    if (error is! Map || !error.containsKey('code')) {
      return (recognizedCode: null, structuredCodePresent: false);
    }

    final code = error['code'];
    const knownCodes = {
      'AUTH_SERVICE_UNAVAILABLE',
      'UPSTREAM_TIMEOUT',
      'UPSTREAM_UNAVAILABLE',
      'EDGE_FUNCTION_ERROR',
    };
    return (
      recognizedCode: code is String && knownCodes.contains(code) ? code : null,
      structuredCodePresent: true,
    );
  }
}
