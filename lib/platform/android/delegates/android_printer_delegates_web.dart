import 'dart:async';
import 'dart:typed_data';

import 'package:another_brother_native/brother_printer.dart';

/// Web stub implementations of the Android transport delegates so conditional
/// imports compile cleanly when targeting Flutter Web (`dart.library.js_interop`).
class AndroidBleGattDeviceDelegate extends BleGattDeviceDelegate {
  final String macAddress;
  final String? localName;

  AndroidBleGattDeviceDelegate({
    required this.macAddress,
    this.localName,
  });

  factory AndroidBleGattDeviceDelegate.fromDiscovered(
    DiscoveredPrinter printer,
  ) {
    return AndroidBleGattDeviceDelegate(
      macAddress: printer.identifier,
      localName: printer.metadata['localName'] as String? ?? printer.modelName,
    );
  }

  int get negotiatedPayloadMtu => 180;

  @override
  bool get isConnected => false;

  @override
  Future<void> connect() async {
    throw UnsupportedError('AndroidBleGattDeviceDelegate is not supported on Web');
  }

  @override
  Future<void> writeCharacteristic(
    Uint8List chunk, {
    bool withoutResponse = true,
  }) async {
    throw UnsupportedError('AndroidBleGattDeviceDelegate is not supported on Web');
  }

  @override
  Stream<Uint8List> get characteristicValueStream => const Stream<Uint8List>.empty();

  @override
  Future<void> disconnect() async {}
}

class AndroidRfcommEndpointDelegate implements StreamEndpointDelegate {
  final String macAddress;
  final String? deviceName;
  final int activeChannel = 1;

  AndroidRfcommEndpointDelegate({
    required this.macAddress,
    this.deviceName,
  });

  factory AndroidRfcommEndpointDelegate.fromDiscovered(
    DiscoveredPrinter printer,
  ) {
    return AndroidRfcommEndpointDelegate(
      macAddress: printer.identifier,
      deviceName: printer.modelName,
    );
  }

  @override
  bool get isOpen => false;

  @override
  Future<void> open() async {
    throw UnsupportedError('AndroidRfcommEndpointDelegate is not supported on Web');
  }

  @override
  Future<void> writeBytes(Uint8List bytes) async {
    throw UnsupportedError('AndroidRfcommEndpointDelegate is not supported on Web');
  }

  @override
  Stream<Uint8List> get inputStream => const Stream<Uint8List>.empty();

  @override
  Future<void> close() async {}
}

class AndroidUsbDeviceDelegate implements UsbBulkDeviceDelegate {
  final String devicePath;

  AndroidUsbDeviceDelegate({required this.devicePath});

  factory AndroidUsbDeviceDelegate.fromDiscovered(DiscoveredPrinter printer) {
    return AndroidUsbDeviceDelegate(devicePath: printer.identifier);
  }

  @override
  bool get isOpen => false;

  @override
  Future<void> open() async {
    throw UnsupportedError('AndroidUsbDeviceDelegate is not supported on Web');
  }

  @override
  Future<void> bulkTransferOut(
    Uint8List data, {
    Duration timeout = UsbBulkDeviceDelegate.defaultWriteTimeout,
  }) async {
    throw UnsupportedError('AndroidUsbDeviceDelegate is not supported on Web');
  }

  @override
  Future<Uint8List> bulkTransferIn(
    int maxLength, {
    Duration timeout = UsbBulkDeviceDelegate.defaultReadTimeout,
  }) async {
    throw UnsupportedError('AndroidUsbDeviceDelegate is not supported on Web');
  }

  @override
  Future<void> close() async {}
}

