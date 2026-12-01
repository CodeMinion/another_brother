import 'dart:async';
import 'dart:typed_data';

import 'package:another_brother_native/brother_printer.dart';

/// Web stub implementations of the macOS transport delegates so conditional
/// imports compile cleanly when targeting Flutter Web (`dart.library.js_interop`).
class MacosBleGattDeviceDelegate extends BleGattDeviceDelegate {
  final String macAddress;
  final String? localName;

  MacosBleGattDeviceDelegate({
    required this.macAddress,
    this.localName,
  });

  factory MacosBleGattDeviceDelegate.fromDiscovered(
    DiscoveredPrinter printer,
  ) {
    return MacosBleGattDeviceDelegate(
      macAddress: printer.identifier,
      localName: printer.metadata['localName'] as String? ?? printer.modelName,
    );
  }

  int get negotiatedPayloadMtu => 180;

  @override
  bool get isConnected => false;

  @override
  Future<void> connect() async {
    throw UnsupportedError('MacosBleGattDeviceDelegate is not supported on Web');
  }

  @override
  Future<void> writeCharacteristic(
    Uint8List chunk, {
    bool withoutResponse = true,
  }) async {
    throw UnsupportedError('MacosBleGattDeviceDelegate is not supported on Web');
  }

  @override
  Stream<Uint8List> get characteristicValueStream =>
      const Stream<Uint8List>.empty();

  @override
  Future<void> disconnect() async {}
}

class MacosRfcommEndpointDelegate implements StreamEndpointDelegate {
  final String macAddress;
  final String? deviceName;
  final String? serialDevicePath;
  final int activeChannel = 1;

  MacosRfcommEndpointDelegate({
    required this.macAddress,
    this.deviceName,
    this.serialDevicePath,
  });

  factory MacosRfcommEndpointDelegate.fromDiscovered(
    DiscoveredPrinter printer,
  ) {
    return MacosRfcommEndpointDelegate(
      macAddress: printer.identifier,
      deviceName: printer.modelName,
      serialDevicePath: printer.metadata['devicePath'] as String?,
    );
  }

  @override
  bool get isOpen => false;

  @override
  Future<void> open() async {
    throw UnsupportedError('MacosRfcommEndpointDelegate is not supported on Web');
  }

  @override
  Future<void> writeBytes(Uint8List bytes) async {
    throw UnsupportedError('MacosRfcommEndpointDelegate is not supported on Web');
  }

  @override
  Stream<Uint8List> get inputStream => const Stream<Uint8List>.empty();

  @override
  Future<void> close() async {}
}

class MacosUsbDeviceDelegate implements UsbBulkDeviceDelegate {
  final String devicePath;

  MacosUsbDeviceDelegate({required this.devicePath});

  factory MacosUsbDeviceDelegate.fromDiscovered(DiscoveredPrinter printer) {
    return MacosUsbDeviceDelegate(devicePath: printer.identifier);
  }

  @override
  bool get isOpen => false;

  @override
  Future<void> open() async {
    throw UnsupportedError('MacosUsbDeviceDelegate is not supported on Web');
  }

  @override
  Future<void> bulkTransferOut(
    Uint8List data, {
    Duration timeout = UsbBulkDeviceDelegate.defaultWriteTimeout,
  }) async {
    throw UnsupportedError('MacosUsbDeviceDelegate is not supported on Web');
  }

  @override
  Future<Uint8List> bulkTransferIn(
    int maxLength, {
    Duration timeout = UsbBulkDeviceDelegate.defaultReadTimeout,
  }) async {
    throw UnsupportedError('MacosUsbDeviceDelegate is not supported on Web');
  }

  @override
  Future<void> close() async {}
}
