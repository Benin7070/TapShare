import 'dart:ui';
import 'package:flutter/material.dart';
import '../../domain/entities/transfer_progress.dart';
import '../bloc/transfer_state.dart';

/// Glassmorphic bottom sheet / modal displaying live 5GHz WiFi Direct transfer speed,
/// encrypted progress percentage, and connection status.
class TransferProgressModal extends StatelessWidget {
  final TransferState state;
  final VoidCallback? onCancel;
  final VoidCallback? onDone;

  const TransferProgressModal({
    super.key,
    required this.state,
    this.onCancel,
    this.onDone,
  });

  Color _getStatusColor() {
    switch (state.status) {
      case TransferStateStatus.handshaking:
        return const Color(0xFFF59E0B); // Amber glow for ECDH crypto
      case TransferStateStatus.transferring:
        return const Color(0xFF00F5D4); // Cyan for active transfer
      case TransferStateStatus.completed:
        return const Color(0xFF10B981); // Emerald green
      case TransferStateStatus.error:
        return const Color(0xFFEF4444); // Red error
      default:
        return const Color(0xFF818CF8); // Slate blue
    }
  }

  String _getStatusText() {
    switch (state.status) {
      case TransferStateStatus.handshaking:
        return 'Securing E2E Tunnel...';
      case TransferStateStatus.transferring:
        return state.progress?.status == TransferStatus.connecting
            ? 'Establishing 5GHz WiFi Direct...'
            : 'Transferring Direct...';
      case TransferStateStatus.completed:
        return 'Transfer Complete 🚀';
      case TransferStateStatus.error:
        return 'Transfer Failed';
      default:
        return 'Ready';
    }
  }

  String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    } else if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    } else {
      return '$bytes B';
    }
  }

  @override
  Widget build(BuildContext context) {
    final statusColor = _getStatusColor();
    final progress = state.progress;
    final percentage = progress?.progressPercentage ?? 0.0;
    final speedText = progress?.formattedSpeed ?? '0.0 KB/s';
    final transferredText = _formatBytes(progress?.bytesTransferred ?? 0);
    final totalText = _formatBytes(progress?.totalBytes ?? 0);

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B).withValues(alpha: 0.85),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(
              top: BorderSide(
                color: Colors.white.withValues(alpha: 0.15),
                width: 1.5,
              ),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Modal drag handle
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),

              // Peer device & Status pill
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          state.isReceiver ? 'RECEIVING FILE' : 'SENDING FILE',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.5),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          state.peerName ?? 'Nearby Peer',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      _getStatusText(),
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 28),

              // Live transfer speed display
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    speedText,
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${(percentage * 100).toInt()}%',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // Animated progress bar
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: percentage,
                  minHeight: 10,
                  backgroundColor: Colors.white.withValues(alpha: 0.1),
                  valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                ),
              ),

              const SizedBox(height: 10),

              // Bytes count subtitle
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '$transferredText / $totalText',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.6),
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    state.activeFile?.name ?? 'File',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.6),
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 28),

              // Action Buttons
              SizedBox(
                width: double.infinity,
                child:
                    state.status == TransferStateStatus.completed ||
                        state.status == TransferStateStatus.error
                    ? ElevatedButton(
                        key: const Key('modal_done_button'),
                        onPressed: onDone,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: statusColor,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: Text(
                          state.status == TransferStateStatus.completed
                              ? 'DONE'
                              : 'CLOSE',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.0,
                          ),
                        ),
                      )
                    : OutlinedButton(
                        key: const Key('modal_cancel_button'),
                        onPressed: onCancel,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFEF4444),
                          side: BorderSide(
                            color: const Color(
                              0xFFEF4444,
                            ).withValues(alpha: 0.5),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: const Text(
                          'CANCEL TRANSFER',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.0,
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
