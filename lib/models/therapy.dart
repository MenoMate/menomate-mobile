import 'package:intl/intl.dart' show DateFormat;

import 'wearable_state.dart';

class WearableSessionRecord {
  const WearableSessionRecord({
    required this.startedAt,
    required this.endedAt,
    required this.status,
    required this.interrupted,
    this.heatTargetC,
    this.vibrationPattern,
    this.vibrationLevel,
  });

  final DateTime startedAt;
  final DateTime endedAt;
  final MotorBenchStatus status;
  final bool interrupted;
  final int? heatTargetC;
  final MotorBenchPattern? vibrationPattern;
  final int? vibrationLevel;

  int? get effectiveHeatTargetC => heatTargetC ?? status.heat?.target;

  MotorBenchPattern? get effectivePattern => vibrationPattern ?? status.pattern;

  int? get effectiveLevel {
    if (effectivePattern == null) return null;
    return vibrationLevel ?? status.level;
  }

  Map<String, Object?> toJson({bool? helped, int? painBefore, int? painAfter}) {
    final heatTarget = effectiveHeatTargetC;
    final pattern = effectivePattern;
    final level = effectiveLevel;
    return {
      'started_at': startedAt.toUtc().toIso8601String(),
      'ended_at': endedAt.toUtc().toIso8601String(),
      'mode': 'custom',
      'target_temperature_c': heatTarget,
      'vibration_intensity': pattern == null || level == null
          ? 0
          : const [75, 85, 95][level - 1],
      'vibration_mode': switch (pattern) {
        MotorBenchPattern.steady => 'continuous',
        MotorBenchPattern.wave => 'wave',
        MotorBenchPattern.pulse => 'pulse',
        MotorBenchPattern.grain => null,
        null => 'off',
      },
      'command_status': 'acknowledged',
      'ack_status': 'acknowledged',
      'session_status': interrupted ? 'incomplete' : 'completed',
      'noticed_improvement': ?helped,
      'pain_before': ?painBefore,
      'pain_after': ?painAfter,
    };
  }
}

/// Shared session summary formatting used by both Recent session and Therapy history.
String formatSessionTitle({required bool hasHeat, required bool hasVibration}) {
  if (hasHeat && hasVibration) return 'Heat + vibration session';
  if (hasHeat) return 'Heat session';
  if (hasVibration) return 'Vibration session';
  return 'Wearable session';
}

String formatSessionElapsed(Duration duration) {
  final clampedMs = duration.inMilliseconds.clamp(0, 86400000);
  if (clampedMs == 0) return '0 sec';
  final secs = clampedMs < 1000 ? 1 : clampedMs ~/ 1000;
  if (secs < 60) return '$secs sec';
  final mins = secs ~/ 60;
  final rem = secs % 60;
  return rem == 0 ? '$mins min' : '$mins min $rem sec';
}

String formatSessionDateTimeAndDuration(
  DateTime startedAt,
  DateTime? endedAt, {
  bool interrupted = false,
}) {
  final datePart = DateFormat('MMM d, h:mm a').format(startedAt.toLocal());
  final parts = <String>[datePart];
  if (endedAt != null) {
    parts.add(formatSessionElapsed(endedAt.difference(startedAt)));
  }
  if (interrupted) parts.add('Interrupted');
  return parts.join(' · ');
}

String? _vibrationPatternLabel(String? mode) {
  switch (mode?.toLowerCase()) {
    case 'continuous':
    case 'steady':
      return 'Steady vibration';
    case 'wave':
      return 'Wave vibration';
    case 'pulse':
      return 'Pulse vibration';
    case 'grain':
      return 'Grain vibration';
    case 'off':
    case null:
    case '':
      return null;
    default:
      final clean = mode!.trim();
      return '${clean[0].toUpperCase()}${clean.substring(1)} vibration';
  }
}

String? _vibrationLevelOrIntensityLabel({int? level, int? intensity}) {
  if (level != null && level >= 1 && level <= 3) return 'Level $level';
  switch (intensity) {
    case 75:
      return 'Level 1';
    case 85:
      return 'Level 2';
    case 95:
      return 'Level 3';
    default:
      if (intensity != null && intensity > 0) return '$intensity%';
      return null;
  }
}

String formatSessionSettings({
  num? heatTargetC,
  String? vibrationMode,
  int? vibrationLevel,
  int? vibrationIntensity,
}) {
  final parts = <String>[];
  if (heatTargetC != null) {
    final rounded = heatTargetC == heatTargetC.roundToDouble()
        ? heatTargetC.round().toString()
        : heatTargetC.toStringAsFixed(1);
    parts.add('Heat $rounded °C');
  }
  final patternLabel = _vibrationPatternLabel(vibrationMode);
  if (patternLabel != null) {
    final levelOrIntensity = _vibrationLevelOrIntensityLabel(
      level: vibrationLevel,
      intensity: vibrationIntensity,
    );
    parts.add(
      levelOrIntensity != null
          ? '$patternLabel, $levelOrIntensity'
          : patternLabel,
    );
  }
  if (parts.isEmpty) return 'Settings unavailable';
  return parts.join(' · ');
}

class TherapyRecommendationResponse {
  final int painScore;
  final double targetTemperatureC;
  final String vibrationMode;
  final int vibrationIntensity;
  final int durationMinutes;
  final String reasoning;
  final double appliedSensitivityIndex;

  TherapyRecommendationResponse({
    required this.painScore,
    required this.targetTemperatureC,
    required this.vibrationMode,
    required this.vibrationIntensity,
    required this.durationMinutes,
    required this.reasoning,
    required this.appliedSensitivityIndex,
  });

  factory TherapyRecommendationResponse.fromJson(Map<String, dynamic> json) {
    return TherapyRecommendationResponse(
      painScore: json['pain_score'] as int,
      targetTemperatureC: (json['target_temperature_c'] as num).toDouble(),
      vibrationMode: json['vibration_mode'] as String,
      vibrationIntensity: json['vibration_intensity'] as int,
      durationMinutes: json['duration_minutes'] as int,
      reasoning: json['reasoning'] as String,
      appliedSensitivityIndex: (json['applied_sensitivity_index'] as num)
          .toDouble(),
    );
  }
}

class TherapySessionResponse {
  final int id;
  final String userId;
  final String? deviceId;
  final DateTime startedAt;
  final DateTime? endedAt;
  final String mode;
  final double? targetTemperatureC;
  final int? vibrationIntensity;
  final String? vibrationMode;
  final int? painBefore;
  final int? painAfter;
  final String? feedback;
  final bool? noticedImprovement;
  final DateTime createdAt;

  TherapySessionResponse({
    required this.id,
    required this.userId,
    this.deviceId,
    required this.startedAt,
    this.endedAt,
    required this.mode,
    this.targetTemperatureC,
    this.vibrationIntensity,
    this.vibrationMode,
    this.painBefore,
    this.painAfter,
    this.feedback,
    this.noticedImprovement,
    required this.createdAt,
  });

  factory TherapySessionResponse.fromJson(Map<String, dynamic> json) {
    return TherapySessionResponse(
      id: json['id'] as int,
      userId: json['user_id'] as String,
      deviceId: json['device_id'] as String?,
      startedAt: DateTime.parse(json['started_at']),
      endedAt: json['ended_at'] != null
          ? DateTime.parse(json['ended_at'])
          : null,
      mode: json['mode'] as String,
      targetTemperatureC: (json['target_temperature_c'] as num?)?.toDouble(),
      vibrationIntensity: json['vibration_intensity'] as int?,
      vibrationMode: json['vibration_mode'] as String?,
      painBefore: json['pain_before'] as int?,
      painAfter: json['pain_after'] as int?,
      feedback: json['feedback'] as String?,
      noticedImprovement: json['noticed_improvement'] as bool?,
      createdAt: DateTime.parse(json['created_at']),
    );
  }
}
