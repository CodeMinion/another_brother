import 'dart:async';
import 'dart:typed_data';

import 'package:another_brother_native/brother_printer.dart';

/// Web stub implementations of the iOS transport delegates so conditional
/// imports compile cleanly when targeting Flutter Web (`dart.library.js_interop`).
class IosBleGattDeviceDelegate extends BleGattDeviceDelegate {
  final String macAddress;
  final String? localName;

  IosBleGattDeviceDelegate({
    required this.macAddress,
    this.localName,
  });

  factory IosBleGattDeviceDelegate.fromDiscovered(
    DiscoveredPrinter printer,
  ) {
    return IosBleGattDeviceDelegate(
      macAddress: printer.identifier,
      localName: printer.metadata['localName'] as String? ?? printer.modelName,
    );
  }

  int get negotiatedPayloadMtu => 180;

  @override
  bool get isConnected => false;

  @override
  Future<void> connect() async {
    throw UnsupportedError('IosBleGattDeviceDelegate is not supported on Web');
  }

  @override
  Future<void> writeCharacteristic(
    Uint8List chunk, {
    bool withoutResponse = true,
  }) async {
    throw UnsupportedError('IosBleGattDeviceDelegate is not supported on Web');
  }

  @override
  Stream<Uint8List> get characteristicValueStream =>
      const Stream<Uint8List>.empty();

  @override
  Future<void> disconnect() async {}
}

class IosRfcommEndpointDelegate implements StreamEndpointDelegate {
  final String macAddress;
  final String? deviceName;
  final String mfiProtocol;
  final int activeChannel = 1;

  IosRfcommEndpointDelegate({
    required this.macAddress,
    this.deviceName,
    this.mfiProtocol = 'com.brother.ptcbp',
  });

  factory IosRfcommEndpointDelegate.fromDiscovered(
    DiscoveredPrinter printer,
  ) {
    return IosRfcommEndpointDelegate(
      macAddress: printer.identifier,
      deviceName: printer.modelName,
      mfiProtocol:
          (printer.metadata['mfiProtocol'] as String?) ??
              'com.brother.ptcbp',
    );
  }

  @override
  bool get isOpen => false;

  @override
  Future<void> open() async {
    throw UnsupportedError('IosRfcommEndpointDelegate is not supported on Web');
  }

  @override
  Future<void> writeBytes(Uint8List bytes) async {
    throw UnsupportedError('IosRfcommEndpointDelegate is not supported on Web');
  }

  @override
  Stream<Uint8List> get inputStream => const Stream<Uint8List>.empty();

  @override
  Future<void> close() async {}
}

class IosUsbDeviceDelegate implements UsbBulkDeviceDelegate {
  final String devicePath;

  IosUsbDeviceDelegate({required this.devicePath});

  factory IosUsbDeviceDelegate.fromDiscovered(DiscoveredPrinter printer) {
    return IosUsbDeviceDelegate(devicePath: printer.identifier);
  }

  @override
  bool get isOpen => false;

  @override
  Future<void> open() async {
    throw UnsupportedError('IosUsbDeviceDelegate is not supported on Web');
  }

  @override
  Future<void> bulkTransferOut(
    Uint8List data, {
    Duration timeout = UsbBulkDeviceDelegate.defaultWriteTimeout,
  }) async {
    throw UnsupportedError('IosUsbDeviceDelegate is not supported on Web');
  }

  @override
  Future<Uint8List> bulkTransferIn(
    int maxLength, {
    Duration timeout = UsbBulkDeviceDelegate.defaultReadTimeout,
  }) async {
    throw UnsupportedError('IosUsbDeviceDelegate is not supported on Web');
  }

  @override
  Future<void> close() async {}
}
