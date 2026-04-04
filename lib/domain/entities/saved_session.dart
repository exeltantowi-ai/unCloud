/// Persisted record of a previously connected unCloud device.
///
/// Stored in SharedPreferences via [SavedSessionService]. Displayed in the
/// "Saved Sessions" tab in Sending mode with an online/offline badge derived
/// from the current discovery state.
class SavedSession {
  final String deviceId; // androidInfo.id — stable, no special permissions
  final String deviceName;
  final String lastKnownIP;
  final int lastKnownPort;
  final String lastConnectedAt; // ISO8601
  final bool hasSDCard;
  final double? lastSDFreeSpace;
  final double? lastInternalFreeSpace;

  const SavedSession({
    required this.deviceId,
    required this.deviceName,
    required this.lastKnownIP,
    required this.lastKnownPort,
    required this.lastConnectedAt,
    required this.hasSDCard,
    this.lastSDFreeSpace,
    this.lastInternalFreeSpace,
  });

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'deviceName': deviceName,
        'lastKnownIP': lastKnownIP,
        'lastKnownPort': lastKnownPort,
        'lastConnectedAt': lastConnectedAt,
        'hasSDCard': hasSDCard,
        'lastSDFreeSpace': lastSDFreeSpace,
        'lastInternalFreeSpace': lastInternalFreeSpace,
      };

  factory SavedSession.fromJson(Map<String, dynamic> json) => SavedSession(
        deviceId: json['deviceId'] as String,
        deviceName: json['deviceName'] as String,
        lastKnownIP: json['lastKnownIP'] as String,
        lastKnownPort: json['lastKnownPort'] as int,
        lastConnectedAt: json['lastConnectedAt'] as String,
        hasSDCard: json['hasSDCard'] as bool? ?? false,
        lastSDFreeSpace: (json['lastSDFreeSpace'] as num?)?.toDouble(),
        lastInternalFreeSpace:
            (json['lastInternalFreeSpace'] as num?)?.toDouble(),
      );
}
