class CareInteractionRequest {
  final String intent;
  final String? userMessage;

  /// Transient active-session turns (most recent last). Never stored
  /// anywhere; the server forwards them to the provider as prompt
  /// context only.
  final List<CareTurn> recentTurns;
  final bool consentGranted;
  final List<String>? allowedCategories;

  CareInteractionRequest({
    required this.intent,
    this.userMessage,
    this.recentTurns = const [],
    this.consentGranted = false,
    this.allowedCategories,
  });

  Map<String, dynamic> toJson() {
    return {
      'intent': intent,
      if (userMessage != null) 'user_message': userMessage,
      'recent_turns': recentTurns.map((t) => t.toJson()).toList(),
      'consent_granted': consentGranted,
      if (allowedCategories != null) 'allowed_categories': allowedCategories,
    };
  }
}

class CareConsentStatus {
  final bool consentGranted;
  final List<String> allowedCategories;
  final String consentVersion;

  const CareConsentStatus({
    this.consentGranted = false,
    this.allowedCategories = const [],
    this.consentVersion = 'v1',
  });

  factory CareConsentStatus.fromJson(Map<String, dynamic> json) {
    final rawCats = json['allowed_categories'] as List<dynamic>? ?? const [];
    return CareConsentStatus(
      consentGranted: json['consent_granted'] as bool? ?? false,
      allowedCategories: rawCats.map((e) => e.toString()).toList(),
      consentVersion: json['consent_version'] as String? ?? 'v1',
    );
  }
}

class CareInsight {
  final String insightId;
  final String insightType;
  final String title;
  final String explanation;
  final String timePeriod;
  final String confidence;
  final String? caveat;
  final Map<String, dynamic> supportingCounts;
  final Map<String, dynamic> dataCompleteness;

  const CareInsight({
    required this.insightId,
    required this.insightType,
    required this.title,
    required this.explanation,
    required this.timePeriod,
    required this.confidence,
    this.caveat,
    this.supportingCounts = const {},
    this.dataCompleteness = const {},
  });

  factory CareInsight.fromJson(Map<String, dynamic> json) {
    final counts = json['supporting_counts'];
    final completeness = json['data_completeness'];
    return CareInsight(
      insightId: json['insight_id'] as String? ?? '',
      insightType: json['insight_type'] as String? ?? '',
      title: json['title'] as String? ?? '',
      explanation: json['explanation'] as String? ?? '',
      timePeriod: json['time_period'] as String? ?? '',
      confidence: json['confidence'] as String? ?? 'low',
      caveat: json['caveat'] as String?,
      supportingCounts: counts is Map<String, dynamic>
          ? counts
          : counts is Map
          ? Map<String, dynamic>.from(counts)
          : const {},
      dataCompleteness: completeness is Map<String, dynamic>
          ? completeness
          : completeness is Map
          ? Map<String, dynamic>.from(completeness)
          : const {},
    );
  }
}

class CareMemoryItem {
  final int id;
  final String category;
  final String key;
  final String value;
  final String source;

  const CareMemoryItem({
    required this.id,
    required this.category,
    required this.key,
    required this.value,
    required this.source,
  });

  factory CareMemoryItem.fromJson(Map<String, dynamic> json) {
    return CareMemoryItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      category: json['category'] as String? ?? '',
      key: json['key'] as String? ?? '',
      value: json['value'] as String? ?? '',
      source: json['source'] as String? ?? 'user_explicit',
    );
  }
}

class CareInteractionResponse {
  final String intent;
  final String responseText;
  final bool isAiGenerated;

  /// Deterministic tier: info, advisory, or urgent. Unknown values fall
  /// back to info so rendering never breaks on contract drift.
  final String tier;
  final List<CareAction> actions;
  final String disclaimer;
  final String? therapyProfile;
  final List<CareInsight> insights;

  const CareInteractionResponse({
    required this.intent,
    required this.responseText,
    required this.isAiGenerated,
    this.tier = 'info',
    this.actions = const [],
    required this.disclaimer,
    this.therapyProfile,
    this.insights = const [],
  });

  String get response => responseText;

  bool get isUrgent => tier == 'urgent';
  bool get isAdvisory => tier == 'advisory';

  factory CareInteractionResponse.fromJson(Map<String, dynamic> json) {
    final tierRaw = json['tier'] as String?;
    final actionsRaw = json['actions'] as List<dynamic>?;
    final insightsRaw = json['insights'] as List<dynamic>?;
    return CareInteractionResponse(
      intent: json['intent'] as String,
      responseText:
          (json['response_text'] ?? json['response']) as String? ?? '',
      isAiGenerated: json['is_ai_generated'] as bool? ?? false,
      tier: (tierRaw == 'urgent' || tierRaw == 'advisory') ? tierRaw! : 'info',
      actions:
          actionsRaw
              ?.map((e) => CareAction.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
      disclaimer: json['disclaimer'] as String? ?? '',
      therapyProfile: json['therapy_profile'] as String?,
      insights:
          insightsRaw
              ?.map((e) => CareInsight.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
    );
  }
}

/// One semantic Care action: stable [id] for routing, [label] for display.
/// Routing must use the id only — never substring-match the label.
class CareAction {
  final String id;
  final String label;

  const CareAction({required this.id, required this.label});

  factory CareAction.fromJson(Map<String, dynamic> json) {
    return CareAction(
      id: json['id'] as String? ?? 'none',
      label: json['label'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {'id': id, 'label': label};
}

const careEmergencyHelpLabel = 'Emergency help information';

/// Semantic routing target for a [CareAction.id]. Pure mapping so action
/// routing is unit-testable without widgets or navigation.
enum CareActionTarget {
  logger,
  periodStart,
  calendar,
  history,
  device,
  therapy,
  emergencyInfo,
  none,
}

CareActionTarget resolveCareActionTarget(String id) {
  return switch (id) {
    'open_logger' => CareActionTarget.logger,
    'log_period_start' => CareActionTarget.periodStart,
    'open_calendar' => CareActionTarget.calendar,
    'open_history' => CareActionTarget.history,
    'connect_wearable' => CareActionTarget.device,
    'view_therapy' => CareActionTarget.therapy,
    'seek_emergency_care' => CareActionTarget.emergencyInfo,
    'call_doctor' => CareActionTarget.emergencyInfo,
    _ => CareActionTarget.none,
  };
}

/// One retained turn of the active Care session (Step 1).
///
/// In-memory only: no persistence, no IDs, no timestamps. Text is
/// truncated to ~300 characters; [facts] carries only the small
/// snapshot relevant to the turn (e.g. intent, profile label).
class CareTurn {
  static const int maxTextLength = 300;

  final String role; // 'user' | 'care'
  final String text;
  final String? topic;
  final Map<String, String> facts;

  CareTurn({
    required this.role,
    required String text,
    this.topic,
    this.facts = const {},
  }) : text = text.length <= maxTextLength
           ? text
           : text.substring(0, maxTextLength);

  Map<String, dynamic> toJson() {
    return {'role': role, 'text': text, if (topic != null) 'topic': topic};
  }
}
