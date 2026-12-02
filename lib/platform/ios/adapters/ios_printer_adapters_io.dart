import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;

import 'package:another_brother_native/brother_printer.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:universal_io/io.dart';

import '../../shared/brother_wifi_discovery_hints.dart';
import '../../shared/enhanced_wifi_discovery.dart';

typedef _ObjcGetClassC = ffi.Pointer<ffi.Void> Function(
  ffi.Pointer<ffi.Char> name,
);
typedef _ObjcGetClassDart = ffi.Pointer<ffi.Void> Function(
  ffi.Pointer<ffi.Char> name,
);

typedef _SelRegisterNameC = ffi.Pointer<ffi.Void> Function(
  ffi.Pointer<ffi.Char> str,
);
typedef _SelRegisterNameDart = ffi.Pointer<ffi.Void> Function(
  ffi.Pointer<ffi.Char> str,
);

typedef _MsgSendPtrC = ffi.Pointer<ffi.Void> Function(
  ffi.Pointer<ffi.Void> receiver,
  ffi.Pointer<ffi.Void> selector,
);
typedef _MsgSendPtrDart = ffi.Pointer<ffi.Void> Function(
  ffi.Pointer<ffi.Void> receiver,
  ffi.Pointer<ffi.Void> selector,
);

typedef _MsgSendUIntC = ffi.UintPtr Function(
  ffi.Pointer<ffi.Void> receiver,
  ffi.Pointer<ffi.Void> selector,
);
typedef _MsgSendUIntDart = int Function(
  ffi.Pointer<ffi.Void> receiver,
  ffi.Pointer<ffi.Void> selector,
);

typedef _MsgSendPtrIndexC = ffi.Pointer<ffi.Void> Function(
  ffi.Pointer<ffi.Void> receiver,
  ffi.Pointer<ffi.Void> selector,
  ffi.UintPtr index,
);
typedef _MsgSendPtrIndexDart = ffi.Pointer<ffi.Void> Function(
  ffi.Pointer<ffi.Void> receiver,
  ffi.Pointer<ffi.Void> selector,
  int index,
);

typedef _MallocC = ffi.Pointer<ffi.Void> Function(ffi.IntPtr size);
typedef _MallocDart = ffi.Pointer<ffi.Void> Function(int size);
typedef _FreeC = ffi.Void Function(ffi.Pointer<ffi.Void> ptr);
typedef _FreeDart = void Function(ffi.Pointer<ffi.Void> ptr);

class _IosEaAccessoryInfo {
  final String connectionId;
  final String name;
  final String modelNumber;
  final String manufacturer;
  final String serialNumber;
  final List<String> protocolStrings;

  const _IosEaAccessoryInfo({
    required this.connectionId,
    required this.name,
    required this.modelNumber,
    required this.manufacturer,
    required this.serialNumber,
    required this.protocolStrings,
  });
}

/// Queries `EAAccessoryManager.sharedAccessoryManager.connectedAccessories`
/// directly via Objective-C runtime `dart:ffi` on iOS to retrieve
/// `modelNumber` and `serialNumber` (which `flutter_classic_bluetooth` omits).
Map<String, _IosEaAccessoryInfo> _queryIosConnectedEaAccessoriesFfi() {
  if (!Platform.isIOS) return const <String, _IosEaAccessoryInfo>{};
  try {
    final proc = ffi.DynamicLibrary.process();
    final malloc = proc.lookupFunction<_MallocC, _MallocDart>('malloc');
    final free = proc.lookupFunction<_FreeC, _FreeDart>('free');
    final objcGetClass = proc.lookupFunction<_ObjcGetClassC, _ObjcGetClassDart>(
      'objc_getClass',
    );
    final selRegisterName = proc
        .lookupFunction<_SelRegisterNameC, _SelRegisterNameDart>(
          'sel_registerName',
        );
    final msgSendPtr = proc.lookup<ffi.NativeType>('objc_msgSend');
    final msgSendObj = msgSendPtr
        .cast<ffi.NativeFunction<_MsgSendPtrC>>()
        .asFunction<_MsgSendPtrDart>();
    final msgSendUInt = msgSendPtr
        .cast<ffi.NativeFunction<_MsgSendUIntC>>()
        .asFunction<_MsgSendUIntDart>();
    final msgSendObjAtIndex = msgSendPtr
        .cast<ffi.NativeFunction<_MsgSendPtrIndexC>>()
        .asFunction<_MsgSendPtrIndexDart>();

    ffi.Pointer<ffi.Char> allocCStr(String s) {
      final bytes = utf8.encode(s);
      final ptr = malloc(bytes.length + 1).cast<ffi.Uint8>();
      for (int i = 0; i < bytes.length; i++) {
        ptr[i] = bytes[i];
      }
      ptr[bytes.length] = 0;
      return ptr.cast<ffi.Char>();
    }

    String readCStr(ffi.Pointer<ffi.Void> cStrPtr) {
      if (cStrPtr == ffi.nullptr) return '';
      final u8 = cStrPtr.cast<ffi.Uint8>();
      final bytes = <int>[];
      for (int i = 0; i < 1024; i++) {
        final b = u8[i];
        if (b == 0) break;
        bytes.add(b);
      }
      return utf8.decode(bytes, allowMalformed: true);
    }

    ffi.Pointer<ffi.Void> sel(String name) {
      final c = allocCStr(name);
      try {
        return selRegisterName(c);
      } finally {
        free(c.cast<ffi.Void>());
      }
    }

    ffi.Pointer<ffi.Void> cls(String name) {
      final c = allocCStr(name);
      try {
        return objcGetClass(c);
      } finally {
        free(c.cast<ffi.Void>());
      }
    }

    final selUtf8 = sel('UTF8String');
    String readNsString(ffi.Pointer<ffi.Void> nsStr) {
      if (nsStr == ffi.nullptr) return '';
      return readCStr(msgSendObj(nsStr, selUtf8));
    }

    final eaManagerClass = cls('EAAccessoryManager');
    if (eaManagerClass == ffi.nullptr) {
      return const <String, _IosEaAccessoryInfo>{};
    }
    final manager = msgSendObj(eaManagerClass, sel('sharedAccessoryManager'));
    if (manager == ffi.nullptr) {
      return const <String, _IosEaAccessoryInfo>{};
    }
    final accessories = msgSendObj(manager, sel('connectedAccessories'));
    if (accessories == ffi.nullptr) {
      return const <String, _IosEaAccessoryInfo>{};
    }

    final selCount = sel('count');
    final selObjectAtIndex = sel('objectAtIndex:');
    final selConnectionId = sel('connectionID');
    final selName = sel('name');
    final selModelNumber = sel('modelNumber');
    final selManufacturer = sel('manufacturer');
    final selSerialNumber = sel('serialNumber');
    final selProtocolStrings = sel('protocolStrings');

    final count = msgSendUInt(accessories, selCount);
    final result = <String, _IosEaAccessoryInfo>{};

    for (int i = 0; i < count; i++) {
      final acc = msgSendObjAtIndex(accessories, selObjectAtIndex, i);
      if (acc == ffi.nullptr) continue;

      final connId = msgSendUInt(acc, selConnectionId).toString();
      final name = readNsString(msgSendObj(acc, selName)).trim();
      final modelNumber = readNsString(msgSendObj(acc, selModelNumber)).trim();
      final manufacturer = readNsString(msgSendObj(acc, selManufacturer))
          .trim();
      final serialNumber = readNsString(msgSendObj(acc, selSerialNumber))
          .trim();

      final protocolsArr = msgSendObj(acc, selProtocolStrings);
      final protocols = <String>[];
      if (protocolsArr != ffi.nullptr) {
        final pCount = msgSendUInt(protocolsArr, selCount);
        for (int j = 0; j < pCount; j++) {
          final pStr = readNsString(
            msgSendObjAtIndex(protocolsArr, selObjectAtIndex, j),
          ).trim();
          if (pStr.isNotEmpty) {
            protocols.add(pStr);
          }
        }
      }

      result[connId] = _IosEaAccessoryInfo(
        connectionId: connId,
        name: name,
        modelNumber: modelNumber,
        manufacturer: manufacturer,
        serialNumber: serialNumber,
        protocolStrings: protocols,
      );
    }

    return result;
  } catch (_) {
    return const <String, _IosEaAccessoryInfo>{};
  }
}

/// Requests iOS runtime Bluetooth permissions via `package:permission_handler`.
///
/// Safely ignored in widget/unit test environments or when the platform
/// channel is not mocked.
Future<void> requestIosBluetoothPermissions() async {
  try {
    await <Permission>[Permission.bluetooth].request();
  } catch (_) {
    // Ignore if running in a unit test environment without permission_handler mock.
  }
}

/// iOS Bluetooth Classic (MFi `ExternalAccessory` / `EASession`) Discovery Service
/// powered by `package:flutter_classic_bluetooth` and `package:permission_handler`.
///
/// On iOS, Bluetooth Classic printers use Apple's MFi `ExternalAccessory` framework
/// (`EAAccessoryManager.shared().connectedAccessories`), advertising Brother's MFi
/// protocol strings (`com.brother.ptouch.escp`, `com.brother.ptouch.ptcbp`) declared
/// under `UISupportedExternalAccessoryProtocols` in `ios/Runner/Info.plist`.
class IosBluetoothDiscoveryService implements PrinterDiscoveryService {
  /// Brother's primary MFi ExternalAccessory protocol string (`com.brother.ptcbp`).
  static const String brotherMfiPtcbpProtocol = 'com.brother.ptcbp';

  /// Brother's P-touch MFi ExternalAccessory protocol string (`com.brother.ptouch.ptcbp`).
  static const String brotherMfiPtouchPtcbpProtocol =
      'com.brother.ptouch.ptcbp';

  /// Brother's secondary MFi ExternalAccessory protocol string (`com.brother.ptouch.escp`).
  static const String brotherMfiEscpProtocol = 'com.brother.ptouch.escp';

  final FlutterClassicBluetooth _classicBluetooth;

  IosBluetoothDiscoveryService({FlutterClassicBluetooth? classicBluetooth})
    : _classicBluetooth = classicBluetooth ?? FlutterClassicBluetooth();

  static String _selectPreferredMfiProtocol(List<String> protocols) {
    if (protocols.contains(brotherMfiPtcbpProtocol)) {
      return brotherMfiPtcbpProtocol;
    }
    if (protocols.contains(brotherMfiPtouchPtcbpProtocol)) {
      return brotherMfiPtouchPtcbpProtocol;
    }
    if (protocols.contains(brotherMfiEscpProtocol)) {
      return brotherMfiEscpProtocol;
    }
    if (protocols.isNotEmpty) {
      return protocols.first;
    }
    return brotherMfiPtcbpProtocol;
  }

  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 4),
  }) async* {
    final seenAddresses = <String>{};

    await requestIosBluetoothPermissions();

    final eaById = _queryIosConnectedEaAccessoriesFfi();

    // Query connected MFi Bluetooth Classic accessories via flutter_classic_bluetooth
    try {
      final paired = await _classicBluetooth.getPairedDevices();
      for (final BtcDevice device in paired) {
        final addr = device.address.trim();
        if (addr.isEmpty || !seenAddresses.add(addr)) continue;
        final eaInfo = eaById[addr];
        final rawName = (device.name ?? eaInfo?.name ?? '').trim();
        final modelNumber = (eaInfo?.modelNumber ?? '').trim();
        final alias = (device.alias ?? eaInfo?.manufacturer ?? '').trim();
        final String displayName;
        if (rawName.isNotEmpty &&
            modelNumber.isNotEmpty &&
            !rawName.toUpperCase().contains(modelNumber.toUpperCase())) {
          displayName = '$rawName ($modelNumber)';
        } else if (rawName.isNotEmpty) {
          displayName = rawName;
        } else if (modelNumber.isNotEmpty) {
          displayName = modelNumber;
        } else if (alias.isNotEmpty) {
          displayName = alias;
        } else {
          displayName = 'Brother MFi Printer ($addr)';
        }

        final protocols = device.uuids.isNotEmpty
            ? device.uuids
            : (eaInfo?.protocolStrings ?? const <String>[]);
        final preferredProtocol = _selectPreferredMfiProtocol(protocols);

        yield DiscoveredPrinter(
          modelName: displayName,
          identifier: addr,
          portType: PrinterPortType.bluetoothClassic,
          metadata: <String, dynamic>{
            'macAddress': addr,
            'bonded': true,
            'protocolStrings': protocols,
            'mfiProtocol': preferredProtocol,
            if (modelNumber.isNotEmpty) 'modelNumber': modelNumber,
            if ((eaInfo?.serialNumber ?? '').isNotEmpty)
              'serialNumber': eaInfo!.serialNumber,
            'platform': 'ios',
          },
        );
      }
    } catch (_) {
      // Ignore if Bluetooth adapter or ExternalAccessory manager is unavailable.
    }

    // Also yield any connected EAAccessory discovered directly via FFI that was
    // not returned by flutter_classic_bluetooth.getPairedDevices().
    for (final eaInfo in eaById.values) {
      final addr = eaInfo.connectionId.trim();
      if (addr.isEmpty || !seenAddresses.add(addr)) continue;
      final rawName = eaInfo.name;
      final modelNumber = eaInfo.modelNumber;
      final String displayName;
      if (rawName.isNotEmpty &&
          modelNumber.isNotEmpty &&
          !rawName.toUpperCase().contains(modelNumber.toUpperCase())) {
        displayName = '$rawName ($modelNumber)';
      } else if (rawName.isNotEmpty) {
        displayName = rawName;
      } else if (modelNumber.isNotEmpty) {
        displayName = modelNumber;
      } else {
        displayName = 'Brother MFi Printer ($addr)';
      }
      final preferredProtocol = _selectPreferredMfiProtocol(
        eaInfo.protocolStrings,
      );

      yield DiscoveredPrinter(
        modelName: displayName,
        identifier: addr,
        portType: PrinterPortType.bluetoothClassic,
        metadata: <String, dynamic>{
          'macAddress': addr,
          'bonded': true,
          'protocolStrings': eaInfo.protocolStrings,
          'mfiProtocol': preferredProtocol,
          if (modelNumber.isNotEmpty) 'modelNumber': modelNumber,
          if (eaInfo.serialNumber.isNotEmpty)
            'serialNumber': eaInfo.serialNumber,
          'platform': 'ios',
        },
      );
    }
  }
}

/// iOS BLE Discovery Service powered by `package:flutter_blue_plus` (CoreBluetooth on iOS).
///
/// Mirrors `com.brother.ptouch.sdk.BLEDeviceSearcher` (`extracted/classes.jar`):
/// - Requests iOS Bluetooth permission
/// - Scans using iOS CoreBluetooth via `FlutterBluePlus`
/// - Matches Brother's BLE Service UUID (`a76eb9e0-f3ac-4990-84cf-3a94d2426b2b`)
///   or Brother printer advertising local names (`RJ-`, `QL-`, `PT-`, `TD-`, `PJ-`, `MW-`)
/// - Extracts `advertisementData.advName` / `device.platformName` (`localName`) and
///   CoreBluetooth peripheral identifier (`device.remoteId.str`).
class IosBleDiscoveryService implements PrinterDiscoveryService {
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
    await requestIosBluetoothPermissions();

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
      final displayName = cleanName.isNotEmpty
          ? cleanName
          : 'Brother BLE Printer ($id)';

      foundByKey[dedupKey] = DiscoveredPrinter(
        modelName: displayName,
        identifier: id,
        portType: PrinterPortType.ble,
        metadata: <String, dynamic>{
          'localName': displayName,
          'macAddress': cleanId,
          if (rssi != null) 'rssi': rssi,
          'platform': 'ios',
        },
      );
    }

    // 1. Check already-connected iOS CoreBluetooth peripherals advertising Brother's service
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

/// iOS Wi-Fi / Network Printer Discovery Service extending cross-platform
/// [WifiDiscoveryService] (pure-Dart SNMPv1 UDP port 161 broadcast & `/24` LAN
/// unicast sweep across active `en0` Wi-Fi interfaces).
class IosWifiDiscoveryService extends WifiDiscoveryService {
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

    final ifaceLines = <String>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        final addrs = iface.addresses.map((a) => a.address).join(',');
        ifaceLines.add('${iface.name}[$addrs]');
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
    } catch (e) {
      // ignore: avoid_print
      print('[BrotherNet] iOS NetworkInterface.list failed: $e');
    }

    final sweepOut = sweep.isNotEmpty
        ? sweep
        : {for (final addr in base.subnetSweepTargets) addr.address: addr};

    // ignore: avoid_print
    print(
      '[BrotherNet] iOS ifaces=${ifaceLines.isEmpty ? "(none)" : ifaceLines.join(" | ")} '
      'sweep=${sweepOut.length}',
    );

    return (
      primaryTargets: primary.values.toList(),
      subnetSweepTargets: sweepOut.values.toList(),
    );
  }
}

/// Callback signature for overriding iOS USB/ExternalAccessory device discovery in unit tests.
typedef IosUsbDeviceLister = Future<List<Map<String, dynamic>>> Function();

/// iOS USB / ExternalAccessory Printer Discovery Service.
///
/// Note: iOS does not expose raw USB Host (`IOUSBHostDevice`) APIs to non-DriverKit
/// iPhone apps; Brother printers connected to iOS via Lightning / USB-C MFi cables
/// surface through `ExternalAccessory` (`flutter_classic_bluetooth.getPairedDevices()`)
/// or an injected [deviceLister] in tests.
class IosUsbDiscoveryService implements PrinterDiscoveryService {
  final IosUsbDeviceLister? _deviceLister;
  final FlutterClassicBluetooth _classicBluetooth;

  IosUsbDiscoveryService({
    IosUsbDeviceLister? deviceLister,
    FlutterClassicBluetooth? classicBluetooth,
  }) : _deviceLister = deviceLister,
       _classicBluetooth = classicBluetooth ?? FlutterClassicBluetooth();

  @override
  Stream<DiscoveredPrinter> discover({
    Duration timeout = const Duration(seconds: 2),
  }) async* {
    final seenPaths = <String>{};

    if (_deviceLister != null) {
      final devices = await _deviceLister();
      for (final device in devices) {
        final vid =
            (device['vendorId'] as num?)?.toInt() ??
            UsbBulkDeviceDelegate.brotherVendorId;
        if (vid != UsbBulkDeviceDelegate.brotherVendorId) continue;

        final pid = (device['productId'] as num?)?.toInt() ?? 0;
        final vidHex = vid.toRadixString(16).padLeft(4, '0');
        final pidHex = pid.toRadixString(16).padLeft(4, '0');
        final rawName = (device['deviceName']?.toString() ?? '').trim();
        final id = rawName.isNotEmpty ? rawName : 'ea://0x$vidHex:0x$pidHex';
        if (!seenPaths.add(id)) continue;

        final productName = (device['productName']?.toString() ?? '').trim();
        yield DiscoveredPrinter(
          modelName: productName.isNotEmpty
              ? productName
              : 'Brother iOS USB/EA Printer ($vidHex:$pidHex)',
          identifier: id,
          portType: PrinterPortType.usb,
          metadata: <String, dynamic>{
            'devicePath': id,
            'mode': 'ios_external_accessory',
            'vendorId': '0x$vidHex',
            'productId': '0x$pidHex',
            'vendorIdInt': vid,
            'productIdInt': pid,
            'platform': 'ios',
          },
        );
      }
      return;
    }

    // Check connected MFi ExternalAccessory devices (which include wired Lightning/USB-C MFi accessories)
    try {
      final accessories = await _classicBluetooth.getPairedDevices();
      for (final BtcDevice acc in accessories) {
        final addr = acc.address.trim();
        if (addr.isEmpty || !seenPaths.add(addr)) continue;
        final name = (acc.name ?? acc.alias ?? '').trim();
        final protocols = acc.uuids;
        final preferredProtocol =
            protocols.contains(
              IosBluetoothDiscoveryService.brotherMfiPtcbpProtocol,
            )
            ? IosBluetoothDiscoveryService.brotherMfiPtcbpProtocol
            : (protocols.contains(
                    IosBluetoothDiscoveryService.brotherMfiEscpProtocol,
                  )
                  ? IosBluetoothDiscoveryService.brotherMfiEscpProtocol
                  : (protocols.isNotEmpty
                        ? protocols.first
                        : IosBluetoothDiscoveryService
                              .brotherMfiPtcbpProtocol));

        yield DiscoveredPrinter(
          modelName: name.isNotEmpty ? name : 'Brother MFi USB Printer ($addr)',
          identifier: addr,
          portType: PrinterPortType.usb,
          metadata: <String, dynamic>{
            'devicePath': addr,
            'mode': 'ios_external_accessory',
            'mfiProtocol': preferredProtocol,
            'protocolStrings': protocols,
            'platform': 'ios',
          },
        );
      }
    } catch (_) {}
  }
}
