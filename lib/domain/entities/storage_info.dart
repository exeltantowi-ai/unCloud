/// Storage volume descriptor used in both the Receiving mode storage card and
/// the Sending mode device picker (when SD card is present on the receiver).
///
/// Populated from two sources:
/// - Local device: via [StorageInfoService.queryLocal] (platform service)
/// - Remote device: via [StorageInfoService.parseInternal] / [parseSD] from /ping JSON
class StorageInfo {
  final double freeGB;
  final double totalGB;
  final String path; // absolute path to unCloud folder on this storage
  final bool isExternal; // false = internal, true = SD card

  const StorageInfo({
    required this.freeGB,
    required this.totalGB,
    required this.path,
    required this.isExternal,
  });

  double get usedGB => totalGB - freeGB;
  double get usedFraction => totalGB > 0 ? usedGB / totalGB : 0.0;
}
