import 'dart:async';
import 'dart:convert';

import 'package:another_brother_native/brother_printer.dart';
// Uses universal_io for cross-platform File/Directory/Process/InternetAddress types.
// Note: Process execution (`bluetoothctl`, `avahi-browse`, `lsusb`) and Linux virtual
// filesystems (`/proc/net/arp`, `/sys/bus/usb/devices`) remain native Linux operations
// where universal_io cannot provide Web equivalents.
import 'package:universal_io/io.dart';

/// Linux BlueZ Discovery Service (`bluetoothctl devices`).
class LinuxBluetoothDiscoveryService implements PrinterDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 4),
  }) async* {
    try {
      await Process.run('bluetoothctl', <String>[
        '--timeout',
        '${timeout.inSeconds}',
        'scan',
        'on',
      ]);
    } catch (_) {
      // Ignore if bluetoothctl is unavailable or scan is already active.
    }

    try {
      final result = await Process.run('bluetoothctl', <String>['devices']);
      if (result.exitCode != 0) return;

      final lines = const LineSplitter().convert(result.stdout.toString());
      final regex = RegExp(r'^Device\s+([0-9A-Fa-f:]{17})\s+(.+)$');

      for (final line in lines) {
        final match = regex.firstMatch(line.trim());
        if (match != null) {
          final mac = match.group(1)!;
          final name = match.group(2)!.trim();
          yield DiscoveredPrinter(
            modelName: name,
            identifier: mac,
            portType: PrinterPortType.bluetoothClassic,
          );
        }
      }
    } catch (_) {
      // Ignore if bluetoothctl binary is not installed.
    }
  }
}

/// Linux BLE Discovery Service (`bluetoothctl --timeout <N> scan le` + `bluetoothctl devices`).
///
/// Automatically deduplicates BLE Resolvable Private Addresses (RPAs) and public MACs
/// sharing the same `localName` (e.g. `RJ-4250WB_5113`), preferring the paired/connected
/// address while retaining all candidate MAC addresses in `metadata['candidateMacs']`.
class LinuxBleDiscoveryService implements PrinterDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(milliseconds: 3000),
  }) async* {
    final scanSec = (timeout.inMilliseconds / 1000).ceil().clamp(1, 10);
    try {
      await Process.run('bluetoothctl', <String>[
        '--timeout',
        '$scanSec',
        'scan',
        'le',
      ]);
    } catch (_) {
      // Ignore if bluetoothctl is unavailable or scan is already active.
    }

    try {
      final result = await Process.run('bluetoothctl', <String>['devices']);
      if (result.exitCode != 0) return;

      final lines = const LineSplitter().convert(result.stdout.toString());
      final regex = RegExp(r'^Device\s+([0-9A-Fa-f:]{17})\s+(.+)$');

      final rawEntries = <({String mac, String name, int score})>[];
      for (final line in lines) {
        final match = regex.firstMatch(line.trim());
        if (match != null) {
          final mac = match.group(1)!.toUpperCase();
          final name = match.group(2)!.trim();
          final score = await _scoreBleDevice(mac);
          rawEntries.add((mac: mac, name: name, score: score));
        }
      }

      // Group entries that share the same non-MAC localName (e.g. RJ-4250WB_5113)
      // so the user does not see duplicate RPA + public MAC entries for one physical printer.
      final groupedByName =
          <String, List<({String mac, String name, int score})>>{};
      for (final entry in rawEntries) {
        final isDefaultMacName = RegExp(r'^[0-9A-Fa-f:-]{17}$')
            .hasMatch(entry.name);
        final key = isDefaultMacName ? entry.mac : entry.name;
        groupedByName
            .putIfAbsent(key, () => <({String mac, String name, int score})>[])
            .add(entry);
      }

      for (final group in groupedByName.values) {
        group.sort((a, b) => b.score.compareTo(a.score));
        final best = group.first;
        final candidateMacs = group.map((e) => e.mac).toList();
        yield DiscoveredPrinter(
          modelName: best.name,
          identifier: best.mac,
          portType: PrinterPortType.ble,
          metadata: <String, dynamic>{
            'localName': best.name,
            'macAddress': best.mac,
            'candidateMacs': candidateMacs,
          },
        );
      }
    } catch (_) {
      // Ignore if bluetoothctl binary is not installed.
    }
  }

  /// Scores a BlueZ device entry so active BLE GATT endpoints (especially random
  /// BLE RPAs advertising Brother's GATT service without Classic Serial Port `0x1101`)
  /// take precedence over stale dual-mode BR/EDR public MAC cache entries.
  static Future<int> _scoreBleDevice(String mac) async {
    int score = 0;
    try {
      final infoRes = await Process.run('bluetoothctl', <String>['info', mac]);
      if (infoRes.exitCode == 0) {
        final out = infoRes.stdout.toString();
        final lower = out.toLowerCase();
        if (out.contains('Connected: yes')) score += 6;
        if (out.contains('ServicesResolved: yes')) score += 4;
        if (lower.contains(BleGattDeviceDelegate.brotherServiceUuid)) {
          score += 10;
        }
        // On dual-mode printers (e.g. RJ-4250WB), BlueZ often binds the public MAC
        // to Classic BR/EDR (`00001101-...` Serial Port) once paired over Classic,
        // causing `bluetoothctl connect <public_mac>` to fail with
        // `br-connection-profile-unavailable`, while the pure BLE endpoint uses
        // a `(random)` RPA without Classic SPP.
        final isRandomBle = lower.contains('(random)');
        final hasClassicSpp = lower.contains(
          '00001101-0000-1000-8000-00805f9b34fb',
        );
        if (isRandomBle && !hasClassicSpp) {
          score += 8;
        } else if (hasClassicSpp) {
          score -= 4;
        }
        if (out.contains('Paired: yes')) score += 1;
      }
    } catch (_) {}
    return score;
  }
}

/// Linux Wi-Fi / Network Printer Discovery Service extending cross-platform
/// [WifiDiscoveryService] with `/proc/net/arp` neighbor harvesting and Linux
/// Avahi / mDNS discovery (`avahi-browse -rt -p _pdl-datastream._tcp`).
class LinuxWifiDiscoveryService extends WifiDiscoveryService {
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

    // Supplement with Linux Avahi mDNS (_pdl-datastream._tcp port 9100)
    try {
      final res = await Process.run('avahi-browse', const <String>[
        '-rt',
        '-p',
        '_pdl-datastream._tcp',
      ]).timeout(const Duration(seconds: 3));
      if (res.exitCode == 0) {
        final lines = const LineSplitter().convert(res.stdout.toString());
        for (final line in lines) {
          // Resolved format: =;iface;IPv4;Brother\032QL-820NWB;_pdl-datastream._tcp;local;BRW....local;192.168.1.82;9100;...
          if (!line.startsWith('=')) continue;
          final parts = line.split(';');
          if (parts.length < 9) continue;
          final name = _unescapeAvahi(parts[3].trim());
          final host = parts[6].trim();
          final ip = parts[7].trim();
          final port = int.tryParse(parts[8].trim()) ?? 9100;
          if (InternetAddress.tryParse(ip)?.type != InternetAddressType.IPv4) {
            continue;
          }
          if (!seenIps.add(ip)) continue;
          yield DiscoveredPrinter(
            modelName: name.isNotEmpty ? name : 'Brother Wi-Fi Printer ($ip)',
            identifier: ip,
            portType: PrinterPortType.tcp,
            metadata: <String, dynamic>{
              'ipAddress': ip,
              'port': port,
              'nodeName': host,
              'discovery': 'mdns',
            },
          );
        }
      }
    } catch (_) {
      // Ignore if avahi-browse is not installed.
    }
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
    final sweep = <String, InternetAddress>{
      for (final addr in base.subnetSweepTargets) addr.address: addr,
    };

    // Include active IPv4 neighbors from Linux /proc/net/arp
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

  static String _unescapeAvahi(String input) {
    return input.replaceAllMapped(RegExp(r'\\(\d{3})'), (Match m) {
      final code = int.tryParse(m.group(1)!) ?? 32;
      return String.fromCharCode(code);
    });
  }
}

/// Linux USB Printer Discovery Service.
///
/// Discovers connected USB printers via:
/// 1. Linux kernel `usblp` character devices (`/dev/usb/lp*` or `/dev/usblp*`), resolving
///    product/vendor metadata from `/sys/class/usbmisc/lp*/device/` or `/sys/class/usb/lp*/device/`.
/// 2. Direct Linux `sysfs` enumeration (`/sys/bus/usb/devices/*`) for Brother Industries
///    (`idVendor == 04f9`) devices, resolving their exact `/dev/bus/usb/<BBB>/<DDD>`
///    `usbfs` node and parsing the raw USB configuration descriptor (`descriptors`) to
///    extract the exact Bulk OUT and Bulk IN endpoint addresses (e.g. `0x02` OUT / `0x81` IN
///    on AltSetting 0, or `0x01` OUT / `0x82` IN on AltSetting 1).
/// 3. `lsusb` fallback matching Brother Industries (`04f9:xxxx`) USB devices and mapping
///    `Bus <BBB> Device <DDD>` to `/dev/bus/usb/<BBB>/<DDD>`.
class LinuxUsbDiscoveryService implements PrinterDiscoveryService {
  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 2),
  }) async* {
    final seenPaths = <String>{};

    // 1. Scan /dev/usb/lp* character device nodes (when bound to kernel usblp)
    for (final dirPath in <String>['/dev/usb', '/dev']) {
      final dir = Directory(dirPath);
      if (!await dir.exists()) continue;
      try {
        await for (final entity in dir.list()) {
          final name = entity.uri.pathSegments.lastWhere(
            (s) => s.isNotEmpty,
            orElse: () => '',
          );
          final isLp =
              (dirPath == '/dev/usb' && name.startsWith('lp')) ||
              (dirPath == '/dev' && name.startsWith('usblp'));
          if (!isLp) continue;

          final devPath = entity.path;
          if (!seenPaths.add(devPath)) continue;

          final sysInfo = await _readSysfsLpMetadata(name);
          final modelName = sysInfo['product'] ?? 'USB Printer ($name)';
          yield DiscoveredPrinter(
            modelName: modelName,
            identifier: devPath,
            portType: PrinterPortType.usb,
            metadata: <String, dynamic>{
              'devicePath': devPath,
              'mode': 'usblp',
              ...sysInfo,
            },
          );
        }
      } catch (_) {
        // Ignore directory permission errors.
      }
    }

    // 2. Scan /sys/bus/usb/devices/* for Brother USB devices (idVendor == 04f9)
    //    and resolve their exact /dev/bus/usb/BBB/DDD device node & Bulk endpoints
    final sysUsbDir = Directory('/sys/bus/usb/devices');
    if (await sysUsbDir.exists()) {
      try {
        await for (final entity in sysUsbDir.list()) {
          final vidFile = File('${entity.path}/idVendor');
          if (!await vidFile.exists()) continue;
          final vid = (await vidFile.readAsString()).trim().toLowerCase();
          if (vid != '04f9') continue;

          final pid = await _readSysfsField('${entity.path}/idProduct') ?? '';
          final busStr = await _readSysfsField('${entity.path}/busnum');
          final devStr = await _readSysfsField('${entity.path}/devnum');
          if (busStr == null || devStr == null) continue;

          final busNum = int.tryParse(busStr);
          final devNum = int.tryParse(devStr);
          if (busNum == null || devNum == null) continue;

          final busPadded = busNum.toString().padLeft(3, '0');
          final devPadded = devNum.toString().padLeft(3, '0');
          final usbfsPath = '/dev/bus/usb/$busPadded/$devPadded';
          if (!seenPaths.add(usbfsPath)) continue;

          final product =
              await _readSysfsField('${entity.path}/product') ??
              'Brother USB ($vid:$pid)';
          final serial = await _readSysfsField('${entity.path}/serial') ?? '';
          final epMeta = await _parseUsbDescriptors(
            '${entity.path}/descriptors',
          );

          yield DiscoveredPrinter(
            modelName: product,
            identifier: usbfsPath,
            portType: PrinterPortType.usb,
            metadata: <String, dynamic>{
              'devicePath': usbfsPath,
              'mode': 'usbfs',
              'vendorId': '0x$vid',
              'productId': '0x$pid',
              'bus': busPadded,
              'device': devPadded,
              'serial': serial,
              'sysfsPath': entity.path,
              ...epMeta,
            },
          );
        }
      } catch (_) {
        // Ignore sysfs read errors.
      }
    }

    // 3. Fallback to lsusb if neither /dev/usb/lp* nor /sys/bus/usb/devices yielded a device
    if (seenPaths.isEmpty) {
      try {
        final result = await Process.run('lsusb', const <String>[]);
        if (result.exitCode == 0) {
          final lines = const LineSplitter().convert(result.stdout.toString());
          // Example: Bus 001 Device 009: ID 04f9:20a8 Brother Industries, Ltd QL-1110NWB Label Printer
          final regex = RegExp(
            r'Bus\s+(\d+)\s+Device\s+(\d+):\s+ID\s+([0-9a-fA-F]{4}):([0-9a-fA-F]{4})\s+(.+)$',
          );
          for (final line in lines) {
            final match = regex.firstMatch(line.trim());
            if (match != null) {
              final bus = match.group(1)!.padLeft(3, '0');
              final dev = match.group(2)!.padLeft(3, '0');
              final vid = match.group(3)!.toLowerCase();
              final pid = match.group(4)!.toLowerCase();
              final desc = match.group(5)!.trim();
              if (vid == '04f9') {
                final cleanName = desc
                    .replaceFirst(
                      RegExp(
                        r'^Brother Industries,\s*Ltd\.?\s*',
                        caseSensitive: false,
                      ),
                      '',
                    )
                    .trim();
                final devNode = '/dev/bus/usb/$bus/$dev';
                if (!seenPaths.add(devNode)) continue;
                yield DiscoveredPrinter(
                  modelName: cleanName.isEmpty
                      ? 'Brother USB ($vid:$pid)'
                      : cleanName,
                  identifier: devNode,
                  portType: PrinterPortType.usb,
                  metadata: <String, dynamic>{
                    'devicePath': devNode,
                    'mode': 'usbfs',
                    'vendorId': '0x$vid',
                    'productId': '0x$pid',
                    'bus': bus,
                    'device': dev,
                    'lsusbDescription': desc,
                  },
                );
              }
            }
          }
        }
      } catch (_) {
        // Ignore if lsusb is not installed.
      }
    }
  }

  static Future<String?> _readSysfsField(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) {
        final val = (await f.readAsString()).trim();
        if (val.isNotEmpty) return val;
      }
    } catch (_) {}
    return null;
  }

  /// Parses the binary USB descriptors file (`/sys/bus/usb/devices/<id>/descriptors`)
  /// to locate Interface 0's bidirectional printer alternate setting (`bInterfaceClass == 0x07`,
  /// `bInterfaceProtocol == 0x02` preferred, or `0x04` fallback) and its Bulk OUT / IN endpoints.
  static Future<Map<String, dynamic>> _parseUsbDescriptors(String path) async {
    final result = <String, dynamic>{
      'interfaceNumber': 0,
      'altSetting': 0,
      'epOut': 0x02,
      'epIn': 0x81,
    };
    try {
      final f = File(path);
      if (!await f.exists()) return result;
      final data = await f.readAsBytes();

      int curIfNum = -1;
      int curAlt = 0;
      int curClass = 0;
      int curProto = 0;
      int? bestAlt;
      int? bestEpOut;
      int? bestEpIn;
      int bestPriority =
          -1; // 2 = proto 0x02 (raw bidirectional), 1 = proto 0x04

      int curEpOut = -1;
      int curEpIn = -1;

      void commitAlt() {
        if (curIfNum == 0 && curClass == 0x07 && curEpOut > 0 && curEpIn > 0) {
          final priority = (curProto == 0x02) ? 2 : 1;
          if (priority > bestPriority) {
            bestPriority = priority;
            bestAlt = curAlt;
            bestEpOut = curEpOut;
            bestEpIn = curEpIn;
          }
        }
      }

      int i = 0;
      while (i + 1 < data.length) {
        final length = data[i];
        if (length <= 0 || i + length > data.length) break;
        final dtype = data[i + 1];
        if (dtype == 4 && length >= 9) {
          // USB_DT_INTERFACE
          commitAlt();
          curIfNum = data[i + 2];
          curAlt = data[i + 3];
          curClass = data[i + 5];
          curProto = data[i + 7];
          curEpOut = -1;
          curEpIn = -1;
        } else if (dtype == 5 && length >= 7) {
          // USB_DT_ENDPOINT
          final epAddr = data[i + 2];
          final bmAttr = data[i + 3];
          final isBulk = (bmAttr & 0x03) == 0x02;
          if (isBulk) {
            if ((epAddr & 0x80) == 0) {
              curEpOut = epAddr;
            } else {
              curEpIn = epAddr;
            }
          }
        }
        i += length;
      }
      commitAlt();

      if (bestAlt != null && bestEpOut != null && bestEpIn != null) {
        result['altSetting'] = bestAlt;
        result['epOut'] = bestEpOut;
        result['epIn'] = bestEpIn;
      }
    } catch (_) {}
    return result;
  }

  static Future<Map<String, String>> _readSysfsLpMetadata(String lpName) async {
    final info = <String, String>{};
    for (final base in <String>[
      '/sys/class/usbmisc/$lpName/device',
      '/sys/class/usb/$lpName/device',
    ]) {
      final dir = Directory(base);
      if (!await dir.exists()) continue;

      // USB interface sysfs directory points to parent USB device (../)
      for (final prefix in <String>[base, '$base/..']) {
        for (final field in <String>[
          'product',
          'manufacturer',
          'idVendor',
          'idProduct',
          'serial',
        ]) {
          if (info.containsKey(field)) continue;
          final f = File('$prefix/$field');
          try {
            if (await f.exists()) {
              final val = (await f.readAsString()).trim();
              if (val.isNotEmpty) {
                info[field] = val;
              }
            }
          } catch (_) {}
        }
      }
    }
    return info;
  }
}
