import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:another_brother_native/brother_printer.dart';
import 'package:universal_io/io.dart';

/// Full-LAN Brother SNMP discovery without the upstream ≤3s clamp, and with
/// serial/node/mac OID queries on the `/24` unicast sweep (broadcast often
/// blocked on office APs).
Stream<DiscoveredPrinter> discoverBrotherWifiPrinters({
  required Future<
    ({
      List<InternetAddress> primaryTargets,
      List<InternetAddress> subnetSweepTargets,
    })
  >
  Function()
  collectTargets,
  Duration timeout = const Duration(seconds: 8),
}) async* {
  final seenIps = <String>{};
  RawDatagramSocket? socket;
  try {
    socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;
    developer.log(
      'SNMP discover start timeout=${timeout.inMilliseconds}ms',
      name: 'BrotherNet',
    );

    final fieldsByIp = <String, Map<String, String>>{};
    socket.listen((RawSocketEvent event) {
      if (event != RawSocketEvent.read) return;
      final dg = socket?.receive();
      if (dg == null) return;
      final ip = dg.address.address;
      final map = BrotherSnmpClient.decodeGetResponse(dg.data);
      if (map.isEmpty) return;

      final info = fieldsByIp.putIfAbsent(ip, () => <String, String>{});

      final rawModel = _decodeAscii(map[BrotherSnmpClient.modelOid]);
      if (rawModel.isNotEmpty) {
        info['model'] = rawModel;
      }

      final sysDescr = _decodeAscii(map[BrotherSnmpClient.sysDescrOid]);
      final sysUpper = sysDescr.toUpperCase();
      if (sysUpper.contains('BROTHER') ||
          sysUpper.contains('QL-') ||
          sysUpper.contains('RJ-') ||
          sysUpper.contains('PJ-') ||
          sysUpper.contains('PT-')) {
        info.putIfAbsent('model', () => sysDescr);
      }

      final statusBytes = map[BrotherSnmpClient.statusOid];
      if (statusBytes != null &&
          statusBytes.length >= 32 &&
          statusBytes[0] == 0x80 &&
          statusBytes[1] == 0x20 &&
          statusBytes[2] == 0x42) {
        final detectedId = ModelRegistry.detectModelFromPacket(statusBytes);
        if (detectedId != ModelRegistry.fallbackModelId) {
          final detectedModel = ModelRegistry.byId(detectedId);
          info.putIfAbsent('model', () => detectedModel.name);
        }
      }

      final serial = _decodeAscii(map[BrotherSnmpClient.serialOid]);
      if (serial.isNotEmpty) {
        info['serial'] = serial;
      }

      final nodeName = _decodeAscii(map[BrotherSnmpClient.nodeNameOid]);
      if (nodeName.isNotEmpty) {
        info['nodeName'] = nodeName;
      }

      final macBytes = map[BrotherSnmpClient.macOid];
      if (macBytes != null && macBytes.length == 6) {
        info['mac'] = macBytes
            .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
            .join(':');
      }
    });

    final modelPkt = BrotherSnmpClient.encodeGetRequest(const <String>[
      BrotherSnmpClient.modelOid,
    ], requestId: 1);
    final statusPkt = BrotherSnmpClient.encodeGetRequest(const <String>[
      BrotherSnmpClient.statusOid,
    ], requestId: 2);
    final serialPkt = BrotherSnmpClient.encodeGetRequest(const <String>[
      BrotherSnmpClient.serialOid,
    ], requestId: 3);
    final nodePkt = BrotherSnmpClient.encodeGetRequest(const <String>[
      BrotherSnmpClient.nodeNameOid,
    ], requestId: 4);
    final macPkt = BrotherSnmpClient.encodeGetRequest(const <String>[
      BrotherSnmpClient.macOid,
    ], requestId: 5);
    final allPkts = <Uint8List>[
      modelPkt,
      statusPkt,
      serialPkt,
      nodePkt,
      macPkt,
    ];

    final targets = await collectTargets();
    developer.log(
      'SNMP targets primary=${targets.primaryTargets.length} '
      'sweep=${targets.subnetSweepTargets.length}',
      name: 'BrotherNet',
    );
    for (final target in targets.primaryTargets) {
      for (final pkt in allPkts) {
        try {
          socket.send(pkt, target, BrotherSnmpClient.snmpPort);
        } catch (_) {}
      }
    }
    // Unicast sweep also asks serial/node/mac — office APs often drop broadcast.
    for (final target in targets.subnetSweepTargets) {
      for (final pkt in allPkts) {
        try {
          socket.send(pkt, target, BrotherSnmpClient.snmpPort);
        } catch (_) {}
      }
    }

    final waitMs = timeout.inMilliseconds.clamp(2000, 12000);
    await Future<void>.delayed(Duration(milliseconds: waitMs));

    developer.log(
      'SNMP replies from ${fieldsByIp.length} host(s)',
      name: 'BrotherNet',
    );

    for (final entry in fieldsByIp.entries) {
      final ip = entry.key;
      final info = entry.value;
      final rawModel = info['model'] ?? '';
      final serial = info['serial'] ?? '';
      final nodeName = info['nodeName'] ?? '';
      var macStr = info['mac'] ?? '';
      if (macStr.isEmpty) {
        macStr = _macFromBrotherNodeName(nodeName);
      }
      if (rawModel.isEmpty && serial.isEmpty && nodeName.isEmpty) continue;

      final cleanModel = rawModel
          .replaceFirst(RegExp(r'^Brother\s+', caseSensitive: false), '')
          .split(',')
          .first
          .trim();
      final displayModel = cleanModel.isNotEmpty
          ? cleanModel
          : (nodeName.isNotEmpty ? nodeName : 'Brother Wi-Fi Printer ($ip)');

      developer.log(
        'SNMP hit ip=$ip model=$displayModel node=$nodeName '
        'serial=$serial mac=$macStr',
        name: 'BrotherNet',
      );

      if (seenIps.add(ip)) {
        yield DiscoveredPrinter(
          modelName: displayModel,
          identifier: ip,
          portType: PrinterPortType.tcp,
          metadata: <String, dynamic>{
            'ipAddress': ip,
            'port': 9100,
            if (serial.isNotEmpty) 'serialNumber': serial,
            if (nodeName.isNotEmpty) 'nodeName': nodeName,
            if (macStr.isNotEmpty) 'macAddress': macStr,
          },
        );
      }
    }
  } catch (e, st) {
    developer.log(
      'SNMP discover failed: $e',
      name: 'BrotherNet',
      error: e,
      stackTrace: st,
    );
  } finally {
    socket?.close();
  }
}

/// Brother Wi‑Fi hostnames are often `BRW` + 12 hex digits (MAC without colons).
String _macFromBrotherNodeName(String nodeName) {
  final upper = nodeName.trim().toUpperCase();
  final match = RegExp(r'BRW([0-9A-F]{12})').firstMatch(upper);
  if (match == null) return '';
  final hex = match.group(1)!;
  return List.generate(6, (i) => hex.substring(i * 2, i * 2 + 2)).join(':');
}

String _decodeAscii(Uint8List? bytes) {
  if (bytes == null || bytes.isEmpty) return '';
  return ascii
      .decode(
        bytes.where((b) => b >= 0x20 && b < 0x7F).toList(),
        allowInvalid: true,
      )
      .trim();
}
