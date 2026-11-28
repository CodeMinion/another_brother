import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'package:another_brother_native/brother_printer.dart';
// Uses universal_io for File/Process/Directory types where possible.
// Note: dart:ffi syscalls against `libc.so.6` (AF_BLUETOOTH RFCOMM sockets and
// usbfs USBDEVFS_* ioctls) and BlueZ `bluetoothctl`/`busctl`/`sdptool` processes
// are native Linux kernel/OS operations where universal_io is not applicable.
import 'package:universal_io/io.dart';

/// Linux BlueZ D-Bus BLE GATT Device Delegate (`org.bluez.GattCharacteristic1`).
///
/// Implements the exact Brother BLE GATT protocol from `com.brother.ptouch.sdk.connection.BLEConnection`
/// (`extracted/classes.jar`):
/// - Service UUID: `a76eb9e0-f3ac-4990-84cf-3a94d2426b2b`
/// - Read Characteristic UUID (`char001e`): `a76eb9e1-f3ac-4990-84cf-3a94d2426b2b`
///   (polled via BlueZ D-Bus `ReadValue` method call)
/// - Write Characteristic UUID (`char0020`): `a76eb9e2-f3ac-4990-84cf-3a94d2426b2b`
///   (written via BlueZ D-Bus `WriteValue` method call in up to 500-byte MTU chunks)
/// - Automatically runs a background `bluetoothctl` `DisplayYesNo` pairing agent to accept
///   LE Secure Connections numeric comparison prompts and resolves BLE Resolvable Private
///   Addresses (RPAs) to the paired public device path in BlueZ.
class LinuxBleGattDeviceDelegate extends BleGattDeviceDelegate {
  final String macAddress;
  final String? localName;
  final List<String> candidateMacs;

  Process? _agentProcess;
  StreamSubscription<String>? _agentOutSub;
  final StreamController<Uint8List> _notifyController =
      StreamController<Uint8List>.broadcast();
  bool _isConnected = false;
  String? _resolvedDevicePath;
  String? _readCharPath;
  String? _writeCharPath;

  LinuxBleGattDeviceDelegate({
    required this.macAddress,
    this.localName,
    List<String>? candidateMacs,
  }) : candidateMacs = candidateMacs ?? <String>[macAddress];

  factory LinuxBleGattDeviceDelegate.fromDiscovered(DiscoveredPrinter printer) {
    final rawCandidates = printer.metadata['candidateMacs'];
    final candidates = rawCandidates is List
        ? rawCandidates.map((e) => e.toString()).toList()
        : <String>[printer.identifier];
    if (!candidates.contains(printer.identifier)) {
      candidates.insert(0, printer.identifier);
    }
    return LinuxBleGattDeviceDelegate(
      macAddress: printer.identifier,
      localName: printer.metadata['localName'] as String? ?? printer.modelName,
      candidateMacs: candidates,
    );
  }

  @override
  bool get isConnected =>
      _isConnected && _readCharPath != null && _writeCharPath != null;

  @override
  Future<void> connect() async {
    await _startPairingAgent();

    // 1. Check if Brother GATT characteristics are already resolved on an active BlueZ device
    await _discoverBrotherGattPaths();
    if (_resolvedDevicePath != null &&
        _readCharPath != null &&
        _writeCharPath != null) {
      await _ensureDevicePathConnected(_resolvedDevicePath!);
      _isConnected = true;
      return;
    }

    // 2. If not yet resolved in BlueZ D-Bus tree, refresh candidate MACs from BlueZ
    //    (including a short LE scan if needed, because dual-mode printers like RJ-4250WB
    //    rotate their BLE RPA or cache a BR/EDR-only public MAC that fails with
    //    `br-connection-profile-unavailable`) and connect each candidate.
    for (int pass = 0; pass < 2; pass++) {
      if (pass == 1) {
        // Trigger a quick 3s LE scan to discover the printer's current BLE RPA
        // and remove any stale BR/EDR-only public MAC record that failed to resolve GATT.
        try {
          await Process.run('bluetoothctl', const <String>[
            '--timeout',
            '3',
            'scan',
            'le',
          ]);
        } catch (_) {}
      }

      final activeCandidates = await _collectCandidateMacs();
      for (final mac in activeCandidates) {
        final connectRes = await Process.run('bluetoothctl', <String>[
          'connect',
          mac,
        ]);
        final connectOut = '${connectRes.stdout}\n${connectRes.stderr}'
            .toLowerCase();

        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (DateTime.now().isBefore(deadline)) {
          await _discoverBrotherGattPaths();
          if (_readCharPath != null && _writeCharPath != null) {
            break;
          }
          // If BlueZ immediately rejected this MAC as a BR/EDR profile connection,
          // don't wait the full 5 seconds on it—remove the stale dual-mode cache entry
          // so the next LE scan pass discovers a clean LE device record.
          if (connectOut.contains('br-connection-profile-unavailable')) {
            try {
              await Process.run('bluetoothctl', <String>['remove', mac]);
            } catch (_) {}
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        if (_readCharPath != null && _writeCharPath != null) {
          break;
        }
      }
      if (_readCharPath != null && _writeCharPath != null) {
        break;
      }
    }

    if (_readCharPath == null || _writeCharPath == null) {
      await _stopPairingAgent();
      throw StateError(
        'Could not resolve Brother BLE GATT characteristics '
        '(${BleGattDeviceDelegate.brotherReadCharacteristicUuid} / '
        '${BleGattDeviceDelegate.brotherWriteCharacteristicUuid}) for $macAddress',
      );
    }

    _isConnected = true;
  }

  /// Collects all candidate MAC addresses matching [localName] or advertising
  /// Brother's BLE service UUID (`a76eb9e0-f3ac-4990-84cf-3a94d2426b2b`), ordered
  /// so pure BLE random RPAs are tried before dual-mode BR/EDR public MACs.
  Future<List<String>> _collectCandidateMacs() async {
    final scored = <String, int>{};
    for (int i = 0; i < candidateMacs.length; i++) {
      scored[candidateMacs[i].toUpperCase()] = 10 - i;
    }

    try {
      final res = await Process.run('bluetoothctl', const <String>['devices']);
      if (res.exitCode == 0) {
        final lines = const LineSplitter().convert(res.stdout.toString());
        final regex = RegExp(r'^Device\s+([0-9A-Fa-f:]{17})\s+(.+)$');
        final targetName = localName?.trim().toLowerCase();

        for (final line in lines) {
          final match = regex.firstMatch(line.trim());
          if (match == null) continue;
          final mac = match.group(1)!.toUpperCase();
          final name = match.group(2)!.trim();
          final nameMatches =
              targetName != null &&
              targetName.isNotEmpty &&
              name.toLowerCase() == targetName;
          if (!nameMatches && !scored.containsKey(mac)) continue;

          int score = scored[mac] ?? 5;
          final infoRes = await Process.run('bluetoothctl', <String>[
            'info',
            mac,
          ]);
          if (infoRes.exitCode == 0) {
            final info = infoRes.stdout.toString().toLowerCase();
            if (info.contains(BleGattDeviceDelegate.brotherServiceUuid)) {
              score += 20;
            }
            if (info.contains('(random)') &&
                !info.contains('00001101-0000-1000-8000-00805f9b34fb')) {
              score += 15;
            }
            if (info.contains('00001101-0000-1000-8000-00805f9b34fb')) {
              score -= 10;
            }
          }
          scored[mac] = score;
        }
      }
    } catch (_) {}

    final sorted = scored.keys.toList()
      ..sort((a, b) => scored[b]!.compareTo(scored[a]!));
    return sorted;
  }

  /// Starts a background `bluetoothctl` agent (`DisplayYesNo`) that automatically
  /// confirms LE Secure Connections numeric comparison prompts (`(yes/no):`).
  Future<void> _startPairingAgent() async {
    if (_agentProcess != null) return;
    try {
      _agentProcess = await Process.start('bluetoothctl', const <String>[]);
      _agentOutSub = _agentProcess!.stdout.transform(utf8.decoder).listen((
        String chunk,
      ) {
        if (chunk.contains('(yes/no):') ||
            chunk.contains('Request confirmation') ||
            chunk.contains('Authorize service')) {
          _agentProcess?.stdin.writeln('yes');
        }
      });
      _agentProcess!.stdin.writeln('agent DisplayYesNo');
      _agentProcess!.stdin.writeln('default-agent');
    } catch (_) {
      // Ignore if bluetoothctl cannot be spawned.
    }
  }

  Future<void> _stopPairingAgent() async {
    await _agentOutSub?.cancel();
    _agentOutSub = null;
    if (_agentProcess != null) {
      try {
        _agentProcess!.stdin.writeln('quit');
      } catch (_) {}
      _agentProcess!.kill();
      _agentProcess = null;
    }
  }

  static String _macToDbusDevSuffix(String mac) =>
      'dev_${mac.toUpperCase().replaceAll(':', '_')}';

  Future<bool> _isDevicePathConnected(String? devPath) async {
    if (devPath == null) return false;
    try {
      final res = await Process.run('busctl', <String>[
        'get-property',
        'org.bluez',
        devPath,
        'org.bluez.Device1',
        'Connected',
      ]);
      return res.exitCode == 0 && res.stdout.toString().trim() == 'b true';
    } catch (_) {
      return false;
    }
  }

  Future<void> _ensureDevicePathConnected(String devPath) async {
    if (await _isDevicePathConnected(devPath)) return;
    final match = RegExp(r'dev_([0-9A-Fa-f_]{17})$').firstMatch(devPath);
    if (match != null) {
      final resolvedMac = match.group(1)!.replaceAll('_', ':');
      await Process.run('bluetoothctl', <String>['connect', resolvedMac]);
    }
  }

  /// Inspects `busctl tree --list org.bluez` to find the BlueZ D-Bus object paths
  /// for Brother's Read (`a76eb9e1-...`) and Write (`a76eb9e2-...`) GATT characteristics.
  Future<void> _discoverBrotherGattPaths() async {
    try {
      final treeRes = await Process.run('busctl', <String>[
        'tree',
        '--list',
        'org.bluez',
      ]);
      if (treeRes.exitCode != 0) return;

      final lines = const LineSplitter().convert(treeRes.stdout.toString());
      final charRegex = RegExp(
        r'^(/org/bluez/hci\d+/dev_[0-9A-Fa-f_]{17})/service[0-9a-fA-F]+/char[0-9a-fA-F]+$',
      );

      final charPathsByDev = <String, List<String>>{};
      for (final line in lines) {
        final trimmed = line.trim();
        final match = charRegex.firstMatch(trimmed);
        if (match != null) {
          final devPath = match.group(1)!;
          charPathsByDev.putIfAbsent(devPath, () => <String>[]).add(trimmed);
        }
      }

      // Order candidate device paths: prefer explicit candidate MACs first, then any other BlueZ device
      final preferredSuffixes = candidateMacs.map(_macToDbusDevSuffix).toSet();
      final orderedDevs = charPathsByDev.keys.toList()
        ..sort((a, b) {
          final aPref = preferredSuffixes.any((s) => a.endsWith(s)) ? 0 : 1;
          final bPref = preferredSuffixes.any((s) => b.endsWith(s)) ? 0 : 1;
          return aPref.compareTo(bPref);
        });

      for (final devPath in orderedDevs) {
        String? foundRead;
        String? foundWrite;
        for (final charPath in charPathsByDev[devPath]!) {
          final uuidRes = await Process.run('busctl', <String>[
            'get-property',
            'org.bluez',
            charPath,
            'org.bluez.GattCharacteristic1',
            'UUID',
          ]);
          if (uuidRes.exitCode != 0) continue;
          final out = uuidRes.stdout.toString().toLowerCase();
          if (out.contains(
            BleGattDeviceDelegate.brotherReadCharacteristicUuid,
          )) {
            foundRead = charPath;
          } else if (out.contains(
            BleGattDeviceDelegate.brotherWriteCharacteristicUuid,
          )) {
            foundWrite = charPath;
          }
        }
        if (foundRead != null && foundWrite != null) {
          _resolvedDevicePath = devPath;
          _readCharPath = foundRead;
          _writeCharPath = foundWrite;
          return;
        }
      }
    } catch (_) {}
  }

  @override
  Future<void> writeCharacteristic(
    Uint8List chunk, {
    bool withoutResponse = true,
  }) async {
    if (!isConnected || _writeCharPath == null) {
      throw StateError('BLE GATT connection to $macAddress is not open');
    }
    if (chunk.isEmpty) return;

    final args = <String>[
      'call',
      'org.bluez',
      _writeCharPath!,
      'org.bluez.GattCharacteristic1',
      'WriteValue',
      'aya{sv}',
      '${chunk.length}',
      ...chunk.map((int b) => '$b'),
      '0',
    ];

    ProcessResult? lastRes;
    for (int attempt = 0; attempt < 3; attempt++) {
      lastRes = await Process.run('busctl', args);
      if (lastRes.exitCode == 0) {
        return;
      }
      if (_resolvedDevicePath != null) {
        await _ensureDevicePathConnected(_resolvedDevicePath!);
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }

    throw StateError(
      'BLE GATT WriteValue failed on $_writeCharPath: '
      '${lastRes?.stderr.toString().trim()}',
    );
  }

  @override
  Future<Uint8List> readCharacteristic({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (!isConnected || _readCharPath == null) {
      throw StateError('BLE GATT connection to $macAddress is not open');
    }

    final res = await Process.run('busctl', <String>[
      'call',
      'org.bluez',
      _readCharPath!,
      'org.bluez.GattCharacteristic1',
      'ReadValue',
      'a{sv}',
      '0',
    ]);
    if (res.exitCode != 0) {
      return Uint8List(0);
    }

    // Output format from busctl: "ay 32 128 32 66 55 68 48 51 0 0 0 102 74 ..."
    final out = res.stdout.toString().trim();
    if (!out.startsWith('ay ')) {
      return Uint8List(0);
    }
    final tokens = out.split(RegExp(r'\s+'));
    if (tokens.length < 2) {
      return Uint8List(0);
    }
    final count = int.tryParse(tokens[1]) ?? 0;
    if (count <= 0 || tokens.length < 2 + count) {
      return Uint8List(0);
    }

    final bytes = Uint8List(count);
    for (int i = 0; i < count; i++) {
      bytes[i] = int.parse(tokens[2 + i]);
    }
    return bytes;
  }

  @override
  Stream<Uint8List> get characteristicValueStream => _notifyController.stream;

  @override
  Future<void> disconnect() async {
    _isConnected = false;
    await _stopPairingAgent();
  }
}

/// Linux `sockaddr_rc` structure (`<bluetooth/rfcomm.h>`, 10 bytes):
/// ```c
/// struct sockaddr_rc {
///     sa_family_t rc_family; // uint16_t (AF_BLUETOOTH = 31)
///     bdaddr_t    rc_bdaddr; // uint8_t[6] (reversed MAC bytes)
///     uint8_t     rc_channel;// uint8_t (RFCOMM channel, typically 1)
/// };
/// ```
final class _SockAddrRc extends ffi.Struct {
  @ffi.Uint16()
  external int rcFamily;

  @ffi.Uint8()
  external int b0;
  @ffi.Uint8()
  external int b1;
  @ffi.Uint8()
  external int b2;
  @ffi.Uint8()
  external int b3;
  @ffi.Uint8()
  external int b4;
  @ffi.Uint8()
  external int b5;

  @ffi.Uint8()
  external int rcChannel;

  @ffi.Uint8()
  external int pad;
}

/// Linux `struct pollfd` (`<poll.h>`, 8 bytes).
final class _PollFd extends ffi.Struct {
  @ffi.Int32()
  external int fd;

  @ffi.Int16()
  external int events;

  @ffi.Int16()
  external int revents;
}

/// Linux `struct usbdevfs_bulktransfer` (`<linux/usbdevice_fs.h>`, 24 bytes on x86_64).
final class _UsbDevFsBulkTransfer extends ffi.Struct {
  @ffi.Uint32()
  external int ep;

  @ffi.Uint32()
  external int len;

  @ffi.Uint32()
  external int timeout;

  @ffi.Uint32()
  external int pad;

  external ffi.Pointer<ffi.Uint8> data;
}

/// Linux `struct usbdevfs_setinterface` (`<linux/usbdevice_fs.h>`, 8 bytes).
final class _UsbDevFsSetInterface extends ffi.Struct {
  @ffi.Uint32()
  external int interfaceNum;

  @ffi.Uint32()
  external int altsetting;
}

/// Linux `struct usbdevfs_ioctl` (`<linux/usbdevice_fs.h>`, 16 bytes on x86_64).
final class _UsbDevFsIoctl extends ffi.Struct {
  @ffi.Int32()
  external int ifno;

  @ffi.Int32()
  external int ioctlCode;

  external ffi.Pointer<ffi.Void> data;
}

typedef _SocketC = ffi.Int32 Function(
  ffi.Int32 domain,
  ffi.Int32 type,
  ffi.Int32 protocol,
);
typedef _SocketDart = int Function(int domain, int type, int protocol);

typedef _ConnectC = ffi.Int32 Function(
  ffi.Int32 fd,
  ffi.Pointer<_SockAddrRc> addr,
  ffi.Uint32 len,
);
typedef _ConnectDart = int Function(
  int fd,
  ffi.Pointer<_SockAddrRc> addr,
  int len,
);

typedef _OpenC = ffi.Int32 Function(
  ffi.Pointer<ffi.Uint8> pathname,
  ffi.Int32 flags,
);
typedef _OpenDart = int Function(ffi.Pointer<ffi.Uint8> pathname, int flags);

typedef _IoctlC = ffi.Int32 Function(
  ffi.Int32 fd,
  ffi.Uint64 request,
  ffi.Pointer<ffi.Void> arg,
);
typedef _IoctlDart = int Function(
  int fd,
  int request,
  ffi.Pointer<ffi.Void> arg,
);

typedef _PollC = ffi.Int32 Function(
  ffi.Pointer<_PollFd> fds,
  ffi.Uint64 nfds,
  ffi.Int32 timeout,
);
typedef _PollDart = int Function(
  ffi.Pointer<_PollFd> fds,
  int nfds,
  int timeout,
);

typedef _GetSockOptC = ffi.Int32 Function(
  ffi.Int32 fd,
  ffi.Int32 level,
  ffi.Int32 optname,
  ffi.Pointer<ffi.Int32> optval,
  ffi.Pointer<ffi.Uint32> optlen,
);
typedef _GetSockOptDart = int Function(
  int fd,
  int level,
  int optname,
  ffi.Pointer<ffi.Int32> optval,
  ffi.Pointer<ffi.Uint32> optlen,
);

typedef _WriteC = ffi.IntPtr Function(
  ffi.Int32 fd,
  ffi.Pointer<ffi.Uint8> buf,
  ffi.IntPtr count,
);
typedef _WriteDart = int Function(
  int fd,
  ffi.Pointer<ffi.Uint8> buf,
  int count,
);

typedef _ReadC = ffi.IntPtr Function(
  ffi.Int32 fd,
  ffi.Pointer<ffi.Uint8> buf,
  ffi.IntPtr count,
);
typedef _ReadDart = int Function(int fd, ffi.Pointer<ffi.Uint8> buf, int count);

typedef _FcntlC = ffi.Int32 Function(
  ffi.Int32 fd,
  ffi.Int32 cmd,
  ffi.Int32 arg,
);
typedef _FcntlDart = int Function(int fd, int cmd, int arg);

typedef _CloseC = ffi.Int32 Function(ffi.Int32 fd);
typedef _CloseDart = int Function(int fd);

typedef _ErrnoLocationC = ffi.Pointer<ffi.Int32> Function();
typedef _ErrnoLocationDart = ffi.Pointer<ffi.Int32> Function();

typedef _StrerrorC = ffi.Pointer<ffi.Char> Function(ffi.Int32 errnum);
typedef _StrerrorDart = ffi.Pointer<ffi.Char> Function(int errnum);

typedef _MallocC = ffi.Pointer<ffi.Void> Function(ffi.IntPtr size);
typedef _MallocDart = ffi.Pointer<ffi.Void> Function(int size);

typedef _FreeC = ffi.Void Function(ffi.Pointer<ffi.Void> ptr);
typedef _FreeDart = void Function(ffi.Pointer<ffi.Void> ptr);

/// Linux RFCOMM Serial Stream Delegate via Direct Linux `AF_BLUETOOTH` (`BTPROTO_RFCOMM`)
/// Kernel Socket (`libc.so.6` `socket` / `connect` / `read` / `write`).
///
/// Connects directly to the Bluetooth MAC address and RFCOMM channel from Dart
/// without `/dev/rfcomm0` permissions and without spawning external Python/Conda interpreters.
class LinuxRfcommEndpointDelegate implements StreamEndpointDelegate {
  static const int _afBluetooth = 31;
  static const int _sockStream = 1;
  static const int _btprotoRfcomm = 3;
  static const int _fGetFl = 3;
  static const int _fSetFl = 4;
  static const int _oNonblock = 0x800; // 2048 on Linux x86_64
  static const int _eIntr =
      4; // EINTR (Interrupted system call by Dart profiler signal)
  static const int _eAgain = 11; // EAGAIN / EWOULDBLOCK
  static const int _eInProgress = 115; // EINPROGRESS
  static const int _eAlready = 114; // EALREADY
  static const int _solSocket = 1; // SOL_SOCKET
  static const int _soError = 4; // SO_ERROR
  static const int _pollOut = 0x0004; // POLLOUT
  static const int _pollErr = 0x0008; // POLLERR
  static const int _pollHup = 0x0010; // POLLHUP

  final String macAddress;
  final int? channel;
  int _activeChannel = 1;

  int get activeChannel => _activeChannel;

  static final ffi.DynamicLibrary _libc = ffi.DynamicLibrary.process();
  static final _SocketDart _socket = _libc
      .lookupFunction<_SocketC, _SocketDart>('socket');
  static final _ConnectDart _connect = _libc
      .lookupFunction<_ConnectC, _ConnectDart>('connect');
  static final _PollDart _poll = _libc.lookupFunction<_PollC, _PollDart>(
    'poll',
  );
  static final _GetSockOptDart _getsockopt = _libc
      .lookupFunction<_GetSockOptC, _GetSockOptDart>('getsockopt');
  static final _WriteDart _write = _libc.lookupFunction<_WriteC, _WriteDart>(
    'write',
  );
  static final _ReadDart _read = _libc.lookupFunction<_ReadC, _ReadDart>(
    'read',
  );
  static final _FcntlDart _fcntl = _libc.lookupFunction<_FcntlC, _FcntlDart>(
    'fcntl',
  );
  static final _CloseDart _close = _libc.lookupFunction<_CloseC, _CloseDart>(
    'close',
  );
  static final _ErrnoLocationDart _errnoLocation = _libc
      .lookupFunction<_ErrnoLocationC, _ErrnoLocationDart>('__errno_location');
  static final _StrerrorDart _strerror = _libc
      .lookupFunction<_StrerrorC, _StrerrorDart>('strerror');
  static final _MallocDart _malloc = _libc
      .lookupFunction<_MallocC, _MallocDart>('malloc');
  static final _FreeDart _free = _libc.lookupFunction<_FreeC, _FreeDart>(
    'free',
  );

  int _fd = -1;
  Timer? _pollTimer;
  final StreamController<Uint8List> _inputController =
      StreamController<Uint8List>.broadcast();
  bool _isOpen = false;

  LinuxRfcommEndpointDelegate({required this.macAddress, this.channel});

  static int get _errno => _errnoLocation().value;

  static String _errnoMessage(int err) {
    final ptr = _strerror(err).cast<ffi.Uint8>();
    if (ptr == ffi.nullptr) return 'errno $err';
    final bytes = <int>[];
    for (int i = 0; i < 256; i++) {
      final b = (ptr + i).value;
      if (b == 0) break;
      bytes.add(b);
    }
    return '${utf8.decode(bytes, allowMalformed: true)} (errno = $err)';
  }

  /// Parses `"58:93:D8:BD:69:95"` into the 6-byte little-endian `bdaddr_t`
  /// expected by Linux BlueZ (`[0x95, 0x69, 0xBD, 0xD8, 0x93, 0x58]`).
  static List<int> _parseBdAddrLittleEndian(String mac) {
    final parts = mac.split(':');
    if (parts.length != 6) {
      throw ArgumentError.value(mac, 'mac', 'Invalid Bluetooth MAC address');
    }
    return parts.reversed
        .map((String hex) => int.parse(hex, radix: 16))
        .toList();
  }

  /// Discovers the SPP (`0x1101` / `"Serial Port"`) RFCOMM channel advertised
  /// by [mac] via `sdptool browse <mac>`.
  ///
  /// For example, `QL-1110NWB` advertises SPP on RFCOMM Channel 1, whereas
  /// `PT-P910BT` advertises `"SPP SERVER"` (`0x1101`) on RFCOMM Channel 2.
  static Future<List<int>> _resolveCandidateChannels(
    String mac, {
    int? explicitChannel,
  }) async {
    if (explicitChannel != null) {
      return <int>[explicitChannel];
    }
    final candidates = <int>[];
    try {
      final res = await Process.run('sdptool', <String>[
        'browse',
        mac,
      ]).timeout(const Duration(seconds: 3));
      if (res.exitCode == 0) {
        final out = res.stdout.toString();
        final blocks = out.split(RegExp(r'\n\s*\n'));
        final channelRegex = RegExp(r'Channel:\s*(\d+)');
        for (final block in blocks) {
          if (block.contains('0x1101') ||
              block.contains('Serial Port') ||
              block.contains('SPP')) {
            final m = channelRegex.firstMatch(block);
            if (m != null) {
              final ch = int.tryParse(m.group(1)!);
              if (ch != null &&
                  ch >= 1 &&
                  ch <= 30 &&
                  !candidates.contains(ch)) {
                candidates.add(ch);
              }
            }
          }
        }
        if (candidates.isEmpty) {
          for (final m in channelRegex.allMatches(out)) {
            final ch = int.tryParse(m.group(1)!);
            if (ch != null && ch >= 1 && ch <= 30 && !candidates.contains(ch)) {
              candidates.add(ch);
            }
          }
        }
      }
    } catch (_) {
      // Ignore if sdptool is not installed or times out; fall back to channels 1, 2, 3.
    }
    for (final fallback in const <int>[1, 2, 3]) {
      if (!candidates.contains(fallback)) {
        candidates.add(fallback);
      }
    }
    return candidates;
  }

  Future<int> _connectChannel(
    List<int> bd,
    int targetChannel, {
    required Duration timeout,
  }) async {
    final fd = _socket(_afBluetooth, _sockStream, _btprotoRfcomm);
    if (fd < 0) {
      final err = _errno;
      throw StateError(
        'Failed to create AF_BLUETOOTH RFCOMM socket: ${_errnoMessage(err)}',
      );
    }

    // Put socket into non-blocking mode BEFORE connect() so Dart VM SIGPROF
    // profiler signals never interrupt a blocking connect() with EINTR (errno = 4)
    // and the Flutter UI never freezes while the Bluetooth radio negotiates RFCOMM.
    final flags = _fcntl(fd, _fGetFl, 0);
    if (flags >= 0) {
      _fcntl(fd, _fSetFl, flags | _oNonblock);
    }

    final addrPtr = _malloc(10).cast<_SockAddrRc>();
    final pollPtr = _malloc(8).cast<_PollFd>();
    final errValPtr = _malloc(4).cast<ffi.Int32>();
    final errLenPtr = _malloc(4).cast<ffi.Uint32>();
    try {
      addrPtr.ref
        ..rcFamily = _afBluetooth
        ..b0 = bd[0]
        ..b1 = bd[1]
        ..b2 = bd[2]
        ..b3 = bd[3]
        ..b4 = bd[4]
        ..b5 = bd[5]
        ..rcChannel = targetChannel
        ..pad = 0;

      int res;
      do {
        res = _connect(fd, addrPtr, 10);
      } while (res < 0 && _errno == _eIntr);

      if (res < 0) {
        final err = _errno;
        if (err != _eInProgress && err != _eAlready && err != _eAgain) {
          _close(fd);
          throw StateError(
            'Failed to initiate RFCOMM connect to $macAddress (channel $targetChannel): '
            '${_errnoMessage(err)}',
          );
        }

        final deadline = DateTime.now().add(timeout);
        bool connected = false;
        while (DateTime.now().isBefore(deadline)) {
          pollPtr.ref
            ..fd = fd
            ..events = _pollOut
            ..revents = 0;

          final pollRes = _poll(pollPtr, 1, 50);
          if (pollRes < 0) {
            final pErr = _errno;
            if (pErr == _eIntr) continue;
            _close(fd);
            throw StateError(
              'RFCOMM poll failed for $macAddress (channel $targetChannel): ${_errnoMessage(pErr)}',
            );
          }

          if (pollRes > 0) {
            errValPtr.value = 0;
            errLenPtr.value = 4;
            _getsockopt(fd, _solSocket, _soError, errValPtr, errLenPtr);
            final soErr = errValPtr.value;
            if (soErr == 0 &&
                (pollPtr.ref.revents & (_pollErr | _pollHup)) == 0) {
              connected = true;
              break;
            }
            if (soErr != 0 &&
                soErr != _eInProgress &&
                soErr != _eAlready &&
                soErr != _eAgain) {
              _close(fd);
              throw StateError(
                'Failed to connect RFCOMM socket to $macAddress (channel $targetChannel): '
                '${_errnoMessage(soErr)}',
              );
            }
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }

        if (!connected) {
          _close(fd);
          throw TimeoutException(
            'Timed out connecting Bluetooth RFCOMM socket to $macAddress (channel $targetChannel)',
          );
        }
      }
      return fd;
    } finally {
      _free(addrPtr.cast<ffi.Void>());
      _free(pollPtr.cast<ffi.Void>());
      _free(errValPtr.cast<ffi.Void>());
      _free(errLenPtr.cast<ffi.Void>());
    }
  }

  @override
  bool get isOpen => _isOpen && _fd >= 0;

  @override
  Future<void> open() async {
    final bd = _parseBdAddrLittleEndian(macAddress);
    final candidates = await _resolveCandidateChannels(
      macAddress,
      explicitChannel: channel,
    );

    Object? lastError;
    int connectedFd = -1;
    for (int i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      // Give the primary SDP-resolved channel up to 10s, and fallback channels 4s each.
      final perChannelTimeout = i == 0
          ? const Duration(seconds: 10)
          : const Duration(seconds: 4);
      try {
        connectedFd = await _connectChannel(
          bd,
          candidate,
          timeout: perChannelTimeout,
        );
        _activeChannel = candidate;
        break;
      } catch (e) {
        lastError = e;
      }
    }

    if (connectedFd < 0) {
      if (lastError is Exception) throw lastError;
      if (lastError is Error) throw lastError;
      throw StateError(
        'Failed to connect Bluetooth RFCOMM socket to $macAddress on channels $candidates',
      );
    }

    _fd = connectedFd;
    _isOpen = true;

    _pollTimer = Timer.periodic(const Duration(milliseconds: 15), (_) {
      if (!isOpen) return;
      final bufPtr = _malloc(512).cast<ffi.Uint8>();
      try {
        while (isOpen) {
          final n = _read(_fd, bufPtr, 512);
          if (n > 0) {
            final copy = Uint8List(n);
            for (int i = 0; i < n; i++) {
              copy[i] = (bufPtr + i).value;
            }
            _inputController.add(copy);
          } else {
            break;
          }
        }
      } finally {
        _free(bufPtr.cast<ffi.Void>());
      }
    });
  }

  @override
  Future<void> writeBytes(Uint8List bytes) async {
    if (!isOpen) {
      throw StateError('Bluetooth RFCOMM socket to $macAddress is not open');
    }
    if (bytes.isEmpty) return;

    final bufPtr = _malloc(bytes.length).cast<ffi.Uint8>();
    try {
      for (int i = 0; i < bytes.length; i++) {
        (bufPtr + i).value = bytes[i];
      }
      int written = 0;
      while (written < bytes.length) {
        final n = _write(_fd, bufPtr + written, bytes.length - written);
        if (n > 0) {
          written += n;
        } else {
          final err = _errno;
          if (err == _eIntr) {
            continue;
          }
          if (err == _eAgain) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            continue;
          }
          throw StateError(
            'RFCOMM write failed to $macAddress: ${_errnoMessage(err)}',
          );
        }
      }
    } finally {
      _free(bufPtr.cast<ffi.Void>());
    }
  }

  @override
  Stream<Uint8List> get inputStream => _inputController.stream;

  @override
  Future<void> close() async {
    _isOpen = false;
    _pollTimer?.cancel();
    _pollTimer = null;
    if (_fd >= 0) {
      _close(_fd);
      _fd = -1;
    }
  }
}

/// Linux USB Printer Device Delegate supporting both:
/// 1. Direct Linux `usbfs` nodes (`/dev/bus/usb/<BBB>/<DDD>`) via `USBDEVFS_*` ioctls
///    (`USBDEVFS_DISCONNECT`, `USBDEVFS_CLAIMINTERFACE`, `USBDEVFS_SETINTERFACE`, `USBDEVFS_BULK`),
///    matching `com.brother.ptouch.sdk.connection.UsbConnection` without requiring `/dev/usb/lp0`.
/// 2. Legacy Linux `usblp` character devices (`/dev/usb/lp*`) via `read` / `write`.
/// Note: If permissions denied on 001/009 execute:
/// - sudo systemctl stop ipp-usb
/// - sudo chmod a+rw /dev/bus/usb/001/009
class LinuxUsbDeviceDelegate implements UsbBulkDeviceDelegate {
  static const int _oRdwr = 0x0002; // O_RDWR
  static const int _oNonblock = 0x0800; // O_NONBLOCK
  static const int _eIntr = 4; // EINTR
  static const int _eAgain = 11; // EAGAIN / EWOULDBLOCK
  static const int _eAcces = 13; // EACCES (Permission denied)
  static const int _eBusy = 16; // EBUSY (Device or resource busy)
  static const int _eTimedOut = 110; // ETIMEDOUT

  // Linux x86_64 <linux/usbdevice_fs.h> ioctl numbers:
  static const int _usbdevfsBulk = 0xC0185502;
  static const int _usbdevfsSetInterface = 0x80085504;
  static const int _usbdevfsClaimInterface = 0x8004550F;
  static const int _usbdevfsReleaseInterface = 0x80045510;
  static const int _usbdevfsIoctl = 0xC0105512;
  static const int _usbdevfsDisconnect = 0x00005516;

  final String devicePath;
  final int interfaceNumber;
  final int altSetting;
  final int endpointOut;
  final int endpointIn;

  static final ffi.DynamicLibrary _libc = ffi.DynamicLibrary.process();
  static final _OpenDart _open = _libc.lookupFunction<_OpenC, _OpenDart>(
    'open',
  );
  static final _IoctlDart _ioctl = _libc.lookupFunction<_IoctlC, _IoctlDart>(
    'ioctl',
  );
  static final _WriteDart _write = _libc.lookupFunction<_WriteC, _WriteDart>(
    'write',
  );
  static final _ReadDart _read = _libc.lookupFunction<_ReadC, _ReadDart>(
    'read',
  );
  static final _CloseDart _close = _libc.lookupFunction<_CloseC, _CloseDart>(
    'close',
  );
  static final _ErrnoLocationDart _errnoLocation = _libc
      .lookupFunction<_ErrnoLocationC, _ErrnoLocationDart>('__errno_location');
  static final _MallocDart _malloc = _libc
      .lookupFunction<_MallocC, _MallocDart>('malloc');
  static final _FreeDart _free = _libc.lookupFunction<_FreeC, _FreeDart>(
    'free',
  );

  int _fd = -1;
  bool _isOpen = false;
  bool _claimedInterface = false;

  bool get _isUsbfs => devicePath.startsWith('/dev/bus/usb/');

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

  static int get _errno => _errnoLocation().value;

  static String _errnoMessage(int err) =>
      LinuxRfcommEndpointDelegate._errnoMessage(err);

  @override
  bool get isOpen => _isOpen && _fd >= 0;

  @override
  Future<void> open() async {
    final pathBytes = utf8.encode(devicePath);
    final pathPtr = _malloc(pathBytes.length + 1).cast<ffi.Uint8>();
    try {
      for (int i = 0; i < pathBytes.length; i++) {
        (pathPtr + i).value = pathBytes[i];
      }
      (pathPtr + pathBytes.length).value = 0;

      final flags = _isUsbfs ? _oRdwr : (_oRdwr | _oNonblock);
      int fd;
      do {
        fd = _open(pathPtr, flags);
      } while (fd < 0 && _errno == _eIntr);

      if (fd < 0) {
        final err = _errno;
        if (err == _eAcces) {
          throw StateError(
            'Permission denied opening $devicePath (${_errnoMessage(err)}). '
            'Grant write access with: sudo chmod a+rw $devicePath '
            '(or add your user to the "lp" group: sudo usermod -aG lp \$USER).',
          );
        }
        throw StateError(
          'Failed to open USB printer device $devicePath: ${_errnoMessage(err)}',
        );
      }

      if (_isUsbfs) {
        final ifPtr = _malloc(4).cast<ffi.Int32>();
        final cmdPtr = _malloc(16).cast<_UsbDevFsIoctl>();
        final setIfPtr = _malloc(8).cast<_UsbDevFsSetInterface>();
        try {
          // 1. Detach any kernel driver (e.g. usblp) currently bound to Interface 0
          cmdPtr.ref
            ..ifno = interfaceNumber
            ..ioctlCode = _usbdevfsDisconnect
            ..data = ffi.nullptr;
          _ioctl(fd, _usbdevfsIoctl, cmdPtr.cast<ffi.Void>());

          // 2. Claim Interface 0
          ifPtr.value = interfaceNumber;
          final claimRes = _ioctl(
            fd,
            _usbdevfsClaimInterface,
            ifPtr.cast<ffi.Void>(),
          );
          if (claimRes < 0) {
            final err = _errno;
            _close(fd);
            if (err == _eBusy) {
              throw StateError(
                'USB Interface $interfaceNumber on $devicePath is currently claimed by another process '
                '(likely "ipp-usb"). Release it with: sudo systemctl stop ipp-usb',
              );
            }
            throw StateError(
              'Failed to claim USB interface $interfaceNumber on $devicePath: ${_errnoMessage(err)}',
            );
          }
          _claimedInterface = true;

          // 3. Select the bidirectional raw printer alternate setting (AltSetting 0 -> Protocol 0x02)
          setIfPtr.ref
            ..interfaceNum = interfaceNumber
            ..altsetting = altSetting;
          _ioctl(fd, _usbdevfsSetInterface, setIfPtr.cast<ffi.Void>());
        } finally {
          _free(ifPtr.cast<ffi.Void>());
          _free(cmdPtr.cast<ffi.Void>());
          _free(setIfPtr.cast<ffi.Void>());
        }
      }

      _fd = fd;
      _isOpen = true;
    } finally {
      _free(pathPtr.cast<ffi.Void>());
    }
  }

  @override
  Future<void> bulkTransferOut(
    Uint8List data, {
    Duration timeout = UsbBulkDeviceDelegate.defaultWriteTimeout,
  }) async {
    if (!isOpen) {
      throw StateError('USB printer device $devicePath is not open');
    }
    if (data.isEmpty) return;

    final bufPtr = _malloc(data.length).cast<ffi.Uint8>();
    try {
      for (int i = 0; i < data.length; i++) {
        (bufPtr + i).value = data[i];
      }

      if (_isUsbfs) {
        final bulkPtr = _malloc(24).cast<_UsbDevFsBulkTransfer>();
        try {
          bulkPtr.ref
            ..ep = endpointOut
            ..len = data.length
            ..timeout = timeout.inMilliseconds
            ..pad = 0
            ..data = bufPtr;

          int res;
          do {
            res = _ioctl(_fd, _usbdevfsBulk, bulkPtr.cast<ffi.Void>());
          } while (res < 0 && _errno == _eIntr);

          if (res < 0) {
            final err = _errno;
            throw StateError(
              'USB bulk write (EP 0x${endpointOut.toRadixString(16)}) failed on $devicePath: '
              '${_errnoMessage(err)}',
            );
          }
        } finally {
          _free(bulkPtr.cast<ffi.Void>());
        }
        return;
      }

      // Character device (/dev/usb/lp*) write loop
      final deadline = DateTime.now().add(timeout);
      int written = 0;
      while (written < data.length) {
        final n = _write(_fd, bufPtr + written, data.length - written);
        if (n > 0) {
          written += n;
        } else {
          final err = _errno;
          if (err == _eIntr) continue;
          if (err == _eAgain) {
            if (DateTime.now().isAfter(deadline)) {
              throw TimeoutException(
                'Timed out writing to USB printer $devicePath',
                timeout,
              );
            }
            await Future<void>.delayed(const Duration(milliseconds: 10));
            continue;
          }
          throw StateError(
            'USB write failed to $devicePath: ${_errnoMessage(err)}',
          );
        }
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
      throw StateError('USB printer device $devicePath is not open');
    }
    if (maxLength <= 0) return Uint8List(0);

    final bufPtr = _malloc(maxLength).cast<ffi.Uint8>();
    try {
      if (_isUsbfs) {
        final bulkPtr = _malloc(24).cast<_UsbDevFsBulkTransfer>();
        try {
          final sliceTimeoutMs = timeout.inMilliseconds.clamp(50, 1000);
          bulkPtr.ref
            ..ep = endpointIn
            ..len = maxLength
            ..timeout = sliceTimeoutMs
            ..pad = 0
            ..data = bufPtr;

          int n;
          do {
            n = _ioctl(_fd, _usbdevfsBulk, bulkPtr.cast<ffi.Void>());
          } while (n < 0 && _errno == _eIntr);

          if (n > 0) {
            final copy = Uint8List(n);
            for (int i = 0; i < n; i++) {
              copy[i] = (bufPtr + i).value;
            }
            return copy;
          }
          if (n < 0) {
            final err = _errno;
            if (err != _eTimedOut && err != _eAgain) {
              throw StateError(
                'USB bulk read (EP 0x${endpointIn.toRadixString(16)}) failed from $devicePath: '
                '${_errnoMessage(err)}',
              );
            }
          }
          return Uint8List(0);
        } finally {
          _free(bulkPtr.cast<ffi.Void>());
        }
      }

      // Character device (/dev/usb/lp*) read
      final n = _read(_fd, bufPtr, maxLength);
      if (n > 0) {
        final copy = Uint8List(n);
        for (int i = 0; i < n; i++) {
          copy[i] = (bufPtr + i).value;
        }
        return copy;
      }
      if (n < 0) {
        final err = _errno;
        if (err != _eIntr && err != _eAgain) {
          throw StateError(
            'USB bulk read failed from $devicePath: ${_errnoMessage(err)}',
          );
        }
      }
      return Uint8List(0);
    } finally {
      _free(bufPtr.cast<ffi.Void>());
    }
  }

  @override
  Future<void> close() async {
    _isOpen = false;
    if (_fd >= 0) {
      if (_isUsbfs && _claimedInterface) {
        final ifPtr = _malloc(4).cast<ffi.Int32>();
        try {
          ifPtr.value = interfaceNumber;
          _ioctl(_fd, _usbdevfsReleaseInterface, ifPtr.cast<ffi.Void>());
        } finally {
          _free(ifPtr.cast<ffi.Void>());
        }
        _claimedInterface = false;
      }
      _close(_fd);
      _fd = -1;
    }
  }
}
