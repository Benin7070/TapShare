import 'dart:io';
import 'package:network_info_plus/network_info_plus.dart';

class NetworkUtils {
  /// Gets the local IP address, falling back to network interfaces if `NetworkInfo` fails.
  /// Crucial for devices acting as Mobile Hotspots where `getWifiIP()` often returns null.
  static Future<String?> getLocalIpRobust() async {
    final ipRegex = RegExp(r'^(\d{1,3}\.){3}\d{1,3}$');

    try {
      final ip = await NetworkInfo().getWifiIP();
      if (ip != null &&
          ipRegex.hasMatch(ip) &&
          ip != '0.0.0.0' &&
          ip != '127.0.0.1' &&
          ip != '192.168.49.1') {
        return ip;
      }
    } catch (_) {}

    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );
      
      // Prefer 192.168.* (standard local subnets and hotspots), explicitly excluding Wi-Fi Direct (192.168.49.1 and p2p interfaces)
      for (var interface in interfaces) {
        if (interface.name.toLowerCase().contains('p2p')) continue;
        for (var addr in interface.addresses) {
          if (!addr.isLoopback &&
              addr.address.startsWith('192.168.') &&
              addr.address != '192.168.49.1') {
            return addr.address;
          }
        }
      }
      
      // If no 192.168.* found, just return the first non-loopback that isn't Wi-Fi direct
      for (var interface in interfaces) {
        if (interface.name.toLowerCase().contains('p2p')) continue;
        for (var addr in interface.addresses) {
          if (!addr.isLoopback && addr.address != '192.168.49.1') {
            return addr.address;
          }
        }
      }
    } catch (_) {}
    
    return null;
  }
}
