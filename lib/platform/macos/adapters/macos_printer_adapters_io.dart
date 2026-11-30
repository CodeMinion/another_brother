import 'dart:async';
import 'dart:convert';

import 'package:another_brother_native/brother_printer.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';
import 'package:universal_io/io.dart';

/// macOS Bluetooth Classic (RFCOMM / SPP) Discovery Service powered by
/// `package:flutter_classic_bluetooth`.
///
/// Mirrors `com.brother.ptouch.sdk.connection.BluetoothConnection.getPrinterDevice()`
/// (`extracted/classes.jar`) by querying paired/bonded Bluetooth Classic devices
/// (`FlutterClassicBluetooth.getPairedDevices()`) as well as running a short
/// active discovery scan (`FlutterClassicBluetooth.scan`).
class MacosBluetoothDiscoveryService implements PrinterDiscoveryService {
  final FlutterClassicBluetooth _classicBluetooth;

  MacosBluetoothDiscoveryService({FlutterClassicBluetooth? classicBluetooth})
      : _classicBluetooth = classicBluetooth ?? FlutterClassicBluetooth();

  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 4),
  }) async* {
    final seenMacs = <String>{};

    // 1. Yield paired/bonded Bluetooth Classic devices immediately via flutter_classic_bluetooth
    try {
      final paired = await _classicBluetooth.getPairedDevices();
      for (final BtcDevice device in paired) {
        final mac =
            device.address.trim().replaceAll('-', ':').toUpperCase();
        if (mac.isEmpty || !seenMacs.add(mac)) continue;
        final name = (device.name ?? device.alias ?? '').trim();
        yield DiscoveredPrinter(
          modelName: name.isNotEmpty ? name : 'Bluetooth Printer ($mac)',
          identifier: mac,
          portType: PrinterPortType.bluetoothClassic,
          metadata: <String, dynamic>{
            'macAddress': mac,
            'bonded': device.bondState == BtcBondState.bonded,
            if (device.rssi != null) 'rssi': device.rssi,
            'platform': 'macos',
          },
        );
      }
    } catch (_) {
      // Ignore if Bluetooth adapter is disabled or unavailable.
    }

    // Matching com.brother.ptouch.sdk.connection.BluetoothConnection.getPrinterDevice():
    // if paired/bonded Bluetooth Classic devices were already returned by macOS IOBluetooth,
    // do not start an active IOBluetoothDeviceInquiry baseband scan right before connecting,
    // because an active inquiry holds the radio in inquiry mode and causes subsequent
    // RFCOMM openRFCOMMChannelAsync calls to stall or fail.
    if (seenMacs.isNotEmpty) {
      return;
    }

    // 2. Fallback: run a short discovery scan if no paired devices were returned
    StreamSubscription<BtcDevice>? sub;
    final discoveredQueue = <DiscoveredPrinter>[];
    try {
      sub = _classicBluetooth.discoveryResults.listen((BtcDevice device) {
        final mac =
            device.address.trim().replaceAll('-', ':').toUpperCase();
        if (mac.isEmpty || !seenMacs.add(mac)) return;
        final name = (device.name ?? device.alias ?? '').trim();
        discoveredQueue.add(
          DiscoveredPrinter(
            modelName: name.isNotEmpty ? name : 'Bluetooth Printer ($mac)',
            identifier: mac,
            portType: PrinterPortType.bluetoothClassic,
            metadata: <String, dynamic>{
              'macAddress': mac,
              'bonded': device.bondState == BtcBondState.bonded,
              if (device.rssi != null) 'rssi': device.rssi,
              'platform': 'macos',
            },
          ),
        );
      });

      await _classicBluetooth.startDiscovery();
      final waitMs = timeout.inMilliseconds.clamp(200, 3000);
      await Future<void>.delayed(Duration(milliseconds: waitMs));
    } catch (_) {
      // Ignore scan errors if discovery is unsupported.
    } finally {
      try {
        await _classicBluetooth.stopDiscovery();
      } catch (_) {}
      await sub?.cancel();
    }

    for (final printer in discoveredQueue) {
      yield printer;
    }
  }
}

/// macOS BLE Discovery Service powered by `package:flutter_blue_plus` (CoreBluetooth on Darwin).
///
/// Mirrors `com.brother.ptouch.sdk.BLEDeviceSearcher` (`extracted/classes.jar`):
/// - Scans using macOS CoreBluetooth via `FlutterBluePlus`
/// - Matches Brother's BLE Service UUID (`a76eb9e0-f3ac-4990-84cf-3a94d2426b2b`)
///   or Brother printer advertising local names (`RJ-`, `QL-`, `PT-`, `TD-`, `PJ-`, `MW-`)
/// - Extracts `advertisementData.advName` / `device.platformName` (`localName`) and
///   CoreBluetooth peripheral identifier (`device.remoteId.str`).
class MacosBleDiscoveryService implements PrinterDiscoveryService {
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
    final targetGuid = Guid(BleGattDeviceDelegate.brotherServiceUuid);
    final foundByKey = <String, DiscoveredPrinter>{};

    void recordDevice({
      required String remoteId,
      required String localName,
      int? rssi,
    }) {
      final cleanId = remoteId.trim().toUpperCase();
      final cleanName = localName.trim();
      if (cleanId.isEmpty && cleanName.isEmpty) return;

      final id = cleanId.isNotEmpty ? cleanId : cleanName;
      final dedupKey = cleanName.isNotEmpty ? cleanName : id;
      final displayName =
          cleanName.isNotEmpty ? cleanName : 'Brother BLE Printer ($id)';

      foundByKey[dedupKey] = DiscoveredPrinter(
        modelName: displayName,
        identifier: id,
        portType: PrinterPortType.ble,
        metadata: <String, dynamic>{
          'localName': displayName,
          'macAddress': cleanId,
          if (rssi != null) 'rssi': rssi,
          'platform': 'macos',
        },
      );
    }

    // 1. Check already-connected macOS CoreBluetooth peripherals advertising Brother's service
    try {
      final sysDevs = await FlutterBluePlus.systemDevices(<Guid>[targetGuid]);
      for (final dev in sysDevs) {
        final name = dev.advName.isNotEmpty ? dev.advName : dev.platformName;
        if (_isBrotherBleName(name)) {
          recordDevice(remoteId: dev.remoteId.str, localName: name);
        }
      }
    } catch (_) {}

    // 2. Run a CoreBluetooth BLE scan via FlutterBluePlus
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
              remoteId: result.device.remoteId.str,
              localName: localName,
              rssi: result.rssi,
            );
          }
        }
      });

      await FlutterBluePlus.startScan(timeout: timeout);
      await Future<void>.delayed(timeout);
    } catch (_) {
      // Ignore if CoreBluetooth is powered off or unauthorized.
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

/// macOS Wi-Fi / Network Printer Discovery Service extending cross-platform
/// [WifiDiscoveryService] (pure-Dart SNMPv1 UDP port 161 broadcast & `/24` LAN
/// unicast sweep) with macOS `arp -an` neighbor harvesting and macOS Bonjour /
/// mDNS (`dns-sd -B _pdl-datastream._tcp`) discovery.
class MacosWifiDiscoveryService extends WifiDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 2),
  }) async* {
    final seenIps = <String>{};

    await for (final printer in super.discover(timeout: timeout)) {
      if (seenIps.add(printer.identifier)) {
        yield printer;
      }
    }

    // Supplement with macOS Bonjour mDNS (_pdl-datastream._tcp port 9100) via dns-sd
    await for (final printer in _discoverBonjourPdlPrinters()) {
      if (seenIps.add(printer.identifier)) {
        yield printer;
      }
    }
  }

  @override
  Future<
      ({
        List<InternetAddress> primaryTargets,
        List<InternetAddress> subnetSweepTargets,
      })> collectSnmpTargets() async {
    final base = await super.collectSnmpTargets();
    final primary = <String, InternetAddress>{
      for (final addr in base.primaryTargets) addr.address: addr,
    };
    final sweep = <String, InternetAddress>{
      for (final addr in base.subnetSweepTargets) addr.address: addr,
    };

    // Harvest resolved IPv4 neighbors from macOS `arp -an` table (skipping "(incomplete)")
    try {
      final res = await Process.run('arp', const <String>['-an'])
          .timeout(const Duration(seconds: 2));
      if (res.exitCode == 0) {
        final lines = const LineSplitter().convert(res.stdout.toString());
        final ipRegex = RegExp(r'\((\d{1,3}(?:\.\d{1,3}){3})\)');
        for (final line in lines) {
          if (line.contains('(incomplete)')) continue;
          final match = ipRegex.firstMatch(line);
          if (match != null) {
            final ip = match.group(1)!;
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

  /// Runs a brief macOS `dns-sd -B` browse pass for `_pdl-datastream._tcp` and
  /// `_ipp._tcp` and resolves discovered Brother instances via `dns-sd -L`.
  static Stream<DiscoveredPrinter> _discoverBonjourPdlPrinters() async* {
    final seenIps = <String>{};
    for (final serviceType in const <String>[
      '_pdl-datastream._tcp',
      '_ipp._tcp',
    ]) {
      final instances = <String>{};
      Process? browseProc;
      try {
        browseProc = await Process.start(
          'dns-sd',
          <String>['-B', serviceType, 'local'],
        );
        final sub = browseProc.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen((String line) {
          final match = RegExp(
            r'\bAdd\s+\d+\s+(-?\d+)\s+\S+\s+\S+\._tcp\.\s+(.+)$',
          ).firstMatch(line);
          if (match != null) {
            final iface = int.tryParse(match.group(1)!) ?? 0;
            final name = match.group(2)!.trim();
            // Skip interface -1 (local machine loopback / IPP-USB proxy)
            if (iface >= 0 &&
                name.isNotEmpty &&
                _looksLikeBrotherPrinter(name)) {
              instances.add(name);
            }
          }
        });
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await sub.cancel();
      } catch (_) {
      } finally {
        browseProc?.kill();
      }

      for (final instanceName in instances) {
        final resolved = await _resolveBonjourInstance(
          instanceName,
          serviceType: serviceType,
        );
        if (resolved != null && seenIps.add(resolved.identifier)) {
          yield resolved;
        }
      }
    }
  }

  static bool _looksLikeBrotherPrinter(String name) {
    final upper = name.toUpperCase();
    return upper.contains('BROTHER') ||
        upper.contains('QL-') ||
        upper.contains('RJ-') ||
        upper.contains('PT-') ||
        upper.contains('PJ-') ||
        upper.contains('TD-') ||
        upper.contains('BRW');
  }

  static Future<DiscoveredPrinter?> _resolveBonjourInstance(
    String instanceName, {
    String serviceType = '_pdl-datastream._tcp',
  }) async {
    String? host;
    int port = 9100;
    Process? lookupProc;
    try {
      lookupProc = await Process.start(
        'dns-sd',
        <String>['-L', instanceName, serviceType, 'local'],
      );
      final completer = Completer<void>();
      final sub = lookupProc.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((String line) {
        final match =
            RegExp(r'can be reached at\s+([^\s:]+):(\d+)').firstMatch(line);
        if (match != null && !completer.isCompleted) {
          host = match.group(1)!.replaceAll(RegExp(r'\.$'), '');
          final resolvedPort = int.tryParse(match.group(2)!) ?? 9100;
          port = serviceType == '_pdl-datastream._tcp' ? resolvedPort : 9100;
          completer.complete();
        }
      });
      await completer.future.timeout(
        const Duration(milliseconds: 600),
        onTimeout: () {},
      );
      await sub.cancel();
    } catch (_) {
    } finally {
      lookupProc?.kill();
    }

    if (host == null ||
        host!.isEmpty ||
        host!.toLowerCase() == 'localhost') {
      return null;
    }

    try {
      final addrs = await InternetAddress.lookup(
        host!,
        type: InternetAddressType.IPv4,
      ).timeout(const Duration(milliseconds: 600));
      if (addrs.isEmpty) return null;
      final ip = addrs.first.address;
      if (ip == '127.0.0.1') return null;
      return DiscoveredPrinter(
        modelName: instanceName,
        identifier: ip,
        portType: PrinterPortType.tcp,
        metadata: <String, dynamic>{
          'ipAddress': ip,
          'port': port,
          'nodeName': host,
          'discovery': 'mdns',
          'platform': 'macos',
        },
      );
    } catch (_) {
      return null;
    }
  }
}

/// Callback signature for overriding IOKit USB device discovery in unit tests.
typedef MacosUsbDeviceLister = Future<List<Map<String, dynamic>>> Function();

/// macOS USB Printer Discovery Service.
///
/// Discovers connected Brother Industries (`VENDORID_BROTHER = 0x04F9`) USB printers
/// directly from Dart via `ioreg -p IOUSB -l -w 0` (or an injected [deviceLister] in tests)
/// without any custom Swift code in the macOS Runner.
class MacosUsbDiscoveryService implements PrinterDiscoveryService {
  final MacosUsbDeviceLister? _deviceLister;

  MacosUsbDiscoveryService({MacosUsbDeviceLister? deviceLister})
      : _deviceLister = deviceLister;

  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 2),
  }) async* {
    final seenPaths = <String>{};

    final rawList = _deviceLister != null
        ? await _deviceLister()
        : await listIoregBrotherUsbDevices(timeout: timeout);

    for (final dev in rawList) {
      final vid = (dev['vendorId'] as num?)?.toInt() ?? 0;
      if (vid != UsbBulkDeviceDelegate.brotherVendorId) continue;

      final pid = (dev['productId'] as num?)?.toInt() ?? 0;
      final locationId = (dev['locationId'] as num?)?.toInt();
      final vidHex = vid.toRadixString(16).padLeft(4, '0');
      final pidHex = pid.toRadixString(16).padLeft(4, '0');
      final rawName = (dev['deviceName']?.toString() ?? '').trim();
      final id = rawName.isNotEmpty
          ? rawName
          : 'iokit://0x$vidHex:0x$pidHex${locationId != null ? "@0x${locationId.toRadixString(16).padLeft(8, '0')}" : ""}';
      if (!seenPaths.add(id)) continue;

      final productName = (dev['productName']?.toString() ?? '').trim();
      final serial = (dev['serialNumber']?.toString() ?? '').trim();

      yield DiscoveredPrinter(
        modelName: productName.isNotEmpty
            ? productName
            : 'Brother USB Printer ($vidHex:$pidHex)',
        identifier: id,
        portType: PrinterPortType.usb,
        metadata: <String, dynamic>{
          'devicePath': id,
          if (locationId != null) 'locationId': locationId,
          'mode': 'macos_iokit_ffi',
          'vendorId': '0x$vidHex',
          'productId': '0x$pidHex',
          'vendorIdInt': vid,
          'productIdInt': pid,
          if (serial.isNotEmpty) 'serial': serial,
          'platform': 'macos',
        },
      );
    }
  }

  /// Queries macOS IOKit USB registry via `ioreg -p IOUSB -l -w 0` for Brother
  /// Industries (`idVendor == 1273` / `0x04f9`) devices.
  static Future<List<Map<String, dynamic>>> listIoregBrotherUsbDevices({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final results = <Map<String, dynamic>>[];
    try {
      final res = await Process.run(
        'ioreg',
        const <String>['-p', 'IOUSB', '-l', '-w', '0'],
      ).timeout(timeout);
      if (res.exitCode != 0) return results;

      final blocks = res.stdout.toString().split('+-o ');
      final vidRegex = RegExp(r'"idVendor"\s*=\s*(\d+)');
      final pidRegex = RegExp(r'"idProduct"\s*=\s*(\d+)');
      final locRegex = RegExp(r'"locationID"\s*=\s*(\d+)');
      final nameRegex = RegExp(r'"USB Product Name"\s*=\s*"([^"]+)"');
      final serialRegex = RegExp(r'"USB Serial Number"\s*=\s*"([^"]+)"');

      for (final block in blocks) {
        final vidMatch = vidRegex.firstMatch(block);
        if (vidMatch == null) continue;
        final vid = int.tryParse(vidMatch.group(1)!) ?? 0;
        if (vid != UsbBulkDeviceDelegate.brotherVendorId) continue;

        final pidMatch = pidRegex.firstMatch(block);
        final pid =
            pidMatch != null ? (int.tryParse(pidMatch.group(1)!) ?? 0) : 0;
        final locMatch = locRegex.firstMatch(block);
        final locationId =
            locMatch != null ? int.tryParse(locMatch.group(1)!) : null;
        final nameMatch = nameRegex.firstMatch(block);
        final serialMatch = serialRegex.firstMatch(block);

        results.add(<String, dynamic>{
          'vendorId': vid,
          'productId': pid,
          if (locationId != null) 'locationId': locationId,
          'productName': nameMatch?.group(1)?.trim() ?? '',
          'serialNumber': serialMatch?.group(1)?.trim() ?? '',
        });
      }
    } catch (_) {}
    return results;
  }
}
