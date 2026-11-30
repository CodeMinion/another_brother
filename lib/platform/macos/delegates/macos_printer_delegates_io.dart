import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;

import 'package:another_brother_native/brother_printer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';

/// macOS BLE GATT Device Delegate powered by `package:flutter_blue_plus` (CoreBluetooth on Darwin).
///
/// Mirrors `com.brother.ptouch.sdk.connection.BLEConnection` (`extracted/classes.jar`):
/// - Target Service UUID: `a76eb9e0-f3ac-4990-84cf-3a94d2426b2b`
/// - Read Characteristic UUID: `a76eb9e1-f3ac-4990-84cf-3a94d2426b2b`
/// - Write Characteristic UUID: `a76eb9e2-f3ac-4990-84cf-3a94d2426b2b`
/// - Uses CoreBluetooth's automatic MTU negotiation (`dev.mtuNow - 3`, up to 509-byte payload chunks)
/// - Retries up to 3 times on initial connection (`CONNECT_RETRY_MAXCOUNT = 3`).
class MacosBleGattDeviceDelegate extends BleGattDeviceDelegate {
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

  MacosBleGattDeviceDelegate({
    required this.macAddress,
    this.localName,
  });

  factory MacosBleGattDeviceDelegate.fromDiscovered(
    DiscoveredPrinter printer,
  ) {
    final mac = (printer.metadata['macAddress'] as String?)?.trim() ?? '';
    return MacosBleGattDeviceDelegate(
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
          mtu: null, // CoreBluetooth negotiates MTU automatically on macOS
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
        'macOS BLE GATT connection to $macAddress is not open',
      );
    }
    if (chunk.isEmpty) return;

    // Inspect characteristic properties: some Brother BLE printers (e.g. RJ-4250WB)
    // only expose the `write` property (`writeWithoutResponse == false`).
    final useWithoutResponse =
        withoutResponse && wc.properties.writeWithoutResponse;

    // Respect the live CoreBluetooth negotiated MTU (`mtuNow - 3`, e.g. 185 - 3 = 182 bytes
    // on RJ-4250WB) so writes never exceed the negotiated ATT payload size.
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
        'macOS BLE GATT connection to $macAddress is not open',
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

/// macOS Bluetooth Classic RFCOMM Stream Endpoint Delegate powered by
/// `package:flutter_classic_bluetooth`.
///
/// Mirrors `com.brother.ptouch.sdk.connection.BluetoothConnection` (`extracted/classes.jar`):
/// - Connects to Brother's Serial Port Profile (SPP) UUID
///   `00001101-0000-1000-8000-00805f9b34fb` (`BtcUuid.spp`) via `FlutterClassicBluetooth.connect`
/// - Writes outgoing command and raster data via `BtcConnection.output.add` + `allSent()`
/// - Streams incoming 32-byte Brother status packets via `BtcConnection.input`.
class MacosRfcommEndpointDelegate implements StreamEndpointDelegate {
  static const String sppUuid = '00001101-0000-1000-8000-00805f9b34fb';

  final String macAddress;
  final String? deviceName;
  final String? serialDevicePath;
  final FlutterClassicBluetooth _classicBluetooth;
  final int activeChannel = 1;

  BtcConnection? _connection;
  StreamSubscription<Uint8List>? _dataSub;
  bool _isOpen = false;
  final StreamController<Uint8List> _inputController =
      StreamController<Uint8List>.broadcast();

  MacosRfcommEndpointDelegate({
    required this.macAddress,
    this.deviceName,
    this.serialDevicePath,
    FlutterClassicBluetooth? classicBluetooth,
  }) : _classicBluetooth = classicBluetooth ?? FlutterClassicBluetooth();

  factory MacosRfcommEndpointDelegate.fromDiscovered(
    DiscoveredPrinter printer, {
    FlutterClassicBluetooth? classicBluetooth,
  }) {
    return MacosRfcommEndpointDelegate(
      macAddress: printer.identifier.replaceAll('-', ':').toUpperCase(),
      deviceName: printer.modelName,
      serialDevicePath: printer.metadata['devicePath'] as String?,
      classicBluetooth: classicBluetooth,
    );
  }

  @override
  bool get isOpen => _isOpen;

  @override
  Future<void> open() async {
    // Stop any active discovery inquiry before opening an RFCOMM channel
    try {
      await _classicBluetooth.stopDiscovery();
    } catch (_) {}

    // Retry up to 3 times with short backoff so back-to-back print jobs
    // (such as PT chain-print loops that disconnect and immediately reconnect)
    // succeed even while macOS IOBluetooth is finishing L2CAP/RFCOMM teardown.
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
        'Failed to connect macOS Bluetooth Classic RFCOMM ($sppUuid) to $macAddress'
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
        'macOS Bluetooth RFCOMM connection to $macAddress is not open',
      );
    }
    if (bytes.isEmpty) return;

    await conn.output.add(bytes);
    await conn.output.allSent;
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
      // Allow macOS IOBluetooth RFCOMM / L2CAP channel teardown to settle
      // before an immediate subsequent printImage() reconnects.
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }
}

// ---------------------------------------------------------------------------
// Direct macOS IOKit.framework / CoreFoundation.framework FFI bindings
// (Same pattern as LinuxUsbDeviceDelegate in linux_printer_delegates_io.dart:
//  zero custom Swift/Obj-C code in macos/Runner/ and zero external Homebrew
//  dylib dependencies).
// ---------------------------------------------------------------------------

/// CoreFoundation `CFUUIDBytes` (16-byte struct passed by value to `QueryInterface`).
final class _CFUUIDBytes extends ffi.Struct {
  @ffi.Uint8()
  external int byte0;
  @ffi.Uint8()
  external int byte1;
  @ffi.Uint8()
  external int byte2;
  @ffi.Uint8()
  external int byte3;
  @ffi.Uint8()
  external int byte4;
  @ffi.Uint8()
  external int byte5;
  @ffi.Uint8()
  external int byte6;
  @ffi.Uint8()
  external int byte7;
  @ffi.Uint8()
  external int byte8;
  @ffi.Uint8()
  external int byte9;
  @ffi.Uint8()
  external int byte10;
  @ffi.Uint8()
  external int byte11;
  @ffi.Uint8()
  external int byte12;
  @ffi.Uint8()
  external int byte13;
  @ffi.Uint8()
  external int byte14;
  @ffi.Uint8()
  external int byte15;
}

typedef _IOServiceMatchingC = ffi.Pointer<ffi.Void> Function(
    ffi.Pointer<ffi.Char> name);
typedef _IOServiceMatchingDart = ffi.Pointer<ffi.Void> Function(
    ffi.Pointer<ffi.Char> name);

typedef _IOServiceGetMatchingServicesC = ffi.Int32 Function(
  ffi.Uint32 mainPort,
  ffi.Pointer<ffi.Void> matching,
  ffi.Pointer<ffi.Uint32> existing,
);
typedef _IOServiceGetMatchingServicesDart = int Function(
  int mainPort,
  ffi.Pointer<ffi.Void> matching,
  ffi.Pointer<ffi.Uint32> existing,
);

typedef _IOIteratorNextC = ffi.Uint32 Function(ffi.Uint32 iterator);
typedef _IOIteratorNextDart = int Function(int iterator);

typedef _IOObjectReleaseC = ffi.Int32 Function(ffi.Uint32 object);
typedef _IOObjectReleaseDart = int Function(int object);

typedef _IOCreatePlugInInterfaceForServiceC = ffi.Int32 Function(
  ffi.Uint32 service,
  ffi.Pointer<ffi.Void> pluginType,
  ffi.Pointer<ffi.Void> interfaceType,
  ffi.Pointer<ffi.Pointer<ffi.Pointer<ffi.Pointer<ffi.Void>>>> theInterface,
  ffi.Pointer<ffi.Int32> theScore,
);
typedef _IOCreatePlugInInterfaceForServiceDart = int Function(
  int service,
  ffi.Pointer<ffi.Void> pluginType,
  ffi.Pointer<ffi.Void> interfaceType,
  ffi.Pointer<ffi.Pointer<ffi.Pointer<ffi.Pointer<ffi.Void>>>> theInterface,
  ffi.Pointer<ffi.Int32> theScore,
);

typedef _CFUUIDGetConstantUUIDWithBytesC = ffi.Pointer<ffi.Void> Function(
  ffi.Pointer<ffi.Void> alloc,
  ffi.Uint8 byte0,
  ffi.Uint8 byte1,
  ffi.Uint8 byte2,
  ffi.Uint8 byte3,
  ffi.Uint8 byte4,
  ffi.Uint8 byte5,
  ffi.Uint8 byte6,
  ffi.Uint8 byte7,
  ffi.Uint8 byte8,
  ffi.Uint8 byte9,
  ffi.Uint8 byte10,
  ffi.Uint8 byte11,
  ffi.Uint8 byte12,
  ffi.Uint8 byte13,
  ffi.Uint8 byte14,
  ffi.Uint8 byte15,
);
typedef _CFUUIDGetConstantUUIDWithBytesDart = ffi.Pointer<ffi.Void> Function(
  ffi.Pointer<ffi.Void> alloc,
  int byte0,
  int byte1,
  int byte2,
  int byte3,
  int byte4,
  int byte5,
  int byte6,
  int byte7,
  int byte8,
  int byte9,
  int byte10,
  int byte11,
  int byte12,
  int byte13,
  int byte14,
  int byte15,
);

typedef _CFUUIDGetUUIDBytesC = _CFUUIDBytes Function(
    ffi.Pointer<ffi.Void> uuid);
typedef _CFUUIDGetUUIDBytesDart = _CFUUIDBytes Function(
    ffi.Pointer<ffi.Void> uuid);

// COM / IOUSBInterfaceInterface942 vtable function pointer typedefs:
typedef _QueryInterfaceC = ffi.Int32 Function(
  ffi.Pointer<ffi.Void> self,
  _CFUUIDBytes iid,
  ffi.Pointer<ffi.Pointer<ffi.Void>> ppv,
);
typedef _QueryInterfaceDart = int Function(
  ffi.Pointer<ffi.Void> self,
  _CFUUIDBytes iid,
  ffi.Pointer<ffi.Pointer<ffi.Void>> ppv,
);

typedef _ReleaseC = ffi.Uint32 Function(ffi.Pointer<ffi.Void> self);
typedef _ReleaseDart = int Function(ffi.Pointer<ffi.Void> self);

typedef _UsbSelfCmdC = ffi.Int32 Function(ffi.Pointer<ffi.Void> self);
typedef _UsbSelfCmdDart = int Function(ffi.Pointer<ffi.Void> self);

typedef _UsbGetUInt8C = ffi.Int32 Function(
    ffi.Pointer<ffi.Void> self, ffi.Pointer<ffi.Uint8> outVal);
typedef _UsbGetUInt8Dart = int Function(
    ffi.Pointer<ffi.Void> self, ffi.Pointer<ffi.Uint8> outVal);

typedef _UsbGetUInt16C = ffi.Int32 Function(
    ffi.Pointer<ffi.Void> self, ffi.Pointer<ffi.Uint16> outVal);
typedef _UsbGetUInt16Dart = int Function(
    ffi.Pointer<ffi.Void> self, ffi.Pointer<ffi.Uint16> outVal);

typedef _UsbGetUInt32C = ffi.Int32 Function(
    ffi.Pointer<ffi.Void> self, ffi.Pointer<ffi.Uint32> outVal);
typedef _UsbGetUInt32Dart = int Function(
    ffi.Pointer<ffi.Void> self, ffi.Pointer<ffi.Uint32> outVal);

typedef _UsbPipeCmdC = ffi.Int32 Function(
    ffi.Pointer<ffi.Void> self, ffi.Uint8 pipeRef);
typedef _UsbPipeCmdDart = int Function(ffi.Pointer<ffi.Void> self, int pipeRef);

typedef _GetPipePropertiesC = ffi.Int32 Function(
  ffi.Pointer<ffi.Void> self,
  ffi.Uint8 pipeRef,
  ffi.Pointer<ffi.Uint8> direction,
  ffi.Pointer<ffi.Uint8> number,
  ffi.Pointer<ffi.Uint8> transferType,
  ffi.Pointer<ffi.Uint16> maxPacketSize,
  ffi.Pointer<ffi.Uint8> interval,
);
typedef _GetPipePropertiesDart = int Function(
  ffi.Pointer<ffi.Void> self,
  int pipeRef,
  ffi.Pointer<ffi.Uint8> direction,
  ffi.Pointer<ffi.Uint8> number,
  ffi.Pointer<ffi.Uint8> transferType,
  ffi.Pointer<ffi.Uint16> maxPacketSize,
  ffi.Pointer<ffi.Uint8> interval,
);

typedef _WritePipeTOC = ffi.Int32 Function(
  ffi.Pointer<ffi.Void> self,
  ffi.Uint8 pipeRef,
  ffi.Pointer<ffi.Uint8> buf,
  ffi.Uint32 size,
  ffi.Uint32 noDataTimeout,
  ffi.Uint32 completionTimeout,
);
typedef _WritePipeTODart = int Function(
  ffi.Pointer<ffi.Void> self,
  int pipeRef,
  ffi.Pointer<ffi.Uint8> buf,
  int size,
  int noDataTimeout,
  int completionTimeout,
);

typedef _ReadPipeTOC = ffi.Int32 Function(
  ffi.Pointer<ffi.Void> self,
  ffi.Uint8 pipeRef,
  ffi.Pointer<ffi.Uint8> buf,
  ffi.Pointer<ffi.Uint32> size,
  ffi.Uint32 noDataTimeout,
  ffi.Uint32 completionTimeout,
);
typedef _ReadPipeTODart = int Function(
  ffi.Pointer<ffi.Void> self,
  int pipeRef,
  ffi.Pointer<ffi.Uint8> buf,
  ffi.Pointer<ffi.Uint32> size,
  int noDataTimeout,
  int completionTimeout,
);

typedef _MallocC = ffi.Pointer<ffi.Void> Function(ffi.IntPtr size);
typedef _MallocDart = ffi.Pointer<ffi.Void> Function(int size);

typedef _FreeC = ffi.Void Function(ffi.Pointer<ffi.Void> ptr);
typedef _FreeDart = void Function(ffi.Pointer<ffi.Void> ptr);

/// macOS USB Bulk Device Delegate using direct `dart:ffi` against macOS system
/// `IOKit.framework` (`IOUSBInterfaceInterface`) — with an optional `MethodChannel`
/// fallback for unit testing without physical USB hardware.
///
/// Mirrors `LinuxUsbDeviceDelegate` in `linux_printer_delegates_io.dart` and
/// `com.brother.ptouch.sdk.connection.UsbConnection` (`extracted/classes.jar`):
/// - Zero custom Swift/Objective-C code in `example/macos/Runner/`
/// - Zero external Homebrew dynamic library dependencies (`IOKit.framework` is part of macOS)
/// - Claims Brother USB Printer Interface 0 (`bInterfaceClass == 7`, `idVendor == 0x04F9`),
///   resolves Bulk OUT (`kUSBOut = 0`) and Bulk IN (`kUSBIn = 1`, `kUSBBulk = 2`) pipes,
///   and performs bulk transfers via `WritePipeTO` / `ReadPipeTO`.
class MacosUsbDeviceDelegate implements UsbBulkDeviceDelegate {
  // IOKit USB constants (<IOKit/usb/USBSpec.h> & <IOKit/usb/IOUSBLib.h>):
  static const int _kIOReturnSuccess = 0;
  static const int _kUSBOut = 0;
  static const int _kUSBIn = 1;
  static const int _kUSBBulk = 2;
  static const int _kUSBPrinterClass = 7;

  // IOUSBInterfaceStruct942 vtable indices (verified via C offsetof(struct IOUSBInterfaceStruct942, ...)):
  //   0: _reserved
  //   1: QueryInterface
  //   2: AddRef
  //   3: Release
  //   8: USBInterfaceOpen
  //   9: USBInterfaceClose
  //  10: GetInterfaceClass
  //  13: GetDeviceVendor
  //  14: GetDeviceProduct
  //  17: GetInterfaceNumber
  //  19: GetNumEndpoints
  //  20: GetLocationID
  //  26: GetPipeProperties
  //  39: ReadPipeTO
  //  40: WritePipeTO
  //  44: USBInterfaceOpenSeize
  //  45: ClearPipeStallBothEnds
  static const int _idxQueryInterface = 1;
  static const int _idxRelease = 3;
  static const int _idxUSBInterfaceOpen = 8;
  static const int _idxUSBInterfaceClose = 9;
  static const int _idxGetInterfaceClass = 10;
  static const int _idxGetDeviceVendor = 13;
  static const int _idxGetDeviceProduct = 14;
  static const int _idxGetInterfaceNumber = 17;
  static const int _idxGetNumEndpoints = 19;
  static const int _idxGetLocationID = 20;
  static const int _idxGetPipeProperties = 26;
  static const int _idxReadPipeTO = 39;
  static const int _idxWritePipeTO = 40;
  static const int _idxUSBInterfaceOpenSeize = 44;
  static const int _idxClearPipeStallBothEnds = 45;

  static final ffi.DynamicLibrary _libc = ffi.DynamicLibrary.process();
  static final ffi.DynamicLibrary _iokit = ffi.DynamicLibrary.open(
    '/System/Library/Frameworks/IOKit.framework/IOKit',
  );
  static final ffi.DynamicLibrary _cf = ffi.DynamicLibrary.open(
    '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation',
  );

  static final _MallocDart _malloc =
      _libc.lookupFunction<_MallocC, _MallocDart>('malloc');
  static final _FreeDart _free =
      _libc.lookupFunction<_FreeC, _FreeDart>('free');

  static final _IOServiceMatchingDart _ioServiceMatching = _iokit
      .lookupFunction<_IOServiceMatchingC, _IOServiceMatchingDart>(
          'IOServiceMatching');
  static final _IOServiceGetMatchingServicesDart _ioServiceGetMatchingServices =
      _iokit.lookupFunction<_IOServiceGetMatchingServicesC,
          _IOServiceGetMatchingServicesDart>('IOServiceGetMatchingServices');
  static final _IOIteratorNextDart _ioIteratorNext =
      _iokit.lookupFunction<_IOIteratorNextC, _IOIteratorNextDart>(
          'IOIteratorNext');
  static final _IOObjectReleaseDart _ioObjectRelease =
      _iokit.lookupFunction<_IOObjectReleaseC, _IOObjectReleaseDart>(
          'IOObjectRelease');
  static final _IOCreatePlugInInterfaceForServiceDart
      _ioCreatePlugInInterfaceForService = _iokit.lookupFunction<
          _IOCreatePlugInInterfaceForServiceC,
          _IOCreatePlugInInterfaceForServiceDart>(
      'IOCreatePlugInInterfaceForService');

  static final _CFUUIDGetConstantUUIDWithBytesDart
      _cfUuidGetConstantUuidWithBytes = _cf.lookupFunction<
          _CFUUIDGetConstantUUIDWithBytesC,
          _CFUUIDGetConstantUUIDWithBytesDart>(
      'CFUUIDGetConstantUUIDWithBytes');
  static final _CFUUIDGetUUIDBytesDart _cfUuidGetUuidBytes = _cf
      .lookupFunction<_CFUUIDGetUUIDBytesC, _CFUUIDGetUUIDBytesDart>(
          'CFUUIDGetUUIDBytes');

  final String devicePath;
  final int? locationId;
  final int vendorId;
  final int? productId;
  final MethodChannel? _mockChannel;

  ffi.Pointer<ffi.Pointer<ffi.Pointer<ffi.Void>>> _usbIf = ffi.nullptr;
  int _pipeOut = 0;
  int _pipeIn = 0;
  bool _isOpen = false;
  bool _usingMockChannel = false;

  MacosUsbDeviceDelegate({
    required this.devicePath,
    this.locationId,
    this.vendorId = UsbBulkDeviceDelegate.brotherVendorId,
    this.productId,
    MethodChannel? channel,
  }) : _mockChannel = channel;

  factory MacosUsbDeviceDelegate.fromDiscovered(
    DiscoveredPrinter printer, {
    MethodChannel? channel,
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
    return MacosUsbDeviceDelegate(
      devicePath: printer.identifier,
      locationId: (meta['locationId'] as num?)?.toInt(),
      vendorId: (meta['vendorIdInt'] as num?)?.toInt() ??
          UsbBulkDeviceDelegate.brotherVendorId,
      productId: parsedPid,
      channel: channel,
    );
  }

  @override
  bool get isOpen => _isOpen;

  static ffi.Pointer<ffi.Void> _allocCString(String str) {
    final bytes = utf8.encode(str);
    final ptr = _malloc(bytes.length + 1).cast<ffi.Uint8>();
    for (int i = 0; i < bytes.length; i++) {
      (ptr + i).value = bytes[i];
    }
    (ptr + bytes.length).value = 0;
    return ptr.cast<ffi.Void>();
  }

  @override
  Future<void> open() async {
    // Allow unit tests to inject a mock MethodChannel without needing hardware IOKit
    if (_mockChannel != null) {
      final ok = await _mockChannel.invokeMethod<bool>(
        'connectUsb',
        <String, Object?>{
          'vendorId': vendorId,
          if (productId != null) 'productId': productId,
          if (locationId != null) 'locationId': locationId,
          'devicePath': devicePath,
        },
      );
      if (ok != true) {
        throw StateError('Failed to open mocked macOS USB device $devicePath');
      }
      _usingMockChannel = true;
      _isOpen = true;
      return;
    }

    await close();

    // kIOUSBInterfaceUserClientTypeID: 2d9786c6-9ef3-11d4-ad51-000a27052861
    final userClientTypeId = _cfUuidGetConstantUuidWithBytes(
      ffi.nullptr,
      0x2d,
      0x97,
      0x86,
      0xc6,
      0x9e,
      0xf3,
      0x11,
      0xD4,
      0xad,
      0x51,
      0x00,
      0x0a,
      0x27,
      0x05,
      0x28,
      0x61,
    );
    // kIOCFPlugInInterfaceID: C244E858-109C-11D4-91D4-0050E4C6426F
    final cfPlugInId = _cfUuidGetConstantUuidWithBytes(
      ffi.nullptr,
      0xC2,
      0x44,
      0xE8,
      0x58,
      0x10,
      0x9C,
      0x11,
      0xD4,
      0x91,
      0xD4,
      0x00,
      0x50,
      0xE4,
      0xC6,
      0x42,
      0x6F,
    );
    // kIOUSBInterfaceInterfaceID100: 73c97ae8-9ef3-11d4-b1d0-000a27052861
    final usbInterfaceId = _cfUuidGetConstantUuidWithBytes(
      ffi.nullptr,
      0x73,
      0xc9,
      0x7a,
      0xe8,
      0x9e,
      0xf3,
      0x11,
      0xD4,
      0xb1,
      0xd0,
      0x00,
      0x0a,
      0x27,
      0x05,
      0x28,
      0x61,
    );
    final usbInterfaceUuidBytes = _cfUuidGetUuidBytes(usbInterfaceId);

    final classNamePtr = _allocCString('IOUSBInterface');
    final iterPtr = _malloc(4).cast<ffi.Uint32>();
    final plugInOutPtr = _malloc(8)
        .cast<ffi.Pointer<ffi.Pointer<ffi.Pointer<ffi.Void>>>>();
    final scorePtr = _malloc(4).cast<ffi.Int32>();
    final rawIfOutPtr = _malloc(8).cast<ffi.Pointer<ffi.Void>>();
    final u8Ptr1 = _malloc(1).cast<ffi.Uint8>();
    final u8Ptr2 = _malloc(1).cast<ffi.Uint8>();
    final u8Ptr3 = _malloc(1).cast<ffi.Uint8>();
    final u8Ptr4 = _malloc(1).cast<ffi.Uint8>();
    final u16Ptr = _malloc(2).cast<ffi.Uint16>();
    final u32Ptr = _malloc(4).cast<ffi.Uint32>();

    int iterator = 0;
    try {
      final matchingDict = _ioServiceMatching(classNamePtr.cast<ffi.Char>());
      if (matchingDict == ffi.nullptr) {
        throw StateError('IOServiceMatching("IOUSBInterface") returned null');
      }

      iterPtr.value = 0;
      final kr = _ioServiceGetMatchingServices(0, matchingDict, iterPtr);
      if (kr != _kIOReturnSuccess) {
        throw StateError('IOServiceGetMatchingServices failed: 0x${kr.toRadixString(16)}');
      }
      iterator = iterPtr.value;

      while (true) {
        final service = _ioIteratorNext(iterator);
        if (service == 0) break;

        try {
          plugInOutPtr.value = ffi.nullptr;
          scorePtr.value = 0;
          final plugKr = _ioCreatePlugInInterfaceForService(
            service,
            userClientTypeId,
            cfPlugInId,
            plugInOutPtr,
            scorePtr,
          );
          if (plugKr != _kIOReturnSuccess || plugInOutPtr.value == ffi.nullptr) {
            continue;
          }

          final plugIn = plugInOutPtr.value;
          final plugVtable = plugIn.value;
          final queryInterface = plugVtable[_idxQueryInterface]
              .cast<ffi.NativeFunction<_QueryInterfaceC>>()
              .asFunction<_QueryInterfaceDart>();
          final releasePlugIn = plugVtable[_idxRelease]
              .cast<ffi.NativeFunction<_ReleaseC>>()
              .asFunction<_ReleaseDart>();

          rawIfOutPtr.value = ffi.nullptr;
          final qRes = queryInterface(
            plugIn.cast<ffi.Void>(),
            usbInterfaceUuidBytes,
            rawIfOutPtr,
          );
          releasePlugIn(plugIn.cast<ffi.Void>());

          if (qRes != 0 || rawIfOutPtr.value == ffi.nullptr) {
            continue;
          }

          final usbIf = rawIfOutPtr.value
              .cast<ffi.Pointer<ffi.Pointer<ffi.Void>>>();
          final vtable = usbIf.value;
          final usbSelf = usbIf.cast<ffi.Void>();

          final releaseIf = vtable[_idxRelease]
              .cast<ffi.NativeFunction<_ReleaseC>>()
              .asFunction<_ReleaseDart>();
          final getVendor = vtable[_idxGetDeviceVendor]
              .cast<ffi.NativeFunction<_UsbGetUInt16C>>()
              .asFunction<_UsbGetUInt16Dart>();
          final getProduct = vtable[_idxGetDeviceProduct]
              .cast<ffi.NativeFunction<_UsbGetUInt16C>>()
              .asFunction<_UsbGetUInt16Dart>();
          final getIfNum = vtable[_idxGetInterfaceNumber]
              .cast<ffi.NativeFunction<_UsbGetUInt8C>>()
              .asFunction<_UsbGetUInt8Dart>();
          final getIfClass = vtable[_idxGetInterfaceClass]
              .cast<ffi.NativeFunction<_UsbGetUInt8C>>()
              .asFunction<_UsbGetUInt8Dart>();
          final getLocId = vtable[_idxGetLocationID]
              .cast<ffi.NativeFunction<_UsbGetUInt32C>>()
              .asFunction<_UsbGetUInt32Dart>();

          u16Ptr.value = 0;
          getVendor(usbSelf, u16Ptr);
          final devVid = u16Ptr.value;

          u16Ptr.value = 0;
          getProduct(usbSelf, u16Ptr);
          final devPid = u16Ptr.value;

          u8Ptr1.value = 255;
          getIfNum(usbSelf, u8Ptr1);
          final ifNum = u8Ptr1.value;

          u8Ptr1.value = 0;
          getIfClass(usbSelf, u8Ptr1);
          final ifClass = u8Ptr1.value;

          u32Ptr.value = 0;
          getLocId(usbSelf, u32Ptr);
          final devLoc = u32Ptr.value;

          final matchesVid = devVid == vendorId;
          final matchesPid =
              productId == null || productId == 0 || devPid == productId;
          final matchesLoc =
              locationId == null || locationId == 0 || devLoc == locationId;
          final matchesPrinterIf = ifNum == 0 || ifClass == _kUSBPrinterClass;

          if (!matchesVid || !matchesPid || !matchesLoc || !matchesPrinterIf) {
            releaseIf(usbSelf);
            continue;
          }

          final openSeize = vtable[_idxUSBInterfaceOpenSeize]
              .cast<ffi.NativeFunction<_UsbSelfCmdC>>()
              .asFunction<_UsbSelfCmdDart>();
          final openNormal = vtable[_idxUSBInterfaceOpen]
              .cast<ffi.NativeFunction<_UsbSelfCmdC>>()
              .asFunction<_UsbSelfCmdDart>();
          final closeIf = vtable[_idxUSBInterfaceClose]
              .cast<ffi.NativeFunction<_UsbSelfCmdC>>()
              .asFunction<_UsbSelfCmdDart>();

          int openKr = openSeize(usbSelf);
          if (openKr != _kIOReturnSuccess) {
            openKr = openNormal(usbSelf);
          }
          if (openKr != _kIOReturnSuccess) {
            releaseIf(usbSelf);
            continue;
          }

          final getNumEndpoints = vtable[_idxGetNumEndpoints]
              .cast<ffi.NativeFunction<_UsbGetUInt8C>>()
              .asFunction<_UsbGetUInt8Dart>();
          final getPipeProperties = vtable[_idxGetPipeProperties]
              .cast<ffi.NativeFunction<_GetPipePropertiesC>>()
              .asFunction<_GetPipePropertiesDart>();
          final clearStall = vtable[_idxClearPipeStallBothEnds]
              .cast<ffi.NativeFunction<_UsbPipeCmdC>>()
              .asFunction<_UsbPipeCmdDart>();

          u8Ptr1.value = 0;
          getNumEndpoints(usbSelf, u8Ptr1);
          final numEndpoints = u8Ptr1.value;

          int foundOut = 0;
          int foundIn = 0;
          for (int pipeRef = 1; pipeRef <= numEndpoints; pipeRef++) {
            u8Ptr1.value = 0; // direction
            u8Ptr2.value = 0; // number
            u8Ptr3.value = 0; // transferType
            u16Ptr.value = 0; // maxPacketSize
            u8Ptr4.value = 0; // interval
            final pKr = getPipeProperties(
              usbSelf,
              pipeRef,
              u8Ptr1,
              u8Ptr2,
              u8Ptr3,
              u16Ptr,
              u8Ptr4,
            );
            if (pKr == _kIOReturnSuccess && u8Ptr3.value == _kUSBBulk) {
              if (u8Ptr1.value == _kUSBOut && foundOut == 0) {
                foundOut = pipeRef;
              } else if (u8Ptr1.value == _kUSBIn && foundIn == 0) {
                foundIn = pipeRef;
              }
            }
          }

          if (foundOut > 0 && foundIn > 0) {
            clearStall(usbSelf, foundOut);
            clearStall(usbSelf, foundIn);
            _usbIf = usbIf;
            _pipeOut = foundOut;
            _pipeIn = foundIn;
            _isOpen = true;
            return;
          }

          closeIf(usbSelf);
          releaseIf(usbSelf);
        } finally {
          _ioObjectRelease(service);
        }
      }
    } finally {
      if (iterator != 0) {
        _ioObjectRelease(iterator);
      }
      _free(classNamePtr);
      _free(iterPtr.cast<ffi.Void>());
      _free(plugInOutPtr.cast<ffi.Void>());
      _free(scorePtr.cast<ffi.Void>());
      _free(rawIfOutPtr.cast<ffi.Void>());
      _free(u8Ptr1.cast<ffi.Void>());
      _free(u8Ptr2.cast<ffi.Void>());
      _free(u8Ptr3.cast<ffi.Void>());
      _free(u8Ptr4.cast<ffi.Void>());
      _free(u16Ptr.cast<ffi.Void>());
      _free(u32Ptr.cast<ffi.Void>());
    }

    throw StateError(
      'Failed to open macOS IOKit USB bulk connection for Brother device $devicePath '
      '(VID: 0x${vendorId.toRadixString(16)}, PID: ${productId != null ? "0x${productId!.toRadixString(16)}" : "any"})',
    );
  }

  @override
  Future<void> bulkTransferOut(
    Uint8List data, {
    Duration timeout = UsbBulkDeviceDelegate.defaultWriteTimeout,
  }) async {
    if (!isOpen) {
      throw StateError('macOS USB printer device $devicePath is not open');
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

    final usbIf = _usbIf;
    if (usbIf == ffi.nullptr || _pipeOut <= 0) {
      throw StateError('macOS IOKit USB interface is not open');
    }

    final vtable = usbIf.value;
    final usbSelf = usbIf.cast<ffi.Void>();
    final writePipeTO = vtable[_idxWritePipeTO]
        .cast<ffi.NativeFunction<_WritePipeTOC>>()
        .asFunction<_WritePipeTODart>();
    final clearStall = vtable[_idxClearPipeStallBothEnds]
        .cast<ffi.NativeFunction<_UsbPipeCmdC>>()
        .asFunction<_UsbPipeCmdDart>();

    final bufPtr = _malloc(data.length).cast<ffi.Uint8>();
    try {
      for (int i = 0; i < data.length; i++) {
        (bufPtr + i).value = data[i];
      }
      final timeoutMs = timeout.inMilliseconds.clamp(1000, 60000);
      final kr = writePipeTO(
        usbSelf,
        _pipeOut,
        bufPtr,
        data.length,
        timeoutMs,
        timeoutMs,
      );
      if (kr != _kIOReturnSuccess) {
        clearStall(usbSelf, _pipeOut);
        throw StateError(
          'macOS IOKit USB WritePipeTO failed on pipe $_pipeOut '
          '(0x${(kr & 0xFFFFFFFF).toRadixString(16)})',
        );
      }
    } finally {
      _free(bufPtr.cast<ffi.Void>());
    }
  }

  @override
  Future<Uint8List> bulkTransferIn(
    int maxLength, {
    Duration timeout = UsbBulkDeviceDelegate.defaultReadTimeout,
  }) async {
    if (!isOpen) {
      throw StateError('macOS USB printer device $devicePath is not open');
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

    final usbIf = _usbIf;
    if (usbIf == ffi.nullptr || _pipeIn <= 0) {
      return Uint8List(0);
    }

    final vtable = usbIf.value;
    final usbSelf = usbIf.cast<ffi.Void>();
    final readPipeTO = vtable[_idxReadPipeTO]
        .cast<ffi.NativeFunction<_ReadPipeTOC>>()
        .asFunction<_ReadPipeTODart>();
    final clearStall = vtable[_idxClearPipeStallBothEnds]
        .cast<ffi.NativeFunction<_UsbPipeCmdC>>()
        .asFunction<_UsbPipeCmdDart>();

    final bufPtr = _malloc(maxLength).cast<ffi.Uint8>();
    final sizePtr = _malloc(4).cast<ffi.Uint32>();
    try {
      sizePtr.value = maxLength;
      final sliceTimeoutMs = timeout.inMilliseconds.clamp(50, 1000);
      final kr = readPipeTO(
        usbSelf,
        _pipeIn,
        bufPtr,
        sizePtr,
        sliceTimeoutMs,
        sliceTimeoutMs,
      );
      if (kr != _kIOReturnSuccess) {
        clearStall(usbSelf, _pipeIn);
        return Uint8List(0);
      }
      final count = sizePtr.value;
      if (count <= 0) {
        return Uint8List(0);
      }
      final copy = Uint8List(count);
      for (int i = 0; i < count; i++) {
        copy[i] = (bufPtr + i).value;
      }
      return copy;
    } finally {
      _free(bufPtr.cast<ffi.Void>());
      _free(sizePtr.cast<ffi.Void>());
    }
  }

  @override
  Future<void> close() async {
    _isOpen = false;
    if (_usingMockChannel && _mockChannel != null) {
      _usingMockChannel = false;
      try {
        await _mockChannel.invokeMethod<void>('disconnectUsb');
      } catch (_) {}
      return;
    }

    final usbIf = _usbIf;
    _usbIf = ffi.nullptr;
    _pipeOut = 0;
    _pipeIn = 0;
    if (usbIf != ffi.nullptr) {
      final vtable = usbIf.value;
      final usbSelf = usbIf.cast<ffi.Void>();
      final closeIf = vtable[_idxUSBInterfaceClose]
          .cast<ffi.NativeFunction<_UsbSelfCmdC>>()
          .asFunction<_UsbSelfCmdDart>();
      final releaseIf = vtable[_idxRelease]
          .cast<ffi.NativeFunction<_ReleaseC>>()
          .asFunction<_ReleaseDart>();
      try {
        closeIf(usbSelf);
      } catch (_) {}
      try {
        releaseIf(usbSelf);
      } catch (_) {}
    }
  }
}
