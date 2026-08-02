/// Configuration constants for the WiFi Direct / Hotspot data transfer engine.
class TransferConstants {
  TransferConstants._();

  /// Chunk size in bytes (64 KB). Optimal for WiFi Direct MTU and socket buffers.
  static const int chunkSize = 65536;

  /// Sliding window size (number of chunks in flight before requiring an ACK).
  /// 8 * 64KB = 512 KB in flight.
  static const int slidingWindowSize = 8;

  /// Maximum retries for a single corrupt/failed chunk before aborting transfer.
  static const int maxRetriesPerChunk = 3;

  /// Keep-alive heartbeat interval for socket connection.
  static const Duration heartbeatInterval = Duration(seconds: 2);

  /// Socket connection timeout.
  static const Duration connectTimeout = Duration(seconds: 15);

  /// Socket read/write timeout for individual chunks.
  static const Duration socketTimeout = Duration(seconds: 10);
}
