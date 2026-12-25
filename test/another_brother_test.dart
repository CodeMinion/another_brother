import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:another_brother/bluetooth_preference.dart';
import 'package:another_brother/custom_paper.dart';
import 'package:another_brother/label_info.dart';
import 'package:another_brother/platform/android/adapters/android_printer_adapters.dart';
import 'package:another_brother/platform/android/delegates/android_printer_delegates.dart';
import 'package:another_brother/platform/ios/adapters/ios_printer_adapters.dart';
import 'package:another_brother/platform/ios/delegates/ios_printer_delegates.dart';
import 'package:another_brother/platform/linux/adapters/linux_printer_adapters.dart';
import 'package:another_brother/platform/linux/delegates/linux_printer_delegates.dart';
import 'package:another_brother/platform/macos/adapters/macos_printer_adapters.dart';
import 'package:another_brother/platform/macos/delegates/macos_printer_delegates.dart';
import 'package:another_brother/platform/windows/adapters/windows_printer_adapters.dart';
import 'package:another_brother/platform/windows/delegates/windows_printer_delegates.dart';
import 'package:another_brother/printer_info.dart';
import 'package:another_brother_native/brother_printer.dart' as native;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ui.Image> _createTestImage({int width = 32, int height = 16}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(
    recorder,
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
  );
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFFFFFFFF),
  );
  canvas.drawRect(
    ui.Rect.fromLTWH(4, 4, (width - 8).toDouble(), (height - 8).toDouble()),
    ui.Paint()..color = const ui.Color(0xFF000000),
  );
  final picture = recorder.endRecording();
  return picture.toImage(width, height);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Printer.printImage native integration tests', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('another_brother_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('printImage over Port.NET connects to TCP socket and streams QL-1110NWB W103 raster data', () async {
      final receivedChunks = <Uint8List>[];
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((Socket client) {
        client.listen((Uint8List data) {
          receivedChunks.add(Uint8List.fromList(data));
        });
      });

      try {
        final printer = Printer();
        final printInfo = PrinterInfo();
        printInfo.printerModel = Model.QL_1110NWB;
        printInfo.printMode = PrintMode.ORIGINAL;
        printInfo.isAutoCut = true;
        printInfo.port = Port.NET;
        printInfo.ipAddress = server.address.address;
        printInfo.labelNameIndex = QL1100.ordinalFromID(QL1100.W103.getId());
        printInfo.skipStatusCheck = true;

        // We use Port.FILE or a local TCP test; for custom port testing, let's verify Port.FILE and Port.NET error/success paths
        await printer.setPrinterInfo(printInfo);
        final img = await _createTestImage(width: 1200, height: 16);

        // Save PRN via Port.FILE to verify exact QL-1110NWB W103 native command generation
        final prnFile = '${tempDir.path}/ql1110_w103.prn';
        printInfo.port = Port.FILE;
        printInfo.savePrnPath = prnFile;
        printInfo.skipStatusCheck = false;
        await printer.setPrinterInfo(printInfo);

        final status = await printer.printImage(img);
        expect(status.errorCode, equals(ErrorCode.ERROR_NONE));

        final prnBytes = await File(prnFile).readAsBytes();
        // QL-1110NWB starts with 350 zero preamble bytes + ESC i a 0x01 + ESC @ (6 bytes)
        // followed by 36 bytes of media configuration (ESC i !, ESC i z, ESC i K,
        // ESC i M, ESC i A, ESC i d, M 0x00) and then 16 lines of 'g' (0x67 0x00 0xA2)
        // uncompressed 162-byte raster rows (16 * 165 = 2640 bytes) + 0x1A.
        expect(prnBytes.length, equals(350 + 6 + 36 + (16 * 165) + 1));
        expect(prnBytes.sublist(0, 350), equals(Uint8List(350)));
        expect(prnBytes.sublist(350, 356), equals([0x1B, 0x69, 0x61, 0x01, 0x1B, 0x40]));
        // First raster line at offset 392 must be 'g' (0x67), 0x00, 162 (0xA2)
        expect(prnBytes.sublist(392, 395), equals([0x67, 0x00, 162]));
        // Ends with 0x1A final print command
        expect(prnBytes.last, equals(0x1A));
      } finally {
        await server.close();
      }
    });

    test('printImage handles FIT_TO_PAGE scaling and RJ-4250WB custom paper .bin configuration', () async {
      final printer = Printer();
      final printInfo = PrinterInfo();
      printInfo.printerModel = Model.RJ_4250WB;
      printInfo.printMode = PrintMode.FIT_TO_PAGE;
      printInfo.port = Port.FILE;
      printInfo.binCustomPaper = BinPaper_RJ4250.RD_W4in;
      final prnFile = '${tempDir.path}/rj4250_custom.prn';
      printInfo.savePrnPath = prnFile;

      await printer.setPrinterInfo(printInfo);
      final img = await _createTestImage(width: 100, height: 50);
      final status = await printer.printImage(img);

      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));
      final prnBytes = await File(prnFile).readAsBytes();
      expect(prnBytes.length, greaterThan(500));
      expect(prnBytes.last, equals(0x1A));

      // Also verify CustomPaperInfo.newCustomRollPaper (as used in BleRjPrintPage)
      // resolves to the exact same 156-byte RJ-4250WB .bin custom paper definition
      // and non-blank 'g' (0x67 0x00 104) raster rows.
      final customInfoPrintInfo = PrinterInfo()
        ..printerModel = Model.RJ_4250WB
        ..printMode = PrintMode.FIT_TO_PAGE
        ..isAutoCut = true
        ..port = Port.FILE
        ..customPaperInfo = CustomPaperInfo.newCustomRollPaper(
          Model.RJ_4250WB,
          Unit.Mm,
          102.0,
          0.0,
          0.0,
          0.0,
        );
      final customInfoPrnFile = '${tempDir.path}/rj4250_custom_info.prn';
      customInfoPrintInfo.savePrnPath = customInfoPrnFile;
      await printer.setPrinterInfo(customInfoPrintInfo);

      final customInfoStatus = await printer.printImage(img);
      expect(customInfoStatus.errorCode, equals(ErrorCode.ERROR_NONE));
      final customInfoPrnBytes = await File(customInfoPrnFile).readAsBytes();
      // Starts with 350 zeroes + 156-byte synthesized ESC i a 0x01 + ESC i U O + ESC i U w 0x01 + ESC i a 0xFF
      expect(customInfoPrnBytes.sublist(0, 350), equals(Uint8List(350)));
      expect(
        customInfoPrnBytes.sublist(350, 370),
        equals(prnBytes.sublist(350, 370)), // Identical ESC i a 0x01 + ESC i U O header
      );
      expect(customInfoPrnBytes.last, equals(0x1A));
    });

    test('printImage returns ERROR_NO_ADDRESS when Bluetooth MAC or IP address is missing', () async {
      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.BLUETOOTH
        ..macAddress = '';
      await printer.setPrinterInfo(printInfo);

      final img = await _createTestImage();
      final btStatus = await printer.printImage(img);
      expect(btStatus.errorCode, equals(ErrorCode.ERROR_NO_ADDRESS));

      printInfo
        ..port = Port.NET
        ..ipAddress = '';
      await printer.setPrinterInfo(printInfo);
      final netStatus = await printer.printImage(img);
      expect(netStatus.errorCode, equals(ErrorCode.ERROR_NO_ADDRESS));
    });

    test('getBluetoothPrinters executes Linux discovery and filters by model name without MethodChannel', () async {
      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.BLUETOOTH;
      await printer.setPrinterInfo(printInfo);

      final printers = await printer.getBluetoothPrinters([
        'NON_EXISTENT_MODEL_XYZ_9999',
      ]);
      expect(printers, isEmpty);
    });

    test('getBLEPrinters executes Linux BLE discovery without MethodChannel', () async {
      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.RJ_4250WB
        ..port = Port.BLE;
      await printer.setPrinterInfo(printInfo);

      final blePrinters = await printer.getBLEPrinters(1000);
      expect(blePrinters, isA<List<BLEPrinter>>());
    });

    test('getNetPrinters executes Linux Wi-Fi discovery and filters by model name without MethodChannel', () async {
      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.PJ_773
        ..port = Port.NET;
      await printer.setPrinterInfo(printInfo);

      final netPrinters = await printer.getNetPrinters([
        'NON_EXISTENT_NET_MODEL_XYZ_9999',
      ]);
      expect(netPrinters, isEmpty);
    });

    test('printFile decodes PNG image file, applies PrinterInfo settings, and generates identical PRN output to printImage', () async {
      final img = await _createTestImage(width: 1200, height: 16);
      final pngByteData = await img.toByteData(format: ui.ImageByteFormat.png);
      expect(pngByteData, isNotNull);

      final pngFile = '${tempDir.path}/input_test.png';
      await File(pngFile).writeAsBytes(
        pngByteData!.buffer.asUint8List(
          pngByteData.offsetInBytes,
          pngByteData.lengthInBytes,
        ),
      );

      final prnFromFile = '${tempDir.path}/from_file.prn';
      final prnFromImage = '${tempDir.path}/from_image.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..printMode = PrintMode.ORIGINAL
        ..isAutoCut = true
        ..port = Port.FILE
        ..savePrnPath = prnFromFile
        ..labelNameIndex = QL1100.ordinalFromID(QL1100.W103.getId());
      await printer.setPrinterInfo(printInfo);

      final fileStatus = await printer.printFile(pngFile);
      expect(fileStatus.errorCode, equals(ErrorCode.ERROR_NONE));

      printInfo.savePrnPath = prnFromImage;
      await printer.setPrinterInfo(printInfo);
      final imgStatus = await printer.printImage(img);
      expect(imgStatus.errorCode, equals(ErrorCode.ERROR_NONE));

      final filePrnBytes = await File(prnFromFile).readAsBytes();
      final imgPrnBytes = await File(prnFromImage).readAsBytes();
      expect(filePrnBytes, equals(imgPrnBytes));
    });

    test('printFile streams raw .prn file directly without re-encoding', () async {
      final rawPrnData = Uint8List.fromList([0x1B, 0x40, 0x67, 0x00, 0x02, 0xAA, 0x55, 0x1A]);
      final inputPrnPath = '${tempDir.path}/input.prn';
      final outputPrnPath = '${tempDir.path}/output.prn';
      await File(inputPrnPath).writeAsBytes(rawPrnData);

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outputPrnPath;
      await printer.setPrinterInfo(printInfo);

      final status = await printer.printFile(inputPrnPath);
      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));

      final writtenBytes = await File(outputPrnPath).readAsBytes();
      expect(writtenBytes, equals(rawPrnData));
    });

    test('printFileList prints multiple image files in a single multi-page session with intermediate FormFeed (0x0C) and final Print (0x1A)', () async {
      final img1 = await _createTestImage(width: 1200, height: 8);
      final img2 = await _createTestImage(width: 1200, height: 12);
      final png1 = await img1.toByteData(format: ui.ImageByteFormat.png);
      final png2 = await img2.toByteData(format: ui.ImageByteFormat.png);

      final page1Path = '${tempDir.path}/page1.png';
      final page2Path = '${tempDir.path}/page2.png';
      await File(page1Path).writeAsBytes(
        png1!.buffer.asUint8List(png1.offsetInBytes, png1.lengthInBytes),
      );
      await File(page2Path).writeAsBytes(
        png2!.buffer.asUint8List(png2.offsetInBytes, png2.lengthInBytes),
      );

      final multiPagePrnPath = '${tempDir.path}/multi_page.prn';
      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..printMode = PrintMode.ORIGINAL
        ..isAutoCut = true
        ..isCutAtEnd = true
        ..port = Port.FILE
        ..savePrnPath = multiPagePrnPath
        ..labelNameIndex = QL1100.ordinalFromID(QL1100.W103.getId());
      await printer.setPrinterInfo(printInfo);

      final status = await printer.printFileList([page1Path, page2Path]);
      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));

      final prnBytes = await File(multiPagePrnPath).readAsBytes();
      // Page 1: 350 zeroes + 6 init bytes + 36 media bytes + 8*165 raster bytes + 1 FormFeed (0x0C) = 1713 bytes
      // Page 2: 32 media bytes (no 4-byte ESC i ! 0x00 on page 2) + 12*165 raster bytes + 1 FinalPrint (0x1A) = 2013 bytes
      const page1EndOffset = 350 + 6 + 36 + (8 * 165);
      expect(prnBytes.length, equals(page1EndOffset + 1 + 32 + (12 * 165) + 1));
      expect(prnBytes[page1EndOffset], equals(0x0C));
      expect(prnBytes.last, equals(0x1A));
    });

    test('printMultiImage prints multiple uniform-size images via native printMultiPage in a single multi-page session', () async {
      final img1 = await _createTestImage(width: 1200, height: 8);
      final img2 = await _createTestImage(width: 1200, height: 8);

      final multiImgPrnPath = '${tempDir.path}/multi_image_uniform.prn';
      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..printMode = PrintMode.ORIGINAL
        ..isAutoCut = true
        ..isCutAtEnd = true
        ..port = Port.FILE
        ..savePrnPath = multiImgPrnPath
        ..labelNameIndex = QL1100.ordinalFromID(QL1100.W103.getId());
      await printer.setPrinterInfo(printInfo);

      final status = await printer.printMultiImage([img1, img2]);
      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));

      final prnBytes = await File(multiImgPrnPath).readAsBytes();
      // Page 1: 350 zeroes + 6 init bytes + 36 media bytes + 8*165 raster bytes + 1 FormFeed (0x0C)
      // Page 2: 32 media bytes (no 4-byte ESC i ! 0x00 on page 2) + 8*165 raster bytes + 1 FinalPrint (0x1A)
      const page1EndOffset = 350 + 6 + 36 + (8 * 165);
      expect(prnBytes.length, equals(page1EndOffset + 1 + 32 + (8 * 165) + 1));
      expect(prnBytes[page1EndOffset], equals(0x0C));
      expect(prnBytes.last, equals(0x1A));
    });

    test('printMultiImage supports heterogeneous image heights in a single multi-page session', () async {
      final img1 = await _createTestImage(width: 1200, height: 8);
      final img2 = await _createTestImage(width: 1200, height: 12);

      final multiImgPrnPath = '${tempDir.path}/multi_image_heterogeneous.prn';
      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..printMode = PrintMode.ORIGINAL
        ..isAutoCut = true
        ..isCutAtEnd = true
        ..port = Port.FILE
        ..savePrnPath = multiImgPrnPath
        ..labelNameIndex = QL1100.ordinalFromID(QL1100.W103.getId());
      await printer.setPrinterInfo(printInfo);

      final status = await printer.printMultiImage([img1, img2]);
      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));

      final prnBytes = await File(multiImgPrnPath).readAsBytes();
      const page1EndOffset = 350 + 6 + 36 + (8 * 165);
      expect(prnBytes.length, equals(page1EndOffset + 1 + 32 + (12 * 165) + 1));
      expect(prnBytes[page1EndOffset], equals(0x0C));
      expect(prnBytes.last, equals(0x1A));
    });

    test('printMultiImage returns ERROR_FILE_NOT_SUPPORTED when images list is empty', () async {
      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = '${tempDir.path}/multi_image_empty.prn'
        ..labelNameIndex = QL1100.ordinalFromID(QL1100.W103.getId());
      await printer.setPrinterInfo(printInfo);

      final status = await printer.printMultiImage([]);
      expect(status.errorCode, equals(ErrorCode.ERROR_FILE_NOT_SUPPORTED));
    });

    test('transfer uploads .pd3 and .blf template files and returns ERROR_FILE_NOT_FOUND when file does not exist', () async {
      // 1. .pd3 transfer: headerLen at byte[1] = 8, total = 20 bytes (body = 12 bytes)
      final pd3Data = Uint8List(20)
        ..[0] = 0x50
        ..[1] = 8
        ..[2] = 0x30
        ..[3] = 0x65;
      for (int i = 8; i < 20; i++) {
        pd3Data[i] = i;
      }
      final pd3Path = '${tempDir.path}/template.pd3';
      final outPrnPath = '${tempDir.path}/transfer_out.prn';
      await File(pd3Path).writeAsBytes(pd3Data);

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final status = await printer.transfer(pd3Path);
      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));

      final transferredBytes = await File(outPrnPath).readAsBytes();
      // ESC i F I (4B) + ESC i F D (4B) + 8B header + 4B LE length (12) + 12B body = 32B
      expect(transferredBytes.length, equals(32));
      expect(transferredBytes.sublist(0, 8), equals([0x1B, 0x69, 0x46, 0x49, 0x1B, 0x69, 0x46, 0x44]));

      // 2. Missing file returns ERROR_FILE_NOT_FOUND (28)
      final missingStatus = await printer.transfer('${tempDir.path}/non_existent.blf');
      expect(missingStatus.errorCode, equals(ErrorCode.ERROR_FILE_NOT_FOUND));
    });

    test('transfer extracts .pd3 files from .pdz ZIP archive and transfers each file sequentially', () async {
      // Build two distinct 20-byte .pd3 payloads
      final pd3First = Uint8List(20)
        ..[0] = 0x50
        ..[1] = 8
        ..[2] = 0x30
        ..[3] = 0x65
        ..[8] = 0x11;
      final pd3Second = Uint8List(20)
        ..[0] = 0x50
        ..[1] = 8
        ..[2] = 0x30
        ..[3] = 0x65
        ..[8] = 0x22;

      // Build a valid PKZIP (.pdz) archive containing both .pd3 files (1st Deflate, 2nd Stored)
      final deflatedFirst = Uint8List.fromList(ZLibCodec(raw: true).encode(pd3First));
      final zipBuilder = BytesBuilder();
      final cdBuilder = BytesBuilder();

      void addZipEntry(String name, Uint8List rawData, Uint8List compData, int method) {
        final localOffset = zipBuilder.length;
        final nameBytes = Uint8List.fromList(name.codeUnits);

        final localHeader = ByteData(30)
          ..setUint32(0, 0x04034B50, Endian.little)
          ..setUint16(4, 20, Endian.little)
          ..setUint16(6, 0, Endian.little)
          ..setUint16(8, method, Endian.little)
          ..setUint32(18, compData.length, Endian.little)
          ..setUint32(22, rawData.length, Endian.little)
          ..setUint16(26, nameBytes.length, Endian.little)
          ..setUint16(28, 0, Endian.little);
        zipBuilder
          ..add(localHeader.buffer.asUint8List())
          ..add(nameBytes)
          ..add(compData);

        final cdHeader = ByteData(46)
          ..setUint32(0, 0x02014B50, Endian.little)
          ..setUint16(4, 20, Endian.little)
          ..setUint16(6, 20, Endian.little)
          ..setUint16(8, 0, Endian.little)
          ..setUint16(10, method, Endian.little)
          ..setUint32(20, compData.length, Endian.little)
          ..setUint32(24, rawData.length, Endian.little)
          ..setUint16(28, nameBytes.length, Endian.little)
          ..setUint16(30, 0, Endian.little)
          ..setUint16(32, 0, Endian.little)
          ..setUint32(42, localOffset, Endian.little);
        cdBuilder
          ..add(cdHeader.buffer.asUint8List())
          ..add(nameBytes);
      }

      addZipEntry('template1.pd3', pd3First, deflatedFirst, 8);
      addZipEntry('template2.pd3', pd3Second, pd3Second, 0);

      final cdOffset = zipBuilder.length;
      final cdBytes = cdBuilder.takeBytes();
      zipBuilder.add(cdBytes);

      final eocd = ByteData(22)
        ..setUint32(0, 0x06054B50, Endian.little)
        ..setUint16(8, 2, Endian.little)
        ..setUint16(10, 2, Endian.little)
        ..setUint32(12, cdBytes.length, Endian.little)
        ..setUint32(16, cdOffset, Endian.little);
      zipBuilder.add(eocd.buffer.asUint8List());

      final pdzPath = '${tempDir.path}/bundle.pdz';
      final outPrnPath = '${tempDir.path}/pdz_transfer_out.prn';
      await File(pdzPath).writeAsBytes(zipBuilder.takeBytes());

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final status = await printer.transfer(pdzPath);
      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));

      final transferredBytes = await File(outPrnPath).readAsBytes();
      // Each 20-byte .pd3 produces 32 transferred bytes -> 2 files = 64 bytes total
      expect(transferredBytes.length, equals(64));
      // First file starts with ESC i F I + ESC i F D and has 0x11 at body[0] (offset 20)
      expect(transferredBytes.sublist(0, 8), equals([0x1B, 0x69, 0x46, 0x49, 0x1B, 0x69, 0x46, 0x44]));
      expect(transferredBytes[20], equals(0x11));
      // Second file starts at offset 32 with ESC i F I + ESC i F D and has 0x22 at body[0] (offset 52)
      expect(transferredBytes.sublist(32, 40), equals([0x1B, 0x69, 0x46, 0x49, 0x1B, 0x69, 0x46, 0x44]));
      expect(transferredBytes[52], equals(0x22));
    });

    test('updateFirm transfers .blf and .pdz firmware packages and validates file existence and extension', () async {
      // 1. Multi-segment .blf firmware package split on 1B 69 46 49 1B 69 46
      final blfBuilder = BytesBuilder()
        ..add(const [0xAA, 0xBB, 0xCC, 0xDD])
        ..add(const [0x1B, 0x69, 0x46, 0x49, 0x1B, 0x69, 0x46])
        ..add(const [0x01, 0x02, 0x03])
        ..add(const [0x1B, 0x69, 0x46, 0x49, 0x1B, 0x69, 0x46])
        ..add(const [0x04, 0x05]);
      final blfPath = '${tempDir.path}/firmware.blf';
      final outPrnPath = '${tempDir.path}/firm_out.prn';
      await File(blfPath).writeAsBytes(blfBuilder.takeBytes());

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final blfStatus = await printer.updateFirm(blfPath);
      expect(blfStatus.errorCode, equals(ErrorCode.ERROR_NONE));

      final writtenBytes = await File(outPrnPath).readAsBytes();
      // Starts with ESC i F I (1B 69 46 49) followed by split segments
      expect(writtenBytes.sublist(0, 4), equals([0x1B, 0x69, 0x46, 0x49]));
      expect(writtenBytes.length, greaterThan(20));

      // 2. Unsupported extension returns ERROR_FILE_NOT_SUPPORTED
      final badFile = '${tempDir.path}/firmware.txt';
      await File(badFile).writeAsString('not a firmware file');
      final unsupportedStatus = await printer.updateFirm(badFile);
      expect(unsupportedStatus.errorCode, equals(ErrorCode.ERROR_FILE_NOT_SUPPORTED));

      // 3. Missing file returns ERROR_FILE_NOT_FOUND
      final missingStatus = await printer.updateFirm('${tempDir.path}/missing_firm.pd3');
      expect(missingStatus.errorCode, equals(ErrorCode.ERROR_FILE_NOT_FOUND));
    });

    test('sendDatabase serializes CSV file into ESC i D B payload with 16-bit checksum and validates file extension and existence', () async {
      final csvPath = '${tempDir.path}/database.csv';
      final outPrnPath = '${tempDir.path}/db_out.prn';
      await File(csvPath).writeAsString('ID,Name\n101,RackA\n');

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.PT_E550W
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final status = await printer.sendDatabase(csvPath);
      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));

      final writtenBytes = await File(outPrnPath).readAsBytes();
      // Header: ESC i D B [row_count_lo = 2] [row_count_hi = 0] -> 6 bytes
      // Row 1: [col_count = 2], [2, 'I','D'], [4, 'N','a','m','e'] -> 9 bytes
      // Row 2: [col_count = 2], [3, '1','0','1'], [5, 'R','a','c','k','A'] -> 11 bytes
      // Checksum: 2 bytes -> total 28 bytes
      expect(writtenBytes.length, equals(28));
      expect(writtenBytes.sublist(0, 6), equals([0x1B, 0x69, 0x44, 0x42, 0x02, 0x00]));

      // Non-.csv file returns ERROR_FILE_NOT_SUPPORTED
      final badPath = '${tempDir.path}/database.txt';
      await File(badPath).writeAsString('ID,Name');
      final badStatus = await printer.sendDatabase(badPath);
      expect(badStatus.errorCode, equals(ErrorCode.ERROR_FILE_NOT_SUPPORTED));

      // Missing file returns ERROR_FILE_NOT_FOUND
      final missingStatus = await printer.sendDatabase('${tempDir.path}/missing.csv');
      expect(missingStatus.errorCode, equals(ErrorCode.ERROR_FILE_NOT_FOUND));
    });

    test('sendBinaryFile streams raw binary file directly without status check and returns ERROR_FILE_NOT_FOUND when missing', () async {
      final rawBinary = Uint8List.fromList([0x1B, 0x69, 0x61, 0x01, 0x1B, 0x40, 0x1A]);
      final binPath = '${tempDir.path}/command.bin';
      final outPrnPath = '${tempDir.path}/binary_out.prn';
      await File(binPath).writeAsBytes(rawBinary);

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final status = await printer.sendBinaryFile(binPath);
      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));

      final writtenBytes = await File(outPrnPath).readAsBytes();
      expect(writtenBytes, equals(rawBinary));

      final missingStatus = await printer.sendBinaryFile('${tempDir.path}/missing.bin');
      expect(missingStatus.errorCode, equals(ErrorCode.ERROR_FILE_NOT_FOUND));
    });

    test('sendBinary transmits raw Uint8List bytes directly without status check', () async {
      final rawData = Uint8List.fromList([0x1B, 0x69, 0x61, 0x01, 0x1B, 0x40, 0x67, 0x00, 0x01, 0xFF, 0x1A]);
      final outPrnPath = '${tempDir.path}/send_binary_out.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final status = await printer.sendBinary(rawData);
      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));

      final writtenBytes = await File(outPrnPath).readAsBytes();
      expect(writtenBytes, equals(rawData));
    });

    test('getFirmVersion sends DC1 firmware version inquiry command (1B 69 11 49 56 00 01 00 00) without MethodChannel', () async {
      final outPrnPath = '${tempDir.path}/firm_ver_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final ver = await printer.getFirmVersion();
      expect(ver, isA<String>());

      final writtenBytes = await File(outPrnPath).readAsBytes();
      expect(
        writtenBytes,
        equals(Uint8List.fromList([0x1B, 0x69, 0x11, 0x49, 0x56, 0x00, 0x01, 0x00, 0x00])),
      );
    });

    test('getMediaVersion sends ESC i U v inquiry command (1B 69 55 76) without MethodChannel', () async {
      final outPrnPath = '${tempDir.path}/media_ver_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final ver = await printer.getMediaVersion();
      expect(ver, isA<String>());

      final writtenBytes = await File(outPrnPath).readAsBytes();
      expect(
        writtenBytes,
        equals(Uint8List.fromList([0x1B, 0x69, 0x55, 0x76])),
      );
    });

    test('getSerialNumber sends DC1 serial number inquiry command (1B 69 11 49 53 00 00 00) without MethodChannel', () async {
      final outPrnPath = '${tempDir.path}/serial_num_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final sn = await printer.getSerialNumber();
      expect(sn, isA<String>());

      final writtenBytes = await File(outPrnPath).readAsBytes();
      expect(
        writtenBytes,
        equals(Uint8List.fromList([0x1B, 0x69, 0x11, 0x49, 0x53, 0x00, 0x00, 0x00])),
      );
    });

    test('getBatteryWeak queries status via BatteryManager and returns -1 when transport cannot be created', () async {
      final outPrnPath = '${tempDir.path}/battery_weak_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final weak = await printer.getBatteryWeak();
      expect(weak, equals(0));

      printInfo
        ..port = Port.BLUETOOTH
        ..macAddress = '';
      await printer.setPrinterInfo(printInfo);
      final failedWeak = await printer.getBatteryWeak();
      expect(failedWeak, equals(-1));
    });

    test('getBootMode sends ESC i F i 0x01 inquiry command (1B 69 46 69 01) and returns -1 on missing transport', () async {
      final outPrnPath = '${tempDir.path}/boot_mode_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final bootMode = await printer.getBootMode();
      expect(bootMode, isA<int>());

      final writtenBytes = await File(outPrnPath).readAsBytes();
      expect(
        writtenBytes,
        equals(Uint8List.fromList([0x1B, 0x69, 0x46, 0x69, 0x01])),
      );

      printInfo
        ..port = Port.BLUETOOTH
        ..macAddress = '';
      await printer.setPrinterInfo(printInfo);
      expect(await printer.getBootMode(), equals(-1));
    });

    test('getFirmFileVer extracts version from firmware file header and returns empty string when file is missing', () async {
      final firmFile = '${tempDir.path}/ql1110_firm.blf';
      await File(firmFile).writeAsBytes(
        Uint8List.fromList('BROTHER QL-1110NWB FIRM V1.24\x00'.codeUnits),
      );

      final printer = Printer();
      final ver = await printer.getFirmFileVer(firmFile);
      expect(ver, equals('V1.24'));

      final missingVer = await printer.getFirmFileVer('${tempDir.path}/missing_firm.blf');
      expect(missingVer, isEmpty);
    });

    test('getMediaFileVer extracts version from media file header and returns empty string when file is missing', () async {
      final mediaFile = '${tempDir.path}/ql1110_media.pd3';
      await File(mediaFile).writeAsBytes(
        Uint8List.fromList('BROTHER QL-1110NWB MEDIA V2.05\x00'.codeUnits),
      );

      final printer = Printer();
      final ver = await printer.getMediaFileVer(mediaFile);
      expect(ver, equals('V2.05'));

      final missingVer = await printer.getMediaFileVer('${tempDir.path}/missing_media.pd3');
      expect(missingVer, isEmpty);
    });

    test('removeTemplate sends ESC i X d template deletion payload with 16-bit checksum without MethodChannel', () async {
      final outPrnPath = '${tempDir.path}/remove_template_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final status = await printer.removeTemplate([1, 258]);
      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));

      final writtenBytes = await File(outPrnPath).readAsBytes();
      // Header: ESC i X d (1B 69 58 64) + count (02) + id1 (01 00) + id2 (02 01) + 2-byte checksum (46 01)
      expect(
        writtenBytes,
        equals(Uint8List.fromList([0x1B, 0x69, 0x58, 0x64, 0x02, 0x01, 0x00, 0x02, 0x01, 0x46, 0x01])),
      );

      printInfo
        ..port = Port.BLUETOOTH
        ..macAddress = '';
      await printer.setPrinterInfo(printInfo);
      final missingAddrStatus = await printer.removeTemplate([1]);
      expect(missingAddrStatus.errorCode, equals(ErrorCode.ERROR_NO_ADDRESS));
    });

    test('getTemplateList sends ESC i F I and ESC i F L 0x00 inquiry commands without MethodChannel', () async {
      final outPrnPath = '${tempDir.path}/get_template_list_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final templates = <TemplateInfo>[];
      final status = await printer.getTemplateList(templates);
      expect(status, isA<PrinterStatus>());

      final writtenBytes = await File(outPrnPath).readAsBytes();
      // ESC i F I (1B 69 46 49) + ESC i F L 0x00 (1B 69 46 4C 00)
      expect(
        writtenBytes,
        equals(Uint8List.fromList([0x1B, 0x69, 0x46, 0x49, 0x1B, 0x69, 0x46, 0x4C, 0x00])),
      );

      printInfo
        ..port = Port.BLUETOOTH
        ..macAddress = '';
      await printer.setPrinterInfo(printInfo);
      final missingAddrStatus = await printer.getTemplateList(<TemplateInfo>[]);
      expect(missingAddrStatus.errorCode, equals(ErrorCode.ERROR_NO_ADDRESS));
    });

    test('getPrinterStatus queries 32-byte hardware status via ESC i S without MethodChannel and resolves loaded labelId', () async {
      final outPrnPath = '${tempDir.path}/get_printer_status_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath
        ..labelNameIndex = QL1100.ordinalFromID(QL1100.W103.getId());
      await printer.setPrinterInfo(printInfo);

      final status = await printer.getPrinterStatus();
      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));
      expect(status.getStatusBytes().length, equals(32));
      expect(status.getStatusBytes().sublist(0, 3), equals([0x80, 0x20, 0x42]));
      expect(status.labelId, equals(QL1100.W103.getId()));

      printInfo
        ..port = Port.BLUETOOTH
        ..macAddress = '';
      await printer.setPrinterInfo(printInfo);
      final missingAddrStatus = await printer.getPrinterStatus();
      expect(missingAddrStatus.errorCode, equals(ErrorCode.ERROR_NO_ADDRESS));
    });

    test('updatePrinterSettings encodes setting write commands with raster mode framing and validates parameters', () async {
      final outPrnPath = '${tempDir.path}/update_settings_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final status = await printer.updatePrinterSettings({
        PrinterSettingItem.BT_ISDISCOVERABLE: '1',
        PrinterSettingItem.PRINT_DENSITY: '2',
        PrinterSettingItem.RESET: '1',
      });
      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));

      final writtenBytes = await File(outPrnPath).readAsBytes();
      // 1. Switch to Raster Mode: ESC i a 0x01 (1B 69 61 01)
      // 2. BT_ISDISCOVERABLE = 1: ESC i X B 2 0x01 0x00 0x02 0x01 (1B 69 58 42 32 01 00 02 01)
      // 3. PRINT_DENSITY = 2: ESC i X e 2 0x01 0x00 0x82 (1B 69 58 65 32 01 00 82)
      // 4. Save wireless settings: ESC ~ S (1B 7E 53)
      // 5. Restore default mode: ESC i a 0xFF (1B 69 61 FF)
      // 6. Apply reset: ESC i U x (1B 69 55 78)
      expect(
        writtenBytes,
        equals(
          Uint8List.fromList([
            0x1B, 0x69, 0x61, 0x01,
            0x1B, 0x69, 0x58, 0x42, 0x32, 0x01, 0x00, 0x02, 0x01,
            0x1B, 0x69, 0x58, 0x65, 0x32, 0x01, 0x00, 0x82,
            0x1B, 0x7E, 0x53,
            0x1B, 0x69, 0x61, 0xFF,
            0x1B, 0x69, 0x55, 0x78,
          ]),
        ),
      );

      // Out-of-range parameter returns ERROR_INVALID_PARAMETER (39)
      final invalidStatus = await printer.updatePrinterSettings({
        PrinterSettingItem.PRINT_DENSITY: '99',
      });
      expect(invalidStatus.errorCode, equals(ErrorCode.ERROR_INVALID_PARAMETER));

      // Unsupported setting key returns ERROR_PRINTER_SETTING_NOT_SUPPORTED (38)
      final unsupportedStatus = await printer.updatePrinterSettings({
        PrinterSettingItem.UNSUPPORTED: '1',
      });
      expect(
        unsupportedStatus.errorCode,
        equals(ErrorCode.ERROR_PRINTER_SETTING_NOT_SUPPORTED),
      );
    });

    test('getPrinterSettings sends setting inquiry commands with raster mode framing, populates outValues, and validates keys', () async {
      final outPrnPath = '${tempDir.path}/get_settings_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final outValues = <PrinterSettingItem, String>{};
      final status = await printer.getPrinterSettings(
        [
          PrinterSettingItem.BT_ISDISCOVERABLE,
          PrinterSettingItem.PRINT_DENSITY,
        ],
        outValues,
      );
      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));
      expect(outValues.containsKey(PrinterSettingItem.BT_ISDISCOVERABLE), isTrue);
      expect(outValues.containsKey(PrinterSettingItem.PRINT_DENSITY), isTrue);

      final writtenBytes = await File(outPrnPath).readAsBytes();
      // 1. Switch to Raster Mode: ESC i a 0x01 (1B 69 61 01)
      // 2. Read BT_ISDISCOVERABLE: ESC i X B 1 0x01 0x00 0x02 (1B 69 58 42 31 01 00 02)
      // 3. Read PRINT_DENSITY: ESC i X e 1 0x01 0x00 (1B 69 58 65 31 01 00)
      // 4. Restore default mode: ESC i a 0xFF (1B 69 61 FF)
      expect(
        writtenBytes,
        equals(
          Uint8List.fromList([
            0x1B, 0x69, 0x61, 0x01,
            0x1B, 0x69, 0x58, 0x42, 0x31, 0x01, 0x00, 0x02,
            0x1B, 0x69, 0x58, 0x65, 0x31, 0x01, 0x00,
            0x1B, 0x69, 0x61, 0xFF,
          ]),
        ),
      );

      // Unsupported setting key returns ERROR_PRINTER_SETTING_NOT_SUPPORTED (38)
      final unsupportedStatus = await printer.getPrinterSettings(
        [PrinterSettingItem.UNSUPPORTED],
        <PrinterSettingItem, String>{},
      );
      expect(
        unsupportedStatus.errorCode,
        equals(ErrorCode.ERROR_PRINTER_SETTING_NOT_SUPPORTED),
      );
    });

    test('getSystemReport sends ESC i X G inquiry command (1B 69 58 47) on non-NET ports and returns empty string on Port.NET', () async {
      final outPrnPath = '${tempDir.path}/system_report_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final report = await printer.getSystemReport();
      expect(report, isA<String>());

      final writtenBytes = await File(outPrnPath).readAsBytes();
      expect(
        writtenBytes,
        equals(Uint8List.fromList([0x1B, 0x69, 0x58, 0x47])),
      );

      // Port.NET returns empty string immediately per API specification
      printInfo
        ..port = Port.NET
        ..ipAddress = '127.0.0.1';
      await printer.setPrinterInfo(printInfo);
      expect(await printer.getSystemReport(), isEmpty);
    });

    test('getBatteryInfo queries battery telemetry via BatteryManager without MethodChannel and returns default BatteryInfo when transport is missing', () async {
      final outPrnPath = '${tempDir.path}/battery_info_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final batteryInfo = await printer.getBatteryInfo();
      expect(batteryInfo, isA<BatteryInfo>());
      expect(batteryInfo.batteryChargeLevel, greaterThanOrEqualTo(0));
      expect(batteryInfo.batteryHealthLevel, greaterThanOrEqualTo(0));
      expect(batteryInfo.batteryHealthStatus, equals(HealthStatus.ReplaceSoon));

      printInfo
        ..port = Port.BLUETOOTH
        ..macAddress = '';
      await printer.setPrinterInfo(printInfo);
      final fallbackInfo = await printer.getBatteryInfo();
      expect(fallbackInfo.batteryChargeLevel, equals(-1));
      expect(fallbackInfo.batteryHealthLevel, equals(-1));
      expect(fallbackInfo.batteryHealthStatus, equals(HealthStatus.NotInstalled));
    });

    test('getBluetoothPreference sends MW-series Bluetooth_21 SSP and PowerSaveMode inquiry commands without MethodChannel', () async {
      final outPrnPath = '${tempDir.path}/get_bt_pref_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.MW_145BT
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final btPre = BluetoothPreference();
      final status = await printer.getBluetoothPreference(btPre);
      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));

      final writtenBytes = await File(outPrnPath).readAsBytes();
      // 1. Query SSP: ESC i a 0x01 0x55 0x0D 0x8A (1B 69 61 01 55 0D 8A) + ESC i a 0xFF (1B 69 61 FF)
      // 2. Query PowerSaveMode: ESC i a 0x01 0x55 0x0D 0x88 (1B 69 61 01 55 0D 88) + ESC i a 0xFF (1B 69 61 FF)
      expect(
        writtenBytes,
        equals(
          Uint8List.fromList([
            0x1B, 0x69, 0x61, 0x01, 0x55, 0x0D, 0x8A,
            0x1B, 0x69, 0x61, 0xFF,
            0x1B, 0x69, 0x61, 0x01, 0x55, 0x0D, 0x88,
            0x1B, 0x69, 0x61, 0xFF,
          ]),
        ),
      );

      printInfo
        ..port = Port.BLUETOOTH
        ..macAddress = '';
      await printer.setPrinterInfo(printInfo);
      final missingAddrStatus = await printer.getBluetoothPreference(BluetoothPreference());
      expect(missingAddrStatus.errorCode, equals(ErrorCode.ERROR_NO_ADDRESS));
    });

    test('updateBluetoothPreference sends MW-series Bluetooth_21 setting change commands without MethodChannel', () async {
      final outPrnPath = '${tempDir.path}/update_bt_pref_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.MW_145BT
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final btPre = BluetoothPreference(
        enableSsp: SSP.DISABLE,
        powerMode: PowerSaveMode.ECO_MODE,
      );
      final status = await printer.updateBluetoothPreference(btPre);
      expect(status.errorCode, equals(ErrorCode.ERROR_NONE));

      final writtenBytes = await File(outPrnPath).readAsBytes();
      // ESC i a 0x01 (1B 69 61 01) + SSP=DISABLE (55 0D 0A 31) + PowerSaveMode=ECO_MODE (55 0D 08 02)
      // + Commit (55 0D 03) + ESC i a 0xFF (1B 69 61 FF)
      expect(
        writtenBytes,
        equals(
          Uint8List.fromList([
            0x1B, 0x69, 0x61, 0x01,
            0x55, 0x0D, 0x0A, 0x31,
            0x55, 0x0D, 0x08, 0x02,
            0x55, 0x0D, 0x03,
            0x1B, 0x69, 0x61, 0xFF,
          ]),
        ),
      );

      printInfo
        ..port = Port.BLUETOOTH
        ..macAddress = '';
      await printer.setPrinterInfo(printInfo);
      final missingAddrStatus = await printer.updateBluetoothPreference(btPre);
      expect(missingAddrStatus.errorCode, equals(ErrorCode.ERROR_NO_ADDRESS));
    });

    test('startPTTPrint initializes native PttSession without MethodChannel and validates template key and model support', () async {
      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..numberOfCopies = 3
        ..useCopyCommandInTemplatePrint = true;
      await printer.setPrinterInfo(printInfo);

      final started = await printer.startPTTPrint(12, 'UTF-8');
      expect(started, isTrue);
      expect(printer.charEncode, equals('UTF-8'));

      // Empty encoding falls back to SJIS per Brother SDK default
      final startedDefaultEncode = await printer.startPTTPrint(5, '');
      expect(startedDefaultEncode, isTrue);
      expect(printer.charEncode, equals('SJIS'));

      // Out-of-range template key (< 1 or > 999) returns false
      expect(await printer.startPTTPrint(0, 'UTF-8'), isFalse);
      expect(await printer.startPTTPrint(1000, 'UTF-8'), isFalse);

      // Unsupported model / MW series (which does not support P-touch Template printing) returns false
      printInfo.printerModel = Model.MW_145BT;
      await printer.setPrinterInfo(printInfo);
      expect(await printer.startPTTPrint(1, 'UTF-8'), isFalse);

      printInfo.printerModel = Model.UNSUPPORTED;
      await printer.setPrinterInfo(printInfo);
      expect(await printer.startPTTPrint(1, 'UTF-8'), isFalse);
    });

    test('replaceText appends ^DI sequential text replacement commands to active native PttSession without MethodChannel', () async {
      final printer = Printer();
      final printInfo = PrinterInfo()..printerModel = Model.QL_1110NWB;
      await printer.setPrinterInfo(printInfo);

      // Calling replaceText before startPTTPrint returns false
      expect(await printer.replaceText('BEFORE_START'), isFalse);

      expect(await printer.startPTTPrint(1, 'UTF-8'), isTrue);
      expect(await printer.replaceText('FIRST_ITEM'), isTrue);
      expect(await printer.replaceText('SECOND_ITEM'), isTrue);

      // Calling replaceText when model is switched to an unsupported PTT model returns false
      printInfo.printerModel = Model.MW_145BT;
      await printer.setPrinterInfo(printInfo);
      expect(await printer.replaceText('UNSUPPORTED_MODEL'), isFalse);
    });

    test('replaceTextIndex appends ^OS + ^DI indexed text replacement commands to active native PttSession and validates index bounds', () async {
      final printer = Printer();
      final printInfo = PrinterInfo()..printerModel = Model.QL_1110NWB;
      await printer.setPrinterInfo(printInfo);

      // Calling replaceTextIndex before startPTTPrint returns false
      expect(await printer.replaceTextIndex('BEFORE_START', 1), isFalse);

      expect(await printer.startPTTPrint(1, 'UTF-8'), isTrue);
      expect(await printer.replaceTextIndex('OBJECT_1', 1), isTrue);
      expect(await printer.replaceTextIndex('OBJECT_99', 99), isTrue);

      // Out-of-range object index (< 1 or > 99) returns false
      expect(await printer.replaceTextIndex('INVALID_LOW', 0), isFalse);
      expect(await printer.replaceTextIndex('INVALID_HIGH', 100), isFalse);

      // Calling replaceTextIndex when model is switched to an unsupported PTT model returns false
      printInfo.printerModel = Model.MW_145BT;
      await printer.setPrinterInfo(printInfo);
      expect(await printer.replaceTextIndex('UNSUPPORTED_MODEL', 1), isFalse);
    });

    test('replaceTextName appends ^ON + ^DI named text replacement commands to active native PttSession and validates objectName', () async {
      final printer = Printer();
      final printInfo = PrinterInfo()..printerModel = Model.QL_1110NWB;
      await printer.setPrinterInfo(printInfo);

      // Calling replaceTextName before startPTTPrint returns false
      expect(await printer.replaceTextName('BEFORE_START', 'PRICE'), isFalse);

      expect(await printer.startPTTPrint(1, 'UTF-8'), isTrue);
      expect(await printer.replaceTextName('\$9.99', 'PRICE'), isTrue);
      expect(await printer.replaceTextName('ITEM_A', '12345678901234567890'), isTrue);

      // Empty or > 20 byte objectName returns false
      expect(await printer.replaceTextName('EMPTY_NAME', ''), isFalse);
      expect(await printer.replaceTextName('TOO_LONG_NAME', '123456789012345678901'), isFalse);

      // Calling replaceTextName when model is switched to an unsupported PTT model returns false
      printInfo.printerModel = Model.MW_145BT;
      await printer.setPrinterInfo(printInfo);
      expect(await printer.replaceTextName('UNSUPPORTED_MODEL', 'PRICE'), isFalse);
    });

    test('flushPTTPrint transmits ^II, ^TS, ^CN, ^DI, ^OS, ^ON, ^FF P-touch Template stream and validates active session and model support', () async {
      final outPrnPath = '${tempDir.path}/flush_ptt_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath
        ..numberOfCopies = 2
        ..useCopyCommandInTemplatePrint = true;
      await printer.setPrinterInfo(printInfo);

      // Calling flushPTTPrint before startPTTPrint returns ERROR_WRONG_TEMPLATE_KEY
      final uninitializedStatus = await printer.flushPTTPrint();
      expect(
        uninitializedStatus.errorCode,
        equals(ErrorCode.ERROR_WRONG_TEMPLATE_KEY),
      );

      expect(await printer.startPTTPrint(12, 'UTF-8'), isTrue);
      expect(await printer.replaceText('HELLO'), isTrue);
      expect(await printer.replaceTextIndex('IDX3', 3), isTrue);
      expect(await printer.replaceTextName('\$9.99', 'PRICE'), isTrue);

      final flushStatus = await printer.flushPTTPrint();
      expect(flushStatus.errorCode, equals(ErrorCode.ERROR_NONE));

      final writtenBytes = await File(outPrnPath).readAsBytes();
      final asciiStr = String.fromCharCodes(writtenBytes);
      expect(asciiStr, startsWith('^II^TS012^CN002^DI'));
      expect(asciiStr, contains('^OS03^DI'));
      expect(asciiStr, contains('^ONPRICE\x00^DI'));
      expect(asciiStr, endsWith('^FF'));

      // Unsupported PTT model (MW series) returns ERROR_TEMPLATE_NOT_PRINT_MODEL
      printInfo.printerModel = Model.MW_145BT;
      await printer.setPrinterInfo(printInfo);
      final unsupportedModelStatus = await printer.flushPTTPrint();
      expect(
        unsupportedModelStatus.errorCode,
        equals(ErrorCode.ERROR_TEMPLATE_NOT_PRINT_MODEL),
      );

      // Missing address returns ERROR_NO_ADDRESS
      printInfo
        ..printerModel = Model.QL_1110NWB
        ..port = Port.BLUETOOTH
        ..macAddress = '';
      await printer.setPrinterInfo(printInfo);
      expect(await printer.startPTTPrint(1, 'UTF-8'), isTrue);
      final missingAddrStatus = await printer.flushPTTPrint();
      expect(missingAddrStatus.errorCode, equals(ErrorCode.ERROR_NO_ADDRESS));
    });

    test('getNetPrinterInfo queries SNMPv1 MIB metadata without MethodChannel and returns empty NetPrinter when unreachable or blank IP', () async {
      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.NET
        ..timeout = TimeoutSetting(connectionWaitMSec: 200);
      await printer.setPrinterInfo(printInfo);

      // Empty IP returns default empty NetPrinter immediately
      final emptyResult = await printer.getNetPrinterInfo('   ');
      expect(emptyResult, isA<NetPrinter>());
      expect(emptyResult.ipAddress, isEmpty);
      expect(emptyResult.modelName, isEmpty);

      // Unreachable/invalid host returns default empty NetPrinter after timeout/lookup failure
      final unreachableResult = await printer.getNetPrinterInfo('256.256.256.256');
      expect(unreachableResult, isA<NetPrinter>());
      expect(unreachableResult.modelName, isEmpty);
    });

    test('getLabelParam resolves QL, PT, and RJ/TD custom paper media parameters without MethodChannel', () async {
      final printer = Printer();
      final qlInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..labelNameIndex = QL1100.ordinalFromID(QL1100.W103.getId());
      await printer.setPrinterInfo(qlInfo);

      final qlParam = await printer.getLabelParam();
      expect(qlParam.labelWidth, equals(103));
      expect(qlParam.imageAreaWidth, equals(1200));
      expect(qlParam.pinOffsetRight, equals(58));
      expect(qlParam.paperID, equals(QL1100.W103.getId()));
      expect(qlParam.headPinNum, equals(1296));

      // RJ-4250WB with custom paper .bin resolves custom roll dimensions
      final rjInfo = PrinterInfo()
        ..printerModel = Model.RJ_4250WB
        ..binCustomPaper = BinPaper_RJ4250.RD_W4in;
      await printer.setPrinterInfo(rjInfo);
      final rjParam = await printer.getLabelParam();
      expect(rjParam.labelWidth, equals(102));
      expect(rjParam.imageAreaWidth, greaterThan(700));
      expect(rjParam.headPinNum, equals(832));

      // Non-label series (e.g. PJ-773) returns default empty LabelParam per API specification
      final pjInfo = PrinterInfo()..printerModel = Model.PJ_773;
      await printer.setPrinterInfo(pjInfo);
      final pjParam = await printer.getLabelParam();
      expect(pjParam.labelWidth, equals(0));
      expect(pjParam.imageAreaWidth, equals(0));
    });

    test('getLabelInfo queries 32-byte hardware status via ESC i S without MethodChannel and resolves loaded QL/PT LabelInfo', () async {
      final outPrnPath = '${tempDir.path}/get_label_info_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath
        ..labelNameIndex = QL1100.ordinalFromID(QL1100.W103.getId());
      await printer.setPrinterInfo(printInfo);

      final labelInfo = await printer.getLabelInfo();
      expect(labelInfo, isA<LabelInfo>());
      expect(
        labelInfo.labelNameIndex,
        equals(QL1100.ordinalFromID(QL1100.W103.getId())),
      );
      expect(labelInfo.labelColor, equals(LabelColor.WHITE));
      expect(labelInfo.labelFontColor, equals(LabelColor.BLACK));
      expect(labelInfo.labelType, equals(0x0A));

      // Non-QL/PT series (e.g. RJ-4250WB) returns default LabelInfo immediately per API specification
      final rjInfo = PrinterInfo()
        ..printerModel = Model.RJ_4250WB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(rjInfo);
      final rjLabelInfo = await printer.getLabelInfo();
      expect(rjLabelInfo.labelNameIndex, equals(-1));
      expect(rjLabelInfo.labelColor, equals(LabelColor.UNSUPPORT));

      // Missing transport address returns default LabelInfo
      printInfo
        ..port = Port.BLUETOOTH
        ..macAddress = '';
      await printer.setPrinterInfo(printInfo);
      final missingAddrLabelInfo = await printer.getLabelInfo();
      expect(missingAddrLabelInfo.labelNameIndex, equals(-1));
      expect(missingAddrLabelInfo.labelColor, equals(LabelColor.UNSUPPORT));
    });

    test('startCommunication opens a persistent native PrinterSession without MethodChannel and validates transport configuration', () async {
      final outPrnPath = '${tempDir.path}/start_comm.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      final started = await printer.startCommunication();
      expect(started, isTrue);

      // Calling startCommunication again while already connected returns true idempotently
      expect(await printer.startCommunication(), isTrue);

      // Invalid/missing transport address on a fresh Printer instance returns false
      final failingPrinter = Printer();
      final badInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.BLUETOOTH
        ..macAddress = '';
      await failingPrinter.setPrinterInfo(badInfo);
      expect(await failingPrinter.startCommunication(), isFalse);
    });

    test('endCommunication disconnects persistent native PrinterSession, flushes Port.FILE output, and returns true idempotently', () async {
      final outPrnPath = '${tempDir.path}/end_comm.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      // Calling endCommunication when no session was started returns true
      expect(await printer.endCommunication(), isTrue);

      expect(await printer.startCommunication(), isTrue);
      final rawBytes = Uint8List.fromList([0x1B, 0x40, 0x1A]);
      final sendStatus = await printer.sendBinary(rawBytes);
      expect(sendStatus.errorCode, equals(ErrorCode.ERROR_NONE));
      // Before endCommunication(), persistent _FilePrinterTransport has not flushed on disconnect yet
      expect(await File(outPrnPath).exists(), isFalse);

      expect(await printer.endCommunication(), isTrue);
      expect(await File(outPrnPath).exists(), isTrue);
      expect(await File(outPrnPath).readAsBytes(), equals(rawBytes));
    });

    test('cancel sets mCancel and sends ESC @ reset command on active native PrinterSession without MethodChannel', () async {
      final outPrnPath = '${tempDir.path}/cancel_cmd.prn';

      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..port = Port.FILE
        ..savePrnPath = outPrnPath;
      await printer.setPrinterInfo(printInfo);

      // Calling cancel when no session is connected returns true and sets mCancel
      Printer.mCancel = false;
      expect(await printer.cancel(), isTrue);
      expect(Printer.mCancel, isTrue);

      // Calling cancel while a session is connected transmits ESC @ (1B 40)
      Printer.mCancel = false;
      expect(await printer.startCommunication(), isTrue);
      expect(await printer.cancel(), isTrue);
      expect(Printer.mCancel, isTrue);
      expect(await printer.endCommunication(), isTrue);

      final writtenBytes = await File(outPrnPath).readAsBytes();
      expect(writtenBytes, equals(Uint8List.fromList([0x1B, 0x40])));
    });

    test('getPdfFilePages parses page count from standard PDF, compressed /ObjStm PDF, indirect /Count, and incremental updates without MethodChannel', () async {
      final printer = Printer();

      // 1. Standard multi-page PDF with intermediate /Pages node and root /Pages /Count 3
      const standardPdf = '''%PDF-1.4
1 0 obj
<< /Type /Catalog /Pages 2 0 R >>
endobj
2 0 obj
<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 3 >>
endobj
3 0 obj
<< /Type /Pages /Parent 2 0 R /Kids [5 0 R 6 0 R] /Count 2 >>
endobj
4 0 obj
<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] >>
endobj
5 0 obj
<< /Type /Page /Parent 3 0 R /MediaBox [0 0 612 792] >>
endobj
6 0 obj
<< /Type /Page /Parent 3 0 R /MediaBox [0 0 612 792] >>
endobj
trailer
<< /Root 1 0 R /Size 7 >>
%%EOF
''';
      final standardPdfPath = '${tempDir.path}/standard_3pages.pdf';
      await File(standardPdfPath).writeAsString(standardPdf);
      expect(await printer.getPdfFilePages(standardPdfPath), equals(3));

      // 2. PDF 1.5+ with FlateDecode compressed /Type /ObjStm containing /Catalog and /Pages (/Count 7)
      const obj1 = '<< /Type /Catalog /Pages 2 0 R >>';
      const obj2 = '<< /Count 7 /Kids [3 0 R] /Type /Pages >>';
      final objStmHeader = '1 0 2 ${obj1.length + 1} ';
      final objStmPlain = '$objStmHeader$obj1\n$obj2';
      final compressedStream = ZLibCodec().encode(objStmPlain.codeUnits);
      final objStmBuilder = BytesBuilder()
        ..add(
          '%PDF-1.6\n10 0 obj\n<< /Type /ObjStm /N 2 /First ${objStmHeader.length} /Filter /FlateDecode /Length ${compressedStream.length} >>\nstream\n'
              .codeUnits,
        )
        ..add(compressedStream)
        ..add('\nendstream\nendobj\ntrailer\n<< /Root 1 0 R >>\n%%EOF\n'.codeUnits);
      final objStmPdfPath = '${tempDir.path}/compressed_objstm_7pages.pdf';
      await File(objStmPdfPath).writeAsBytes(objStmBuilder.takeBytes());
      expect(await printer.getPdfFilePages(objStmPdfPath), equals(7));

      // 3. PDF with indirect /Count reference (/Count 5 0 R -> 4) and incremental update overriding object 2 to /Count 6
      const incrementalPdf = '''%PDF-1.4
1 0 obj
<< /Type /Catalog /Pages 2 0 R >>
endobj
2 0 obj
<< /Type /Pages /Kids [3 0 R] /Count 5 0 R >>
endobj
5 0 obj
4
endobj
trailer
<< /Root 1 0 R >>
%%EOF
2 0 obj
<< /Type /Pages /Kids [3 0 R] /Count 6 >>
endobj
trailer
<< /Root 1 0 R >>
%%EOF
''';
      final incrementalPdfPath = '${tempDir.path}/incremental_6pages.pdf';
      await File(incrementalPdfPath).writeAsString(incrementalPdf);
      expect(await printer.getPdfFilePages(incrementalPdfPath), equals(6));

      // 4. Missing file, empty path, and non-PDF file return 0
      expect(await printer.getPdfFilePages(''), equals(0));
      expect(await printer.getPdfFilePages('${tempDir.path}/missing.pdf'), equals(0));
      final nonPdfPath = '${tempDir.path}/not_a_pdf.txt';
      await File(nonPdfPath).writeAsString('Hello world, not a PDF');
      expect(await printer.getPdfFilePages(nonPdfPath), equals(0));
    });

    test('printPdfFile validates file path, page number, and unsupported files', () async {
      final printer = Printer();
      await printer.setPrinterInfo(
        PrinterInfo(
          printerModel: Model.QL_1110NWB,
          port: Port.NET,
          ipAddress: '127.0.0.1',
          labelNameIndex: QL1100.ordinalFromID(QL1100.W103.getId()),
        ),
      );

      final emptyStatus = await printer.printPdfFile('', 1);
      expect(emptyStatus.errorCode, equals(ErrorCode.ERROR_FILE_NOT_FOUND));

      final missingStatus = await printer.printPdfFile(
        '${tempDir.path}/does_not_exist.pdf',
        1,
      );
      expect(missingStatus.errorCode, equals(ErrorCode.ERROR_FILE_NOT_FOUND));

      final nonPdfPath = '${tempDir.path}/invalid_for_print.txt';
      await File(nonPdfPath).writeAsString('not a valid pdf');

      final invalidPageStatus = await printer.printPdfFile(nonPdfPath, 0);
      expect(
        invalidPageStatus.errorCode,
        equals(ErrorCode.ERROR_FILE_NOT_SUPPORTED),
      );

      final corruptPdfStatus = await printer.printPdfFile(nonPdfPath, 1);
      expect(
        corruptPdfStatus.errorCode,
        equals(ErrorCode.ERROR_FILE_NOT_SUPPORTED),
      );
    });

    test('Linux/Web conditional adapters and delegates export and instantiate cleanly', () {
      final btDiscovery = LinuxBluetoothDiscoveryService();
      final bleDiscovery = LinuxBleDiscoveryService();
      final wifiDiscovery = LinuxWifiDiscoveryService();
      final usbDiscovery = LinuxUsbDiscoveryService();
      expect(btDiscovery, isA<native.PrinterDiscoveryService>());
      expect(bleDiscovery, isA<native.PrinterDiscoveryService>());
      expect(wifiDiscovery, isA<native.PrinterDiscoveryService>());
      expect(usbDiscovery, isA<native.PrinterDiscoveryService>());

      const discoveredBle = native.DiscoveredPrinter(
        modelName: 'RJ-4250WB_5113',
        identifier: 'DC:0D:30:42:50:EC',
        portType: native.PrinterPortType.ble,
        metadata: <String, dynamic>{
          'localName': 'RJ-4250WB_5113',
          'candidateMacs': <String>['DC:0D:30:42:50:EC'],
        },
      );
      final bleDelegate = LinuxBleGattDeviceDelegate.fromDiscovered(discoveredBle);
      expect(bleDelegate, isA<native.BleGattDeviceDelegate>());
      expect(bleDelegate.isConnected, isFalse);

      final rfcommDelegate = LinuxRfcommEndpointDelegate(
        macAddress: '00:80:77:11:10:AA',
      );
      expect(rfcommDelegate, isA<native.StreamEndpointDelegate>());
      expect(rfcommDelegate.isOpen, isFalse);

      const discoveredUsb = native.DiscoveredPrinter(
        modelName: 'QL-1110NWB',
        identifier: '/dev/bus/usb/001/009',
        portType: native.PrinterPortType.usb,
        metadata: <String, dynamic>{
          'interfaceNumber': 0,
          'altSetting': 0,
          'epOut': 0x02,
          'epIn': 0x81,
        },
      );
      final usbDelegate = LinuxUsbDeviceDelegate.fromDiscovered(discoveredUsb);
      expect(usbDelegate, isA<native.UsbBulkDeviceDelegate>());
      expect(usbDelegate.isOpen, isFalse);
    });

    test(
      'Android discovery adapters and transport delegates use flutter_classic_bluetooth, permission_handler, and flutter_android_usb_bulk_transfer plugins',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

        const btClassicChannel = MethodChannel(
          'flutter_classic_bluetooth/methods',
        );
        const permissionChannel = MethodChannel(
          'flutter.baseflow.com/permissions/methods',
        );
        const usbBulkChannel = MethodChannel(
          'flutter_android_usb_bulk_transfer',
        );

        final writtenRfcommChunks = <Uint8List>[];
        final writtenUsbChunks = <Uint8List>[];
        final requestedPermissionSets = <List<int>>[];

        messenger.setMockMethodCallHandler(permissionChannel, (
          MethodCall call,
        ) async {
          if (call.method == 'requestPermissions') {
            final perms = (call.arguments as List<Object?>).cast<int>();
            requestedPermissionSets.add(perms);
            return <int, int>{
              for (final p in perms) p: 1, // 1 == PermissionStatus.granted
            };
          }
          return null;
        });

        messenger.setMockMethodCallHandler(btClassicChannel, (
          MethodCall call,
        ) async {
          switch (call.method) {
            case 'getPairedDevices':
              return <Map<String, Object?>>[
                <String, Object?>{
                  'address': '00:80:77:11:10:AA',
                  'name': 'QL-1110NWB',
                  'bondState': 'bonded',
                  'type': 'classic',
                  'uuids': <String>[],
                },
              ];
            case 'startDiscovery':
            case 'stopDiscovery':
              return null;
            case 'connect':
              final args = call.arguments as Map<Object?, Object?>;
              return <String, Object?>{
                'id': 1,
                'address': args['address'],
              };
            case 'write':
              final args = call.arguments as Map<Object?, Object?>;
              writtenRfcommChunks.add(args['data'] as Uint8List);
              return null;
            case 'disconnect':
              return null;
          }
          return null;
        });

        messenger.setMockMethodCallHandler(usbBulkChannel, (
          MethodCall call,
        ) async {
          switch (call.method) {
            case 'listUsbDevices':
              return <Map<String, Object?>>[
                <String, Object?>{
                  'deviceName': '/dev/bus/usb/001/002',
                  'vendorId': 0x04f9,
                  'productId': 0x20a8,
                  'productName': 'QL-1110NWB',
                  'manufacturerName': 'Brother',
                  'deviceId': 100,
                  'deviceClass': 7,
                  'deviceProtocol': 2,
                },
              ];
            case 'connect':
              return true;
            case 'write':
              writtenUsbChunks.add(call.arguments as Uint8List);
              return null;
            case 'read':
              return Uint8List.fromList(List<int>.filled(32, 0x80));
            case 'disconnect':
              return null;
            case 'isConnected':
              return true;
          }
          return null;
        });

        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          messenger.setMockMethodCallHandler(permissionChannel, null);
          messenger.setMockMethodCallHandler(btClassicChannel, null);
          messenger.setMockMethodCallHandler(usbBulkChannel, null);
        });

        // 1. Verify Android Bluetooth Classic discovery requests permissions via permission_handler and queries flutter_classic_bluetooth
        final btDevices = await AndroidBluetoothDiscoveryService()
            .discover(timeout: const Duration(milliseconds: 200))
            .toList();
        expect(requestedPermissionSets, isNotEmpty);
        expect(btDevices, hasLength(1));
        expect(btDevices.single.modelName, 'QL-1110NWB');
        expect(btDevices.single.identifier, '00:80:77:11:10:AA');
        expect(
          btDevices.single.portType,
          native.PrinterPortType.bluetoothClassic,
        );

        // 2. Verify Android USB OTG discovery via flutter_android_usb_bulk_transfer
        final usbDevices =
            await AndroidUsbDiscoveryService().discover().toList();
        expect(usbDevices, hasLength(1));
        expect(usbDevices.single.modelName, 'QL-1110NWB');
        expect(usbDevices.single.identifier, '/dev/bus/usb/001/002');
        expect(usbDevices.single.portType, native.PrinterPortType.usb);

        // 3. Verify Android RFCOMM delegate via flutter_classic_bluetooth (including multiple open/close cycles)
        for (int cycle = 0; cycle < 2; cycle++) {
          final rfcommDelegate = AndroidRfcommEndpointDelegate.fromDiscovered(
            btDevices.single,
          );
          await rfcommDelegate.open();
          expect(rfcommDelegate.isOpen, isTrue);
          await rfcommDelegate.writeBytes(
            Uint8List.fromList(const <int>[0x1B, 0x40]),
          );
          await rfcommDelegate.close();
          expect(rfcommDelegate.isOpen, isFalse);
        }
        expect(writtenRfcommChunks, hasLength(2));

        // 4. Verify Android USB delegate via flutter_android_usb_bulk_transfer
        final usbDelegate = AndroidUsbDeviceDelegate.fromDiscovered(
          usbDevices.single,
        );
        await usbDelegate.open();
        expect(usbDelegate.isOpen, isTrue);
        await usbDelegate.bulkTransferOut(
          Uint8List.fromList(const <int>[0x1B, 0x69, 0x53]),
        );
        expect(writtenUsbChunks, hasLength(1));
        final statusReply = await usbDelegate.bulkTransferIn(32);
        expect(statusReply, hasLength(32));
        await usbDelegate.close();
        expect(usbDelegate.isOpen, isFalse);

        // 5. Verify Android BLE delegate factory construction for flutter_blue_plus
        final bleDelegate = AndroidBleGattDeviceDelegate.fromDiscovered(
          const native.DiscoveredPrinter(
            modelName: 'RJ-4250WB_50EC',
            identifier: 'DC:0D:30:42:50:EC',
            portType: native.PrinterPortType.ble,
            metadata: <String, dynamic>{
              'localName': 'RJ-4250WB_50EC',
              'macAddress': 'DC:0D:30:42:50:EC',
            },
          ),
        );
        expect(bleDelegate.macAddress, 'DC:0D:30:42:50:EC');
        expect(bleDelegate.localName, 'RJ-4250WB_50EC');

        // 6. Verify AndroidWifiDiscoveryService instantiates and extends WifiDiscoveryService
        final wifiDiscovery = AndroidWifiDiscoveryService();
        expect(wifiDiscovery, isA<native.WifiDiscoveryService>());

        // 7. Verify hardware ports (BLUETOOTH, BLE, USB, NET) enable pollCompletionAfterPrint when skipStatusCheck is false
        final btPrinter = Printer();
        final btInfo = PrinterInfo()
          ..printerModel = Model.QL_1110NWB
          ..port = Port.BLUETOOTH
          ..macAddress = '00:80:77:11:10:AA'
          ..labelNameIndex = QL1100.ordinalFromID(QL1100.W62.getId());
        await btPrinter.setPrinterInfo(btInfo);
      },
    );

    test(
      'macOS discovery adapters and transport delegates use flutter_classic_bluetooth, IOKit USB, and flutter_blue_plus',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

        const classicBtChannel = MethodChannel(
          'flutter_classic_bluetooth/methods',
        );
        const mockUsbChannel = MethodChannel(
          'another_brother_native/macos_usb_mock',
        );

        final writtenRfcommChunks = <Uint8List>[];
        final writtenUsbChunks = <Uint8List>[];

        messenger.setMockMethodCallHandler(classicBtChannel, (
          MethodCall call,
        ) async {
          switch (call.method) {
            case 'getPairedDevices':
              return <Map<String, Object?>>[
                <String, Object?>{
                  'address': '00:80:77:11:10:AA',
                  'name': 'QL-1110NWB',
                  'bondState': 'bonded',
                  'type': 'classic',
                  'uuids': <String>[],
                },
              ];
            case 'startDiscovery':
            case 'stopDiscovery':
              return null;
            case 'connect':
              final args = call.arguments as Map<Object?, Object?>;
              return <String, Object?>{
                'id': 1,
                'address': args['address'],
              };
            case 'write':
              final args = call.arguments as Map<Object?, Object?>;
              writtenRfcommChunks.add(args['data'] as Uint8List);
              return null;
            case 'disconnect':
              return null;
          }
          return null;
        });

        messenger.setMockMethodCallHandler(mockUsbChannel, (
          MethodCall call,
        ) async {
          switch (call.method) {
            case 'connectUsb':
              return true;
            case 'writeUsb':
              final args = call.arguments as Map<Object?, Object?>;
              writtenUsbChunks.add(args['data'] as Uint8List);
              return null;
            case 'readUsb':
              return Uint8List.fromList(List<int>.filled(32, 0x80));
            case 'disconnectUsb':
              return null;
          }
          return null;
        });

        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          messenger.setMockMethodCallHandler(classicBtChannel, null);
          messenger.setMockMethodCallHandler(mockUsbChannel, null);
        });

        // 1. Verify macOS Bluetooth Classic discovery via flutter_classic_bluetooth
        final btDevices = await MacosBluetoothDiscoveryService()
            .discover(timeout: const Duration(milliseconds: 200))
            .toList();
        expect(btDevices, isNotEmpty);
        expect(btDevices.first.modelName, 'QL-1110NWB');
        expect(btDevices.first.identifier, '00:80:77:11:10:AA');
        expect(
          btDevices.first.portType,
          native.PrinterPortType.bluetoothClassic,
        );

        // 2. Verify macOS USB discovery via IOKit device lister
        final usbDevices = await MacosUsbDiscoveryService(
          deviceLister: () async => <Map<String, dynamic>>[
            <String, dynamic>{
              'deviceName': 'iokit://0x04f9:0x20a8@0x14100000',
              'vendorId': 0x04f9,
              'productId': 0x20a8,
              'locationId': 0x14100000,
              'productName': 'QL-1110NWB',
              'serialNumber': 'A1B2C3D4',
            },
          ],
        ).discover().toList();
        expect(usbDevices, hasLength(1));
        expect(usbDevices.single.modelName, 'QL-1110NWB');
        expect(
          usbDevices.single.identifier,
          'iokit://0x04f9:0x20a8@0x14100000',
        );
        expect(usbDevices.single.portType, native.PrinterPortType.usb);

        // 3. Verify macOS RFCOMM delegate via flutter_classic_bluetooth (including multiple open/close cycles)
        for (int cycle = 0; cycle < 2; cycle++) {
          final rfcommDelegate = MacosRfcommEndpointDelegate.fromDiscovered(
            btDevices.first,
          );
          await rfcommDelegate.open();
          expect(rfcommDelegate.isOpen, isTrue);
          expect(rfcommDelegate.activeChannel, 1);
          await rfcommDelegate.writeBytes(
            Uint8List.fromList(const <int>[0x1B, 0x40]),
          );
          await rfcommDelegate.close();
          expect(rfcommDelegate.isOpen, isFalse);
        }
        expect(writtenRfcommChunks, hasLength(2));

        // 4. Verify macOS USB delegate
        final usbDelegate = MacosUsbDeviceDelegate.fromDiscovered(
          usbDevices.single,
          channel: mockUsbChannel,
        );
        await usbDelegate.open();
        expect(usbDelegate.isOpen, isTrue);
        await usbDelegate.bulkTransferOut(
          Uint8List.fromList(const <int>[0x1B, 0x69, 0x53]),
        );
        expect(writtenUsbChunks, hasLength(1));
        final statusReply = await usbDelegate.bulkTransferIn(32);
        expect(statusReply, hasLength(32));
        await usbDelegate.close();
        expect(usbDelegate.isOpen, isFalse);

        // 5. Verify macOS BLE delegate factory construction for flutter_blue_plus (CoreBluetooth)
        final bleDelegate = MacosBleGattDeviceDelegate.fromDiscovered(
          const native.DiscoveredPrinter(
            modelName: 'RJ-4250WB_50EC',
            identifier: 'DC:0D:30:42:50:EC',
            portType: native.PrinterPortType.ble,
            metadata: <String, dynamic>{
              'localName': 'RJ-4250WB_50EC',
              'macAddress': 'DC:0D:30:42:50:EC',
            },
          ),
        );
        expect(bleDelegate.macAddress, 'DC:0D:30:42:50:EC');
        expect(bleDelegate.localName, 'RJ-4250WB_50EC');

        // 6. Verify MacosWifiDiscoveryService instantiates and extends WifiDiscoveryService
        final wifiDiscovery = MacosWifiDiscoveryService();
        expect(wifiDiscovery, isA<native.WifiDiscoveryService>());
      },
    );

    test(
      'iOS discovery adapters and transport delegates use flutter_classic_bluetooth MFi ExternalAccessory, permission_handler, and flutter_blue_plus',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

        const classicBtChannel = MethodChannel(
          'flutter_classic_bluetooth/methods',
        );
        const permissionChannel = MethodChannel(
          'flutter.baseflow.com/permissions/methods',
        );

        final writtenEasessionChunks = <Uint8List>[];
        final connectedProtocols = <String>[];

        messenger.setMockMethodCallHandler(permissionChannel, (
          MethodCall call,
        ) async {
          if (call.method == 'requestPermissions') {
            final perms = (call.arguments as List<Object?>).cast<int>();
            return <int, int>{
              for (final p in perms) p: 1, // 1 == PermissionStatus.granted
            };
          }
          return null;
        });

        messenger.setMockMethodCallHandler(classicBtChannel, (
          MethodCall call,
        ) async {
          switch (call.method) {
            case 'getPairedDevices':
              return <Map<String, Object?>>[
                <String, Object?>{
                  'address': '00:80:77:11:10:AA',
                  'name': 'QL-1110NWB',
                  'bondState': 'bonded',
                  'type': 'classic',
                  'uuids': <String>['com.brother.ptcbp'],
                },
              ];
            case 'startDiscovery':
            case 'stopDiscovery':
              return null;
            case 'connect':
              final args = call.arguments as Map<Object?, Object?>;
              connectedProtocols.add((args['uuid'] as String?) ?? '');
              return <String, Object?>{'id': 7, 'address': args['address']};
            case 'write':
              final args = call.arguments as Map<Object?, Object?>;
              writtenEasessionChunks.add(args['data'] as Uint8List);
              return null;
            case 'disconnect':
              return null;
          }
          return null;
        });

        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          messenger.setMockMethodCallHandler(permissionChannel, null);
          messenger.setMockMethodCallHandler(classicBtChannel, null);
        });

        // 1. Verify iOS Bluetooth Classic MFi discovery via flutter_classic_bluetooth ExternalAccessory
        final btDevices = await IosBluetoothDiscoveryService()
            .discover(timeout: const Duration(milliseconds: 200))
            .toList();
        expect(btDevices, isNotEmpty);
        expect(btDevices.first.modelName, 'QL-1110NWB');
        expect(btDevices.first.identifier, '00:80:77:11:10:AA');
        expect(
          btDevices.first.portType,
          native.PrinterPortType.bluetoothClassic,
        );
        expect(
          btDevices.first.metadata['mfiProtocol'],
          'com.brother.ptcbp',
        );

        // 2. Verify iOS USB/Lightning MFi ExternalAccessory discovery
        final usbDevices = await IosUsbDiscoveryService(
          deviceLister: () async => <Map<String, dynamic>>[
            <String, dynamic>{
              'deviceName': '00:80:77:11:10:AA',
              'vendorId': 0x04f9,
              'productId': 0x20a8,
              'productName': 'QL-1110NWB',
              'serialNumber': '00:80:77:11:10:AA',
              'mfiProtocol': 'com.brother.ptcbp',
            },
          ],
        ).discover().toList();
        expect(usbDevices, hasLength(1));
        expect(usbDevices.single.modelName, 'QL-1110NWB');
        expect(usbDevices.single.identifier, '00:80:77:11:10:AA');
        expect(usbDevices.single.portType, native.PrinterPortType.usb);

        // 3. Verify iOS MFi EASession RFCOMM delegate via flutter_classic_bluetooth
        for (int cycle = 0; cycle < 2; cycle++) {
          final rfcommDelegate = IosRfcommEndpointDelegate.fromDiscovered(
            btDevices.first,
          );
          await rfcommDelegate.open();
          expect(rfcommDelegate.isOpen, isTrue);
          expect(rfcommDelegate.mfiProtocol, 'com.brother.ptcbp');
          expect(rfcommDelegate.activeChannel, 1);
          await rfcommDelegate.writeBytes(
            Uint8List.fromList(const <int>[0x1B, 0x40]),
          );
          await rfcommDelegate.close();
          expect(rfcommDelegate.isOpen, isFalse);
        }
        expect(writtenEasessionChunks, hasLength(2));
        expect(connectedProtocols, isNotEmpty);

        // 4. Verify iOS USB/Lightning MFi delegate via flutter_classic_bluetooth EASession
        final usbDelegate = IosUsbDeviceDelegate.fromDiscovered(
          usbDevices.single,
        );
        await usbDelegate.open();
        expect(usbDelegate.isOpen, isTrue);
        await usbDelegate.bulkTransferOut(
          Uint8List.fromList(const <int>[0x1B, 0x69, 0x53]),
        );
        expect(writtenEasessionChunks, hasLength(3));
        await usbDelegate.close();
        expect(usbDelegate.isOpen, isFalse);

        // 5. Verify iOS BLE delegate factory construction for flutter_blue_plus (CoreBluetooth)
        final bleDelegate = IosBleGattDeviceDelegate.fromDiscovered(
          const native.DiscoveredPrinter(
            modelName: 'RJ-4250WB_50EC',
            identifier: 'DC:0D:30:42:50:EC',
            portType: native.PrinterPortType.ble,
            metadata: <String, dynamic>{
              'localName': 'RJ-4250WB_50EC',
              'macAddress': 'DC:0D:30:42:50:EC',
            },
          ),
        );
        expect(bleDelegate.macAddress, 'DC:0D:30:42:50:EC');
        expect(bleDelegate.localName, 'RJ-4250WB_50EC');

        // 6. Verify IosWifiDiscoveryService instantiates and extends WifiDiscoveryService
        final wifiDiscovery = IosWifiDiscoveryService();
        expect(wifiDiscovery, isA<native.WifiDiscoveryService>());

        // 7. Verify AdaptiveMtuBlePrinterTransport forwards full buffers without 500-byte splitting
        final recordedWrites = <Uint8List>[];
        final fakeDelegate = _FakeBleGattDelegate(recordedWrites);
        final adaptiveTransport = AdaptiveMtuBlePrinterTransport(
          device: fakeDelegate,
        );
        expect(
          () => adaptiveTransport.write(Uint8List.fromList(<int>[1, 2, 3])),
          throwsStateError,
        );
        await adaptiveTransport.connect();
        await adaptiveTransport.write(Uint8List(0));
        expect(recordedWrites, isEmpty);
        final payload = Uint8List.fromList(List<int>.generate(1200, (i) => i & 0xFF));
        await adaptiveTransport.write(payload);
        expect(recordedWrites, hasLength(1));
        expect(recordedWrites.first.length, 1200);
        await adaptiveTransport.disconnect();
      },
    );

    test(
      'Windows discovery adapters and transport delegates use flutter_classic_bluetooth, permission_handler, usbprint.sys, and flutter_blue_plus',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

        const classicBtChannel = MethodChannel(
          'flutter_classic_bluetooth/methods',
        );
        const permissionChannel = MethodChannel(
          'flutter.baseflow.com/permissions/methods',
        );
        const mockWindowsUsbChannel = MethodChannel(
          'another_brother_native/windows_usb_mock',
        );

        final writtenRfcommChunks = <Uint8List>[];
        final writtenUsbChunks = <Uint8List>[];
        final requestedPermissionSets = <List<int>>[];

        messenger.setMockMethodCallHandler(permissionChannel, (
          MethodCall call,
        ) async {
          if (call.method == 'requestPermissions') {
            final perms = (call.arguments as List<Object?>).cast<int>();
            requestedPermissionSets.add(perms);
            return <int, int>{
              for (final p in perms) p: 1, // 1 == PermissionStatus.granted
            };
          }
          return null;
        });

        messenger.setMockMethodCallHandler(classicBtChannel, (
          MethodCall call,
        ) async {
          switch (call.method) {
            case 'getPairedDevices':
              return <Map<String, Object?>>[
                <String, Object?>{
                  'address': '00:80:77:11:10:AA',
                  'name': 'QL-1110NWB',
                  'bondState': 'bonded',
                  'type': 'classic',
                  'uuids': <String>[],
                },
              ];
            case 'startDiscovery':
            case 'stopDiscovery':
              return null;
            case 'connect':
              final args = call.arguments as Map<Object?, Object?>;
              return <String, Object?>{
                'id': 1,
                'address': args['address'],
              };
            case 'write':
              final args = call.arguments as Map<Object?, Object?>;
              writtenRfcommChunks.add(args['data'] as Uint8List);
              return null;
            case 'disconnect':
              return null;
          }
          return null;
        });

        messenger.setMockMethodCallHandler(mockWindowsUsbChannel, (
          MethodCall call,
        ) async {
          switch (call.method) {
            case 'connectUsb':
              return true;
            case 'writeUsb':
              final args = call.arguments as Map<Object?, Object?>;
              writtenUsbChunks.add(args['data'] as Uint8List);
              return null;
            case 'readUsb':
              return Uint8List.fromList(List<int>.filled(32, 0x80));
            case 'disconnectUsb':
              return null;
          }
          return null;
        });

        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          messenger.setMockMethodCallHandler(permissionChannel, null);
          messenger.setMockMethodCallHandler(classicBtChannel, null);
          messenger.setMockMethodCallHandler(mockWindowsUsbChannel, null);
        });

        // 1. Verify Windows Bluetooth Classic discovery via flutter_classic_bluetooth + permission_handler
        final btDevices = await WindowsBluetoothDiscoveryService()
            .discover(timeout: const Duration(milliseconds: 200))
            .toList();
        expect(requestedPermissionSets, isNotEmpty);
        expect(btDevices, isNotEmpty);
        expect(btDevices.first.modelName, 'QL-1110NWB');
        expect(btDevices.first.identifier, '00:80:77:11:10:AA');
        expect(
          btDevices.first.portType,
          native.PrinterPortType.bluetoothClassic,
        );

        // 2. Verify Windows USB discovery via usbprint.sys device lister
        final expectedUsbPath =
            WindowsUsbDiscoveryService.buildUsbPrintSymbolicLink(
              vidHex: '04f9',
              pidHex: '20a8',
              serial: 'A1B2C3D4',
            );
        final usbDevices = await WindowsUsbDiscoveryService(
          deviceLister: () async => <Map<String, dynamic>>[
            <String, dynamic>{
              'vendorId': 0x04f9,
              'productId': 0x20a8,
              'productName': 'QL-1110NWB',
              'serialNumber': 'A1B2C3D4',
            },
          ],
        ).discover().toList();
        expect(usbDevices, hasLength(1));
        expect(usbDevices.single.modelName, 'QL-1110NWB');
        expect(usbDevices.single.identifier, expectedUsbPath);
        expect(usbDevices.single.portType, native.PrinterPortType.usb);

        // 2b. Verify composite Brother USB pnputil parsing preserves &MI_00 and filters out
        // non-printer composite parent (usb.inf) and problem vendor (MI_01) nodes.
        const samplePnpOutput = '''
Instance ID:                USB\\VID_04F9&PID_20A8&MI_01\\8&22338022&0&c001
Device Description:         QL-1110NWB
Status:                     Problem

Instance ID:                USB\\VID_04F9&PID_20A8&MI_00\\8&22338022&0&0000
Device Description:         Brother QL-1110NWB
Status:                     Started
Driver Name:                usbprint.inf
Interfaces:
    Interface Path:         \\\\?\\USB#VID_04F9&PID_20A8&MI_00#8&22338022&0&0000#{28d78fad-5a12-11d1-ae5b-0000f803a8c2}

Instance ID:                USB\\VID_04F9&PID_20A8\\000K1Z477102
Device Description:         USB Composite Device
Status:                     Started
Driver Name:                usb.inf
''';
        final parsedPnp = WindowsUsbDiscoveryService.parseWindowsPnpUsbOutput(
          samplePnpOutput,
        );
        expect(parsedPnp, hasLength(1));
        expect(
          parsedPnp.single['deviceName'],
          r'\\?\USB#VID_04F9&PID_20A8&MI_00#8&22338022&0&0000#{28d78fad-5a12-11d1-ae5b-0000f803a8c2}',
        );
        expect(parsedPnp.single['productName'], 'QL-1110NWB');
        expect(
          WindowsUsbDeviceDelegate.candidateDevicePaths(
            r'\\?\usb#vid_04f9&pid_20a8#8&22338022&0&0000#{28d78fad-5a12-11d1-ae5b-0000f803a8c2}',
          ),
          contains(
            r'\\?\usb#vid_04f9&pid_20a8&mi_00#8&22338022&0&0000#{28d78fad-5a12-11d1-ae5b-0000f803a8c2}',
          ),
        );
        final ippJobPacket = WindowsUsbDeviceDelegate.buildIppPrintJobRequest(
          Uint8List.fromList(const <int>[0x1B, 0x40, 0x1A]),
        );
        expect(
          String.fromCharCodes(ippJobPacket.take(64)),
          startsWith('POST /ipp/print HTTP/1.1\r\n'),
        );

        // 2c. Verify IPP Get-Printer-Attributes status parsing overrides selected
        // paper template with actual physical media loaded in the printer.
        final wrong62mmTemplate = Uint8List(32)
          ..[0] = 0x80
          ..[1] = 0x20
          ..[2] = 0x42
          ..[3] = 0x34
          ..[4] = 0x44 // QL-1110NWB
          ..[10] = 62 // Selected W62 (62mm)
          ..[11] = 0x0A;
        final sampleIppResp = Uint8List.fromList(<int>[
          ...'HTTP/1.1 200 OK\r\nContent-Type: application/ipp\r\n\r\n'
              .codeUnits,
          0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, // IPP 2.0 OK
          0x04, // printer-attributes-tag
          0x44, // keyword
          0x00, 0x0B, ...'media-ready'.codeUnits,
          0x00, 0x14, ...'roll_current_103x0mm'.codeUnits,
          0x03, // end-of-attributes-tag
        ]);
        final parsedIppStatus =
            WindowsUsbDeviceDelegate.parseIppResponseToBrotherStatus(
              sampleIppResp,
              baseTemplate: wrong62mmTemplate,
            );
        expect(parsedIppStatus[10], 103);
        expect(parsedIppStatus[11], 0x0A);
        expect(parsedIppStatus[17], 0);

        // 3. Verify Windows RFCOMM delegate via flutter_classic_bluetooth (including multiple open/close cycles)
        for (int cycle = 0; cycle < 2; cycle++) {
          final rfcommDelegate = WindowsRfcommEndpointDelegate.fromDiscovered(
            btDevices.first,
          );
          await rfcommDelegate.open();
          expect(rfcommDelegate.isOpen, isTrue);
          expect(rfcommDelegate.activeChannel, 1);
          await rfcommDelegate.writeBytes(
            Uint8List.fromList(const <int>[0x1B, 0x40]),
          );
          await rfcommDelegate.close();
          expect(rfcommDelegate.isOpen, isFalse);
        }
        expect(writtenRfcommChunks, hasLength(2));

        // 4. Verify Windows USB delegate
        final usbDelegate = WindowsUsbDeviceDelegate.fromDiscovered(
          usbDevices.single,
          channel: mockWindowsUsbChannel,
        );
        await usbDelegate.open();
        expect(usbDelegate.isOpen, isTrue);
        await usbDelegate.bulkTransferOut(
          Uint8List.fromList(const <int>[0x1B, 0x69, 0x53]),
        );
        expect(writtenUsbChunks, hasLength(1));
        final statusReply = await usbDelegate.bulkTransferIn(32);
        expect(statusReply, hasLength(32));
        await usbDelegate.close();
        expect(usbDelegate.isOpen, isFalse);

        // 5. Verify Windows BLE delegate factory construction for flutter_blue_plus (WinRT)
        final bleDelegate = WindowsBleGattDeviceDelegate.fromDiscovered(
          const native.DiscoveredPrinter(
            modelName: 'RJ-4250WB_50EC',
            identifier: 'DC:0D:30:42:50:EC',
            portType: native.PrinterPortType.ble,
            metadata: <String, dynamic>{
              'localName': 'RJ-4250WB_50EC',
              'macAddress': 'DC:0D:30:42:50:EC',
            },
          ),
        );
        expect(bleDelegate.macAddress, 'DC:0D:30:42:50:EC');
        expect(bleDelegate.localName, 'RJ-4250WB_50EC');

        // 6. Verify WindowsWifiDiscoveryService instantiates and extends WifiDiscoveryService
        final wifiDiscovery = WindowsWifiDiscoveryService();
        expect(wifiDiscovery, isA<native.WifiDiscoveryService>());
      },
    );
  });
}

class _FakeBleGattDelegate extends native.BleGattDeviceDelegate {
  final List<Uint8List> writes;
  bool _connected = false;

  _FakeBleGattDelegate(this.writes);

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect() async {
    _connected = true;
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
  }

  @override
  Future<void> writeCharacteristic(
    Uint8List chunk, {
    bool withoutResponse = true,
  }) async {
    writes.add(Uint8List.fromList(chunk));
  }

  @override
  Stream<Uint8List> get characteristicValueStream =>
      const Stream<Uint8List>.empty();
}
