import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:firebase_ai/firebase_ai.dart';

import 'cancellable_http_client.dart';
import 'gemini_model_config.dart';

/// Structured error categories for routing and privacy-safe telemetry.
enum AiErrorCategory {
  serverError,
  networkError,
  timeout,
  quotaExceeded,
  authenticationOrApiKey,
  unsupportedModel,
  invalidRequest,
  serviceNotEnabled,
  invalidConfiguration,
  unknownPermanent;

  bool get isTransientRetryable => switch (this) {
        AiErrorCategory.serverError ||
        AiErrorCategory.networkError ||
        AiErrorCategory.timeout =>
          true,
        _ => false,
      };
}

/// Privacy-safe operational telemetry for a single model attempt.
///
/// Never contains API keys, auth tokens, report images, or medical data.
class AiAttemptLog {
  const AiAttemptLog({
    required this.modelId,
    required this.startedAt,
    required this.completedAt,
    required this.duration,
    required this.succeeded,
    required this.fallbackActivated,
    this.errorCategory,
  });

  final String modelId;
  final DateTime startedAt;
  final DateTime completedAt;
  final Duration duration;
  final bool succeeded;
  final bool fallbackActivated;
  final AiErrorCategory? errorCategory;
}

/// Result returned by [GeminiRetryRunner.execute] including telemetry.
class GeminiCallResult<T> {
  const GeminiCallResult({
    required this.value,
    required this.modelIdUsed,
    required this.attemptsMade,
    required this.usedFallbackModel,
    this.attemptLogs = const [],
  });

  final T value;
  final String modelIdUsed;
  final int attemptsMade;
  final bool usedFallbackModel;
  final List<AiAttemptLog> attemptLogs;
}

/// Per-attempt cancellation handle passed to model invocations.
class AiRequestCancellation {
  CancellableHttpClient? _client;
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  CancellableHttpClient attachHttpClient() {
    final client = CancellableHttpClient();
    _client = client;
    if (_cancelled) {
      client.cancel();
    }
    return client;
  }

  void cancel() {
    _cancelled = true;
    _client?.cancel();
  }
}

typedef AiAttemptInvoker<T> = Future<T> Function(
  AiModelRoute route,
  AiRequestCancellation cancellation,
);

/// Fast primary-first, immediate-secondary-fallback execution engine:
/// 1. Attempts the primary model exactly once with a bounded timeout (default 28s).
/// 2. If it succeeds, returns immediately without invoking the secondary route.
/// 3. If it fails with a transient error (500/502/503/504, network, timeout),
///    cancels the timed-out request and immediately attempts the secondary route once.
/// 4. Classifies quota errors separately and skips secondary if it shares
///    the same project quota as primary.
/// 5. Fails immediately on permanent errors (auth, API key, invalid request,
///    unsupported model, service not enabled).
class GeminiRetryRunner {
  GeminiRetryRunner({
    GeminiModelConfig? config,
    this.onAttemptLogged,
    DateTime Function()? clock,
  })  : _config = config ?? const GeminiModelConfig(),
        _clock = clock ?? DateTime.now;

  final GeminiModelConfig _config;
  final void Function(AiAttemptLog log)? onAttemptLogged;
  final DateTime Function() _clock;

  Future<GeminiCallResult<T>> executeWithRoute<T>(
    AiAttemptInvoker<T> invoke, {
    void Function()? onFallbackStarted,
  }) async {
    final primary = _config.primaryRoute;
    if (!primary.isValid) {
      throw StateError('Primary AI route configuration is invalid.');
    }

    final logs = <AiAttemptLog>[];
    final primaryOutcome = await _runSingleAttempt(
      route: primary,
      fallbackActivated: false,
      invoke: invoke,
      logs: logs,
    );

    if (primaryOutcome.succeeded) {
      return GeminiCallResult<T>(
        value: primaryOutcome.value as T,
        modelIdUsed: primary.modelId,
        attemptsMade: 1,
        usedFallbackModel: false,
        attemptLogs: List.unmodifiable(logs),
      );
    }

    final primaryError = primaryOutcome.error!;
    final category = primaryOutcome.errorCategory!;
    final secondary = _config.secondaryRoute;

    final canUseSecondaryForError = secondary != null &&
        secondary.isValid &&
        (category.isTransientRetryable ||
            (category == AiErrorCategory.quotaExceeded &&
                !secondary.sharesQuotaWithPrimary));

    if (!canUseSecondaryForError) {
      throw primaryError;
    }

    onFallbackStarted?.call();

    final secondaryOutcome = await _runSingleAttempt(
      route: secondary,
      fallbackActivated: true,
      invoke: invoke,
      logs: logs,
    );

    if (secondaryOutcome.succeeded) {
      return GeminiCallResult<T>(
        value: secondaryOutcome.value as T,
        modelIdUsed: secondary.modelId,
        attemptsMade: 2,
        usedFallbackModel: true,
        attemptLogs: List.unmodifiable(logs),
      );
    }

    throw secondaryOutcome.error!;
  }

  /// Convenience wrapper matching simple `(String modelId)` callers.
  Future<GeminiCallResult<T>> execute<T>(
    Future<T> Function(String modelId) invoke, {
    void Function()? onFallbackStarted,
  }) {
    return executeWithRoute<T>(
      (route, _) => invoke(route.modelId),
      onFallbackStarted: onFallbackStarted,
    );
  }

  Future<_AttemptOutcome<T>> _runSingleAttempt<T>({
    required AiModelRoute route,
    required bool fallbackActivated,
    required AiAttemptInvoker<T> invoke,
    required List<AiAttemptLog> logs,
  }) async {
    final startedAt = _clock();
    final cancellation = AiRequestCancellation();

    try {
      final value = await invoke(route, cancellation).timeout(
        _config.requestTimeout,
        onTimeout: () {
          cancellation.cancel();
          throw TimeoutException(
            'Analysis attempt timed out after ${_config.requestTimeout.inSeconds}s.',
          );
        },
      );
      final completedAt = _clock();
      _recordLog(
        logs,
        AiAttemptLog(
          modelId: route.modelId,
          startedAt: startedAt,
          completedAt: completedAt,
          duration: completedAt.difference(startedAt),
          succeeded: true,
          fallbackActivated: fallbackActivated,
        ),
      );
      return _AttemptOutcome.success(value);
    } catch (error) {
      cancellation.cancel();
      final completedAt = _clock();
      final category = classifyError(error);
      _recordLog(
        logs,
        AiAttemptLog(
          modelId: route.modelId,
          startedAt: startedAt,
          completedAt: completedAt,
          duration: completedAt.difference(startedAt),
          succeeded: false,
          fallbackActivated: fallbackActivated,
          errorCategory: category,
        ),
      );
      return _AttemptOutcome.failure(error, category);
    }
  }

  void _recordLog(List<AiAttemptLog> logs, AiAttemptLog entry) {
    logs.add(entry);
    onAttemptLogged?.call(entry);
    developer.log(
      'route=${entry.modelId} ok=${entry.succeeded} '
      'durationMs=${entry.duration.inMilliseconds} '
      'fallback=${entry.fallbackActivated}'
      '${entry.errorCategory != null ? ' errorCategory=${entry.errorCategory!.name}' : ''}',
      name: 'BloodSenz.AI',
    );
  }

  static bool isTransientError(Object error) =>
      classifyError(error).isTransientRetryable;

  static AiErrorCategory classifyError(Object error) {
    if (error is TimeoutException) {
      return AiErrorCategory.timeout;
    }
    if (error is SocketException ||
        error is HttpException ||
        error.runtimeType.toString().contains('ClientException')) {
      return AiErrorCategory.networkError;
    }

    if (error is InvalidApiKey) {
      return AiErrorCategory.authenticationOrApiKey;
    }
    if (error is ServiceApiNotEnabled) {
      return AiErrorCategory.serviceNotEnabled;
    }
    if (error is UnsupportedUserLocation ||
        error is StateError ||
        error is ArgumentError) {
      return AiErrorCategory.invalidConfiguration;
    }
    if (error is QuotaExceeded) {
      return AiErrorCategory.quotaExceeded;
    }

    if (error is FirebaseAIException) {
      final msg = error.message.toLowerCase();

      if (msg.contains('quota') ||
          msg.contains('resource_exhausted') ||
          msg.contains('[429]')) {
        return AiErrorCategory.quotaExceeded;
      }
      if (msg.contains('api_key_invalid') ||
          msg.contains('api key not valid') ||
          msg.contains('unauthenticated') ||
          msg.contains('permission_denied') ||
          msg.contains('permission denied') ||
          msg.contains('[401]') ||
          msg.contains('[403]')) {
        return AiErrorCategory.authenticationOrApiKey;
      }
      if (msg.contains('not_found') ||
          msg.contains('not found') ||
          msg.contains('is not supported') ||
          msg.contains('unsupported') ||
          msg.contains('[404]')) {
        return AiErrorCategory.unsupportedModel;
      }
      if (msg.contains('invalid_argument') ||
          msg.contains('invalid argument') ||
          msg.contains('bad request') ||
          msg.contains('[400]')) {
        return AiErrorCategory.invalidRequest;
      }
      if (msg.contains('deadline_exceeded') ||
          msg.contains('deadline exceeded') ||
          msg.contains('timeout') ||
          msg.contains('timed out')) {
        return AiErrorCategory.timeout;
      }
      if (msg.contains('connection reset') ||
          msg.contains('connection closed') ||
          msg.contains('socket')) {
        return AiErrorCategory.networkError;
      }
      if (msg.contains('500') ||
          msg.contains('502') ||
          msg.contains('503') ||
          msg.contains('504') ||
          msg.contains('internal') ||
          msg.contains('unavailable') ||
          msg.contains('high demand') ||
          msg.contains('temporarily') ||
          msg.contains('try again later')) {
        return AiErrorCategory.serverError;
      }
    }

    return AiErrorCategory.unknownPermanent;
  }
}

class _AttemptOutcome<T> {
  const _AttemptOutcome._({
    this.value,
    this.error,
    this.errorCategory,
    required this.succeeded,
  });

  factory _AttemptOutcome.success(T value) =>
      _AttemptOutcome._(value: value, succeeded: true);

  factory _AttemptOutcome.failure(Object error, AiErrorCategory category) =>
      _AttemptOutcome._(
        error: error,
        errorCategory: category,
        succeeded: false,
      );

  final T? value;
  final Object? error;
  final AiErrorCategory? errorCategory;
  final bool succeeded;
}
