import 'package:equatable/equatable.dart';

enum TransferStatus {
  notStarted,
  connecting,
  transferring,
  completed,
  failed,
  cancelled,
}

/// Represents real-time file transfer progress and transfer speed metrics.
class TransferProgress extends Equatable {
  final String fileId;
  final String fileName;
  final int totalBytes;
  final int bytesTransferred;
  final double speedBytesPerSecond;
  final TransferStatus status;
  final String? error;

  const TransferProgress({
    required this.fileId,
    required this.fileName,
    required this.totalBytes,
    this.bytesTransferred = 0,
    this.speedBytesPerSecond = 0.0,
    this.status = TransferStatus.notStarted,
    this.error,
  });

  double get progressPercentage =>
      totalBytes > 0 ? (bytesTransferred / totalBytes).clamp(0.0, 1.0) : 0.0;

  String get formattedSpeed {
    if (speedBytesPerSecond >= 1024 * 1024) {
      return '${(speedBytesPerSecond / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    } else if (speedBytesPerSecond >= 1024) {
      return '${(speedBytesPerSecond / 1024).toStringAsFixed(1)} KB/s';
    } else {
      return '${speedBytesPerSecond.toInt()} B/s';
    }
  }

  TransferProgress copyWith({
    String? fileId,
    String? fileName,
    int? totalBytes,
    int? bytesTransferred,
    double? speedBytesPerSecond,
    TransferStatus? status,
    String? error,
  }) {
    return TransferProgress(
      fileId: fileId ?? this.fileId,
      fileName: fileName ?? this.fileName,
      totalBytes: totalBytes ?? this.totalBytes,
      bytesTransferred: bytesTransferred ?? this.bytesTransferred,
      speedBytesPerSecond: speedBytesPerSecond ?? this.speedBytesPerSecond,
      status: status ?? this.status,
      error: error ?? this.error,
    );
  }

  @override
  List<Object?> get props => [
        fileId,
        fileName,
        totalBytes,
        bytesTransferred,
        speedBytesPerSecond,
        status,
        error,
      ];
}
