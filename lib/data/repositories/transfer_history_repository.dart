import 'dart:async';
import 'dart:convert';
import 'package:hive/hive.dart';
import '../../domain/entities/transfer_history_item.dart';

/// Manages persistent storage of TapShare file transfer history using Hive.
/// Includes automatic in-memory fallback for unit testing environments.
class TransferHistoryRepository {
  static const String _boxName = 'tapshare_transfer_history';
  Box<String>? _box;
  final List<TransferHistoryItem> _inMemoryFallback = [];
  final StreamController<List<TransferHistoryItem>> _historyController =
      StreamController<List<TransferHistoryItem>>.broadcast();

  bool _isInitialized = false;
  final bool _useHive;

  TransferHistoryRepository({bool useHive = true}) : _useHive = useHive;

  Stream<List<TransferHistoryItem>> get historyStream =>
      _historyController.stream;

  /// Initializes Hive storage box or falls back to in-memory store.
  Future<void> initialize({String? customPath}) async {
    if (_isInitialized) return;
    _isInitialized = true;

    if (!_useHive) {
      _box = null;
      return;
    }

    try {
      if (customPath != null) {
        Hive.init(customPath);
      }
      _box = await Hive.openBox<String>(_boxName);
    } catch (_) {
      // Fallback for simulated/test environments without local storage permissions
      _box = null;
    }
  }

  /// Retrieves all transfer history records sorted by newest first.
  Future<List<TransferHistoryItem>> getHistory() async {
    await initialize();
    List<TransferHistoryItem> items = [];

    if (_box != null && _box!.isOpen) {
      for (final rawJson in _box!.values) {
        try {
          final map = json.decode(rawJson) as Map<String, dynamic>;
          items.add(TransferHistoryItem.fromJson(map));
        } catch (_) {}
      }
    } else {
      items = List.from(_inMemoryFallback);
    }

    // Sort newest first
    items.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return items;
  }

  /// Adds a new transfer history record and emits updated list on [historyStream].
  Future<void> addHistoryItem(TransferHistoryItem item) async {
    await initialize();
    if (_box != null && _box!.isOpen) {
      await _box!.put(item.id, json.encode(item.toJson()));
    } else {
      _inMemoryFallback.add(item);
    }
    final updatedList = await getHistory();
    if (!_historyController.isClosed) {
      _historyController.add(updatedList);
    }
  }

  /// Clears all stored transfer records.
  Future<void> clearHistory() async {
    await initialize();
    if (_box != null && _box!.isOpen) {
      await _box!.clear();
    } else {
      _inMemoryFallback.clear();
    }
    if (!_historyController.isClosed) {
      _historyController.add([]);
    }
  }

  /// Closes Hive box and stream controller.
  Future<void> close() async {
    _historyController.close();
    if (_box != null && _box!.isOpen) {
      await _box!.close();
    }
  }

  void dispose() {
    close();
  }
}
