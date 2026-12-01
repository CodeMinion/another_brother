import 'dart:async';

import 'package:another_brother_native/brother_printer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';
import 'package:universal_io/io.dart';

import '../adapters/ios_printer_adapters_io.dart'
    show IosBluetoothDiscoveryService, requestIosBluetoothPermissions;

/// iOS BLE GATT Device Delegate powered by `package:flutter_blue_plus` (CoreBluetooth on iOS).
///
/// Mirrors `com.brother.ptouch.sdk.connection.BLEConnection` (`extracted/classes.jar`):
/// - Target Service UUID: `a76eb9e0-f3ac-4990-84cf-3a94d2426b2b`
/// - Read Characteristic UUID: `a76eb9e1-f3ac-4990-84cf-3a94d2426b2b`
/// - Write Characteristic UUID: `a76eb9e2-f3ac-4990-84cf-3a94d2426b2b`
/// - Uses CoreBluetooth's automatic MTU negotiation (`dev.mtuNow - 3`, up to 509-byte payload chunks)
/// - Retries up to 3 times on initial connection (`CONNECT_RETRY_MAXCOUNT = 3`).
class IosBleGattDeviceDelegate extends BleGattDeviceDelegate {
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

  IosBleGattDeviceDelegate({
    required this.macAddress,
    this.localName,
  });

  factory IosBleGattDeviceDelegate.fromDiscovered(
    DiscoveredPrinter printer,
  ) {
    final mac = (printer.metadata['macAddress'] as String?)?.trim() ?? '';
    return IosBleGattDeviceDelegate(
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
    await requestIosBluetoothPermissions();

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
          mtu: null, // CoreBluetooth negotiates MTU automatically on iOS
          autoConnect: false,
          timeout: const Duration(seconds: 10),
        );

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
          // CoreBluetooth negotiates MTU asynchronously right after connect;
          // flutter_blue_plus polls it every 100ms. If mtuNow is still at the
          // default 23 after service discovery, wait briefly for it to settle
          // so the first writes don't fall back to 20-byte chunks.
          if (dev.mtuNow <= 23) {
            try {
              _negotiatedMtu = await dev.mtu
                  .firstWhere((int mtu) => mtu > 23)
                  .timeout(const Duration(milliseconds: 500));
            } catch (_) {
              _negotiatedMtu = dev.mtuNow;
            }
          } else {
            _negotiatedMtu = dev.mtuNow;
          }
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
        'iOS BLE GATT connection to $macAddress is not open',
      );
    }
    if (chunk.isEmpty) return;

    // Inspect characteristic properties: some Brother BLE printers (e.g. RJ-4250WB)
    // only expose the `write` property (`writeWithoutResponse == false`).
    final useWithoutResponse =
        withoutResponse && wc.properties.writeWithoutResponse;

    // Respect the live CoreBluetooth negotiated MTU (`mtuNow - 3`, e.g. 185 - 3 = 182 bytes
    // on RJ-4250WB over iOS) so writes never fail with `dataLen: 500 > max: 182`.
    final currentMtu = _device?.mtuNow ?? _negotiatedMtu;
    if (currentMtu > 23) {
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
        'iOS BLE GATT connection to $macAddress is not open',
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

/// iOS Bluetooth Classic (MFi `ExternalAccessory` / `EASession`) Stream Endpoint Delegate
/// powered by `package:flutter_classic_bluetooth` and `package:permission_handler`.
///
/// On iOS, Bluetooth Classic printers communicate via Apple's `ExternalAccessory`
/// framework using Brother's MFi protocol string (`com.brother.ptouch.escp` or
/// `com.brother.ptouch.ptcbp`, passed via `uuid:` on iOS or falling back to
/// `BtcUuid.spp` when running in cross-platform unit tests).
class IosRfcommEndpointDelegate implements StreamEndpointDelegate {
  static const String sppUuid = '00001101-0000-1000-8000-00805f9b34fb';

  final String macAddress;
  final String? deviceName;
  final String mfiProtocol;
  final FlutterClassicBluetooth _classicBluetooth;
  final int activeChannel = 1;

  BtcConnection? _connection;
  StreamSubscription<Uint8List>? _dataSub;
  bool _isOpen = false;
  final StreamController<Uint8List> _inputController =
      StreamController<Uint8List>.broadcast();

  IosRfcommEndpointDelegate({
    required this.macAddress,
    this.deviceName,
    this.mfiProtocol = IosBluetoothDiscoveryService.brotherMfiPtcbpProtocol,
    FlutterClassicBluetooth? classicBluetooth,
  }) : _classicBluetooth = classicBluetooth ?? FlutterClassicBluetooth();

  factory IosRfcommEndpointDelegate.fromDiscovered(
    DiscoveredPrinter printer, {
    FlutterClassicBluetooth? classicBluetooth,
  }) {
    final proto = (printer.metadata['mfiProtocol'] as String?)?.trim() ?? '';
    return IosRfcommEndpointDelegate(
      macAddress: printer.identifier,
      deviceName: printer.modelName,
      mfiProtocol: proto.isNotEmpty
          ? proto
          : IosBluetoothDiscoveryService.brotherMfiPtcbpProtocol,
      classicBluetooth: classicBluetooth,
    );
  }

  @override
  bool get isOpen => _isOpen;

  @override
  Future<void> open() async {
    await requestIosBluetoothPermissions();

    // Note: FlutterClassicBluetooth._validateUuid skips 128-bit UUID regex
    // validation only when `Platform.isIOS` is true, allowing MFi reverse-DNS
    // protocol strings (`com.brother.ptouch.escp`). When running unit tests on
    // a macOS/Linux host with `TargetPlatform.iOS`, use `sppUuid` (which the
    // iOS native plugin also auto-resolves to the accessory's MFi protocol).
    final candidateUuids = Platform.isIOS
        ? <String>{
            mfiProtocol,
            IosBluetoothDiscoveryService.brotherMfiPtcbpProtocol,
            IosBluetoothDiscoveryService.brotherMfiPtouchPtcbpProtocol,
            IosBluetoothDiscoveryService.brotherMfiEscpProtocol,
            sppUuid,
          }.toList()
        : <String>[sppUuid];

    BtcConnection? conn;
    Object? lastError;
    for (final candidate in candidateUuids) {
      try {
        conn = await _classicBluetooth.connect(
          address: macAddress,
          uuid: candidate,
        );
        break;
      } catch (e) {
        lastError = e;
      }
    }
    if (conn == null) {
      if (lastError is Exception) throw lastError;
      if (lastError is Error) throw lastError;
      throw StateError(
        'Failed to open iOS MFi Bluetooth session to $macAddress',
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

    // Give iOS's ExternalAccessory socket (`EAOutputStream` / `/var/mobile/Library/ExternalAccessory/ea.*`)
    // one run-loop cycle after `outputStream.open()` to transition `hasSpaceAvailable` to true
    // before the first status inquiry (`ESC i S`) is written.
    if (Platform.isIOS) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  @override
  Future<void> writeBytes(Uint8List bytes) async {
    final conn = _connection;
    if (!_isOpen || conn == null) {
      throw StateError(
        'iOS Bluetooth MFi connection to $macAddress is not open',
      );
    }
    if (bytes.isEmpty) return;

    // On iOS ExternalAccessory (`EAOutputStream`), calling `outputStream.write`
    // in a tight loop or with a large buffer before the iAP2 Bluetooth RFCOMM
    // socket drains causes `-[EAOutputStream write:maxLength:] failed to write
    // because stream does not have space available`.
    // Chunk outgoing payloads into 512-byte blocks and yield to the iOS main
    // RunLoop between chunks so `EAOutputStream` can flush and replenish space.
    const int maxEaChunk = 512;
    for (int offset = 0; offset < bytes.length; offset += maxEaChunk) {
      final end = (offset + maxEaChunk < bytes.length)
          ? offset + maxEaChunk
          : bytes.length;
      final chunk = Uint8List.sublistView(bytes, offset, end);

      Object? lastErr;
      bool sent = false;
      for (int attempt = 0; attempt < 8; attempt++) {
        try {
          await conn.output.add(chunk);
          await conn.output.allSent;
          sent = true;
          break;
        } catch (e) {
          lastErr = e;
          // Wait for EAOutputStream to drain its internal iAP2 socket buffer
          await Future<void>.delayed(Duration(milliseconds: 40 * (attempt + 1)));
        }
      }
      if (!sent) {
        if (lastErr is Exception) throw lastErr;
        if (lastErr is Error) throw lastErr;
        throw StateError('iOS MFi EAOutputStream write failed to $macAddress');
      }

      if (end < bytes.length && Platform.isIOS) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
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
        await conn.close();
      } catch (_) {}
      try {
        conn.dispose();
      } catch (_) {}
    }
  }
}

/// iOS USB / MFi ExternalAccessory Device Delegate powered by
/// `package:flutter_classic_bluetooth` (`EASession` over wired Lightning / USB-C MFi)
/// with an optional `MethodChannel` override for unit testing.
class IosUsbDeviceDelegate implements UsbBulkDeviceDelegate {
  final String devicePath;
  final String mfiProtocol;
  final FlutterClassicBluetooth _classicBluetooth;
  final MethodChannel? _mockChannel;

  BtcConnection? _connection;
  StreamSubscription<Uint8List>? _dataSub;
  final List<int> _rxBuffer = <int>[];
  bool _isOpen = false;
  bool _usingMockChannel = false;

  IosUsbDeviceDelegate({
    required this.devicePath,
    this.mfiProtocol = IosBluetoothDiscoveryService.brotherMfiPtcbpProtocol,
    FlutterClassicBluetooth? classicBluetooth,
    MethodChannel? channel,
  })  : _classicBluetooth = classicBluetooth ?? FlutterClassicBluetooth(),
        _mockChannel = channel;

  factory IosUsbDeviceDelegate.fromDiscovered(
    DiscoveredPrinter printer, {
    FlutterClassicBluetooth? classicBluetooth,
    MethodChannel? channel,
  }) {
    final proto = (printer.metadata['mfiProtocol'] as String?)?.trim() ?? '';
    return IosUsbDeviceDelegate(
      devicePath: printer.identifier,
      mfiProtocol: proto.isNotEmpty
          ? proto
          : IosBluetoothDiscoveryService.brotherMfiPtcbpProtocol,
      classicBluetooth: classicBluetooth,
      channel: channel,
    );
  }

  @override
  bool get isOpen => _isOpen;

  @override
  Future<void> open() async {
    if (_mockChannel != null) {
      final ok = await _mockChannel.invokeMethod<bool>(
        'connectUsb',
        <String, Object?>{
          'devicePath': devicePath,
          'mfiProtocol': mfiProtocol,
        },
      );
      if (ok != true) {
        throw StateError('Failed to open mocked iOS USB device $devicePath');
      }
      _usingMockChannel = true;
      _isOpen = true;
      return;
    }

    final connectUuid =
        Platform.isIOS ? mfiProtocol : IosRfcommEndpointDelegate.sppUuid;
    final conn = await _classicBluetooth.connect(
      address: devicePath,
      uuid: connectUuid,
    );
    _connection = conn;
    _rxBuffer.clear();

    await _dataSub?.cancel();
    _dataSub = conn.input.listen(
      (Uint8List data) {
        if (data.isNotEmpty) {
          _rxBuffer.addAll(data);
        }
      },
      onError: (_) {},
    );

    _isOpen = true;
    if (Platform.isIOS) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  @override
  Future<void> bulkTransferOut(
    Uint8List data, {
    Duration timeout = UsbBulkDeviceDelegate.defaultWriteTimeout,
  }) async {
    if (!isOpen) {
      throw StateError('iOS USB/EA printer device $devicePath is not open');
    }
    if (data.isEmpty) return;

    if (_usingMockChannel && _mockChannel != null) {
      await _mockChannel
          .invokeMethod<void>(
            'writeUsb',
            <String, Object?>{
              'data': data,
              'timeoutMs': timeout.inMilliseconds,
            },
          )
          .timeout(timeout);
      return;
    }

    final conn = _connection;
    if (conn == null) {
      throw StateError('iOS ExternalAccessory session is not open');
    }
    const int maxEaChunk = 512;
    for (int offset = 0; offset < data.length; offset += maxEaChunk) {
      final end = (offset + maxEaChunk < data.length)
          ? offset + maxEaChunk
          : data.length;
      final chunk = Uint8List.sublistView(data, offset, end);
      await conn.output.add(chunk).timeout(timeout);
      await conn.output.allSent.timeout(timeout);
      if (end < data.length && Platform.isIOS) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
    }
  }

  @override
  Future<Uint8List> bulkTransferIn(
    int maxLength, {
    Duration timeout = UsbBulkDeviceDelegate.defaultReadTimeout,
  }) async {
    if (!isOpen) {
      throw StateError('iOS USB/EA printer device $devicePath is not open');
    }
    if (maxLength <= 0) return Uint8List(0);

    if (_usingMockChannel && _mockChannel != null) {
      final received = await _mockChannel
          .invokeMethod<Uint8List>(
            'readUsb',
            <String, Object?>{
              'maxLength': maxLength,
              'timeoutMs': timeout.inMilliseconds.clamp(50, 2000),
            },
          )
          .timeout(timeout);
      return received ?? Uint8List(0);
    }

    final deadline =
        DateTime.now().add(Duration(milliseconds: timeout.inMilliseconds.clamp(50, 1000)));
    while (_rxBuffer.isEmpty && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    if (_rxBuffer.isEmpty) {
      return Uint8List(0);
    }

    final takeCount = _rxBuffer.length < maxLength ? _rxBuffer.length : maxLength;
    final out = Uint8List.fromList(_rxBuffer.sublist(0, takeCount));
    _rxBuffer.removeRange(0, takeCount);
    return out;
  }

  @override
  Future<void> close() async {
    _isOpen = false;
    await _dataSub?.cancel();
    _dataSub = null;
    _rxBuffer.clear();

    if (_usingMockChannel && _mockChannel != null) {
      _usingMockChannel = false;
      try {
        await _mockChannel.invokeMethod<void>('disconnectUsb');
      } catch (_) {}
      return;
    }

    final conn = _connection;
    _connection = null;
    if (conn != null) {
      try {
        await conn.close();
      } catch (_) {}
      try {
        conn.dispose();
      } catch (_) {}
    }
  }
}
