import 'dart:async';

import 'package:another_brother_native/brother_printer.dart';
import 'package:bluetooth_classic/bluetooth_classic.dart';
import 'package:bluetooth_classic/models/device.dart' as bt_classic;
import 'package:flutter_android_usb_bulk_transfer/flutter_android_usb_bulk_transfer.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:universal_io/io.dart';

import '../../shared/brother_wifi_discovery_hints.dart';
import '../../shared/enhanced_wifi_discovery.dart';

/// Requests Android runtime Bluetooth and Location permissions via
/// `package:permission_handler`.
///
/// Safely ignored in widget/unit test environments or when the platform
/// channel is not mocked.
Future<void> requestAndroidBluetoothPermissions() async {
  try {
    await <Permission>[
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();
  } catch (_) {
    // Ignore if running in a unit test environment without permission_handler mock.
  }
}

/// Android Bluetooth Classic (RFCOMM / SPP) Discovery Service powered by
/// `package:bluetooth_classic` and `package:permission_handler`.
///
/// Mirrors `com.brother.ptouch.sdk.connection.BluetoothConnection.getPrinterDevice()`
/// (`extracted/classes.jar`) by requesting Android Bluetooth permissions via
/// `permission_handler` and querying bonded/paired devices
/// (`BluetoothClassic.getPairedDevices()`) as well as listening to
/// `onDeviceDiscovered()` during an active scan.
class AndroidBluetoothDiscoveryService implements PrinterDiscoveryService {
  final BluetoothClassic _bluetoothClassic;

  /// Cached broadcast stream wrapping `BluetoothClassic.onDeviceDiscovered()`,
  /// because `package:bluetooth_classic` uses a single-subscription
  /// `StreamController` on a global singleton `BluetoothClassicPlatform.instance`.
  static Stream<bt_classic.Device>? _sharedDiscoveryBroadcastStream;

  AndroidBluetoothDiscoveryService({BluetoothClassic? bluetoothClassic})
    : _bluetoothClassic = bluetoothClassic ?? BluetoothClassic();

  Stream<bt_classic.Device> _getDiscoveryBroadcastStream() {
    return _sharedDiscoveryBroadcastStream ??= _bluetoothClassic
        .onDeviceDiscovered()
        .asBroadcastStream();
  }

  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 4),
  }) async* {
    final seenMacs = <String>{};

    await requestAndroidBluetoothPermissions();

    // 1. Yield paired/bonded Bluetooth Classic devices immediately
    try {
      final paired = await _bluetoothClassic.getPairedDevices();
      for (final bt_classic.Device device in paired) {
        final mac = device.address.trim().toUpperCase();
        if (mac.isEmpty || !seenMacs.add(mac)) continue;
        final name = (device.name ?? '').trim();
        yield DiscoveredPrinter(
          modelName: name.isNotEmpty ? name : 'Bluetooth Printer ($mac)',
          identifier: mac,
          portType: PrinterPortType.bluetoothClassic,
          metadata: <String, dynamic>{
            'macAddress': mac,
            'bonded': true,
            'platform': 'android',
          },
        );
      }
    } catch (_) {
      // Ignore if Bluetooth adapter is disabled or unavailable.
    }

    // Matching com.brother.ptouch.sdk.connection.BluetoothConnection.getPrinterDevice():
    // if paired/bonded Bluetooth Classic devices are already available, return them
    // immediately without running an active radio discovery scan right before connecting.
    if (seenMacs.isNotEmpty) {
      return;
    }

    // 2. Fallback: run a short discovery scan if no paired devices were returned
    StreamSubscription<bt_classic.Device>? sub;
    final discoveredQueue = <DiscoveredPrinter>[];
    try {
      sub = _getDiscoveryBroadcastStream().listen((bt_classic.Device device) {
        final mac = device.address.trim().toUpperCase();
        if (mac.isEmpty || !seenMacs.add(mac)) return;
        final name = (device.name ?? '').trim();
        discoveredQueue.add(
          DiscoveredPrinter(
            modelName: name.isNotEmpty ? name : 'Bluetooth Printer ($mac)',
            identifier: mac,
            portType: PrinterPortType.bluetoothClassic,
            metadata: <String, dynamic>{
              'macAddress': mac,
              'bonded': false,
              'platform': 'android',
            },
          ),
        );
      });

      await _bluetoothClassic.startScan();
      final waitMs = timeout.inMilliseconds.clamp(200, 3000);
      await Future<void>.delayed(Duration(milliseconds: waitMs));
    } catch (_) {
      // Ignore scan errors if discovery is unsupported.
    } finally {
      try {
        await _bluetoothClassic.stopScan();
      } catch (_) {}
      await sub?.cancel();
    }

    for (final printer in discoveredQueue) {
      yield printer;
    }
  }
}

/// Android BLE Discovery Service powered by `package:flutter_blue_plus`.
///
/// Mirrors `com.brother.ptouch.sdk.BLEDeviceSearcher` (`extracted/classes.jar`):
/// - Scans with `AndroidScanMode.lowLatency`
/// - Matches Brother's BLE Service UUID (`a76eb9e0-f3ac-4990-84cf-3a94d2426b2b`)
///   or Brother printer advertising local names (`RJ-`, `QL-`, `PT-`, `TD-`, `PJ-`, `MW-`)
/// - Extracts `advertisementData.advName` / `device.platformName` (`localName`) and
///   hardware MAC address (`device.remoteId.str`).
class AndroidBleDiscoveryService implements PrinterDiscoveryService {
  static const List<String> _brotherPrefixes = <String>[
    'RJ-',
    'RJ_',
    'QL-',
    'QL_',
    'PT-',
    'PT_',
    'TD-',
    'PJ-',
    'MW-',
    'BROTHER',
  ];

  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(milliseconds: 3000),
  }) async* {
    await requestAndroidBluetoothPermissions();

    final targetGuid = Guid(BleGattDeviceDelegate.brotherServiceUuid);
    final foundByKey = <String, DiscoveredPrinter>{};

    void recordDevice({
      required String mac,
      required String localName,
      int? rssi,
    }) {
      final cleanMac = mac.trim().toUpperCase();
      final cleanName = localName.trim();
      if (cleanMac.isEmpty && cleanName.isEmpty) return;

      final id = cleanMac.isNotEmpty ? cleanMac : cleanName;
      final dedupKey = cleanName.isNotEmpty ? cleanName : id;
      final displayName = cleanName.isNotEmpty
          ? cleanName
          : 'Brother BLE Printer ($id)';

      foundByKey[dedupKey] = DiscoveredPrinter(
        modelName: displayName,
        identifier: id,
        portType: PrinterPortType.ble,
        metadata: <String, dynamic>{
          'localName': displayName,
          'macAddress': cleanMac,
          if (rssi != null) 'rssi': rssi,
          'platform': 'android',
        },
      );
    }

    // 1. Check already-connected system BLE devices advertising Brother's service
    try {
      final sysDevs = await FlutterBluePlus.systemDevices(<Guid>[targetGuid]);
      for (final dev in sysDevs) {
        final name = dev.advName.isNotEmpty ? dev.advName : dev.platformName;
        if (_isBrotherBleName(name)) {
          recordDevice(mac: dev.remoteId.str, localName: name);
        }
      }
    } catch (_) {}

    // 2. Run a low-latency BLE scan via FlutterBluePlus
    StreamSubscription<List<ScanResult>>? scanSub;
    try {
      scanSub = FlutterBluePlus.scanResults.listen((List<ScanResult> results) {
        for (final result in results) {
          final adv = result.advertisementData;
          final hasBrotherService = adv.serviceUuids.contains(targetGuid);
          final localName = adv.advName.isNotEmpty
              ? adv.advName
              : result.device.platformName;
          final hasBrotherName = _isBrotherBleName(localName);

          if (hasBrotherService || hasBrotherName) {
            recordDevice(
              mac: result.device.remoteId.str,
              localName: localName,
              rssi: result.rssi,
            );
          }
        }
      });

      await FlutterBluePlus.startScan(
        timeout: timeout,
        androidScanMode: AndroidScanMode.lowLatency,
      );
      await Future<void>.delayed(timeout);
    } catch (_) {
      // Ignore if BLE adapter is disabled or unavailable.
    } finally {
      try {
        await FlutterBluePlus.stopScan();
      } catch (_) {}
      await scanSub?.cancel();
    }

    for (final printer in foundByKey.values) {
      yield printer;
    }
  }

  static bool _isBrotherBleName(String name) {
    if (name.isEmpty) return false;
    final upper = name.toUpperCase();
    return _brotherPrefixes.any(upper.startsWith);
  }
}

/// Android Wi-Fi / Network Printer Discovery Service extending cross-platform
/// [WifiDiscoveryService] (pure-Dart SNMPv1 UDP port 161 broadcast & `/24` LAN
/// unicast sweep) with `/proc/net/arp` neighbor harvesting.
class AndroidWifiDiscoveryService extends WifiDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 8),
  }) {
    return discoverBrotherWifiPrinters(
      collectTargets: collectSnmpTargets,
      timeout: timeout,
    );
  }

  @override
  Future<
    ({
      List<InternetAddress> primaryTargets,
      List<InternetAddress> subnetSweepTargets,
    })
  >
  collectSnmpTargets() async {
    final base = await super.collectSnmpTargets();
    final primary = <String, InternetAddress>{
      for (final addr in base.primaryTargets) addr.address: addr,
    };
    final sweep = <String, InternetAddress>{};

    // Rebuild /24 from LAN ifaces only (skip cellular / VPN).
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        if (isNonLanSnmpInterface(iface.name)) continue;
        for (final addr in iface.addresses) {
          final octets = addr.address.split('.');
          if (octets.length != 4) continue;
          final prefix = '${octets[0]}.${octets[1]}.${octets[2]}';
          for (var host = 1; host < 255; host++) {
            final hostIp = '$prefix.$host';
            if (hostIp == addr.address) continue;
            final parsed = InternetAddress.tryParse(hostIp);
            if (parsed != null) sweep[hostIp] = parsed;
          }
        }
      }
    } catch (_) {}

    if (sweep.isEmpty) {
      for (final addr in base.subnetSweepTargets) {
        sweep[addr.address] = addr;
      }
    }

    try {
      final arpFile = File('/proc/net/arp');
      if (await arpFile.exists()) {
        final lines = await arpFile.readAsLines();
        for (int i = 1; i < lines.length; i++) {
          final cols = lines[i].trim().split(RegExp(r'\s+'));
          if (cols.isNotEmpty) {
            final ip = cols.first;
            final parsed = InternetAddress.tryParse(ip);
            if (parsed != null && parsed.type == InternetAddressType.IPv4) {
              primary[ip] = parsed;
              sweep.remove(ip);
            }
          }
        }
      }
    } catch (_) {}

    return (
      primaryTargets: primary.values.toList(),
      subnetSweepTargets: sweep.values.toList(),
    );
  }
}

/// Android USB OTG Printer Discovery Service powered by
/// `package:flutter_android_usb_bulk_transfer`.
///
/// Mirrors `com.brother.ptouch.sdk.connection.UsbConnection.getUsbDevice(UsbManager)`
/// (`extracted/classes.jar`) by calling `FlutterAndroidUsbBulkTransfer.listUsbDevices()`
/// and filtering for Brother Industries (`VENDORID_BROTHER = 1273` / `0x04F9`).
class AndroidUsbDiscoveryService implements PrinterDiscoveryService {
  final FlutterAndroidUsbBulkTransfer _usbBulk;

  AndroidUsbDiscoveryService({FlutterAndroidUsbBulkTransfer? usbBulk})
    : _usbBulk = usbBulk ?? FlutterAndroidUsbBulkTransfer();

  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 2),
  }) async* {
    try {
      final devices = await _usbBulk.listUsbDevices();
      final seenPaths = <String>{};

      for (final Map<String, dynamic> device in devices) {
        final vid = (device['vendorId'] as num?)?.toInt() ?? 0;
        if (vid != UsbBulkDeviceDelegate.brotherVendorId) continue;

        final rawDeviceName = (device['deviceName'] as String? ?? '').trim();
        final deviceId = (device['deviceId'] as num?)?.toInt();
        final deviceName = rawDeviceName.isNotEmpty
            ? rawDeviceName
            : 'usb:${deviceId ?? 0}';
        if (!seenPaths.add(deviceName)) continue;

        final pid = (device['productId'] as num?)?.toInt() ?? 0;
        final vidHex = vid.toRadixString(16).padLeft(4, '0');
        final pidHex = pid.toRadixString(16).padLeft(4, '0');
        final productName = (device['productName'] as String? ?? '').trim();

        yield DiscoveredPrinter(
          modelName: productName.isNotEmpty
              ? productName
              : 'Brother USB Printer ($vidHex:$pidHex)',
          identifier: deviceName,
          portType: PrinterPortType.usb,
          metadata: <String, dynamic>{
            'devicePath': deviceName,
            'deviceId': deviceId,
            'mode': 'flutter_android_usb_bulk_transfer',
            'vendorId': '0x$vidHex',
            'productId': '0x$pidHex',
            'vendorIdInt': vid,
            'productIdInt': pid,
            'platform': 'android',
          },
        );
      }
    } catch (_) {
      // Ignore if USB host service is unavailable or running outside Android.
    }
  }
}
