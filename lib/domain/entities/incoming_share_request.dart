import 'package:equatable/equatable.dart';

/// Represents an incoming file sharing request received over BLE after a tap.
class IncomingShareRequest extends Equatable {
  final String peerId;
  final String senderName;
  final String fileName;
  final int fileSize;
  final String sessionCode;

  const IncomingShareRequest({
    required this.peerId,
    required this.senderName,
    required this.fileName,
    required this.fileSize,
    required this.sessionCode,
  });

  @override
  List<Object?> get props => [
    peerId,
    senderName,
    fileName,
    fileSize,
    sessionCode,
  ];
}
