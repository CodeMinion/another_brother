import 'package:universal_io/io.dart';

/// Optional IP hints for SNMP discovery (site-saved Brother LAN / Soft‑AP IPs).
///
/// Set by the app around [Printer.getNetPrinters] so the `/24` sweep is not the
/// only way to find a printer that is already known on the same WLAN.
class BrotherWifiDiscoveryHints {
  BrotherWifiDiscoveryHints._();

  static final List<String> _ips = <String>[];

  static List<String> get ips => List<String>.unmodifiable(_ips);

  static void set(Iterable<String> ips) {
    _ips
      ..clear()
      ..addAll(
        ips
            .map((e) => e.trim().split(':').first)
            .where((e) => e.isNotEmpty && InternetAddress.tryParse(e) != null),
      );
  }

  static void clear() => _ips.clear();

  static List<InternetAddress> asAddresses() {
    final out = <InternetAddress>[];
    for (final ip in _ips) {
      final parsed = InternetAddress.tryParse(ip);
      if (parsed != null && parsed.type == InternetAddressType.IPv4) {
        out.add(parsed);
      }
    }
    return out;
  }
}

/// True for cellular / tether / VPN-ish interfaces that must not drive the LAN `/24` sweep.
bool isNonLanSnmpInterface(String ifaceName) {
  final n = ifaceName.toLowerCase();
  return n.startsWith('pdp_ip') ||
      n.startsWith('rmnet') ||
      n.startsWith('ccmni') ||
      n.startsWith('wwan') ||
      n.startsWith('utun') ||
      n.startsWith('ipsec') ||
      n.startsWith('awdl') ||
      n.startsWith('llw');
}
