/// Backend provider type supported by the Firebase AI Logic SDK.
enum AiBackendType {
  googleAI,
  agentPlatform,
}

/// Configuration for a single primary or secondary AI execution route.
class AiModelRoute {
  const AiModelRoute({
    required this.modelId,
    this.backend = AiBackendType.googleAI,
    this.sharesQuotaWithPrimary = false,
  });

  final String modelId;
  final AiBackendType backend;

  /// True when this route shares the same project API quota pool as the
  /// primary route (for example two Gemini Developer API models under the
  /// same `FirebaseAI.googleAI()` project).
  final bool sharesQuotaWithPrimary;

  bool get isValid => modelId.trim().isNotEmpty;
}

/// Centralized model and timeout configuration for BloodSenz AI services.
///
/// Primary and secondary model IDs can be overridden via `--dart-define`:
/// - `BLOODSENZ_GEMINI_MODEL`
/// - `BLOODSENZ_GEMINI_FALLBACK_MODEL`
///
/// Note on provider independence:
/// By default both `gemini-3.8-flash` and `gemini-4-hydrogen` execute through
/// `FirebaseAI.googleAI()` (Gemini Developer API). They route to separate model
/// serving pools (mitigating single-model demand spikes), while sharing the
/// project's Firebase AI Logic gateway and Developer API quota unless an
/// independent backend (`AiBackendType.agentPlatform`) is configured.
class GeminiModelConfig {
  const GeminiModelConfig({
    this.primaryModelId = defaultPrimaryModelId,
    this.fallbackModelIds = const [defaultFallbackModelId],
    this.secondaryRouteOverride,
    this.requestTimeout = const Duration(seconds: 28),
  });

  static const String defaultPrimaryModelId = String.fromEnvironment(
    'BLOODSENZ_GEMINI_MODEL',
    defaultValue: 'gemini-3.8-flash',
  );

  static const String defaultFallbackModelId = String.fromEnvironment(
    'BLOODSENZ_GEMINI_FALLBACK_MODEL',
    defaultValue: 'gemini-4-hydrogen',
  );

  final String primaryModelId;
  final List<String> fallbackModelIds;
  final AiModelRoute? secondaryRouteOverride;
  final Duration requestTimeout;

  AiModelRoute get primaryRoute => AiModelRoute(
        modelId: primaryModelId.trim(),
        backend: AiBackendType.googleAI,
        sharesQuotaWithPrimary: false,
      );

  AiModelRoute? get secondaryRoute {
    if (secondaryRouteOverride != null) {
      return secondaryRouteOverride!.isValid ? secondaryRouteOverride : null;
    }
    for (final candidate in fallbackModelIds) {
      final trimmed = candidate.trim();
      if (trimmed.isNotEmpty && trimmed != primaryModelId.trim()) {
        return AiModelRoute(
          modelId: trimmed,
          backend: AiBackendType.googleAI,
          sharesQuotaWithPrimary: true,
        );
      }
    }
    return null;
  }

  List<String> get orderedModelIds => [
        if (primaryRoute.isValid) primaryRoute.modelId,
        if (secondaryRoute != null) secondaryRoute!.modelId,
      ];
}
