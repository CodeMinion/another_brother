import 'dart:async';
import 'dart:convert';

import 'package:another_brother_native/brother_printer.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:universal_io/io.dart';

/// Requests Windows runtime Bluetooth permissions via
/// `package:permission_handler` (`permission_handler_windows`).
///
/// Safely ignored in widget/unit test environments or when the platform
/// channel is not mocked.
Future<void> requestWindowsBluetoothPermissions() async {
  try {
    await <Permission>[
      Permission.bluetooth,
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
    ].request();
  } catch (_) {
    // Ignore if running in a unit test environment without permission_handler mock.
  }
}

/// Windows Bluetooth Classic (RFCOMM / SPP) Discovery Service powered by
/// `package:flutter_classic_bluetooth` and `package:permission_handler`.
///
/// Mirrors `com.brother.ptouch.sdk.connection.BluetoothConnection.getPrinterDevice()`
/// (`extracted/classes.jar`) by querying paired/bonded Bluetooth Classic devices
/// (`FlutterClassicBluetooth.getPairedDevices()`) as well as running a short
/// active discovery scan (`FlutterClassicBluetooth.startDiscovery()`) when no
/// paired devices are present.
class WindowsBluetoothDiscoveryService implements PrinterDiscoveryService {
  final FlutterClassicBluetooth _classicBluetooth;

  WindowsBluetoothDiscoveryService({FlutterClassicBluetooth? classicBluetooth})
      : _classicBluetooth = classicBluetooth ?? FlutterClassicBluetooth();

  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 4),
  }) async* {
    final seenMacs = <String>{};

    await requestWindowsBluetoothPermissions();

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
            'platform': 'windows',
          },
        );
      }
    } catch (_) {
      // Ignore if Bluetooth adapter is disabled or unavailable.
    }

    // Matching com.brother.ptouch.sdk.connection.BluetoothConnection.getPrinterDevice():
    // if paired/bonded Bluetooth Classic devices were already returned by Windows Win32
    // BluetoothFindFirstDevice, do not start an active inquiry scan right before connecting,
    // because an active inquiry holds the radio in inquiry mode and causes subsequent
    // RFCOMM socket connect() calls to stall or fail.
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
              'platform': 'windows',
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

/// Windows BLE Discovery Service powered by `package:flutter_blue_plus`
/// (`flutter_blue_plus_winrt` on Windows).
///
/// Mirrors `com.brother.ptouch.sdk.BLEDeviceSearcher` (`extracted/classes.jar`):
/// - Requests Windows Bluetooth permission via `permission_handler`
/// - Scans using WinRT Bluetooth LE via `FlutterBluePlus`
/// - Matches Brother's BLE Service UUID (`a76eb9e0-f3ac-4990-84cf-3a94d2426b2b`)
///   or Brother printer advertising local names (`RJ-`, `QL-`, `PT-`, `TD-`, `PJ-`, `MW-`)
/// - Extracts `advertisementData.advName` / `device.platformName` (`localName`) and
///   hardware MAC / WinRT BLE address (`device.remoteId.str`).
class WindowsBleDiscoveryService implements PrinterDiscoveryService {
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
    await requestWindowsBluetoothPermissions();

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
          'platform': 'windows',
        },
      );
    }

    // 1. Check already-connected Windows BLE peripherals advertising Brother's service
    try {
      final sysDevs = await FlutterBluePlus.systemDevices(<Guid>[targetGuid]);
      for (final dev in sysDevs) {
        final name = dev.advName.isNotEmpty ? dev.advName : dev.platformName;
        if (_isBrotherBleName(name)) {
          recordDevice(remoteId: dev.remoteId.str, localName: name);
        }
      }
    } catch (_) {}

    // 2. Run a WinRT BLE scan via FlutterBluePlus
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
      // Ignore if WinRT Bluetooth LE adapter is powered off or unavailable.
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

/// Windows Wi-Fi / Network Printer Discovery Service extending cross-platform
/// [WifiDiscoveryService] (pure-Dart SNMPv1 UDP port 161 broadcast & `/24` LAN
/// unicast sweep) with Windows `arp -a` neighbor harvesting and `dns-sd -B`
/// mDNS discovery (when Bonjour is installed on Windows).
class WindowsWifiDiscoveryService extends WifiDiscoveryService {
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

    // Supplement with Bonjour mDNS (_pdl-datastream._tcp port 9100) if dns-sd is available on Windows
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

    // Harvest resolved IPv4 neighbors from Windows `arp -a` table
    try {
      final res = await Process.run('arp', const <String>['-a'])
          .timeout(const Duration(seconds: 2));
      if (res.exitCode == 0) {
        final lines = const LineSplitter().convert(res.stdout.toString());
        final ipRegex = RegExp(r'^\s*(\d{1,3}(?:\.\d{1,3}){3})\s+([0-9a-fA-F-]+)\s+(dynamic|static)', caseSensitive: false);
        for (final line in lines) {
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
          'platform': 'windows',
        },
      );
    } catch (_) {
      return null;
    }
  }
}

/// Callback signature for overriding Windows SetupDi / USB Print device discovery in unit tests.
typedef WindowsUsbDeviceLister = Future<List<Map<String, dynamic>>> Function();

/// Windows USB Printer Discovery Service.
///
/// Discovers connected Brother Industries (`VENDORID_BROTHER = 0x04F9` / `VID_04F9`)
/// USB printers on Windows via `pnputil /enum-devices /connected` or PowerShell
/// `Get-PnpDevice` (or an injected [deviceLister] in unit tests) without any custom
/// C++ code in `example/windows/runner/`.
class WindowsUsbDiscoveryService implements PrinterDiscoveryService {
  /// Windows USB Printing Support device interface GUID (`GUID_DEVINTERFACE_USBPRINT`).
  static const String usbPrintInterfaceGuid =
      '{28d78fad-5a12-11d1-ae5b-0000f803a8c2}';

  final WindowsUsbDeviceLister? _deviceLister;

  WindowsUsbDiscoveryService({WindowsUsbDeviceLister? deviceLister})
      : _deviceLister = deviceLister;

  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 2),
  }) async* {
    final seenPaths = <String>{};

    final rawList = _deviceLister != null
        ? await _deviceLister()
        : await listWindowsBrotherUsbDevices(timeout: timeout);

    for (final dev in rawList) {
      final vid = (dev['vendorId'] as num?)?.toInt() ?? 0;
      if (vid != UsbBulkDeviceDelegate.brotherVendorId) continue;

      final pid = (dev['productId'] as num?)?.toInt() ?? 0;
      final vidHex = vid.toRadixString(16).padLeft(4, '0');
      final pidHex = pid.toRadixString(16).padLeft(4, '0');
      final serial = (dev['serialNumber']?.toString() ?? '').trim();
      final interfaceSuffix =
          (dev['interfaceSuffix']?.toString() ?? '').trim();
      final rawName = (dev['deviceName']?.toString() ?? '').trim();
      final id = rawName.isNotEmpty
          ? rawName
          : buildUsbPrintSymbolicLink(
              vidHex: vidHex,
              pidHex: pidHex,
              serial: serial.isNotEmpty ? serial : '0000',
              interfaceSuffix:
                  interfaceSuffix.isNotEmpty ? interfaceSuffix : null,
            );
      if (!seenPaths.add(id.toLowerCase())) continue;

      final productName = (dev['productName']?.toString() ?? '').trim();

      yield DiscoveredPrinter(
        modelName: productName.isNotEmpty
            ? productName
            : 'Brother USB Printer ($vidHex:$pidHex)',
        identifier: id,
        portType: PrinterPortType.usb,
        metadata: <String, dynamic>{
          'devicePath': id,
          'mode': 'windows_usbprint',
          'vendorId': '0x$vidHex',
          'productId': '0x$pidHex',
          'vendorIdInt': vid,
          'productIdInt': pid,
          if (serial.isNotEmpty) 'serial': serial,
          if (interfaceSuffix.isNotEmpty) 'interfaceSuffix': interfaceSuffix,
          'platform': 'windows',
        },
      );
    }
  }

  /// Constructs a Windows `usbprint.sys` symbolic device path
  /// (`\\?\usb#vid_04f9&pid_xxxx[&mi_00]#...#{28d78fad-5a12-11d1-ae5b-0000f803a8c2}`).
  static String buildUsbPrintSymbolicLink({
    required String vidHex,
    required String pidHex,
    required String serial,
    String? interfaceSuffix,
  }) {
    final cleanSerial = serial.replaceAll('\\', '#').replaceAll('/', '#');
    final rawMi = (interfaceSuffix ?? '').trim().toLowerCase();
    final cleanMi = rawMi.isEmpty
        ? ''
        : (rawMi.startsWith('&') ? rawMi : '&$rawMi');
    return r'\\?\usb#vid_'
        '${vidHex.toLowerCase()}&pid_${pidHex.toLowerCase()}$cleanMi#$cleanSerial#$usbPrintInterfaceGuid';
  }

  /// Parses `pnputil /enum-devices` output (with or without `/interfaces`) and
  /// extracts connected Brother `usbprint.sys` printer interfaces.
  ///
  /// Filters out non-printer USB composite parent containers (`usb.inf` /
  /// `USB Composite Device`) and driverless vendor interfaces (`Status: Problem`)
  /// while preserving composite interface suffixes (`&MI_00`) required by
  /// `CreateFileW` on Windows `usbprint.sys`.
  static List<Map<String, dynamic>> parseWindowsPnpUsbOutput(String rawOutput) {
    final results = <Map<String, dynamic>>[];
    if (rawOutput.trim().isEmpty) return results;

    final blocks = rawOutput.contains('Instance ID:')
        ? rawOutput.split(RegExp(r'(?=Instance ID:)', caseSensitive: false))
        : rawOutput.split(RegExp(r'\r?\n\r?\n'));

    final instanceRegex = RegExp(
      r'Instance ID:\s*USB\\VID_([0-9A-Fa-f]{4})&PID_([0-9A-Fa-f]{4})(&MI_[0-9A-Fa-f]+)?\\([^\r\n]+)',
      caseSensitive: false,
    );
    final descRegex = RegExp(
      r'Device Description:\s*([^\r\n]+)',
      caseSensitive: false,
    );
    final statusRegex = RegExp(
      r'Status:\s*([^\r\n]+)',
      caseSensitive: false,
    );
    final driverRegex = RegExp(
      r'Driver Name:\s*([^\r\n]+)',
      caseSensitive: false,
    );
    final interfacePathRegex = RegExp(
      r'Interface Path:\s*([^\r\n]+)',
      caseSensitive: false,
    );

    final candidates = <Map<String, dynamic>>[];

    for (final block in blocks) {
      final instMatch = instanceRegex.firstMatch(block);
      if (instMatch == null) continue;
      final vidHex = instMatch.group(1)!.toLowerCase();
      final pidHex = instMatch.group(2)!.toLowerCase();
      final miSuffix = (instMatch.group(3) ?? '').trim();
      final serial = instMatch.group(4)!.trim();
      final vid = int.tryParse(vidHex, radix: 16) ?? 0;
      if (vid != UsbBulkDeviceDelegate.brotherVendorId) continue;

      final status = statusRegex.firstMatch(block)?.group(1)?.trim() ?? '';
      final statusLower = status.toLowerCase();
      if (statusLower.startsWith('problem') ||
          statusLower.startsWith('stopped') ||
          statusLower.startsWith('disconnected') ||
          statusLower.startsWith('disabled')) {
        continue;
      }

      final driver = driverRegex.firstMatch(block)?.group(1)?.trim() ?? '';
      final driverLower = driver.toLowerCase();
      final rawDesc = descRegex.firstMatch(block)?.group(1)?.trim() ?? '';
      final rawDescLower = rawDesc.toLowerCase();

      // Skip the USB Composite Parent container (usb.inf / usbccgp) which only
      // exposes GUID_DEVINTERFACE_USB_DEVICE ({a5dcbf10-...}) and not usbprint.sys.
      final isCompositeContainer = driverLower == 'usb.inf' ||
          rawDescLower == 'usb composite device';

      String? usbPrintInterfacePath;
      for (final m in interfacePathRegex.allMatches(block)) {
        final p = m.group(1)!.trim();
        if (p.toLowerCase().contains(usbPrintInterfaceGuid)) {
          usbPrintInterfacePath = p;
          break;
        }
      }

      final isUsbPrintDriver = driverLower == 'usbprint.inf' ||
          usbPrintInterfacePath != null;

      final pid = int.tryParse(pidHex, radix: 16) ?? 0;
      final cleanDesc = rawDesc
          .replaceFirst(
            RegExp(r'^Brother\s+', caseSensitive: false),
            '',
          )
          .trim();

      candidates.add(<String, dynamic>{
        'deviceName': usbPrintInterfacePath ??
            buildUsbPrintSymbolicLink(
              vidHex: vidHex,
              pidHex: pidHex,
              serial: serial,
              interfaceSuffix: miSuffix.isNotEmpty ? miSuffix : null,
            ),
        'vendorId': vid,
        'productId': pid,
        'productName': cleanDesc.isNotEmpty ? cleanDesc : rawDesc,
        'serialNumber': serial,
        if (miSuffix.isNotEmpty) 'interfaceSuffix': miSuffix.toLowerCase(),
        '_isCompositeContainer': isCompositeContainer,
        '_isUsbPrintDriver': isUsbPrintDriver,
      });
    }

    // Prefer actual usbprint.inf / GUID_DEVINTERFACE_USBPRINT interfaces over
    // generic USB composite parent containers.
    final hasUsbPrintCandidate =
        candidates.any((c) => c['_isUsbPrintDriver'] == true);
    for (final c in candidates) {
      if (hasUsbPrintCandidate && c['_isCompositeContainer'] == true) {
        continue;
      }
      if (c['_isCompositeContainer'] == true && candidates.length > 1) {
        continue;
      }
      final entry = Map<String, dynamic>.of(c)
        ..remove('_isCompositeContainer')
        ..remove('_isUsbPrintDriver');
      results.add(entry);
    }

    return results;
  }

  /// Queries Windows Plug-and-Play (`pnputil /enum-devices /connected /class USB /interfaces`)
  /// for connected Brother USB printer interfaces (`USB\VID_04F9&PID_XXXX[&MI_00]\SERIAL`).
  static Future<List<Map<String, dynamic>>> listWindowsBrotherUsbDevices({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    if (!Platform.isWindows) return <Map<String, dynamic>>[];

    for (final args in const <List<String>>[
      <String>['/enum-devices', '/connected', '/class', 'USB', '/interfaces'],
      <String>['/enum-devices', '/connected', '/interfaces'],
      <String>['/enum-devices', '/connected'],
    ]) {
      try {
        final res = await Process.run('pnputil', args).timeout(timeout);
        if (res.exitCode != 0) continue;
        final parsed = parseWindowsPnpUsbOutput(res.stdout.toString());
        if (parsed.isNotEmpty) {
          return parsed;
        }
      } catch (_) {}
    }
    return <Map<String, dynamic>>[];
  }
}
