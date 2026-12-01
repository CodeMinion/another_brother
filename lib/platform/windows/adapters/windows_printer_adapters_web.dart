import 'dart:async';

import 'package:another_brother_native/brother_printer.dart';

/// Web stub implementations of the Windows discovery services so conditional
/// imports compile cleanly when targeting Flutter Web (`dart.library.js_interop`).
class WindowsBluetoothDiscoveryService implements PrinterDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 4),
  }) async* {}
}

class WindowsBleDiscoveryService implements PrinterDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(milliseconds: 3000),
  }) async* {}
}

class WindowsWifiDiscoveryService extends WifiDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 2),
  }) async* {}
}

class WindowsUsbDiscoveryService implements PrinterDiscoveryService {
  static const String usbPrintInterfaceGuid =
      '{28d78fad-5a12-11d1-ae5b-0000f803a8c2}';

  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 2),
  }) async* {}

  static String buildUsbPrintSymbolicLink({
    required String vidHex,
    required String pidHex,
    required String serial,
    String? interfaceSuffix,
  }) {
    final cleanSerial = serial.replaceAll('\\', '#').replaceAll('/', '#');
    final rawMi = (interfaceSuffix ?? '').trim().toLowerCase();
    final cleanMi = rawMi.isEmpty
        ? ''
        : (rawMi.startsWith('&') ? rawMi : '&$rawMi');
    return r'\\?\usb#vid_'
        '${vidHex.toLowerCase()}&pid_${pidHex.toLowerCase()}$cleanMi#$cleanSerial#$usbPrintInterfaceGuid';
  }

  static List<Map<String, dynamic>> parseWindowsPnpUsbOutput(String rawOutput) =>
      const <Map<String, dynamic>>[];

  static Future<List<Map<String, dynamic>>> listWindowsBrotherUsbDevices({
    Duration timeout = const Duration(seconds: 3),
  }) async =>
      const <Map<String, dynamic>>[];
}
