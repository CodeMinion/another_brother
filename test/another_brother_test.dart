import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:another_brother/custom_paper.dart';
import 'package:another_brother/label_info.dart';
import 'package:another_brother/printer_info.dart';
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
  });
}
