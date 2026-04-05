// lib/domain/entities/sync_registration.dart
//
// Represents one Sender folder → Receiver sync pair.
// Stored per-receiver in SharedPreferences via SyncRegistrationService.

enum SyncStatus { upToDate, syncing, failed, pending }

class SyncRegistration {
  final String id;               // unique ID (microsecond timestamp + hash)
  final String receiverDeviceId; // matches SavedSession.deviceId
  final String localFolderPath;  // absolute path on Sender's phone e.g. /storage/emulated/0/DCIM
  final String localFolderName;  // display name (last segment of localFolderPath)
  final String registeredAt;     // ISO8601
  final SyncStatus status;
  final String? lastSyncAt;      // ISO8601 — null if never synced
  final String? lastError;       // human-readable error message
  final int pendingCount;        // files not yet synced (best-effort estimate)

  const SyncRegistration({
    required this.id,
    required this.receiverDeviceId,
    required this.localFolderPath,
    required this.localFolderName,
    required this.registeredAt,
    this.status = SyncStatus.pending,
    this.lastSyncAt,
    this.lastError,
    this.pendingCount = 0,
  });

  SyncRegistration copyWith({
    SyncStatus? status,
    String? lastSyncAt,
    String? lastError,
    int? pendingCount,
  }) =>
      SyncRegistration(
        id: id,
        receiverDeviceId: receiverDeviceId,
        localFolderPath: localFolderPath,
        localFolderName: localFolderName,
        registeredAt: registeredAt,
        status: status ?? this.status,
        lastSyncAt: lastSyncAt ?? this.lastSyncAt,
        lastError: lastError ?? this.lastError,
        pendingCount: pendingCount ?? this.pendingCount,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'receiverDeviceId': receiverDeviceId,
        'localFolderPath': localFolderPath,
        'localFolderName': localFolderName,
        'registeredAt': registeredAt,
        'status': status.name,
        'lastSyncAt': lastSyncAt,
        'lastError': lastError,
        'pendingCount': pendingCount,
      };

  factory SyncRegistration.fromJson(Map<String, dynamic> json) =>
      SyncRegistration(
        id: json['id'] as String,
        receiverDeviceId: json['receiverDeviceId'] as String,
        localFolderPath: json['localFolderPath'] as String,
        localFolderName: json['localFolderName'] as String,
        registeredAt: json['registeredAt'] as String,
        status: SyncStatus.values.firstWhere(
          (s) => s.name == json['status'],
          orElse: () => SyncStatus.pending,
        ),
        lastSyncAt: json['lastSyncAt'] as String?,
        lastError: json['lastError'] as String?,
        pendingCount: (json['pendingCount'] as num?)?.toInt() ?? 0,
      );

  static String generateId() =>
      DateTime.now().microsecondsSinceEpoch.toRadixString(36) +
      (DateTime.now().hashCode ^ Object.hash(Object(), Object()))
          .abs()
          .toRadixString(36);
}
