class DownloadProgressState {
  final int receivedBytes;
  final int totalBytes;
  final double bytesPerSecond;
  final bool isSaving;
  final bool isDone;
  final bool isCancelled;
  final String? error;
  final String? savedPath;
  final String? contentUri;

  const DownloadProgressState({
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.bytesPerSecond = 0,
    this.isSaving = false,
    this.isDone = false,
    this.isCancelled = false,
    this.error,
    this.savedPath,
    this.contentUri,
  });

  double? get fraction =>
      totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : null;

  int? get etaSeconds {
    if (totalBytes <= 0 || bytesPerSecond <= 100 || receivedBytes >= totalBytes) {
      return null;
    }
    return ((totalBytes - receivedBytes) / bytesPerSecond).ceil();
  }
}

class DownloadHandle {
  void Function()? cancel;
}
