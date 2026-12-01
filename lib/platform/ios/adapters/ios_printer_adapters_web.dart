import 'dart:async';

import 'package:another_brother_native/brother_printer.dart';

/// Web stub implementations of the iOS discovery services so conditional
/// imports compile cleanly when targeting Flutter Web (`dart.library.js_interop`).
class IosBluetoothDiscoveryService implements PrinterDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 4),
  }) async* {}
}

class IosBleDiscoveryService implements PrinterDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(milliseconds: 3000),
  }) async* {}
}

class IosWifiDiscoveryService extends WifiDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 2),
  }) async* {}
}

class IosUsbDiscoveryService implements PrinterDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 2),
  }) async* {}
}
