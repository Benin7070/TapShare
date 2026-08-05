import 'dart:ui';
import 'package:flutter/material.dart';
import '../../data/repositories/transfer_history_repository.dart';
import '../../domain/entities/transfer_history_item.dart';

/// Screen displaying chronological log of sent and received TapShare transfers.
/// Highlights saved file location (Download/TapShare) and transfer status.
class HistoryScreen extends StatefulWidget {
  final TransferHistoryRepository repository;
  final void Function(String filePath)? onOpenFile;

  const HistoryScreen({super.key, required this.repository, this.onOpenFile});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<TransferHistoryItem>> _historyFuture;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  void _loadHistory() {
    setState(() {
      _historyFuture = widget.repository.getHistory();
    });
  }

  Future<void> _clearHistory() async {
    await widget.repository.clearHistory();
    _loadHistory();
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A), // Sleek slate dark background
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'TRANSFER HISTORY',
              style: TextStyle(
                color: Color(0xFF818CF8),
                fontSize: 14,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.5,
              ),
            ),
            SizedBox(height: 2),
            Text(
              'Saved to Download/TapShare',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const Key('clear_history_button'),
            icon: const Icon(Icons.delete_sweep_rounded, color: Colors.white70),
            tooltip: 'Clear History',
            onPressed: _clearHistory,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: StreamBuilder<List<TransferHistoryItem>>(
        stream: widget.repository.historyStream,
        builder: (context, snapshot) {
          return FutureBuilder<List<TransferHistoryItem>>(
            future: _historyFuture,
            builder: (context, futureSnapshot) {
              final items = snapshot.data ?? futureSnapshot.data ?? [];

              if (futureSnapshot.connectionState == ConnectionState.waiting &&
                  snapshot.data == null) {
                return const Center(
                  child: CircularProgressIndicator(color: Color(0xFF6366F1)),
                );
              }

              if (items.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.history_toggle_off_rounded,
                          size: 64,
                          color: Colors.white.withValues(alpha: 0.3),
                        ),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'No Transfers Yet',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Files shared via TapShare will appear here',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.5),
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                itemCount: items.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final item = items[index];
                  final isIncoming = item.isIncoming;
                  final accentColor = isIncoming
                      ? const Color(0xFF00F5D4) // Cyan for receive
                      : const Color(0xFF8B5CF6); // Purple for send

                  return ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.12),
                          ),
                        ),
                        child: InkWell(
                          onTap: widget.onOpenFile != null
                              ? () => widget.onOpenFile!(item.filePath)
                              : null,
                          child: Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: accentColor.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  isIncoming
                                      ? Icons.arrow_downward_rounded
                                      : Icons.arrow_upward_rounded,
                                  color: accentColor,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.fileName,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${isIncoming ? "Received from" : "Sent to"} ${item.peerName} • ${item.formattedSize}',
                                      style: TextStyle(
                                        color: Colors.white.withValues(
                                          alpha: 0.6,
                                        ),
                                        fontSize: 12,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _formatDate(item.timestamp),
                                      style: TextStyle(
                                        color: Colors.white.withValues(
                                          alpha: 0.4,
                                        ),
                                        fontSize: 11,
                                      ),
                                    ),
                                    if (item.maxSpeedMBps > 0.0) ...[
                                      const SizedBox(height: 6),
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.speed_rounded,
                                            size: 12,
                                            color: accentColor.withValues(
                                              alpha: 0.7,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Max: ${item.maxSpeedMBps.toStringAsFixed(1)} MB/s',
                                            style: TextStyle(
                                              color: accentColor.withValues(
                                                alpha: 0.9,
                                              ),
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Icon(
                                            Icons.analytics_outlined,
                                            size: 12,
                                            color: Colors.white.withValues(
                                              alpha: 0.5,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Avg: ${item.avgSpeedMBps.toStringAsFixed(1)} MB/s',
                                            style: TextStyle(
                                              color: Colors.white.withValues(
                                                alpha: 0.6,
                                              ),
                                              fontSize: 11,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Icon(
                                item.isSuccess
                                    ? Icons.check_circle_rounded
                                    : Icons.error_rounded,
                                color: item.isSuccess
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFEF4444),
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
