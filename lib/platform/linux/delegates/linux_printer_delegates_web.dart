import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:another_brother_native/brother_printer.dart';

import '../adapters/linux_printer_adapters_web.dart';

/// Web Bluetooth / Web Serial / WebUSB Delegate implementations for Flutter Web.
///
/// Exported via conditional export from `linux_printer_delegates.dart` when
/// compiled for the Web (`dart.library.js_interop`).
class LinuxBleGattDeviceDelegate extends BleGattDeviceDelegate {
  static final Map<String, ({JSObject server, JSObject readChar, JSObject writeChar})>
      _cachedSessions =
      <String, ({JSObject server, JSObject readChar, JSObject writeChar})>{};

  final String macAddress;
  final String? localName;
  final List<String> candidateMacs;

  JSObject? _gattServer;
  JSObject? _readChar;
  JSObject? _writeChar;
  bool _isConnected = false;
  final StreamController<Uint8List> _notifyController =
      StreamController<Uint8List>.broadcast();

  LinuxBleGattDeviceDelegate({
    required this.macAddress,
    this.localName,
    List<String>? candidateMacs,
  }) : candidateMacs = candidateMacs ?? <String>[macAddress];

  factory LinuxBleGattDeviceDelegate.fromDiscovered(DiscoveredPrinter printer) {
    return LinuxBleGattDeviceDelegate(
      macAddress: printer.identifier,
      localName: printer.metadata['localName'] as String? ?? printer.modelName,
    );
  }

  @override
  bool get isConnected => _isConnected;

  @override
  Future<void> connect() async {
    final sw = Stopwatch()..start();
    // Fast-path: Reuse already-connected GATT server and resolved characteristics
    // so subsequent prints don't pay the 3-8 second BlueZ GATT discovery latency.
    final cacheKey = macAddress.isNotEmpty ? macAddress : (localName ?? '');
    final cached = _cachedSessions[cacheKey] ??
        (localName != null ? _cachedSessions[localName!] : null);
    if (cached != null) {
      final serverConnected =
          (cached.server['connected'] as JSBoolean?)?.toDart ?? false;
      if (serverConnected) {
        _gattServer = cached.server;
        _readChar = cached.readChar;
        _writeChar = cached.writeChar;
        _isConnected = true;
        // ignore: avoid_print
        print('[WebBLE] Reused cached GATT session in ${sw.elapsedMilliseconds}ms');
        return;
      }
      _cachedSessions.remove(cacheKey);
      if (localName != null) {
        _cachedSessions.remove(localName!);
      }
    }

    // Reuse the BluetoothDevice handle selected during "Scan BLE", or prompt if not cached
    JSObject? device = WebHardwareHandleRegistry.bleDevices[macAddress] ??
        (localName != null ? WebHardwareHandleRegistry.bleDevices[localName!] : null);
    if (device == null) {
      final nav = globalContext['navigator'] as JSObject?;
      final bt = nav?['bluetooth'] as JSObject?;
      if (bt == null) {
        throw UnsupportedError(
          'Web Bluetooth API (navigator.bluetooth) is not available in this browser. '
          'Use a Chromium-based browser over HTTPS/localhost or use a Simulated printer.',
        );
      }

      final services =
          <JSString>[BleGattDeviceDelegate.brotherServiceUuid.toJS].toJS;
      final options = JSObject()
        ..['filters'] = <JSObject>[
          JSObject()..['services'] = services,
        ].toJS
        ..['optionalServices'] = services;

      device = await bt
          .callMethod<JSPromise<JSObject>>('requestDevice'.toJS, options)
          .toDart;
      if (macAddress.isNotEmpty) {
        WebHardwareHandleRegistry.bleDevices[macAddress] = device;
      }
      if (localName != null && localName!.isNotEmpty) {
        WebHardwareHandleRegistry.bleDevices[localName!] = device;
      }
    }

    final gatt = device['gatt'] as JSObject?;
    if (gatt == null) {
      throw StateError('Selected Web Bluetooth device does not expose GATT');
    }

    // ignore: avoid_print
    print('[WebBLE] Calling gatt.connect() at ${sw.elapsedMilliseconds}ms...');
    _gattServer =
        await gatt.callMethod<JSPromise<JSObject>>('connect'.toJS).toDart;
    // ignore: avoid_print
    print('[WebBLE] gatt.connect() resolved at ${sw.elapsedMilliseconds}ms. Calling getPrimaryService...');

    JSObject service;
    try {
      // On Linux BlueZ, if the device was previously marked Connected=true with ServicesResolved=false,
      // Chrome's getPrimaryService() can wait indefinitely for BlueZ to emit ServicesResolved=true.
      // Time out after 4 seconds and cycle gatt.disconnect() -> gatt.connect() to force BlueZ GATT discovery.
      service = await _gattServer!
          .callMethod<JSPromise<JSObject>>(
            'getPrimaryService'.toJS,
            BleGattDeviceDelegate.brotherServiceUuid.toJS,
          )
          .toDart
          .timeout(const Duration(seconds: 4));
    } on TimeoutException {
      // ignore: avoid_print
      print('[WebBLE] getPrimaryService() timed out waiting for BlueZ ServicesResolved; cycling GATT connection...');
      try {
        _gattServer?.callMethod<JSAny?>('disconnect'.toJS);
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 300));
      _gattServer =
          await gatt.callMethod<JSPromise<JSObject>>('connect'.toJS).toDart;
      service = await _gattServer!
          .callMethod<JSPromise<JSObject>>(
            'getPrimaryService'.toJS,
            BleGattDeviceDelegate.brotherServiceUuid.toJS,
          )
          .toDart
          .timeout(const Duration(seconds: 10));
    }
    // ignore: avoid_print
    print('[WebBLE] getPrimaryService() resolved at ${sw.elapsedMilliseconds}ms. Resolving characteristics...');

    _readChar = await service
        .callMethod<JSPromise<JSObject>>(
          'getCharacteristic'.toJS,
          BleGattDeviceDelegate.brotherReadCharacteristicUuid.toJS,
        )
        .toDart;
    _writeChar = await service
        .callMethod<JSPromise<JSObject>>(
          'getCharacteristic'.toJS,
          BleGattDeviceDelegate.brotherWriteCharacteristicUuid.toJS,
        )
        .toDart;
    // ignore: avoid_print
    print('[WebBLE] Characteristics resolved at ${sw.elapsedMilliseconds}ms.');

    final sessionEntry = (
      server: _gattServer!,
      readChar: _readChar!,
      writeChar: _writeChar!,
    );
    if (cacheKey.isNotEmpty) {
      _cachedSessions[cacheKey] = sessionEntry;
    }
    if (localName != null && localName!.isNotEmpty) {
      _cachedSessions[localName!] = sessionEntry;
    }
    _isConnected = true;
  }

  @override
  Future<void> writeCharacteristic(
    Uint8List chunk, {
    bool withoutResponse = true,
  }) async {
    if (!_isConnected || _writeChar == null) {
      throw StateError('Web Bluetooth GATT connection is not open');
    }
    if (chunk.isEmpty) return;

    // Inspect the characteristic's GATT properties (`characteristic.properties`)
    // because Brother's RJ-4250WB write characteristic (`a76eb9e2-f3ac-4990-84cf-3a94d2426b2b`)
    // only sets the `"write"` property (`writeWithResponse == true`, `writeWithoutResponse == false`).
    // Calling `writeValueWithoutResponse` on a `"write"`-only characteristic in Chrome throws:
    // `NotSupportedError: GATT operation failed for unknown reason.`
    final props = _writeChar!['properties'] as JSObject?;
    final supportsWriteWithoutResponse =
        (props?['writeWithoutResponse'] as JSBoolean?)?.toDart ?? false;

    final jsData = chunk.toJS;
    try {
      if (withoutResponse &&
          supportsWriteWithoutResponse &&
          _writeChar!.has('writeValueWithoutResponse')) {
        await _writeChar!
            .callMethod<JSPromise<JSAny?>>(
              'writeValueWithoutResponse'.toJS,
              jsData,
            )
            .toDart;
      } else if (_writeChar!.has('writeValueWithResponse')) {
        await _writeChar!
            .callMethod<JSPromise<JSAny?>>(
              'writeValueWithResponse'.toJS,
              jsData,
            )
            .toDart;
      } else {
        await _writeChar!
            .callMethod<JSPromise<JSAny?>>('writeValue'.toJS, jsData)
            .toDart;
      }
    } catch (e) {
      throw StateError(
        'BLE GATT write (${chunk.length}B, withoutResponse=$supportsWriteWithoutResponse) failed: $e',
      );
    }
  }

  @override
  Future<Uint8List> readCharacteristic({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (!_isConnected || _readChar == null) {
      throw StateError('Web Bluetooth GATT connection is not open');
    }
    try {
      final dataView = await _readChar!
          .callMethod<JSPromise<JSDataView>>('readValue'.toJS)
          .toDart;
      final byteData = dataView.toDart;
      return byteData.buffer.asUint8List(
        byteData.offsetInBytes,
        byteData.lengthInBytes,
      );
    } catch (e) {
      throw StateError('BLE GATT readValue failed: $e');
    }
  }

  @override
  Stream<Uint8List> get characteristicValueStream => _notifyController.stream;

  @override
  Future<void> disconnect() async {
    _isConnected = false;
    // Note: Do NOT call `_gattServer.disconnect()` on Linux/BlueZ Web Bluetooth!
    // Dual-mode Brother printers (like RJ-4250WB) resolve their BLE RPA to their public
    // BR/EDR MAC (`F8:5B:3B:70:BF:57`) upon LE Secure Connections pairing. If the BLE
    // link is explicitly disconnected, BlueZ attempts a BR/EDR Classic reconnect on the
    // next `gatt.connect()` (`br-connection-profile-unavailable`), causing subsequent
    // Web Bluetooth GATT calls to fail with `NotSupportedError: GATT operation failed`.
    _gattServer = null;
    _readChar = null;
    _writeChar = null;
  }
}

/// Web Serial API fallback for Bluetooth Classic SPP / Serial endpoints on Web.
class LinuxRfcommEndpointDelegate implements StreamEndpointDelegate {
  final String macAddress;
  final int? channel;
  final int activeChannel = 1;

  JSObject? _port;
  JSObject? _reader;
  bool _isOpen = false;
  final StreamController<Uint8List> _inputController =
      StreamController<Uint8List>.broadcast();

  LinuxRfcommEndpointDelegate({
    required this.macAddress,
    this.channel,
  });

  @override
  bool get isOpen => _isOpen;

  @override
  Future<void> open() async {
    _port = WebHardwareHandleRegistry.serialPorts[macAddress];
    if (_port == null) {
      final nav = globalContext['navigator'] as JSObject?;
      final serial = nav?['serial'] as JSObject?;
      if (serial == null) {
        throw UnsupportedError(
          'Direct AF_BLUETOOTH RFCOMM sockets are not supported in browser sandboxes, '
          'and Web Serial API (navigator.serial) is unavailable in this browser. '
          'Use a desktop Chromium browser or test with "Add Simulated Printer".',
        );
      }

      _port = await serial
          .callMethod<JSPromise<JSObject>>('requestPort'.toJS)
          .toDart;
      WebHardwareHandleRegistry.serialPorts[macAddress] = _port!;
    }

    final openOpts = JSObject()..['baudRate'] = 115200.toJS;
    await _port!.callMethod<JSPromise<JSAny?>>('open'.toJS, openOpts).toDart;
    _isOpen = true;
    _startReadLoop();
  }

  void _startReadLoop() {
    Future<void>(() async {
      final readable = _port?['readable'] as JSObject?;
      if (readable == null) return;
      _reader = readable.callMethod<JSObject>('getReader'.toJS);
      try {
        while (_isOpen && _reader != null) {
          final res = await _reader!
              .callMethod<JSPromise<JSObject>>('read'.toJS)
              .toDart;
          final done = (res['done'] as JSBoolean?)?.toDart ?? true;
          if (done) break;
          final val = res['value'] as JSUint8Array?;
          if (val != null) {
            _inputController.add(Uint8List.fromList(val.toDart));
          }
        }
      } catch (_) {
      } finally {
        try {
          _reader?.callMethod<JSAny?>('releaseLock'.toJS);
        } catch (_) {}
      }
    });
  }

  @override
  Future<void> writeBytes(Uint8List bytes) async {
    if (!_isOpen || _port == null) {
      throw StateError('Web Serial port is not open');
    }
    if (bytes.isEmpty) return;
    final writable = _port!['writable'] as JSObject?;
    if (writable == null) {
      throw StateError('Web Serial port is not writable');
    }
    final writer = writable.callMethod<JSObject>('getWriter'.toJS);
    try {
      await writer
          .callMethod<JSPromise<JSAny?>>('write'.toJS, bytes.toJS)
          .toDart;
    } finally {
      writer.callMethod<JSAny?>('releaseLock'.toJS);
    }
  }

  @override
  Stream<Uint8List> get inputStream => _inputController.stream;

  @override
  Future<void> close() async {
    _isOpen = false;
    try {
      await _reader?.callMethod<JSPromise<JSAny?>>('cancel'.toJS).toDart;
    } catch (_) {}
    _reader = null;
    try {
      await _port?.callMethod<JSPromise<JSAny?>>('close'.toJS).toDart;
    } catch (_) {}
    _port = null;
  }
}

/// WebUSB API implementation of [UsbBulkDeviceDelegate] for Brother USB printers (`vendorId: 0x04f9`).
class LinuxUsbDeviceDelegate implements UsbBulkDeviceDelegate {
  final String devicePath;
  final int interfaceNumber;
  final int altSetting;
  final int endpointOut;
  final int endpointIn;

  JSObject? _usbDevice;
  bool _isOpen = false;

  LinuxUsbDeviceDelegate({
    required this.devicePath,
    this.interfaceNumber = 0,
    this.altSetting = 0,
    this.endpointOut = 0x02,
    this.endpointIn = 0x81,
  });

  factory LinuxUsbDeviceDelegate.fromDiscovered(DiscoveredPrinter printer) {
    final meta = printer.metadata;
    return LinuxUsbDeviceDelegate(
      devicePath: printer.identifier,
      interfaceNumber: (meta['interfaceNumber'] as int?) ?? 0,
      altSetting: (meta['altSetting'] as int?) ?? 0,
      endpointOut: (meta['epOut'] as int?) ?? 0x02,
      endpointIn: (meta['epIn'] as int?) ?? 0x81,
    );
  }

  @override
  bool get isOpen => _isOpen && _usbDevice != null;

  @override
  Future<void> open() async {
    _usbDevice = WebHardwareHandleRegistry.usbDevices[devicePath];
    if (_usbDevice == null) {
      final nav = globalContext['navigator'] as JSObject?;
      final usb = nav?['usb'] as JSObject?;
      if (usb == null) {
        throw UnsupportedError(
          'WebUSB API (navigator.usb) is not available in this browser. '
          'Use a Chromium-based browser over HTTPS/localhost or use a Simulated printer.',
        );
      }

      final filter = JSObject()
        ..['vendorId'] = UsbBulkDeviceDelegate.brotherVendorId.toJS;
      final options = JSObject()..['filters'] = <JSObject>[filter].toJS;
      _usbDevice = await usb
          .callMethod<JSPromise<JSObject>>('requestDevice'.toJS, options)
          .toDart;
      WebHardwareHandleRegistry.usbDevices[devicePath] = _usbDevice!;
    }

    final vid = ((_usbDevice!['vendorId'] as JSNumber?)?.toDartInt ?? 0x04f9)
        .toRadixString(16)
        .padLeft(4, '0');
    final pid = ((_usbDevice!['productId'] as JSNumber?)?.toDartInt ?? 0)
        .toRadixString(16)
        .padLeft(4, '0');
    final productName =
        (_usbDevice!['productName'] as JSString?)?.toDart.trim() ??
            'Brother USB ($vid:$pid)';

    try {
      await _usbDevice!.callMethod<JSPromise<JSAny?>>('open'.toJS).toDart;
    } catch (e) {
      final errStr = e.toString();
      if (errStr.contains('SecurityError') || errStr.contains('Access denied')) {
        throw StateError(
          'WebUSB Permission Denied opening $productName (USB ID $vid:$pid): $e\n'
          'On Linux, Chrome opens the raw /dev/bus/usb/<BUS>/<DEV> node. Grant read/write permission by running:\n'
          '  1) Find bus/device: lsusb -d $vid:$pid\n'
          '  2) Grant permission: sudo chmod a+rw /dev/bus/usb/\$(lsusb -d $vid:$pid | awk \'{print \$2"/"substr(\$4,1,3)}\')\n'
          '  (Or add a permanent udev rule: echo \'SUBSYSTEM=="usb", ATTR{idVendor}=="04f9", MODE="0666", GROUP="plugdev"\' | sudo tee /etc/udev/rules.d/99-brother-webusb.rules && sudo udevadm control --reload-rules && sudo udevadm trigger)',
        );
      }
      rethrow;
    }

    if (_usbDevice!['configuration'] == null) {
      await _usbDevice!
          .callMethod<JSPromise<JSAny?>>('selectConfiguration'.toJS, 1.toJS)
          .toDart;
    }

    try {
      await _usbDevice!
          .callMethod<JSPromise<JSAny?>>(
            'claimInterface'.toJS,
            interfaceNumber.toJS,
          )
          .toDart;
    } catch (e) {
      final errStr = e.toString();
      if (errStr.contains('NetworkError') || errStr.contains('claimInterface')) {
        throw StateError(
          'WebUSB could not claim USB Interface $interfaceNumber on $productName ($vid:$pid): $e\n'
          'A Linux kernel driver (usblp) or daemon (ipp-usb) is holding the USB interface. Release it by running:\n'
          '  sudo systemctl stop ipp-usb && sudo modprobe -r usblp',
        );
      }
      rethrow;
    }

    await _usbDevice!
        .callMethod<JSPromise<JSAny?>>(
          'selectAlternateInterface'.toJS,
          interfaceNumber.toJS,
          altSetting.toJS,
        )
        .toDart;
    _isOpen = true;
  }

  @override
  Future<void> bulkTransferOut(
    Uint8List data, {
    Duration timeout = UsbBulkDeviceDelegate.defaultWriteTimeout,
  }) async {
    if (!isOpen) {
      throw StateError('WebUSB printer device is not open');
    }
    if (data.isEmpty) return;
    final epNum = endpointOut & 0x0F;
    await _usbDevice!
        .callMethod<JSPromise<JSObject>>(
          'transferOut'.toJS,
          epNum.toJS,
          data.toJS,
        )
        .toDart;
  }

  @override
  Future<Uint8List> bulkTransferIn(
    int maxLength, {
    Duration timeout = UsbBulkDeviceDelegate.defaultReadTimeout,
  }) async {
    if (!isOpen) {
      throw StateError('WebUSB printer device is not open');
    }
    if (maxLength <= 0) return Uint8List(0);
    final epNum = endpointIn & 0x0F;
    final res = await _usbDevice!
        .callMethod<JSPromise<JSObject>>(
          'transferIn'.toJS,
          epNum.toJS,
          maxLength.toJS,
        )
        .toDart;
    final dataView = res['data'] as JSDataView?;
    if (dataView == null) return Uint8List(0);
    final byteData = dataView.toDart;
    return Uint8List.fromList(
      byteData.buffer.asUint8List(
        byteData.offsetInBytes,
        byteData.lengthInBytes,
      ),
    );
  }

  @override
  Future<void> close() async {
    _isOpen = false;
    if (_usbDevice != null) {
      try {
        await _usbDevice!
            .callMethod<JSPromise<JSAny?>>(
              'releaseInterface'.toJS,
              interfaceNumber.toJS,
            )
            .toDart;
      } catch (_) {}
      try {
        await _usbDevice!.callMethod<JSPromise<JSAny?>>('close'.toJS).toDart;
      } catch (_) {}
      _usbDevice = null;
    }
  }
}

