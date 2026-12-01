import 'dart:async';
import 'dart:typed_data';

import 'package:another_brother_native/brother_printer.dart';

/// Web stub implementations of the Windows transport delegates so conditional
/// imports compile cleanly when targeting Flutter Web (`dart.library.js_interop`).
class WindowsBleGattDeviceDelegate extends BleGattDeviceDelegate {
  final String macAddress;
  final String? localName;

  WindowsBleGattDeviceDelegate({
    required this.macAddress,
    this.localName,
  });

  factory WindowsBleGattDeviceDelegate.fromDiscovered(
    DiscoveredPrinter printer,
  ) {
    return WindowsBleGattDeviceDelegate(
      macAddress: printer.identifier,
      localName: printer.metadata['localName'] as String? ?? printer.modelName,
    );
  }

  int get negotiatedPayloadMtu => 180;

  @override
  bool get isConnected => false;

  @override
  Future<void> connect() async {
    throw UnsupportedError('WindowsBleGattDeviceDelegate is not supported on Web');
  }

  @override
  Future<void> writeCharacteristic(
    Uint8List chunk, {
    bool withoutResponse = true,
  }) async {
    throw UnsupportedError('WindowsBleGattDeviceDelegate is not supported on Web');
  }

  @override
  Stream<Uint8List> get characteristicValueStream =>
      const Stream<Uint8List>.empty();

  @override
  Future<void> disconnect() async {}
}

class WindowsRfcommEndpointDelegate implements StreamEndpointDelegate {
  final String macAddress;
  final String? deviceName;
  final String? comPortName;
  final int activeChannel = 1;

  WindowsRfcommEndpointDelegate({
    required this.macAddress,
    this.deviceName,
    this.comPortName,
  });

  factory WindowsRfcommEndpointDelegate.fromDiscovered(
    DiscoveredPrinter printer,
  ) {
    return WindowsRfcommEndpointDelegate(
      macAddress: printer.identifier,
      deviceName: printer.modelName,
      comPortName: printer.metadata['comPort'] as String?,
    );
  }

  @override
  bool get isOpen => false;

  @override
  Future<void> open() async {
    throw UnsupportedError('WindowsRfcommEndpointDelegate is not supported on Web');
  }

  @override
  Future<void> writeBytes(Uint8List bytes) async {
    throw UnsupportedError('WindowsRfcommEndpointDelegate is not supported on Web');
  }

  @override
  Stream<Uint8List> get inputStream => const Stream<Uint8List>.empty();

  @override
  Future<void> close() async {}
}

class WindowsUsbDeviceDelegate implements UsbBulkDeviceDelegate {
  final String devicePath;
  final Uint8List? fallbackReadyStatus;

  WindowsUsbDeviceDelegate({
    required this.devicePath,
    this.fallbackReadyStatus,
  });

  factory WindowsUsbDeviceDelegate.fromDiscovered(
    DiscoveredPrinter printer, {
    Uint8List? fallbackReadyStatus,
  }) {
    return WindowsUsbDeviceDelegate(
      devicePath: printer.identifier,
      fallbackReadyStatus: fallbackReadyStatus,
    );
  }

  static List<String> candidateDevicePaths(String rawPath) => <String>[rawPath];

  static Uint8List buildIppGetPrinterAttributesRequest() => Uint8List(0);

  static Uint8List buildIppPrintJobRequest(Uint8List payload) => payload;

  static Uint8List parseIppResponseToBrotherStatus(
    Uint8List httpAndIppBytes, {
    Uint8List? baseTemplate,
    int? productId,
  }) =>
      baseTemplate ?? Uint8List(32);

  @override
  bool get isOpen => false;

  @override
  Future<void> open() async {
    throw UnsupportedError('WindowsUsbDeviceDelegate is not supported on Web');
  }

  @override
  Future<void> bulkTransferOut(
    Uint8List data, {
    Duration timeout = UsbBulkDeviceDelegate.defaultWriteTimeout,
  }) async {
    throw UnsupportedError('WindowsUsbDeviceDelegate is not supported on Web');
  }

  @override
  Future<Uint8List> bulkTransferIn(
    int maxLength, {
    Duration timeout = UsbBulkDeviceDelegate.defaultReadTimeout,
  }) async {
    throw UnsupportedError('WindowsUsbDeviceDelegate is not supported on Web');
  }

  @override
  Future<void> close() async {}
}
