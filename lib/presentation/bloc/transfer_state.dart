import 'package:equatable/equatable.dart';
import '../../domain/entities/shared_file.dart';
import '../../domain/entities/transfer_progress.dart';

enum TransferStateStatus {
  idle,
  readyToSend, // AKA 'ready'
  waitingForAck, // Sender is waiting for BLE ACK from receiver
  receivingRequest, // Receiver got a tap — showing accept/reject UI
  handshaking,
  transferring,
  completed,
  error,
}

/// Represents the reactive UI state of an ongoing or completed TapShare transfer.
class TransferState extends Equatable {
  final TransferStateStatus status;
  final SharedFile? activeFile;
  final TransferProgress? progress;
  final String? peerId;
  final String? peerName;
  final String? errorMessage;
  final bool isReceiver;
  final String? receiverLanIp;
  final String? activeTransferMode;
  // Incoming request fields (receiver side)
  final String? incomingFileName;
  final int? incomingFileSize;
  final String? incomingSenderName;
  // Tap animation trigger
  final bool showTapAnimation;
  final bool showSuccessAnimation;
  // Optional explicit text to display for the current status
  final String? statusMessage;

  const TransferState({
    this.status = TransferStateStatus.idle,
    this.activeFile,
    this.progress,
    this.peerId,
    this.peerName,
    this.errorMessage,
    this.isReceiver = false,
    this.receiverLanIp,
    this.activeTransferMode,
    this.incomingFileName,
    this.incomingFileSize,
    this.incomingSenderName,
    this.showTapAnimation = false,
    this.showSuccessAnimation = false,
    this.statusMessage,
  });

  TransferState copyWith({
    TransferStateStatus? status,
    SharedFile? activeFile,
    TransferProgress? progress,
    String? peerId,
    String? peerName,
    String? errorMessage,
    bool? isReceiver,
    String? receiverLanIp,
    String? activeTransferMode,
    String? incomingFileName,
    int? incomingFileSize,
    String? incomingSenderName,
    bool? showTapAnimation,
    bool? showSuccessAnimation,
    String? statusMessage,
  }) {
    return TransferState(
      status: status ?? this.status,
      activeFile: activeFile ?? this.activeFile,
      progress: progress ?? this.progress,
      peerId: peerId ?? this.peerId,
      peerName: peerName ?? this.peerName,
      errorMessage: errorMessage ?? this.errorMessage,
      isReceiver: isReceiver ?? this.isReceiver,
      receiverLanIp: receiverLanIp ?? this.receiverLanIp,
      activeTransferMode: activeTransferMode ?? this.activeTransferMode,
      incomingFileName: incomingFileName ?? this.incomingFileName,
      incomingFileSize: incomingFileSize ?? this.incomingFileSize,
      incomingSenderName: incomingSenderName ?? this.incomingSenderName,
      showTapAnimation: showTapAnimation ?? this.showTapAnimation,
      showSuccessAnimation: showSuccessAnimation ?? this.showSuccessAnimation,
      statusMessage: statusMessage ?? this.statusMessage,
    );
  }

  @override
  List<Object?> get props => [
    status,
    activeFile,
    progress,
    peerId,
    peerName,
    errorMessage,
    isReceiver,
    receiverLanIp,
    activeTransferMode,
    incomingFileName,
    incomingFileSize,
    incomingSenderName,
    showTapAnimation,
    showSuccessAnimation,
    statusMessage,
  ];
}
