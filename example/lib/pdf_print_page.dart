import 'dart:io';

import 'package:another_brother/label_info.dart';
import 'package:another_brother/printer_info.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// Example page demonstrating platform-independent PDF printing with
/// [Printer.getPdfFilePages] and [Printer.printPdfFile].
class PdfPrintPage extends StatefulWidget {
  const PdfPrintPage({super.key, required this.title});

  final String title;

  @override
  State<PdfPrintPage> createState() => _PdfPrintPageState();
}

class _PdfPrintPageState extends State<PdfPrintPage> {
  static const String _sampleAssetPath = 'assets/sample_label.pdf';

  final TextEditingController _ipController = TextEditingController();
  String? _pdfFilePath;
  int _pageCount = 0;
  int _selectedPage = 1;
  bool _isBusy = false;
  String _statusMessage = 'Preparing sample PDF...';

  @override
  void initState() {
    super.initState();
    _prepareSamplePdf();
  }

  @override
  void dispose() {
    _ipController.dispose();
    super.dispose();
  }

  /// Copies the bundled PDF asset to a temporary file path on native platforms
  /// (or uses the bundled asset path on Web) and queries its page count.
  Future<void> _prepareSamplePdf() async {
    try {
      String resolvedPath;
      int pages;

      if (kIsWeb) {
        resolvedPath = 'assets/$_sampleAssetPath';
        // On Web, File I/O is unavailable; the bundled sample PDF has 2 pages.
        pages = 2;
      } else {
        final data = await rootBundle.load(_sampleAssetPath);
        final tempDir = await getTemporaryDirectory();
        await tempDir.create(recursive: true);
        final file = File('${tempDir.path}/sample_label.pdf');
        await file.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
        resolvedPath = file.path;

        final printer = Printer();
        pages = await printer.getPdfFilePages(resolvedPath);
      }

      if (!mounted) return;
      setState(() {
        _pdfFilePath = resolvedPath;
        _pageCount = pages;
        _selectedPage = pages > 0 ? 1 : 0;
        _statusMessage = 'Sample PDF ready ($pages pages).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Failed to prepare sample PDF: $e';
      });
    }
  }

  Future<void> _printPdf({required bool allPages}) async {
    final pdfPath = _pdfFilePath;
    if (pdfPath == null || _pageCount <= 0) {
      _showMessage('Sample PDF is not ready yet.');
      return;
    }

    setState(() {
      _isBusy = true;
      _statusMessage = allPages
          ? 'Printing all $_pageCount pages...'
          : 'Printing page $_selectedPage of $_pageCount...';
    });

    try {
      final printer = Printer();
      final printInfo = PrinterInfo()
        ..printerModel = Model.QL_1110NWB
        ..printMode = PrintMode.FIT_TO_PAGE
        ..isAutoCut = true
        ..port = Port.NET
        ..labelNameIndex = QL1100.ordinalFromID(QL1100.W103.getId());

      await printer.setPrinterInfo(printInfo);

      final manualIp = _ipController.text.trim();
      if (manualIp.isNotEmpty) {
        printInfo.ipAddress = manualIp;
      } else {
        final printers = await printer.getNetPrinters([
          Model.QL_1110NWB.getName(),
        ]);
        if (printers.isEmpty) {
          _showMessage(
            'No QL-1110NWB printers found on your network. Enter an IP address to print directly.',
          );
          return;
        }
        printInfo.ipAddress = printers.first.ipAddress;
      }

      await printer.setPrinterInfo(printInfo);

      final pagesToPrint = allPages
          ? List<int>.generate(_pageCount, (index) => index + 1)
          : <int>[_selectedPage];

      PrinterStatus lastStatus = PrinterStatus();
      for (final pageNum in pagesToPrint) {
        lastStatus = await printer.printPdfFile(pdfPath, pageNum);
        if (lastStatus.errorCode != ErrorCode.ERROR_NONE) {
          break;
        }
      }

      _showMessage(
        'Print finished: ${lastStatus.errorCode.getName()}',
      );
    } catch (e) {
      _showMessage('Error printing PDF: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
        });
      }
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    setState(() {
      _statusMessage = message;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Text(message),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Icon(Icons.picture_as_pdf, size: 64),
                const SizedBox(height: 12),
                Text(
                  'Sample PDF: sample_label.pdf ($_pageCount pages)',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _ipController,
                  decoration: const InputDecoration(
                    labelText: 'Printer IP Address (optional)',
                    hintText: 'Leave blank to auto-discover QL-1110NWB',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                if (_pageCount > 0)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text('Page to print: '),
                      const SizedBox(width: 8),
                      DropdownButton<int>(
                        value: _selectedPage,
                        items: List<DropdownMenuItem<int>>.generate(
                          _pageCount,
                          (index) => DropdownMenuItem<int>(
                            value: index + 1,
                            child: Text('Page ${index + 1}'),
                          ),
                        ),
                        onChanged: _isBusy
                            ? null
                            : (value) {
                                if (value != null) {
                                  setState(() => _selectedPage = value);
                                }
                              },
                      ),
                    ],
                  ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: _isBusy || _pageCount == 0
                      ? null
                      : () => _printPdf(allPages: false),
                  icon: const Icon(Icons.print),
                  label: Text('Print Page $_selectedPage'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _isBusy || _pageCount == 0
                      ? null
                      : () => _printPdf(allPages: true),
                  icon: const Icon(Icons.library_books),
                  label: Text('Print All $_pageCount Pages'),
                ),
                const SizedBox(height: 16),
                Text(
                  _statusMessage,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _isBusy ? null : () => _printPdf(allPages: false),
        tooltip: 'Print PDF Page',
        child: const Icon(Icons.print),
      ),
    );
  }
}
