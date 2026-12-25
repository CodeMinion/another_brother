import 'dart:async';

import 'package:another_brother_native/brother_printer.dart';
import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_android_usb_bulk_transfer/flutter_android_usb_bulk_transfer.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../adapters/android_printer_adapters_io.dart'
    show requestAndroidBluetoothPermissions;

/// Android BLE GATT Device Delegate powered by `package:flutter_blue_plus`.
///
/// Mirrors `com.brother.ptouch.sdk.connection.BLEConnection` (`extracted/classes.jar`):
/// - Target Service UUID: `a76eb9e0-f3ac-4990-84cf-3a94d2426b2b`
/// - Read Characteristic UUID: `a76eb9e1-f3ac-4990-84cf-3a94d2426b2b`
/// - Write Characteristic UUID: `a76eb9e2-f3ac-4990-84cf-3a94d2426b2b`
/// - Requests `mtu: 512` on connect (`mMTU - 3`, up to 509-byte payload chunks)
/// - Retries up to 3 times on initial connection (`CONNECT_RETRY_MAXCOUNT = 3`).
class AndroidBleGattDeviceDelegate extends BleGattDeviceDelegate {
  static const int maxMtu = 512;
  static const int writeRequestHeaderSize = 3;

  final String macAddress;
  final String? localName;

  BluetoothDevice? _device;
  BluetoothCharacteristic? _readChar;
  BluetoothCharacteristic? _writeChar;
  StreamSubscription<List<int>>? _valueSub;
  bool _isConnected = false;
  int _negotiatedMtu = 183;
  final StreamController<Uint8List> _notifyController =
      StreamController<Uint8List>.broadcast();

  AndroidBleGattDeviceDelegate({
    required this.macAddress,
    this.localName,
  });

  factory AndroidBleGattDeviceDelegate.fromDiscovered(
    DiscoveredPrinter printer,
  ) {
    final mac = (printer.metadata['macAddress'] as String?)?.trim() ?? '';
    return AndroidBleGattDeviceDelegate(
      macAddress: mac.isNotEmpty ? mac : printer.identifier,
      localName: printer.metadata['localName'] as String? ?? printer.modelName,
    );
  }

  /// Maximum payload size per GATT write (`mMTU - 3`), matching `BLEConnection.send`.
  int get negotiatedPayloadMtu =>
      (_negotiatedMtu - writeRequestHeaderSize).clamp(20, 509);

  @override
  bool get isConnected =>
      _isConnected && _readChar != null && _writeChar != null;

  @override
  Future<void> connect() async {
    await requestAndroidBluetoothPermissions();

    final targetServiceGuid = Guid(BleGattDeviceDelegate.brotherServiceUuid);
    final readGuid = Guid(BleGattDeviceDelegate.brotherReadCharacteristicUuid);
    final writeGuid =
        Guid(BleGattDeviceDelegate.brotherWriteCharacteristicUuid);

    final dev = BluetoothDevice.fromId(macAddress);
    _device = dev;

    Object? lastError;
    // Match BLEConnection.open(): retry up to 3 times (CONNECT_RETRY_MAXCOUNT = 3)
    for (int attempt = 0; attempt < 3; attempt++) {
      try {
        await dev.connect(
          license: License.nonprofit,
          mtu: maxMtu,
          autoConnect: false,
          timeout: const Duration(seconds: 10),
        );
        _negotiatedMtu = dev.mtuNow;

        final services = await dev.discoverServices();
        BluetoothCharacteristic? foundRead;
        BluetoothCharacteristic? foundWrite;

        for (final service in services) {
          if (service.uuid == targetServiceGuid) {
            for (final c in service.characteristics) {
              if (c.uuid == readGuid) {
                foundRead = c;
              } else if (c.uuid == writeGuid) {
                foundWrite = c;
              }
            }
          }
        }

        if (foundRead != null && foundWrite != null) {
          _readChar = foundRead;
          _writeChar = foundWrite;
          if (foundRead.properties.notify || foundRead.properties.indicate) {
            try {
              await foundRead.setNotifyValue(true);
              await _valueSub?.cancel();
              _valueSub = foundRead.onValueReceived.listen((List<int> data) {
                if (data.isNotEmpty) {
                  _notifyController.add(Uint8List.fromList(data));
                }
              });
            } catch (_) {}
          }
          _isConnected = true;
          return;
        }
      } catch (e) {
        lastError = e;
        try {
          await dev.disconnect();
        } catch (_) {}
      }
    }

    throw StateError(
      'Could not resolve Brother BLE GATT characteristics '
      '(${BleGattDeviceDelegate.brotherReadCharacteristicUuid} / '
      '${BleGattDeviceDelegate.brotherWriteCharacteristicUuid}) for $macAddress'
      '${lastError != null ? ": $lastError" : ""}',
    );
  }

  @override
  Future<void> writeCharacteristic(
    Uint8List chunk, {
    bool withoutResponse = true,
  }) async {
    final wc = _writeChar;
    if (!isConnected || wc == null) {
      throw StateError(
        'Android BLE GATT connection to $macAddress is not open',
      );
    }
    if (chunk.isEmpty) return;

    // Inspect characteristic properties: some Brother BLE printers (e.g. RJ-4250WB)
    // only expose the `write` property (`writeWithoutResponse == false`).
    final useWithoutResponse =
        withoutResponse && wc.properties.writeWithoutResponse;

    final currentMtu = _device?.mtuNow ?? _negotiatedMtu;
    if (currentMtu > 0) {
      _negotiatedMtu = currentMtu;
    }
    final maxSlice = negotiatedPayloadMtu;
    for (int offset = 0; offset < chunk.length; offset += maxSlice) {
      final end =
          (offset + maxSlice < chunk.length) ? offset + maxSlice : chunk.length;
      await wc.write(
        Uint8List.sublistView(chunk, offset, end),
        withoutResponse: useWithoutResponse,
      );
    }
  }

  @override
  Future<Uint8List> readCharacteristic({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final rc = _readChar;
    if (!isConnected || rc == null) {
      throw StateError(
        'Android BLE GATT connection to $macAddress is not open',
      );
    }

    final timeoutSec = timeout.inSeconds.clamp(1, 15);
    final value = await rc.read(timeout: timeoutSec);
    if (value.isEmpty) {
      return Uint8List(0);
    }
    return Uint8List.fromList(value);
  }

  @override
  Stream<Uint8List> get characteristicValueStream => _notifyController.stream;

  @override
  Future<void> disconnect() async {
    _isConnected = false;
    await _valueSub?.cancel();
    _valueSub = null;
    _readChar = null;
    _writeChar = null;
    try {
      await _device?.disconnect();
    } catch (_) {}
  }
}

/// Android Bluetooth Classic RFCOMM Stream Endpoint Delegate powered by
/// `package:flutter_classic_bluetooth` and `package:permission_handler`.
///
/// Mirrors `com.brother.ptouch.sdk.connection.BluetoothConnection` (`extracted/classes.jar`):
/// - Connects to Brother's Serial Port Profile (SPP) UUID
///   `00001101-0000-1000-8000-00805f9b34fb` (`MY_UUID` / `BtcUuid.spp`) via `FlutterClassicBluetooth.connect`
/// - Writes outgoing command and raster data via `BtcConnection.output.add` + `allSent`
/// - Streams incoming 32-byte Brother status packets via `BtcConnection.input`.
class AndroidRfcommEndpointDelegate implements StreamEndpointDelegate {
  static const String sppUuid = '00001101-0000-1000-8000-00805f9b34fb';

  final String macAddress;
  final String? deviceName;
  final FlutterClassicBluetooth _classicBluetooth;
  final int activeChannel = 1;

  BtcConnection? _connection;
  bool _isOpen = false;
  StreamSubscription<Uint8List>? _dataSub;
  final StreamController<Uint8List> _inputController =
      StreamController<Uint8List>.broadcast();

  AndroidRfcommEndpointDelegate({
    required this.macAddress,
    this.deviceName,
    FlutterClassicBluetooth? classicBluetooth,
  }) : _classicBluetooth = classicBluetooth ?? FlutterClassicBluetooth();

  factory AndroidRfcommEndpointDelegate.fromDiscovered(
    DiscoveredPrinter printer, {
    FlutterClassicBluetooth? classicBluetooth,
  }) {
    return AndroidRfcommEndpointDelegate(
      macAddress: printer.identifier.replaceAll('-', ':').toUpperCase(),
      deviceName: printer.modelName,
      classicBluetooth: classicBluetooth,
    );
  }

  @override
  bool get isOpen => _isOpen;

  @override
  Future<void> open() async {
    await requestAndroidBluetoothPermissions();

    // Ensure any ongoing classic Bluetooth discovery scan is stopped before
    // opening an RFCOMM socket (Android Bluetooth Guide recommends always
    // calling cancelDiscovery() before BluetoothSocket.connect()).
    try {
      await _classicBluetooth.stopDiscovery();
    } catch (_) {}

    // Retry up to 3 times with short backoff so back-to-back print jobs
    // succeed even while Android's RFCOMM stack finishes socket teardown.
    BtcConnection? conn;
    Object? lastError;
    for (int attempt = 0; attempt < 3; attempt++) {
      try {
        conn = await _classicBluetooth.connect(
          address: macAddress,
          uuid: sppUuid,
        );
        break;
      } catch (e) {
        lastError = e;
        if (attempt < 2) {
          await Future<void>.delayed(
            Duration(milliseconds: 350 * (attempt + 1)),
          );
        }
      }
    }
    if (conn == null) {
      throw StateError(
        'Failed to connect Android Bluetooth Classic RFCOMM ($sppUuid) to $macAddress'
        '${lastError != null ? ": $lastError" : ""}',
      );
    }
    _connection = conn;

    await _dataSub?.cancel();
    _dataSub = conn.input.listen(
      (Uint8List data) {
        if (data.isNotEmpty) {
          _inputController.add(Uint8List.fromList(data));
        }
      },
      onError: (_) {},
    );

    _isOpen = true;
  }

  @override
  Future<void> writeBytes(Uint8List bytes) async {
    final conn = _connection;
    if (!_isOpen || conn == null) {
      throw StateError(
        'Android Bluetooth RFCOMM connection to $macAddress is not open',
      );
    }
    if (bytes.isEmpty) return;

    // Match BluetoothConnection$SendThread: write in chunks and pace RFCOMM TX
    // so Android's BluetoothSocket output buffer isn't overrun or torn down
    // before the RFCOMM baseband flushes all bytes to the printer.
    const int maxChunk = 4096;
    for (int offset = 0; offset < bytes.length; offset += maxChunk) {
      final end = (offset + maxChunk < bytes.length)
          ? offset + maxChunk
          : bytes.length;
      await conn.output.add(Uint8List.sublistView(bytes, offset, end));
      await conn.output.allSent;
      if (end < bytes.length) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }
  }

  @override
  Stream<Uint8List> get inputStream => _inputController.stream;

  @override
  Future<void> close() async {
    final wasOpen = _isOpen;
    _isOpen = false;
    await _dataSub?.cancel();
    _dataSub = null;
    final conn = _connection;
    _connection = null;
    if (wasOpen && conn != null) {
      try {
        await conn.finish();
      } catch (_) {
        try {
          await conn.close();
        } catch (_) {}
      }
      try {
        conn.dispose();
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }
}

/// Android USB OTG Device Delegate powered by
/// `package:flutter_android_usb_bulk_transfer`.
///
/// Mirrors `com.brother.ptouch.sdk.connection.UsbConnection` (`extracted/classes.jar`),
/// opening the Brother USB printer interface via `UsbManager` raw Bulk OUT/IN
/// endpoints (`FlutterAndroidUsbBulkTransfer.connect(vid, pid)`), streaming
/// outgoing raster chunks via `write`, and reading status packets via `read`.
class AndroidUsbDeviceDelegate implements UsbBulkDeviceDelegate {
  final String devicePath;
  final int? deviceId;
  final int vendorId;
  final int? productId;
  final FlutterAndroidUsbBulkTransfer _usbBulk;

  bool _isOpen = false;

  AndroidUsbDeviceDelegate({
    required this.devicePath,
    this.deviceId,
    this.vendorId = UsbBulkDeviceDelegate.brotherVendorId,
    this.productId,
    FlutterAndroidUsbBulkTransfer? usbBulk,
  }) : _usbBulk = usbBulk ?? FlutterAndroidUsbBulkTransfer();

  factory AndroidUsbDeviceDelegate.fromDiscovered(
    DiscoveredPrinter printer, {
    FlutterAndroidUsbBulkTransfer? usbBulk,
  }) {
    final meta = printer.metadata;
    int? parsedPid = (meta['productIdInt'] as num?)?.toInt();
    if (parsedPid == null) {
      final pidStr = (meta['productId'] as String? ?? '').trim();
      if (pidStr.startsWith('0x') || pidStr.startsWith('0X')) {
        parsedPid = int.tryParse(pidStr.substring(2), radix: 16);
      } else {
        parsedPid = int.tryParse(pidStr);
      }
    }
    return AndroidUsbDeviceDelegate(
      devicePath: printer.identifier,
      deviceId: (meta['deviceId'] as num?)?.toInt(),
      vendorId: (meta['vendorIdInt'] as num?)?.toInt() ??
          UsbBulkDeviceDelegate.brotherVendorId,
      productId: parsedPid,
      usbBulk: usbBulk,
    );
  }

  @override
  bool get isOpen => _isOpen;

  @override
  Future<void> open() async {
    int? targetPid = productId;
    if (targetPid == null) {
      try {
        final devices = await _usbBulk.listUsbDevices();
        for (final dev in devices) {
          final vid = (dev['vendorId'] as num?)?.toInt() ?? 0;
          if (vid == vendorId) {
            targetPid = (dev['productId'] as num?)?.toInt();
            if (dev['deviceName'] == devicePath) break;
          }
        }
      } catch (_) {}
    }

    final connected = await _usbBulk.connect(
      vid: vendorId,
      pid: targetPid,
    );
    if (!connected) {
      throw StateError(
        'Failed to open USB bulk connection for Brother device $devicePath '
        '(VID: 0x${vendorId.toRadixString(16)}, PID: ${targetPid != null ? "0x${targetPid.toRadixString(16)}" : "any"})',
      );
    }

    _isOpen = true;
  }

  @override
  Future<void> bulkTransferOut(
    Uint8List data, {
    Duration timeout = UsbBulkDeviceDelegate.defaultWriteTimeout,
  }) async {
    if (!isOpen) {
      throw StateError('Android USB printer device $devicePath is not open');
    }
    if (data.isEmpty) return;

    await _usbBulk.write(data).timeout(timeout);
  }

  @override
  Future<Uint8List> bulkTransferIn(
    int maxLength, {
    Duration timeout = UsbBulkDeviceDelegate.defaultReadTimeout,
  }) async {
    if (!isOpen) {
      throw StateError('Android USB printer device $devicePath is not open');
    }
    if (maxLength <= 0) return Uint8List(0);

    try {
      final received = await _usbBulk.read(maxLength).timeout(timeout);
      if (received == null || received.isEmpty) {
        return Uint8List(0);
      }
      return received;
    } on PlatformException catch (e) {
      // `READ_FAILED` is thrown by flutter_android_usb_bulk_transfer when a read
      // poll times out with 0 bytes available; return an empty buffer so
      // UsbPrinterTransport's status polling loop can continue.
      if (e.code == 'READ_FAILED') {
        return Uint8List(0);
      }
      rethrow;
    } on TimeoutException {
      return Uint8List(0);
    }
  }

  @override
  Future<void> close() async {
    _isOpen = false;
    try {
      await _usbBulk.disconnect();
    } catch (_) {}
  }
}
