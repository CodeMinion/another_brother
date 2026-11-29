import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:another_brother_native/brother_printer.dart';

/// Shared cache of authorized browser hardware handles (`BluetoothDevice`, `USBDevice`, `SerialPort`)
/// selected during a user-initiated "Scan" button click in Chrome, keyed by `DiscoveredPrinter.identifier`.
class WebHardwareHandleRegistry {
  static final Map<String, JSObject> bleDevices = <String, JSObject>{};
  static final Map<String, JSObject> usbDevices = <String, JSObject>{};
  static final Map<String, JSObject> serialPorts = <String, JSObject>{};
}

/// Web Bluetooth Discovery Service (`navigator.bluetooth.requestDevice`).
///
/// When triggered by clicking "Scan BLE" in Chrome, opens the browser's Web Bluetooth
/// device chooser filtered by Brother's BLE Printer Service UUID
/// (`a76eb9e0-f3ac-4990-84cf-3a94d2426b2b`) and common Brother printer name prefixes
/// (`RJ-`, `QL-`, `PT-`, `TD-`, `PJ-`, `MW-`).
class LinuxBleDiscoveryService implements PrinterDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(milliseconds: 3000),
  }) async* {
    final nav = globalContext['navigator'] as JSObject?;
    final bt = nav?['bluetooth'] as JSObject?;
    if (bt == null) {
      // ignore: avoid_print
      print(
        '[WebBLE] navigator.bluetooth is null. Enable chrome://flags/#enable-web-bluetooth '
        'or chrome://flags/#enable-experimental-web-platform-features in this Chrome profile.',
      );
      return;
    }

    final seenIds = <String>{};

    // 1. Call `requestDevice` FIRST synchronously within the user gesture handler
    //    so Chrome's transient user activation is never delayed by `getDevices()`.
    try {
      final services =
          <JSString>[BleGattDeviceDelegate.brotherServiceUuid.toJS].toJS;
      final options = JSObject()
        ..['filters'] = <JSObject>[
          JSObject()..['services'] = services,
        ].toJS
        ..['optionalServices'] = services;

      final device = await bt
          .callMethod<JSPromise<JSObject>>('requestDevice'.toJS, options)
          .toDart;
      final printer = _registerBleDevice(device);
      if (printer != null && seenIds.add(printer.identifier)) {
        yield printer;
      }
    } catch (e) {
      // ignore: avoid_print
      print(
        '[WebBLE] navigator.bluetooth.requestDevice failed: $e\n'
        'If the Web Bluetooth chooser did not open on Linux Chrome, open '
        'chrome://flags/#enable-experimental-web-platform-features (or '
        'chrome://flags/#enable-web-bluetooth) in THIS Chrome window, set it to Enabled, and click Relaunch.',
      );
    }

    // 2. Also yield any already-authorized Web Bluetooth devices if `getDevices()` is available
    //    and `requestDevice` did not yield a device (e.g., called without user gesture).
    if (seenIds.isEmpty && bt.has('getDevices')) {
      try {
        final existing = await bt
            .callMethod<JSPromise<JSArray<JSObject>>>('getDevices'.toJS)
            .toDart;
        for (final dev in existing.toDart) {
          final printer = _registerBleDevice(dev);
          if (printer != null && seenIds.add(printer.identifier)) {
            yield printer;
          }
        }
      } catch (_) {}
    }
  }

  static DiscoveredPrinter? _registerBleDevice(JSObject device) {
    final rawId = (device['id'] as JSString?)?.toDart ?? '';
    final rawName = (device['name'] as JSString?)?.toDart ?? '';
    if (rawId.isEmpty && rawName.isEmpty) return null;
    final id = rawId.isNotEmpty ? rawId : rawName;
    final displayName =
        rawName.isNotEmpty ? rawName : 'Brother BLE Printer ($id)';
    WebHardwareHandleRegistry.bleDevices[id] = device;
    if (rawName.isNotEmpty) {
      WebHardwareHandleRegistry.bleDevices[rawName] = device;
    }
    return DiscoveredPrinter(
      modelName: displayName,
      identifier: id,
      portType: PrinterPortType.ble,
      metadata: <String, dynamic>{
        'localName': displayName,
        'macAddress': id,
        'webBluetooth': true,
      },
    );
  }
}

/// WebUSB Discovery Service (`navigator.usb.getDevices` + `navigator.usb.requestDevice`).
///
/// Discovers Brother Industries (`vendorId == 0x04f9`) USB printers in Chrome via WebUSB.
class LinuxUsbDiscoveryService implements PrinterDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 2),
  }) async* {
    final nav = globalContext['navigator'] as JSObject?;
    final usb = nav?['usb'] as JSObject?;
    if (usb == null) return;

    final seenIds = <String>{};

    // 1. Check already-paired WebUSB devices (`navigator.usb.getDevices()`)
    try {
      final devices = await usb
          .callMethod<JSPromise<JSArray<JSObject>>>('getDevices'.toJS)
          .toDart;
      for (final dev in devices.toDart) {
        final vid = (dev['vendorId'] as JSNumber?)?.toDartInt ?? 0;
        if (vid != UsbBulkDeviceDelegate.brotherVendorId) continue;
        final printer = _registerUsbDevice(dev);
        if (seenIds.add(printer.identifier)) {
          yield printer;
        }
      }
    } catch (_) {}

    // 2. Prompt Chrome's WebUSB chooser when triggered by a user click on "Scan USB"
    try {
      final filter = JSObject()
        ..['vendorId'] = UsbBulkDeviceDelegate.brotherVendorId.toJS;
      final options = JSObject()..['filters'] = <JSObject>[filter].toJS;
      final device = await usb
          .callMethod<JSPromise<JSObject>>('requestDevice'.toJS, options)
          .toDart;
      final printer = _registerUsbDevice(device);
      if (seenIds.add(printer.identifier)) {
        yield printer;
      }
    } catch (_) {
      // Ignore if called without a user gesture (e.g. initState) or user cancels dialog.
    }
  }

  static DiscoveredPrinter _registerUsbDevice(JSObject dev) {
    final vid = (dev['vendorId'] as JSNumber?)?.toDartInt ?? 0x04f9;
    final pid = (dev['productId'] as JSNumber?)?.toDartInt ?? 0;
    final productName = (dev['productName'] as JSString?)?.toDart.trim() ?? '';
    final serialNumber =
        (dev['serialNumber'] as JSString?)?.toDart.trim() ?? '';
    final vidHex = vid.toRadixString(16).padLeft(4, '0');
    final pidHex = pid.toRadixString(16).padLeft(4, '0');
    final id = serialNumber.isNotEmpty
        ? 'webusb:$vidHex:$pidHex:$serialNumber'
        : 'webusb:$vidHex:$pidHex';
    final name = productName.isNotEmpty
        ? productName
        : 'Brother USB Printer ($vidHex:$pidHex)';

    WebHardwareHandleRegistry.usbDevices[id] = dev;
    return DiscoveredPrinter(
      modelName: name,
      identifier: id,
      portType: PrinterPortType.usb,
      metadata: <String, dynamic>{
        'devicePath': id,
        'mode': 'webusb',
        'vendorId': '0x$vidHex',
        'productId': '0x$pidHex',
        'serial': serialNumber,
      },
    );
  }
}

/// Web Serial Discovery Service (`navigator.serial.getPorts` + `navigator.serial.requestPort`)
/// for Bluetooth Classic SPP virtual serial ports on desktop Chrome.
class LinuxBluetoothDiscoveryService implements PrinterDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 4),
  }) async* {
    final nav = globalContext['navigator'] as JSObject?;
    final serial = nav?['serial'] as JSObject?;
    if (serial == null) return;

    final seenIds = <String>{};

    // 1. Check already-authorized Web Serial ports
    try {
      final ports = await serial
          .callMethod<JSPromise<JSArray<JSObject>>>('getPorts'.toJS)
          .toDart;
      int idx = 0;
      for (final port in ports.toDart) {
        final printer = _registerSerialPort(port, idx++);
        if (seenIds.add(printer.identifier)) {
          yield printer;
        }
      }
    } catch (_) {}

    // 2. Prompt Chrome's Web Serial port chooser on user click ("Scan Bluetooth")
    try {
      final port = await serial
          .callMethod<JSPromise<JSObject>>('requestPort'.toJS)
          .toDart;
      final printer = _registerSerialPort(port, seenIds.length);
      if (seenIds.add(printer.identifier)) {
        yield printer;
      }
    } catch (_) {
      // Ignore if called without user gesture or cancelled.
    }
  }

  static DiscoveredPrinter _registerSerialPort(JSObject port, int index) {
    String id = 'webserial:port-$index';
    String label = 'Brother Serial / BT SPP Port #${index + 1}';
    try {
      if (port.has('getInfo')) {
        final info = port.callMethod<JSObject>('getInfo'.toJS);
        final vid = (info['usbVendorId'] as JSNumber?)?.toDartInt;
        final pid = (info['usbProductId'] as JSNumber?)?.toDartInt;
        final btClass =
            (info['bluetoothServiceClassId'] as JSString?)?.toDart ?? '';
        if (vid != null && pid != null) {
          final vHex = vid.toRadixString(16).padLeft(4, '0');
          final pHex = pid.toRadixString(16).padLeft(4, '0');
          id = 'webserial:$vHex:$pHex';
          label = 'Brother Serial Port ($vHex:$pHex)';
        } else if (btClass.isNotEmpty) {
          id = 'webserial:bt-$index';
          label = 'Brother Bluetooth SPP ($btClass)';
        }
      }
    } catch (_) {}

    WebHardwareHandleRegistry.serialPorts[id] = port;
    return DiscoveredPrinter(
      modelName: label,
      identifier: id,
      portType: PrinterPortType.bluetoothClassic,
      metadata: <String, dynamic>{
        'webSerial': true,
      },
    );
  }
}

/// Web Wi-Fi Discovery Service stub (browsers block raw UDP SNMP port 161 broadcast & mDNS).
class LinuxWifiDiscoveryService extends WifiDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 2),
  }) async* {
    // Raw UDP SNMPv1 broadcast (port 161) and Avahi mDNS are not permitted in browser sandboxes.
  }
}

