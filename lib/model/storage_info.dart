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
