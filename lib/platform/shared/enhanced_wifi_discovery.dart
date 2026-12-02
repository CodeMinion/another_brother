import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:another_brother/platform/shared/brother_wifi_discovery_hints.dart';
import 'package:another_brother_native/brother_printer.dart';
import 'package:universal_io/io.dart';

/// Full-LAN Brother SNMP discovery without the upstream ≤3s clamp, and with
/// serial/node/mac OID queries on the `/24` unicast sweep (broadcast often
/// blocked on office APs).
///
/// iOS often reports `SocketException: No route to host (errno=65)` for UDP
/// sends to unreachable /24 hosts or when Local Network is denied. Those must
/// not escape as unhandled platform errors (socket stream + sync throw).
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
    socket.listen(
      (RawSocketEvent event) {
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
      },
      onError: (Object e, StackTrace st) {
        if (_isUdpRouteNoise(e)) {
          developer.log('SNMP socket noise (ignored): $e', name: 'BrotherNet');
          return;
        }
        developer.log(
          'SNMP socket error: $e',
          name: 'BrotherNet',
          error: e,
          stackTrace: st,
        );
      },
      cancelOnError: false,
    );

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

    final collected = await collectTargets();
    final primary = <String, InternetAddress>{
      for (final addr in collected.primaryTargets) addr.address: addr,
    };
    final sweep = <String, InternetAddress>{
      for (final addr in collected.subnetSweepTargets) addr.address: addr,
    };
    for (final hint in BrotherWifiDiscoveryHints.asAddresses()) {
      primary[hint.address] = hint;
      sweep.remove(hint.address);
    }
    final primaryTargets = primary.values.toList();
    final subnetSweepTargets = sweep.values.toList();
    // ignore: avoid_print
    print(
      '[BrotherNet] SNMP targets primary=${primaryTargets.length} '
      'sweep=${subnetSweepTargets.length} '
      'hints=${BrotherWifiDiscoveryHints.ips}',
    );
    developer.log(
      'SNMP targets primary=${primaryTargets.length} '
      'sweep=${subnetSweepTargets.length} '
      'hints=${BrotherWifiDiscoveryHints.ips}',
      name: 'BrotherNet',
    );

    var routeFailures = 0;
    var consecutiveRouteFailures = 0;
    const maxConsecutiveRouteFailures = 32;

    void sendAll(InternetAddress target, {required bool countTowardAbort}) {
      for (final pkt in allPkts) {
        if (_safeUdpSend(socket!, pkt, target)) {
          if (countTowardAbort) consecutiveRouteFailures = 0;
        } else {
          routeFailures++;
          if (countTowardAbort) consecutiveRouteFailures++;
        }
      }
    }

    for (final target in primaryTargets) {
      sendAll(target, countTowardAbort: false);
    }

    for (final target in subnetSweepTargets) {
      if (consecutiveRouteFailures >= maxConsecutiveRouteFailures) {
        // ignore: avoid_print
        print(
          '[BrotherNet] SNMP sweep aborted after $consecutiveRouteFailures '
          'consecutive no-route (total routeFailures=$routeFailures)',
        );
        developer.log(
          'SNMP sweep aborted after $consecutiveRouteFailures consecutive '
          'no-route sends (total routeFailures=$routeFailures)',
          name: 'BrotherNet',
        );
        break;
      }
      sendAll(target, countTowardAbort: true);
    }

    final waitMs = timeout.inMilliseconds.clamp(2000, 12000);
    await Future<void>.delayed(Duration(milliseconds: waitMs));

    // ignore: avoid_print
    print(
      '[BrotherNet] SNMP replies from ${fieldsByIp.length} host(s) '
      '(routeFailures=$routeFailures)',
    );
    developer.log(
      'SNMP replies from ${fieldsByIp.length} host(s) '
      '(routeFailures=$routeFailures)',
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

bool _safeUdpSend(
  RawDatagramSocket socket,
  Uint8List pkt,
  InternetAddress target,
) {
  try {
    socket.send(pkt, target, BrotherSnmpClient.snmpPort);
    return true;
  } on SocketException catch (e) {
    if (_isUdpRouteNoise(e)) return false;
    developer.log('SNMP send $target failed: $e', name: 'BrotherNet');
    return false;
  } catch (e) {
    developer.log('SNMP send $target failed: $e', name: 'BrotherNet');
    return false;
  }
}

bool _isUdpRouteNoise(Object error) {
  final msg = error.toString().toLowerCase();
  return msg.contains('no route to host') ||
      msg.contains('network is unreachable') ||
      msg.contains('errno = 65') ||
      msg.contains('errno = 51') ||
      msg.contains('errno = 101') ||
      msg.contains('errno = 113');
}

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
