import 'package:equatable/equatable.dart';

/// Represents a historical record of a sent or received TapShare file transfer.
class TransferHistoryItem extends Equatable {
  final String id;
  final String fileName;
  final int fileSizeBytes;
  final String peerName;
  final DateTime timestamp;
  final bool isIncoming;
  final bool isSuccess;
  final String filePath;

  const TransferHistoryItem({
    required this.id,
    required this.fileName,
    required this.fileSizeBytes,
    required this.peerName,
    required this.timestamp,
    required this.isIncoming,
    required this.isSuccess,
    required this.filePath,
  });

  /// Formats byte count into human-readable MB / KB representation.
  String get formattedSize {
    if (fileSizeBytes >= 1024 * 1024) {
      return '${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    } else if (fileSizeBytes >= 1024) {
      return '${(fileSizeBytes / 1024).toStringAsFixed(1)} KB';
    } else {
      return '$fileSizeBytes B';
    }
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'fileName': fileName,
      'fileSizeBytes': fileSizeBytes,
      'peerName': peerName,
      'timestamp': timestamp.toIso8601String(),
      'isIncoming': isIncoming,
      'isSuccess': isSuccess,
      'filePath': filePath,
    };
  }

  factory TransferHistoryItem.fromJson(Map<String, dynamic> json) {
    return TransferHistoryItem(
      id: json['id'] as String,
      fileName: json['fileName'] as String,
      fileSizeBytes: json['fileSizeBytes'] as int,
      peerName: json['peerName'] as String,
      timestamp: DateTime.parse(json['timestamp'] as String),
      isIncoming: json['isIncoming'] as bool,
      isSuccess: json['isSuccess'] as bool,
      filePath: json['filePath'] as String,
    );
  }

  TransferHistoryItem copyWith({
    String? id,
    String? fileName,
    int? fileSizeBytes,
    String? peerName,
    DateTime? timestamp,
    bool? isIncoming,
    bool? isSuccess,
    String? filePath,
  }) {
    return TransferHistoryItem(
      id: id ?? this.id,
      fileName: fileName ?? this.fileName,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      peerName: peerName ?? this.peerName,
      timestamp: timestamp ?? this.timestamp,
      isIncoming: isIncoming ?? this.isIncoming,
      isSuccess: isSuccess ?? this.isSuccess,
      filePath: filePath ?? this.filePath,
    );
  }

  @override
  List<Object?> get props => [
        id,
        fileName,
        fileSizeBytes,
        peerName,
        timestamp,
        isIncoming,
        isSuccess,
        filePath,
      ];
}
