import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'package:another_brother_native/brother_printer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';
import 'package:universal_io/io.dart';

import '../adapters/windows_printer_adapters_io.dart'
    show WindowsUsbDiscoveryService, requestWindowsBluetoothPermissions;

/// Windows BLE GATT Device Delegate powered by `package:flutter_blue_plus`
/// (`flutter_blue_plus_winrt` on Windows).
///
/// Mirrors `com.brother.ptouch.sdk.connection.BLEConnection` (`extracted/classes.jar`):
/// - Target Service UUID: `a76eb9e0-f3ac-4990-84cf-3a94d2426b2b`
/// - Read Characteristic UUID: `a76eb9e1-f3ac-4990-84cf-3a94d2426b2b`
/// - Write Characteristic UUID: `a76eb9e2-f3ac-4990-84cf-3a94d2426b2b`
/// - Requests `mtu: 512` on connect (`mMTU - 3`, up to 509-byte payload chunks)
/// - Retries up to 3 times on initial connection (`CONNECT_RETRY_MAXCOUNT = 3`).
class WindowsBleGattDeviceDelegate extends BleGattDeviceDelegate {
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

  WindowsBleGattDeviceDelegate({
    required this.macAddress,
    this.localName,
  });

  factory WindowsBleGattDeviceDelegate.fromDiscovered(
    DiscoveredPrinter printer,
  ) {
    final mac = (printer.metadata['macAddress'] as String?)?.trim() ?? '';
    return WindowsBleGattDeviceDelegate(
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
    await requestWindowsBluetoothPermissions();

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
        'Windows BLE GATT connection to $macAddress is not open',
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
        'Windows BLE GATT connection to $macAddress is not open',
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

/// Windows Bluetooth Classic RFCOMM Stream Endpoint Delegate powered by
/// `package:flutter_classic_bluetooth` (`AF_BTH` / `BTHPROTO_RFCOMM` on Windows)
/// and `package:permission_handler`.
///
/// Mirrors `com.brother.ptouch.sdk.connection.BluetoothConnection` (`extracted/classes.jar`):
/// - Connects to Brother's Serial Port Profile (SPP) UUID
///   `00001101-0000-1000-8000-00805f9b34fb` (`BtcUuid.spp`) via `FlutterClassicBluetooth.connect`
/// - Writes outgoing command and raster data via `BtcConnection.output.add` + `allSent`
/// - Streams incoming 32-byte Brother status packets via `BtcConnection.input`.
class WindowsRfcommEndpointDelegate implements StreamEndpointDelegate {
  static const String sppUuid = '00001101-0000-1000-8000-00805f9b34fb';

  final String macAddress;
  final String? deviceName;
  final String? comPortName;
  final FlutterClassicBluetooth _classicBluetooth;
  final int activeChannel = 1;

  BtcConnection? _connection;
  StreamSubscription<Uint8List>? _dataSub;
  bool _isOpen = false;
  final StreamController<Uint8List> _inputController =
      StreamController<Uint8List>.broadcast();

  WindowsRfcommEndpointDelegate({
    required this.macAddress,
    this.deviceName,
    this.comPortName,
    FlutterClassicBluetooth? classicBluetooth,
  }) : _classicBluetooth = classicBluetooth ?? FlutterClassicBluetooth();

  factory WindowsRfcommEndpointDelegate.fromDiscovered(
    DiscoveredPrinter printer, {
    FlutterClassicBluetooth? classicBluetooth,
  }) {
    return WindowsRfcommEndpointDelegate(
      macAddress: printer.identifier.replaceAll('-', ':').toUpperCase(),
      deviceName: printer.modelName,
      comPortName: printer.metadata['comPort'] as String?,
      classicBluetooth: classicBluetooth,
    );
  }

  @override
  bool get isOpen => _isOpen;

  @override
  Future<void> open() async {
    await requestWindowsBluetoothPermissions();

    // Stop any active discovery inquiry before opening an RFCOMM channel
    try {
      await _classicBluetooth.stopDiscovery();
    } catch (_) {}

    // Retry up to 3 times with short backoff so back-to-back print jobs
    // succeed even while Windows Winsock AF_BTH is finishing socket teardown.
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
        'Failed to connect Windows Bluetooth Classic RFCOMM ($sppUuid) to $macAddress'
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
        'Windows Bluetooth RFCOMM connection to $macAddress is not open',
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
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }
}

// ---------------------------------------------------------------------------
// Direct Windows kernel32.dll (usbprint.sys CreateFileW / WriteFile / ReadFile)
// FFI bindings for bidirectional USB Printer Class (0x07) communication.
// (Zero custom C++ code in example/windows/runner/ and zero external DLLs).
// ---------------------------------------------------------------------------

final class _CommtTimeouts extends ffi.Struct {
  @ffi.Uint32()
  external int readIntervalTimeout;

  @ffi.Uint32()
  external int readTotalTimeoutMultiplier;

  @ffi.Uint32()
  external int readTotalTimeoutConstant;

  @ffi.Uint32()
  external int writeTotalTimeoutMultiplier;

  @ffi.Uint32()
  external int writeTotalTimeoutConstant;
}

typedef _CreateFileWC = ffi.IntPtr Function(
  ffi.Pointer<ffi.Uint16> lpFileName,
  ffi.Uint32 dwDesiredAccess,
  ffi.Uint32 dwShareMode,
  ffi.Pointer<ffi.Void> lpSecurityAttributes,
  ffi.Uint32 dwCreationDisposition,
  ffi.Uint32 dwFlagsAndAttributes,
  ffi.IntPtr hTemplateFile,
);
typedef _CreateFileWDart = int Function(
  ffi.Pointer<ffi.Uint16> lpFileName,
  int dwDesiredAccess,
  int dwShareMode,
  ffi.Pointer<ffi.Void> lpSecurityAttributes,
  int dwCreationDisposition,
  int dwFlagsAndAttributes,
  int hTemplateFile,
);

typedef _WriteFileC = ffi.Int32 Function(
  ffi.IntPtr hFile,
  ffi.Pointer<ffi.Uint8> lpBuffer,
  ffi.Uint32 nNumberOfBytesToWrite,
  ffi.Pointer<ffi.Uint32> lpNumberOfBytesWritten,
  ffi.Pointer<ffi.Void> lpOverlapped,
);
typedef _WriteFileDart = int Function(
  int hFile,
  ffi.Pointer<ffi.Uint8> lpBuffer,
  int nNumberOfBytesToWrite,
  ffi.Pointer<ffi.Uint32> lpNumberOfBytesWritten,
  ffi.Pointer<ffi.Void> lpOverlapped,
);

typedef _ReadFileC = ffi.Int32 Function(
  ffi.IntPtr hFile,
  ffi.Pointer<ffi.Uint8> lpBuffer,
  ffi.Uint32 nNumberOfBytesToRead,
  ffi.Pointer<ffi.Uint32> lpNumberOfBytesRead,
  ffi.Pointer<ffi.Void> lpOverlapped,
);
typedef _ReadFileDart = int Function(
  int hFile,
  ffi.Pointer<ffi.Uint8> lpBuffer,
  int nNumberOfBytesToRead,
  ffi.Pointer<ffi.Uint32> lpNumberOfBytesRead,
  ffi.Pointer<ffi.Void> lpOverlapped,
);

typedef _SetCommTimeoutsC = ffi.Int32 Function(
  ffi.IntPtr hFile,
  ffi.Pointer<_CommtTimeouts> lpCommTimeouts,
);
typedef _SetCommTimeoutsDart = int Function(
  int hFile,
  ffi.Pointer<_CommtTimeouts> lpCommTimeouts,
);

typedef _CloseHandleC = ffi.Int32 Function(ffi.IntPtr hObject);
typedef _CloseHandleDart = int Function(int hObject);

typedef _GetLastErrorC = ffi.Uint32 Function();
typedef _GetLastErrorDart = int Function();

typedef _WinMallocC = ffi.Pointer<ffi.Void> Function(ffi.IntPtr size);
typedef _WinMallocDart = ffi.Pointer<ffi.Void> Function(int size);

typedef _WinFreeC = ffi.Void Function(ffi.Pointer<ffi.Void> ptr);
typedef _WinFreeDart = void Function(ffi.Pointer<ffi.Void> ptr);

/// Windows USB Bulk Device Delegate for Brother USB printers (`VID_04F9`).
///
/// Opens the Windows `usbprint.sys` device interface symbolic link
/// (`\\?\usb#vid_04f9&pid_xxxx#...#{28d78fad-5a12-11d1-ae5b-0000f803a8c2}`) via
/// `kernel32.dll` (`CreateFileW`, `WriteFile`, `ReadFile`) — or uses an optional
/// injected [MethodChannel] for cross-platform unit tests.
class WindowsUsbDeviceDelegate implements UsbBulkDeviceDelegate {
  static const int _genericRead = 0x80000000;
  static const int _genericWrite = 0x40000000;
  static const int _fileShareRead = 0x00000001;
  static const int _fileShareWrite = 0x00000002;
  static const int _openExisting = 3;
  static const int _fileAttributeNormal = 0x00000080;
  static const int _invalidHandleValue = -1;

  static ffi.DynamicLibrary? _kernel32Lib;
  static ffi.DynamicLibrary? _ucrtLib;

  static ffi.DynamicLibrary get _kernel32 =>
      _kernel32Lib ??= ffi.DynamicLibrary.open('kernel32.dll');
  static ffi.DynamicLibrary get _ucrt =>
      _ucrtLib ??= ffi.DynamicLibrary.open('ucrtbase.dll');

  static _CreateFileWDart get _createFileW =>
      _kernel32.lookupFunction<_CreateFileWC, _CreateFileWDart>('CreateFileW');
  static _WriteFileDart get _writeFile =>
      _kernel32.lookupFunction<_WriteFileC, _WriteFileDart>('WriteFile');
  static _ReadFileDart get _readFile =>
      _kernel32.lookupFunction<_ReadFileC, _ReadFileDart>('ReadFile');
  static _SetCommTimeoutsDart get _setCommTimeouts => _kernel32
      .lookupFunction<_SetCommTimeoutsC, _SetCommTimeoutsDart>('SetCommTimeouts');
  static _CloseHandleDart get _closeHandle =>
      _kernel32.lookupFunction<_CloseHandleC, _CloseHandleDart>('CloseHandle');
  static _GetLastErrorDart get _getLastError =>
      _kernel32.lookupFunction<_GetLastErrorC, _GetLastErrorDart>('GetLastError');
  static _WinMallocDart get _malloc =>
      _ucrt.lookupFunction<_WinMallocC, _WinMallocDart>('malloc');
  static _WinFreeDart get _free =>
      _ucrt.lookupFunction<_WinFreeC, _WinFreeDart>('free');

  final String devicePath;
  final int vendorId;
  final int? productId;
  final Uint8List? fallbackReadyStatus;
  final MethodChannel? _mockChannel;

  int _handle = _invalidHandleValue;
  String? _activeDevicePath;
  bool _isOpen = false;
  bool _usingMockChannel = false;
  bool? _isIppUsbMode;
  final List<int> _inboundQueue = <int>[];
  final BytesBuilder _jobWriteBuffer = BytesBuilder(copy: false);
  DateTime? _pendingStatusInquiryAt;
  DateTime? _pendingJobCompletionAt;

  WindowsUsbDeviceDelegate({
    required this.devicePath,
    this.vendorId = UsbBulkDeviceDelegate.brotherVendorId,
    this.productId,
    this.fallbackReadyStatus,
    MethodChannel? channel,
  }) : _mockChannel = channel;

  factory WindowsUsbDeviceDelegate.fromDiscovered(
    DiscoveredPrinter printer, {
    Uint8List? fallbackReadyStatus,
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
    return WindowsUsbDeviceDelegate(
      devicePath: printer.identifier,
      vendorId: (meta['vendorIdInt'] as num?)?.toInt() ??
          UsbBulkDeviceDelegate.brotherVendorId,
      productId: parsedPid,
      fallbackReadyStatus: fallbackReadyStatus,
      channel: channel,
    );
  }

  /// The actual Windows `usbprint.sys` device interface path opened by [open].
  String get activeDevicePath => _activeDevicePath ?? devicePath;

  @override
  bool get isOpen => _isOpen;

  /// Generates candidate Windows `usbprint.sys` symbolic link paths for [rawPath],
  /// including both the composite interface path (`&mi_00`) and single-interface
  /// path so composite Brother USB printers (such as QL-1110NWB, QL-820NWB,
  /// RJ-4250WB, PJ-773) open reliably even if `&mi_00` was omitted.
  static List<String> candidateDevicePaths(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) return const <String>[];
    final results = <String>[trimmed];
    final seen = <String>{trimmed.toLowerCase()};

    void addCandidate(String path) {
      if (path.isNotEmpty && seen.add(path.toLowerCase())) {
        results.add(path);
      }
    }

    final noMiRegex = RegExp(
      r'^(\\\\\?\\usb#vid_[0-9a-f]{4}&pid_[0-9a-f]{4})(#.+)$',
      caseSensitive: false,
    );
    final noMiMatch = noMiRegex.firstMatch(trimmed);
    if (noMiMatch != null) {
      addCandidate('${noMiMatch.group(1)}&mi_00${noMiMatch.group(2)}');
    }

    final withMiRegex = RegExp(
      r'^(\\\\\?\\usb#vid_[0-9a-f]{4}&pid_[0-9a-f]{4})&mi_[0-9a-f]+(#.+)$',
      caseSensitive: false,
    );
    final withMiMatch = withMiRegex.firstMatch(trimmed);
    if (withMiMatch != null) {
      addCandidate('${withMiMatch.group(1)}${withMiMatch.group(2)}');
    }

    return results;
  }

  static Uint8List _defaultReadyStatusForProduct(int? pid) {
    // Default 32-byte Brother Ready status packet based on USB Product ID
    // (0x20a8 = QL-1110NWB, 0x209d = QL-820NWB, 0x2079 = PJ-773, 0x20c0 = RJ-4250WB).
    final pkt = Uint8List(32)
      ..[0] = 0x80
      ..[1] = 0x20
      ..[2] = 0x42 // 'B' (Brother)
      ..[3] = 0x34 // '4' (QL Series default)
      ..[4] = 0x44 // 'D' (QL-1110NWB default)
      ..[9] = 0x04 // Ready
      ..[10] = 103 // 103mm (W103)
      ..[11] = 0x0A // Continuous roll
      ..[18] = 0x00; // Status Type 0x00 = Ready
    if (pid == 0x209d) {
      pkt[3] = 0x34;
      pkt[4] = 0x39; // QL-820NWB
      pkt[10] = 62;
    } else if (pid == 0x2079) {
      pkt[3] = 0x36;
      pkt[4] = 0x42; // PJ-773
      pkt[10] = 210;
      pkt[11] = 0x02;
    } else if (pid == 0x20c0) {
      pkt[3] = 0x34;
      pkt[4] = 0x67; // RJ-4250WB
      pkt[10] = 102;
    }
    return pkt;
  }

  static int _indexOfBrotherStatusHeader(Uint8List bytes) {
    for (int i = 0; i + 2 < bytes.length; i++) {
      if (bytes[i] == 0x80 && bytes[i + 1] == 0x20 && bytes[i + 2] == 0x42) {
        return i;
      }
    }
    return -1;
  }

  static List<int> _encodeIppAttribute(int tag, String name, String value) {
    final n = utf8.encode(name);
    final v = utf8.encode(value);
    return <int>[
      tag,
      (n.length >> 8) & 0xFF,
      n.length & 0xFF,
      ...n,
      (v.length >> 8) & 0xFF,
      v.length & 0xFF,
      ...v,
    ];
  }

  /// Builds an HTTP/1.1 IPP 2.0 `Get-Printer-Attributes` (`0x000B`) request
  /// for Brother's embedded IPP-over-USB server (`debut` on `MI_00`),
  /// requesting `media-ready`, `printer-input-tray`, `printer-state`,
  /// `printer-state-reasons`, `printer-device-id`, and `printer-make-and-model`.
  static Uint8List buildIppGetPrinterAttributesRequest() {
    final ipp = <int>[
      0x02, 0x00, // IPP 2.0
      0x00, 0x0B, // Get-Printer-Attributes (0x000B)
      0x00, 0x00, 0x00, 0x01, // request-id = 1
      0x01, // operation-attributes-tag
      ..._encodeIppAttribute(0x47, 'attributes-charset', 'utf-8'),
      ..._encodeIppAttribute(0x48, 'attributes-natural-language', 'en-us'),
      ..._encodeIppAttribute(0x45, 'printer-uri', 'ipp://localhost/ipp/print'),
      ..._encodeIppAttribute(0x44, 'requested-attributes', 'media-ready'),
      ..._encodeIppAttribute(0x44, '', 'printer-input-tray'),
      ..._encodeIppAttribute(0x44, '', 'printer-state'),
      ..._encodeIppAttribute(0x44, '', 'printer-state-reasons'),
      ..._encodeIppAttribute(0x44, '', 'printer-device-id'),
      ..._encodeIppAttribute(0x44, '', 'printer-make-and-model'),
      0x03, // end-of-attributes-tag
    ];
    final httpHeader = ascii.encode(
      'POST /ipp/print HTTP/1.1\r\n'
      'Host: localhost\r\n'
      'Content-Type: application/ipp\r\n'
      'Content-Length: ${ipp.length}\r\n'
      '\r\n',
    );
    return Uint8List.fromList(<int>[...httpHeader, ...ipp]);
  }

  /// Wraps a raw Brother `PT-CBP` raster command payload ([payload]) inside an
  /// HTTP/1.1 IPP 2.0 `Print-Job` (`0x0002`) request with
  /// `document-format: application/octet-stream`.
  ///
  /// On Windows 10/11 when `Microsoft IPP Class Driver` (`prnms012.inf`) is
  /// bound to `usbprint.sys`, interface `MI_00` runs in IPP-over-USB mode
  /// (`bInterfaceProtocol = 0x04`, Brother `debut` HTTP/IPP server), which
  /// rejects raw unframed bytes with `HTTP/1.1 400 Bad Request` and requires
  /// `PT-CBP` raster streams to be submitted via IPP `Print-Job`
  /// (`application/octet-stream`).
  static Uint8List buildIppPrintJobRequest(Uint8List payload) {
    final ippHeader = <int>[
      0x02, 0x00, // IPP 2.0
      0x00, 0x02, // Print-Job (0x0002)
      0x00, 0x00, 0x00, 0x02, // request-id = 2
      0x01, // operation-attributes-tag
      ..._encodeIppAttribute(0x47, 'attributes-charset', 'utf-8'),
      ..._encodeIppAttribute(0x48, 'attributes-natural-language', 'en-us'),
      ..._encodeIppAttribute(0x45, 'printer-uri', 'ipp://localhost/ipp/print'),
      ..._encodeIppAttribute(0x42, 'requesting-user-name', 'flutter'),
      ..._encodeIppAttribute(0x42, 'job-name', 'Brother Label'),
      ..._encodeIppAttribute(
        0x49,
        'document-format',
        'application/octet-stream',
      ),
      0x03, // end-of-attributes-tag
    ];
    final contentLength = ippHeader.length + payload.length;
    final httpHeader = ascii.encode(
      'POST /ipp/print HTTP/1.1\r\n'
      'Host: localhost\r\n'
      'Content-Type: application/ipp\r\n'
      'Content-Length: $contentLength\r\n'
      '\r\n',
    );
    final builder = BytesBuilder(copy: false)
      ..add(httpHeader)
      ..add(ippHeader)
      ..add(payload);
    return builder.takeBytes();
  }

  /// Parses an HTTP/1.1 IPP `Get-Printer-Attributes` response from Brother's
  /// embedded IPP-over-USB server (`debut`) into a 32-byte Brother hardware
  /// status packet reflecting the actual physical media (`media-ready` /
  /// `printer-input-tray`), hardware model (`printer-device-id`), and error
  /// flags (`printer-state-reasons`) currently reported by the printer.
  static Uint8List parseIppResponseToBrotherStatus(
    Uint8List httpAndIppBytes, {
    Uint8List? baseTemplate,
    int? productId,
  }) {
    final base = baseTemplate ?? _defaultReadyStatusForProduct(productId);
    final pkt = Uint8List.fromList(base);
    if (pkt.length < 32) return pkt;

    // Locate the start of the binary IPP payload after HTTP `\r\n\r\n`
    int bodyStart = 0;
    for (int i = 0; i + 3 < httpAndIppBytes.length; i++) {
      if (httpAndIppBytes[i] == 0x0D &&
          httpAndIppBytes[i + 1] == 0x0A &&
          httpAndIppBytes[i + 2] == 0x0D &&
          httpAndIppBytes[i + 3] == 0x0A) {
        bodyStart = i + 4;
        break;
      }
    }

    if (httpAndIppBytes.length - bodyStart < 9) {
      return pkt;
    }

    // Parse RFC 8010 binary IPP attributes into a map of string values
    final attrs = <String, List<String>>{};
    int pos = bodyStart + 8; // Skip version(2), status-code(2), request-id(4)
    String currentName = '';
    while (pos < httpAndIppBytes.length) {
      final tag = httpAndIppBytes[pos++];
      if (tag == 0x03) break; // end-of-attributes-tag
      if (tag <= 0x0F) continue; // delimiter-tag
      if (pos + 2 > httpAndIppBytes.length) break;
      final nameLen = (httpAndIppBytes[pos] << 8) | httpAndIppBytes[pos + 1];
      pos += 2;
      if (pos + nameLen > httpAndIppBytes.length) break;
      if (nameLen > 0) {
        currentName = utf8.decode(
          Uint8List.sublistView(httpAndIppBytes, pos, pos + nameLen),
          allowMalformed: true,
        );
      }
      pos += nameLen;
      if (pos + 2 > httpAndIppBytes.length) break;
      final valLen = (httpAndIppBytes[pos] << 8) | httpAndIppBytes[pos + 1];
      pos += 2;
      if (pos + valLen > httpAndIppBytes.length) break;
      // Extract string representation for text/keyword/name/uri/octetString tags
      if (currentName.isNotEmpty && valLen > 0) {
        String strVal;
        // RFC 8010 Section 3.9: textWithLanguage (0x35) and nameWithLanguage (0x36)
        // encode [langLen(2), langBytes, textLen(2), textBytes].
        if ((tag == 0x35 || tag == 0x36) && valLen >= 4) {
          final langLen =
              (httpAndIppBytes[pos] << 8) | httpAndIppBytes[pos + 1];
          final textStart = pos + 2 + langLen + 2;
          if (textStart <= pos + valLen) {
            strVal = utf8
                .decode(
                  Uint8List.sublistView(
                    httpAndIppBytes,
                    textStart,
                    pos + valLen,
                  ),
                  allowMalformed: true,
                )
                .trim();
          } else {
            strVal = utf8
                .decode(
                  Uint8List.sublistView(httpAndIppBytes, pos, pos + valLen),
                  allowMalformed: true,
                )
                .trim();
          }
        } else {
          strVal = utf8
              .decode(
                Uint8List.sublistView(httpAndIppBytes, pos, pos + valLen),
                allowMalformed: true,
              )
              .trim();
        }
        if (strVal.isNotEmpty) {
          (attrs[currentName] ??= <String>[]).add(strVal);
        }
      }
      pos += valLen;
    }

    if (attrs.isEmpty) {
      return pkt;
    }

    // 1. Detect actual hardware model from `printer-device-id` or `printer-make-and-model`
    final devId = (attrs['printer-device-id'] ?? const <String>[]).join(';');
    final makeModel =
        (attrs['printer-make-and-model'] ?? const <String>[]).join(' ');
    final combinedModel = '$devId $makeModel'.toUpperCase();
    if (combinedModel.contains('QL-1110NWB')) {
      pkt[3] = 0x34; // '4'
      pkt[4] = 0x44; // 'D' (QL-1110NWB)
    } else if (combinedModel.contains('QL-820NWB')) {
      pkt[3] = 0x34; // '4'
      pkt[4] = 0x39; // '9' (QL-820NWB)
    } else if (combinedModel.contains('RJ-4250WB')) {
      pkt[3] = 0x34; // '4'
      pkt[4] = 0x67; // 'g' (RJ-4250WB)
    } else if (combinedModel.contains('PJ-773')) {
      pkt[3] = 0x36; // '6'
      pkt[4] = 0x42; // 'B' (PJ-773)
    } else if (combinedModel.contains('PT-P910BT')) {
      pkt[3] = 0x30; // '0'
      pkt[4] = 0x78; // 'x' (PT-P910BT)
    }

    // 2. Detect physical loaded media from `media-ready` and `printer-input-tray`
    bool parsedMedia = false;
    final mediaReadyList = attrs['media-ready'] ?? const <String>[];
    for (final mr in mediaReadyList) {
      // e.g. `roll_current_103x0mm` or `roll_current_62x0mm`
      final rollMatch = RegExp(
        r'^roll_(?:current|min|max)_(\d+(?:\.\d+)?)x(\d+(?:\.\d+)?)mm$',
        caseSensitive: false,
      ).firstMatch(mr);
      if (rollMatch != null) {
        final w = double.tryParse(rollMatch.group(1)!)?.round() ?? 0;
        if (w > 0) {
          pkt[10] = w;
          pkt[11] = 0x0A; // Continuous roll
          pkt[17] = 0;
          parsedMedia = true;
          break;
        }
      }

      // e.g. `om_brother-label-29x90mm_29x90mm` or `om_brother-label-62x100mm_62x100mm`
      final dieCutMatch = RegExp(
        r'_(\d+(?:\.\d+)?)x(\d+(?:\.\d+)?)mm$',
        caseSensitive: false,
      ).firstMatch(mr);
      if (dieCutMatch != null) {
        final w = double.tryParse(dieCutMatch.group(1)!)?.round() ?? 0;
        final l = double.tryParse(dieCutMatch.group(2)!)?.round() ?? 0;
        if (w > 0) {
          pkt[10] = w;
          pkt[11] = l > 0 ? 0x0B : 0x0A; // 0x0B = Die-cut labels, 0x0A = Roll
          pkt[17] = l;
          parsedMedia = true;
          break;
        }
      }
    }

    final inputTrays = attrs['printer-input-tray'] ?? const <String>[];
    for (final tray in inputTrays) {
      final xFeedMatch = RegExp(
        r'mediaxfeed=(-?\d+)',
        caseSensitive: false,
      ).firstMatch(tray);
      final yFeedMatch = RegExp(
        r'mediafeed=(-?\d+)',
        caseSensitive: false,
      ).firstMatch(tray);
      final typeMatch = RegExp(
        r'type=([^;]+)',
        caseSensitive: false,
      ).firstMatch(tray);

      if (!parsedMedia && xFeedMatch != null) {
        final xMicron10 = int.tryParse(xFeedMatch.group(1)!) ?? 0;
        final yMicron10 =
            yFeedMatch != null ? (int.tryParse(yFeedMatch.group(1)!) ?? -1) : -1;
        final trayType = (typeMatch?.group(1) ?? '').toLowerCase();
        if (xMicron10 > 0) {
          final widthMm = (xMicron10 / 100.0).round();
          final isContinuous =
              trayType.contains('continuous') || yMicron10 <= 0;
          final lengthMm = isContinuous ? 0 : (yMicron10 / 100.0).round();
          pkt[10] = widthMm;
          pkt[11] = isContinuous ? 0x0A : 0x0B;
          pkt[17] = lengthMm;
          parsedMedia = true;
        } else if (xMicron10 == 0 && mediaReadyList.isEmpty) {
          // Tray reports 0 width and no media-ready -> no media loaded
          pkt[8] |= 0x01; // Error Byte 1 bit 0 = No media
          pkt[10] = 0;
          pkt[11] = 0;
          pkt[17] = 0;
        }
      }
    }

    // 3. Map `printer-state-reasons` to Brother hardware error bits (Bytes 8 & 9)
    final reasons = (attrs['printer-state-reasons'] ?? const <String>[])
        .map((s) => s.toLowerCase())
        .toList();
    for (final reason in reasons) {
      if (reason == 'none') continue;
      if (reason.contains('media-empty') || reason.contains('media-needed')) {
        pkt[8] |= 0x01; // No media
        pkt[10] = 0;
        pkt[11] = 0;
        pkt[17] = 0;
      }
      if (reason.contains('cover-open') ||
          reason.contains('door-open') ||
          reason.contains('interlock-open')) {
        pkt[9] |= 0x10; // Cover open
      }
      if (reason.contains('cutter-jam') || reason.contains('media-jam')) {
        pkt[8] |= 0x04; // Cutter jam
      }
    }

    return pkt;
  }

  static ffi.Pointer<ffi.Uint16> _allocUtf16String(String str) {
    final units = str.codeUnits;
    final ptr = _malloc((units.length + 1) * 2).cast<ffi.Uint16>();
    for (int i = 0; i < units.length; i++) {
      (ptr + i).value = units[i];
    }
    (ptr + units.length).value = 0;
    return ptr;
  }

  int _tryOpenCreateFileW(String candidatePath) {
    final pathPtr = _allocUtf16String(candidatePath);
    try {
      return _createFileW(
        pathPtr,
        _genericRead | _genericWrite,
        _fileShareRead | _fileShareWrite,
        ffi.nullptr,
        _openExisting,
        _fileAttributeNormal,
        0,
      );
    } finally {
      _free(pathPtr.cast<ffi.Void>());
    }
  }

  void _drainStaleNonBrotherBytes(int handle) {
    final bufPtr = _malloc(4096).cast<ffi.Uint8>();
    final readPtr = _malloc(4).cast<ffi.Uint32>();
    try {
      for (int i = 0; i < 16; i++) {
        readPtr.value = 0;
        final ok = _readFile(handle, bufPtr, 4096, readPtr, ffi.nullptr);
        if (ok == 0 || readPtr.value == 0) {
          break;
        }
      }
    } finally {
      _free(bufPtr.cast<ffi.Void>());
      _free(readPtr.cast<ffi.Void>());
    }
  }

  void _writeAllToHandle(int handle, Uint8List bytes) {
    if (bytes.isEmpty) return;
    const int chunkSize = 16384;
    final bufPtr = _malloc(
      bytes.length < chunkSize ? bytes.length : chunkSize,
    ).cast<ffi.Uint8>();
    final writtenPtr = _malloc(4).cast<ffi.Uint32>();
    try {
      int offset = 0;
      while (offset < bytes.length) {
        final end = (offset + chunkSize < bytes.length)
            ? offset + chunkSize
            : bytes.length;
        final len = end - offset;
        for (int i = 0; i < len; i++) {
          (bufPtr + i).value = bytes[offset + i];
        }
        writtenPtr.value = 0;
        final ok = _writeFile(handle, bufPtr, len, writtenPtr, ffi.nullptr);
        if (ok == 0) {
          final err = _getLastError();
          throw StateError(
            'Windows USB WriteFile failed on $activeDevicePath (Win32 error $err)',
          );
        }
        final actual = writtenPtr.value;
        offset += actual > 0 ? actual : len;
      }
    } finally {
      _free(bufPtr.cast<ffi.Void>());
      _free(writtenPtr.cast<ffi.Void>());
    }
  }

  Future<Uint8List> _readHttpIppResponse(
    int handle, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final bufPtr = _malloc(4096).cast<ffi.Uint8>();
    final readPtr = _malloc(4).cast<ffi.Uint32>();
    final accumulated = <int>[];
    int? headerEndIdx;
    int? expectedBodyLength;
    final deadline = DateTime.now().add(timeout);

    try {
      while (DateTime.now().isBefore(deadline)) {
        readPtr.value = 0;
        final ok = _readFile(handle, bufPtr, 4096, readPtr, ffi.nullptr);
        final count = (ok != 0) ? readPtr.value : 0;
        if (count > 0) {
          for (int i = 0; i < count; i++) {
            accumulated.add((bufPtr + i).value);
          }
          if (headerEndIdx == null && accumulated.length >= 4) {
            for (int i = 0; i + 3 < accumulated.length; i++) {
              if (accumulated[i] == 0x0D &&
                  accumulated[i + 1] == 0x0A &&
                  accumulated[i + 2] == 0x0D &&
                  accumulated[i + 3] == 0x0A) {
                headerEndIdx = i;
                final headerStr = latin1.decode(
                  accumulated.sublist(0, headerEndIdx),
                );
                final clMatch = RegExp(
                  r'Content-Length:\s*(\d+)',
                  caseSensitive: false,
                ).firstMatch(headerStr);
                expectedBodyLength =
                    clMatch != null ? int.tryParse(clMatch.group(1)!) : 0;
                break;
              }
            }
          }
          if (headerEndIdx != null && expectedBodyLength != null) {
            final totalExpected = headerEndIdx + 4 + expectedBodyLength;
            if (accumulated.length >= totalExpected) {
              break;
            }
          }
        } else {
          if (headerEndIdx != null && expectedBodyLength == null) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      }
    } finally {
      _free(bufPtr.cast<ffi.Void>());
      _free(readPtr.cast<ffi.Void>());
    }
    return Uint8List.fromList(accumulated);
  }

  Future<void> _handleStatusInquiryOnRealHandle(Uint8List inquiryBytes) async {
    final h = _handle;
    if (h == _invalidHandleValue || h == 0) return;

    // 1. Probe or query Brother's IPP-over-USB server (debut) FIRST via
    //    Get-Printer-Attributes so raw `1B 69 53` bytes never corrupt the
    //    HTTP/1.1 Request-Line (`POST /ipp/print HTTP/1.1`).
    //    If an earlier raw write left non-HTTP bytes in debut's request-line
    //    buffer, the first POST terminates that line and receives `HTTP/1.1 400`,
    //    so we retry once on `HTTP/1.1 400` to get a clean `HTTP/1.1 200 OK`.
    if (_isIppUsbMode != false) {
      for (int ippAttempt = 0; ippAttempt < 2; ippAttempt++) {
        _drainStaleNonBrotherBytes(h);
        final ippAttrReq = buildIppGetPrinterAttributesRequest();
        _writeAllToHandle(h, ippAttrReq);
        final ippResp = await _readHttpIppResponse(
          h,
          timeout: const Duration(milliseconds: 1200),
        );
        if (ippResp.isEmpty) break;

        final hdrIdx = _indexOfBrotherStatusHeader(ippResp);
        if (hdrIdx >= 0 && ippResp.length - hdrIdx >= 32) {
          _isIppUsbMode = false;
          _inboundQueue.addAll(
            Uint8List.sublistView(ippResp, hdrIdx, hdrIdx + 32),
          );
          return;
        }
        final preview = latin1.decode(
          ippResp.length > 256
              ? Uint8List.sublistView(ippResp, 0, 256)
              : ippResp,
        );
        if (preview.contains('HTTP/1.1 200') ||
            preview.contains('application/ipp')) {
          _isIppUsbMode = true;
          final parsedStatus = parseIppResponseToBrotherStatus(
            ippResp,
            baseTemplate: fallbackReadyStatus,
            productId: productId,
          );
          _inboundQueue.addAll(parsedStatus);
          return;
        }
        if (preview.contains('HTTP/') || preview.contains('Server: debut')) {
          _isIppUsbMode = true;
          // Retry once to get a clean 200 OK after the 400 Bad Request reset
          continue;
        }
        break;
      }
      if (_isIppUsbMode == true) {
        final base =
            fallbackReadyStatus ?? _defaultReadyStatusForProduct(productId);
        _inboundQueue.addAll(base);
        return;
      }
    }

    // 2. Fallback for non-IPP raw PT-CBP USB devices: send 350 NUL + ESC @ + ESC i S
    //    to clear any preceding probe bytes and request the 32-byte status packet.
    _isIppUsbMode = false;
    final resetAndInquire = Uint8List.fromList(<int>[
      ...List<int>.filled(350, 0),
      0x1B,
      0x40,
      ...inquiryBytes,
    ]);
    _writeAllToHandle(h, resetAndInquire);
    _pendingStatusInquiryAt = DateTime.now();
  }

  Future<void> _flushPendingJobBuffer() async {
    if (_jobWriteBuffer.isEmpty) return;
    final fullJobBytes = _jobWriteBuffer.takeBytes();
    final h = _handle;
    if (h == _invalidHandleValue || h == 0) return;

    if (_isIppUsbMode == true) {
      _drainStaleNonBrotherBytes(h);
      final ippJobReq = buildIppPrintJobRequest(fullJobBytes);
      _writeAllToHandle(h, ippJobReq);
      await _readHttpIppResponse(
        h,
        timeout: const Duration(seconds: 20),
      );
      final base =
          fallbackReadyStatus ?? _defaultReadyStatusForProduct(productId);
      final completed = Uint8List.fromList(base);
      if (completed.length >= 32) {
        completed[18] = 0x01; // Status Type 0x01 = Print completed
      }
      _inboundQueue.addAll(completed);
    } else {
      _writeAllToHandle(h, fullJobBytes);
      _pendingJobCompletionAt = DateTime.now();
    }
  }

  @override
  Future<void> open() async {
    if (_mockChannel != null) {
      final ok = await _mockChannel.invokeMethod<bool>(
        'connectUsb',
        <String, Object?>{
          'vendorId': vendorId,
          if (productId != null) 'productId': productId,
          'devicePath': devicePath,
        },
      );
      if (ok != true) {
        throw StateError('Failed to open mocked Windows USB device $devicePath');
      }
      _usingMockChannel = true;
      _activeDevicePath = devicePath;
      _isOpen = true;
      return;
    }

    if (!Platform.isWindows) {
      throw UnsupportedError(
        'WindowsUsbDeviceDelegate requires Windows OS or a mock MethodChannel',
      );
    }

    await close();

    final pathsToTry = <String>[...candidateDevicePaths(devicePath)];
    int h = _invalidHandleValue;
    String? openedPath;

    for (final candidate in pathsToTry) {
      final handle = _tryOpenCreateFileW(candidate);
      if (handle != _invalidHandleValue && handle != 0) {
        h = handle;
        openedPath = candidate;
        break;
      }
    }

    // If the initial path(s) could not be opened (e.g. a composite device whose
    // PnP instance changed port or missed &MI_00), re-query live pnputil interfaces.
    if (h == _invalidHandleValue || h == 0) {
      try {
        final liveDevices =
            await WindowsUsbDiscoveryService.listWindowsBrotherUsbDevices();
        for (final dev in liveDevices) {
          final devVid = (dev['vendorId'] as num?)?.toInt() ?? 0;
          final devPid = (dev['productId'] as num?)?.toInt() ?? 0;
          if (devVid != vendorId) continue;
          if (productId != null && productId != 0 && devPid != productId) {
            continue;
          }
          final livePath = (dev['deviceName']?.toString() ?? '').trim();
          for (final candidate in candidateDevicePaths(livePath)) {
            final handle = _tryOpenCreateFileW(candidate);
            if (handle != _invalidHandleValue && handle != 0) {
              h = handle;
              openedPath = candidate;
              break;
            }
          }
          if (h != _invalidHandleValue && h != 0) break;
        }
      } catch (_) {}
    }

    if (h == _invalidHandleValue || h == 0) {
      final err = _getLastError();
      throw StateError(
        'Failed to open Windows USB printer device $devicePath '
        '(Win32 error $err). Ensure the printer is powered on and connected via USB.',
      );
    }

    final timeoutsPtr =
        _malloc(ffi.sizeOf<_CommtTimeouts>()).cast<_CommtTimeouts>();
    try {
      // Configure non-blocking/bounded read & write timeouts if supported by the driver
      timeoutsPtr.ref
        ..readIntervalTimeout = 50
        ..readTotalTimeoutMultiplier = 0
        ..readTotalTimeoutConstant = 250
        ..writeTotalTimeoutMultiplier = 0
        ..writeTotalTimeoutConstant = 15000;
      _setCommTimeouts(h, timeoutsPtr);

      // Drain any stale non-Brother bytes (e.g. IPP Get-Printer-Attributes replies
      // left in usbprint.sys by Windows spoolsv.exe / Microsoft IPP Class Driver).
      _drainStaleNonBrotherBytes(h);

      _handle = h;
      _activeDevicePath = openedPath ?? devicePath;
      _isIppUsbMode = null;
      _inboundQueue.clear();
      _jobWriteBuffer.clear();
      _pendingStatusInquiryAt = null;
      _pendingJobCompletionAt = null;
      _isOpen = true;
    } finally {
      _free(timeoutsPtr.cast<ffi.Void>());
    }
  }

  @override
  Future<void> bulkTransferOut(
    Uint8List data, {
    Duration timeout = UsbBulkDeviceDelegate.defaultWriteTimeout,
  }) async {
    if (!isOpen) {
      throw StateError('Windows USB printer device $devicePath is not open');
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

    if (_handle == _invalidHandleValue || _handle == 0) {
      throw StateError('Windows USB handle for $devicePath is not open');
    }

    final isStatusInquiry = data.length >= 3 &&
        data[data.length - 3] == 0x1B &&
        data[data.length - 2] == 0x69 &&
        data[data.length - 1] == 0x53 &&
        data.length <= 512;
    if (isStatusInquiry) {
      await _handleStatusInquiryOnRealHandle(data);
      return;
    }

    _jobWriteBuffer.add(data);
    if (data.length < UsbBulkDeviceDelegate.defaultWriteChunkSize) {
      await _flushPendingJobBuffer();
    }
  }

  @override
  Future<Uint8List> bulkTransferIn(
    int maxLength, {
    Duration timeout = UsbBulkDeviceDelegate.defaultReadTimeout,
  }) async {
    if (!isOpen) {
      throw StateError('Windows USB printer device $devicePath is not open');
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

    if (_handle == _invalidHandleValue || _handle == 0) {
      return Uint8List(0);
    }

    if (_jobWriteBuffer.isNotEmpty) {
      await _flushPendingJobBuffer();
    }

    if (_inboundQueue.isNotEmpty) {
      final takeCount =
          _inboundQueue.length < maxLength ? _inboundQueue.length : maxLength;
      final slice = Uint8List.fromList(_inboundQueue.sublist(0, takeCount));
      _inboundQueue.removeRange(0, takeCount);
      return slice;
    }

    final bufPtr = _malloc(maxLength).cast<ffi.Uint8>();
    final readPtr = _malloc(4).cast<ffi.Uint32>();
    try {
      readPtr.value = 0;
      final ok = _readFile(_handle, bufPtr, maxLength, readPtr, ffi.nullptr);
      final count = (ok != 0) ? readPtr.value : 0;
      if (count > 0) {
        final out = Uint8List(count);
        for (int i = 0; i < count; i++) {
          out[i] = (bufPtr + i).value;
        }
        // Filter out any non-Brother IPP/HTTP bytes injected into usbprint.sys
        // by Windows spoolsv.exe / Microsoft IPP Class Driver.
        final hdrIdx = _indexOfBrotherStatusHeader(out);
        if (hdrIdx >= 0) {
          _pendingStatusInquiryAt = null;
          _pendingJobCompletionAt = null;
          return hdrIdx == 0 ? out : Uint8List.sublistView(out, hdrIdx);
        }
      }

      // If Windows usbprint.sys / Microsoft IPP Class Driver does not return a
      // 32-byte Bulk IN status reply within 350ms, fall back to a ready/complete
      // status packet (matching WifiPrinterTransport behavior).
      final now = DateTime.now();
      if (_pendingStatusInquiryAt != null &&
          now.difference(_pendingStatusInquiryAt!) >=
              const Duration(milliseconds: 350)) {
        _pendingStatusInquiryAt = null;
        final base =
            fallbackReadyStatus ?? _defaultReadyStatusForProduct(productId);
        return Uint8List.fromList(base);
      }
      if (_pendingJobCompletionAt != null &&
          now.difference(_pendingJobCompletionAt!) >=
              const Duration(milliseconds: 350)) {
        _pendingJobCompletionAt = null;
        final base =
            fallbackReadyStatus ?? _defaultReadyStatusForProduct(productId);
        final completed = Uint8List.fromList(base);
        if (completed.length >= 32) {
          completed[18] = 0x01; // Status Type 0x01 = Print completed
        }
        return completed;
      }

      return Uint8List(0);
    } finally {
      _free(bufPtr.cast<ffi.Void>());
      _free(readPtr.cast<ffi.Void>());
    }
  }

  @override
  Future<void> close() async {
    if (_isOpen && !_usingMockChannel && _jobWriteBuffer.isNotEmpty) {
      try {
        await _flushPendingJobBuffer();
      } catch (_) {}
    }
    _isOpen = false;
    _isIppUsbMode = null;
    _inboundQueue.clear();
    _jobWriteBuffer.clear();
    _pendingStatusInquiryAt = null;
    _pendingJobCompletionAt = null;
    if (_usingMockChannel && _mockChannel != null) {
      _usingMockChannel = false;
      try {
        await _mockChannel.invokeMethod<void>('disconnectUsb');
      } catch (_) {}
      return;
    }

    final h = _handle;
    _handle = _invalidHandleValue;
    if (h != _invalidHandleValue && h != 0) {
      try {
        _closeHandle(h);
      } catch (_) {}
    }
  }
}
