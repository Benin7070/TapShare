import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import '../../core/constants/app_constants.dart';
import '../../domain/entities/shared_file.dart';
import '../../platform/permissions/permission_manager.dart';
import '../../platform/service/tapshare_foreground_service.dart';
import '../bloc/transfer_cubit.dart';
import '../bloc/transfer_state.dart';
import '../widgets/pulse_indicator.dart';
import '../widgets/service_toggle.dart';
import '../widgets/tap_detected_overlay.dart';
import '../../data/repositories/transfer_history_repository.dart';
import 'permission_setup_screen.dart';
import 'history_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  final TransferHistoryRepository? historyRepository;
  const HomeScreen({super.key, this.historyRepository});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _intentChannel = MethodChannel('com.tapshare/intent');

  bool _isRunning = false;
  bool _isLoading = false;
  bool _hasPermissions = false;
  bool _isCheckingIntent = true;
  bool _isIncomingSheetShowing = false;

  @override
  void initState() {
    super.initState();
    _checkInitialState();
    _initZeroCopyIntentListener();
  }

  void _initZeroCopyIntentListener() {
    // Listen for intents while app is running in memory
    _intentChannel.setMethodCallHandler((call) async {
      if (call.method == 'onNewIntent') {
        final List? data = call.arguments as List?;
        if (data != null && data.isNotEmpty) {
          _handleSharedFiles(data);
        }
      }
    });

    // Check if app was launched via an intent
    _intentChannel
        .invokeMethod<List>('getInitialIntent')
        .then((data) {
          if (data != null && data.isNotEmpty) {
            _handleSharedFiles(data);
          }
        })
        .catchError((err) {
          debugPrint(
            '[TapShare-RT] [INTENT-ERROR] Failed to get initial intent: $err',
          );
        })
        .whenComplete(() {
          if (mounted) {
            setState(() => _isCheckingIntent = false);
          }
        });
  }

  Future<void> _handleSharedFiles(List files) async {
    if (files.isEmpty) return;

    final isServiceRunning = await TapShareForegroundService.isRunning();
    if (!isServiceRunning) {
      if (mounted) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: const Color(0xFF141620),
            title: const Text(
              'Service Offline',
              style: TextStyle(color: Colors.white),
            ),
            content: const Text(
              'The TapShare service is not active. Please activate the service in the app and enjoy fast P2P sharing!',
              style: TextStyle(color: Colors.white70),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text(
                  'Got it',
                  style: TextStyle(color: Colors.blueAccent),
                ),
              ),
            ],
          ),
        );
      }
      return;
    }

    final Map fileMap = files.first as Map;
    final String? contentUri = fileMap['contentUri']?.toString();
    final String name = fileMap['name']?.toString() ?? 'shared_file';
    final int size = (fileMap['size'] is int)
        ? fileMap['size'] as int
        : int.tryParse(fileMap['size']?.toString() ?? '0') ?? 0;
    final String? mimeType = fileMap['mimeType']?.toString();

    final sharedFile = SharedFile(
      path: '', // Zero-copy: no local file path!
      contentUri: contentUri,
      name: name,
      size: size,
      mimeType: mimeType,
    );

    debugPrint(
      '[TapShare-RT] [ZERO-COPY] Prepared shared file from URI: $contentUri ($name, $size bytes)',
    );
    context.read<TransferCubit>().prepareToSendFile(sharedFile);
  }

  Future<void> _checkInitialState() async {
    final perms = await PermissionManager.arePermissionsGranted();
    final running = await TapShareForegroundService.isRunning();
    if (mounted) {
      setState(() {
        _hasPermissions = perms;
        _isRunning = running;
      });
    }
  }

  Future<void> _toggleService() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);

    if (!_hasPermissions) {
      final (granted, permanentlyDenied) =
          await PermissionManager.requestAllPermissions();
      if (!granted) {
        if (mounted) {
          if (permanentlyDenied) {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const PermissionSetupScreen()),
            );
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Permissions required to run TapShare background service.',
                ),
                backgroundColor: Colors.redAccent,
              ),
            );
          }
          setState(() => _isLoading = false);
        }
        return;
      }
      _hasPermissions = true;
    }

    // Enforce Bluetooth ON before starting service
    if (!_isRunning) {
      final btEnabled = await _ensureBluetoothOn();
      if (!btEnabled) {
        if (mounted) {
          setState(() => _isLoading = false);
        }
        return;
      }
    }

    if (_isRunning) {
      await TapShareForegroundService.stop();
      // Stop BLE discovery + advertising when service is stopped
      context.read<TransferCubit>().stopDiscovery();
      context.read<TransferCubit>().stopReceiverListening();
      if (mounted) {
        setState(() {
          _isRunning = false;
          _isLoading = false;
        });
      }
    } else {
      await TapShareForegroundService.start();
      // Start BLE discovery + advertising so this device is discoverable
      final cubit = context.read<TransferCubit>();
      cubit.startDiscovery();
      cubit.startReceiverListening();
      if (mounted) {
        setState(() {
          _isRunning = true;
          _isLoading = false;
        });
      }
    }
  }

  /// Checks if Bluetooth is on. If not, shows a dialog and attempts to turn it on.
  Future<bool> _ensureBluetoothOn() async {
    try {
      final adapterState = await FlutterBluePlus.adapterState.first;
      if (adapterState == BluetoothAdapterState.on) {
        return true;
      }

      if (!mounted) return false;
      final shouldEnable = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF1A1B2E),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Row(
            children: [
              Icon(Icons.bluetooth_disabled, color: Colors.redAccent, size: 28),
              SizedBox(width: 12),
              Text(
                'Bluetooth Required',
                style: TextStyle(color: Colors.white, fontSize: 18),
              ),
            ],
          ),
          content: const Text(
            'TapShare uses Bluetooth to detect nearby devices and initiate secure file transfers.\n\nPlease turn on Bluetooth to continue.',
            style: TextStyle(color: Colors.white70, fontSize: 14, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text(
                'Cancel',
                style: TextStyle(color: Colors.white54),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF6C63FF),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Turn On Bluetooth'),
            ),
          ],
        ),
      );

      if (shouldEnable != true) return false;

      try {
        await FlutterBluePlus.turnOn();
      } catch (_) {}

      await Future.delayed(const Duration(seconds: 2));
      final newState = await FlutterBluePlus.adapterState.first;
      if (newState == BluetoothAdapterState.on) {
        return true;
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Bluetooth is still off. Please enable it from system settings.',
            ),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
      return false;
    } catch (e) {
      debugPrint('[TapShare-RT] [BT-CHECK] Error checking Bluetooth: $e');
      return true;
    }
  }

  void _showIncomingRequestSheet(TransferState state) {
    if (_isIncomingSheetShowing) return;
    _isIncomingSheetShowing = true;

    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _IncomingRequestSheet(
        senderName:
            state.incomingSenderName ?? state.peerName ?? 'Unknown Device',
        fileName: state.incomingFileName ?? 'File',
        fileSize: state.incomingFileSize ?? 0,
        onAccept: () {
          _isIncomingSheetShowing = false;
          Navigator.of(ctx).pop();
          context.read<TransferCubit>().acceptIncomingTransfer();
        },
        onReject: () {
          _isIncomingSheetShowing = false;
          Navigator.of(ctx).pop();
          context.read<TransferCubit>().rejectIncomingTransfer();
        },
      ),
    ).then((_) {
      _isIncomingSheetShowing = false;
    });
  }

  void _dismissIncomingRequestSheet() {
    if (_isIncomingSheetShowing && mounted) {
      _isIncomingSheetShowing = false;
      Navigator.of(context, rootNavigator: true).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeColor = const Color(0xFF00F5D4);
    final inactiveColor = const Color(0xFF6C63FF);

    return BlocListener<TransferCubit, TransferState>(
      listenWhen: (prev, curr) =>
          prev.status != curr.status ||
          prev.showTapAnimation != curr.showTapAnimation,
      listener: (context, state) {
        // Automatically dismiss bottom sheet if state changed away from receivingRequest
        if (state.status != TransferStateStatus.receivingRequest) {
          _dismissIncomingRequestSheet();
        }

        // Show incoming request bottom sheet when receiver gets a tap
        if (state.status == TransferStateStatus.receivingRequest &&
            !state.showTapAnimation) {
          _showIncomingRequestSheet(state);
        }

        // Auto-restart receiver listening if we returned to idle and the service is still ON
        if (state.status == TransferStateStatus.idle && _isRunning) {
          context.read<TransferCubit>().startReceiverListening();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0A0B10),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          actions: [
            IconButton(
              icon: const Icon(Icons.settings, color: Colors.white),
              tooltip: 'Settings',
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SettingsScreen()),
                ).then((_) {
                  if (mounted) setState(() {});
                });
              },
            ),
            IconButton(
              key: const Key('open_history_button'),
              icon: const Icon(Icons.history_rounded, color: Colors.white70),
              tooltip: 'Transfer History',
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => HistoryScreen(
                      repository:
                          widget.historyRepository ??
                          TransferHistoryRepository(),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: Stack(
          children: [
            // Background ambient gradient glow
            Positioned(
              top: -100,
              right: -100,
              child: Container(
                width: 350,
                height: 350,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      (_isRunning ? activeColor : inactiveColor).withValues(
                        alpha: 0.15,
                      ),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (_isCheckingIntent) {
                    return const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CircularProgressIndicator(color: Color(0xFF6C63FF)),
                          SizedBox(height: 16),
                          Text(
                            'Loading File...',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  return SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24.0,
                      vertical: 20.0,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight - 40.0,
                      ),
                      child: IntrinsicHeight(
                        child: Column(
                          children: [
                            const SizedBox(height: 8),
                            Text(
                              AppConstants.appName,
                              style: const TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                letterSpacing: -0.5,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              AppConstants.appTagline,
                              style: TextStyle(
                                fontSize: 15,
                                color: Colors.white.withValues(alpha: 0.6),
                                letterSpacing: 0.2,
                              ),
                            ),
                            Expanded(
                              child: Center(
                                child: PulseIndicator(
                                  isRunning: _isRunning,
                                  size: 190,
                                  color: activeColor,
                                ),
                              ),
                            ),
                            // Bottom Controls Group
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Status Text Card
                                _buildStatusCard(activeColor),
                                const SizedBox(height: 20),
                                // Permission Warning Banner
                                if (!_hasPermissions) _buildPermissionWarning(),
                                // Active File Info
                                _buildActiveFileCard(),
                                // Transfer Progress
                                _buildTransferProgress(),
                                // Service Toggle Switch
                                ServiceToggle(
                                  isRunning: _isRunning,
                                  isLoading: _isLoading,
                                  onToggle: _toggleService,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            // Tap Detection Animation Overlay
            BlocBuilder<TransferCubit, TransferState>(
              buildWhen: (prev, curr) =>
                  prev.showTapAnimation != curr.showTapAnimation,
              builder: (context, state) {
                if (!state.showTapAnimation) return const SizedBox.shrink();
                return TapDetectedOverlay(
                  peerName: state.peerName ?? 'TapShare Device',
                  isReceiver: state.isReceiver,
                  onDismiss: () {
                    context.read<TransferCubit>().dismissTapAnimation();
                  },
                );
              },
            ),
            // Success Animation Overlay
            BlocBuilder<TransferCubit, TransferState>(
              buildWhen: (prev, curr) =>
                  prev.showSuccessAnimation != curr.showSuccessAnimation,
              builder: (context, state) {
                if (!state.showSuccessAnimation) return const SizedBox.shrink();
                return Container(
                  color: Colors.black87,
                  alignment: Alignment.center,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0.0, end: 1.0),
                    duration: const Duration(milliseconds: 600),
                    curve: Curves.elasticOut,
                    builder: (context, value, child) {
                      return Transform.scale(
                        scale: value,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.check_circle_rounded,
                              color: Color(0xFF00F5D4),
                              size: 120,
                            ),
                            const SizedBox(height: 24),
                            Text(
                              'Transfer Complete!',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 26,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.2,
                                shadows: [
                                  Shadow(
                                    color: const Color(0xFF00F5D4).withValues(alpha: 0.5),
                                    blurRadius: 10,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusCard(Color activeColor) {
    return BlocBuilder<TransferCubit, TransferState>(
      builder: (context, state) {
        String statusText;
        Color statusColor;

        switch (state.status) {
          case TransferStateStatus.readyToSend:
            statusText = state.statusMessage ?? 'FILE READY — TAP TO SHARE';
            statusColor = const Color(0xFF6C63FF);
          case TransferStateStatus.waitingForAck:
            statusText = state.statusMessage ?? 'WAITING FOR ACK...';
            statusColor = Colors.orangeAccent;
          case TransferStateStatus.receivingRequest:
            statusText = state.statusMessage ?? 'INCOMING REQUEST';
            statusColor = Colors.amber;
          case TransferStateStatus.handshaking:
            statusText = state.statusMessage ?? 'ESTABLISHING CONNECTION...';
            statusColor = Colors.orange;
          case TransferStateStatus.transferring:
            statusText = state.statusMessage ?? 'TRANSFERRING...';
            statusColor = activeColor;
          case TransferStateStatus.completed:
            statusText = state.statusMessage ?? 'TRANSFER COMPLETE ✓';
            statusColor = activeColor;
          case TransferStateStatus.error:
            statusText = state.statusMessage ?? 'TRANSFER FAILED';
            statusColor = Colors.redAccent;
          default:
            statusText = state.statusMessage ?? (_isRunning
                ? 'SERVICE ACTIVE — READY TO TAP'
                : 'SERVICE INACTIVE');
            statusColor = _isRunning ? activeColor : Colors.white70;
        }

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusColor,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  statusText,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPermissionWarning() {
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.amber.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: Colors.amber,
            size: 28,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              'TapShare requires Bluetooth, Location & Nearby Devices permissions.',
              style: TextStyle(color: Colors.amber.shade200, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveFileCard() {
    return BlocBuilder<TransferCubit, TransferState>(
      builder: (context, state) {
        if (state.activeFile == null) return const SizedBox.shrink();
        final file = state.activeFile!;
        final sizeMB = (file.size / (1024 * 1024)).toStringAsFixed(2);

        return Container(
          margin: const EdgeInsets.only(bottom: 24),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF1A1B2E),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFF6C63FF).withValues(alpha: 0.5),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF6C63FF).withValues(alpha: 0.15),
                blurRadius: 16,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6C63FF).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'READY TO TAP & SHARE',
                      style: TextStyle(
                        color: Color(0xFF6C63FF),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white70,
                      size: 20,
                    ),
                    tooltip: 'Remove File',
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      context.read<TransferCubit>().reset();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: const Color(0xFF00F5D4).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.insert_drive_file_rounded,
                      color: Color(0xFF00F5D4),
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          file.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$sizeMB MB • Tap another phone to send',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    context.read<TransferCubit>().reset();
                  },
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text(
                    'REMOVE FILE',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFEF4444),
                    side: BorderSide(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.4),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTransferProgress() {
    return BlocBuilder<TransferCubit, TransferState>(
      builder: (context, state) {
        final isHandshaking = state.status == TransferStateStatus.handshaking;
        final isTransferring = state.status == TransferStateStatus.transferring;
        final isComplete = state.status == TransferStateStatus.completed;
        final isError = state.status == TransferStateStatus.error;

        if (!isHandshaking && !isTransferring && !isComplete && !isError) {
          return const SizedBox.shrink();
        }

        final progress = state.progress;
        final percentage = progress?.progressPercentage ?? 0.0;
        final speed = progress?.formattedSpeed ?? '';

        final Color themeColor = isError
            ? const Color(0xFFEF4444) // Red for error
            : (isComplete
                  ? const Color(0xFF00F5D4) // Green for complete
                  : (isHandshaking
                        ? Colors
                              .orangeAccent // Orange for connecting
                        : const Color(0xFF6C63FF))); // Purple for transferring

        final String statusHeader = isError
            ? 'TRANSFER FAILED'
            : (isComplete
                  ? 'TRANSFER COMPLETE!'
                  : (isHandshaking
                        ? 'ESTABLISHING CONNECTION...'
                        : '${state.isReceiver ? 'RECEIVING FROM' : 'SENDING TO'} ${(state.peerName ?? 'NEARBY PEER').toUpperCase()}'));

        final String subtitleText = state.statusMessage ?? (isError
            ? (state.errorMessage ?? 'Transaction failed. Please try again.')
            : (isComplete
                  ? 'Successfully ${state.isReceiver ? 'received from' : 'sent to'} ${state.peerName ?? 'peer'}'
                  : (isHandshaking
                        ? 'Connecting with ${state.peerName ?? 'Nearby Device'}'
                        : (progress?.fileName ??
                              state.activeFile?.name ??
                              'File transfer in progress'))));

        return AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
          margin: const EdgeInsets.only(bottom: 20),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: themeColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: themeColor.withValues(alpha: isError ? 0.6 : 0.35),
              width: isError ? 1.5 : 1.0,
            ),
            boxShadow: isError
                ? [
                    BoxShadow(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                      blurRadius: 16,
                      spreadRadius: 2,
                    ),
                  ]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    isError
                        ? Icons.error_outline_rounded
                        : (isComplete
                              ? Icons.check_circle
                              : (isHandshaking
                                    ? Icons.sync_rounded
                                    : Icons.sync)),
                    color: themeColor,
                    size: 26,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                statusHeader,
                                style: TextStyle(
                                  color: themeColor,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.0,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (state.activeTransferMode != null &&
                                !isError) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: themeColor.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: themeColor.withValues(alpha: 0.5),
                                  ),
                                ),
                                child: Text(
                                  state.activeTransferMode!,
                                  style: TextStyle(
                                    color: themeColor,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitleText,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: isError ? 3 : 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (isTransferring) ...[
                    const SizedBox(width: 8),
                    Text(
                      (state.progress?.totalBytes ?? 0) > 0
                          ? '${(percentage * 100).toInt()}%'
                          : '...',
                      style: TextStyle(
                        color: themeColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  // X Button to cancel transaction or dismiss error/complete banner
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () {
                        if (isError || isComplete) {
                          context.read<TransferCubit>().reset();
                        } else {
                          context.read<TransferCubit>().cancelTransfer();
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.close_rounded,
                          color: isError
                              ? const Color(0xFFEF4444)
                              : Colors.white70,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (isHandshaking) ...[
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    minHeight: 4,
                    backgroundColor: Colors.white.withValues(alpha: 0.1),
                    valueColor: AlwaysStoppedAnimation(themeColor),
                  ),
                ),
              ],
              if (isTransferring) ...[
                const SizedBox(height: 16),
                // Progress bar
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (state.progress?.totalBytes ?? 0) > 0
                        ? percentage
                        : null,
                    minHeight: 6,
                    backgroundColor: Colors.white.withValues(alpha: 0.1),
                    valueColor: AlwaysStoppedAnimation(themeColor),
                  ),
                ),
                if (speed.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Transferring file blocks...',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.5),
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        speed,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Bottom sheet showing incoming file transfer request with Accept/Reject buttons.
class _IncomingRequestSheet extends StatelessWidget {
  final String senderName;
  final String fileName;
  final int fileSize;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  const _IncomingRequestSheet({
    required this.senderName,
    required this.fileName,
    required this.fileSize,
    required this.onAccept,
    required this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    final sizeStr = fileSize > 0
        ? '${(fileSize / (1024 * 1024)).toStringAsFixed(2)} MB'
        : 'Unknown size';

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: const BoxDecoration(
        color: Color(0xFF1A1B2E),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle bar
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(bottom: 20),
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          // Icon
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF6C63FF).withValues(alpha: 0.2),
            ),
            child: const Icon(
              Icons.file_download_rounded,
              color: Color(0xFF6C63FF),
              size: 32,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Incoming File',
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'From $senderName',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.6),
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 20),
          // File info card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.insert_drive_file,
                  color: Color(0xFF00F5D4),
                  size: 36,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fileName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        sizeStr,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.5),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          // Accept / Reject buttons
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onReject,
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.2),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text(
                    'Decline',
                    style: TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: ElevatedButton(
                  onPressed: onAccept,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00F5D4),
                    foregroundColor: const Color(0xFF0A0B10),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text(
                    'RECEIVE',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
