import 'dart:async';
import 'dart:developer' as developer;
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:another_brother_native/brother_printer.dart' as native;
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart' as pdfrx;
import 'package:universal_io/io.dart';
import 'package:universal_platform/universal_platform.dart';

import 'custom_paper.dart';
import "label_info.dart";
import 'bluetooth_preference.dart';
import 'platform/android/adapters/android_printer_adapters.dart';
import 'platform/android/delegates/android_printer_delegates.dart';
import 'platform/ios/adapters/ios_printer_adapters.dart';
import 'platform/ios/delegates/ios_printer_delegates.dart';
import 'platform/linux/adapters/linux_printer_adapters.dart';
import 'platform/linux/delegates/linux_printer_delegates.dart';
import 'platform/macos/adapters/macos_printer_adapters.dart';
import 'platform/macos/delegates/macos_printer_delegates.dart';
import 'platform/windows/adapters/windows_printer_adapters.dart';
import 'platform/windows/delegates/windows_printer_delegates.dart';

class PaperSize implements ALabelName {
  final int _id;
  final String _name;

  const PaperSize._internal(this._id, this._name);

  static const CUSTOM = PaperSize._internal(254, "CUSTOM");
  static const A7 = const PaperSize._internal(6, "A7");
  static const A6 = PaperSize._internal(7, "A6");
  static const A4 = PaperSize._internal(1, "A4");
  static const A5 = PaperSize._internal(2, "A5");
  static const A5_LANDSCAPE = PaperSize._internal(3, "A5_LANDSCAPE");
  static const LETTER = PaperSize._internal(4, "LETTER");
  static const LEGAL = PaperSize._internal(5, "LEGAL");

  static final _values = [CUSTOM, A7, A6, A4, A5, A5_LANDSCAPE, LETTER, LEGAL];

  int getPaperId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  List<PaperSize> getValues() => List.of(_values);

  static int getItemId(index) {
    if (index < 0 || index > _values.length) {
      return CUSTOM.getPaperId();
    }

    return _values[index].getPaperId();
  }

  static PaperSize valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      PaperSize num = _values[i];
      if (num.getPaperId() == id) {
        return num;
      }
    }
    return CUSTOM;
  }

  static PaperSize fromMap(Map<dynamic, dynamic> map) {
    int id = map["id"];
    //String name = map["name"];
    return PaperSize.valueFromID(id);
  }

  Map<String, dynamic> toMap() {
    return {"id": this._id, "name": this._name};
  }
}

abstract class AModel {
  String getDisplayName();
  String getName();
}

class Model implements AModel {
  final int _defaultPaper;
  final int _id;
  final PrinterSeries _series;
  final String _name;

  const Model._internal(this._name, this._id, this._defaultPaper, this._series);

  Model._internal2(this._name, this._id, Model alias)
    : _defaultPaper = alias._defaultPaper,
      _series = alias._series;

  //const Model.model(this._id, Model alias): _defaultPaper = 0, _series = MW_140BT

  static final MW_140BT = Model._internal(
    "MW_140BT",
    0,
    PaperSize.A7.getPaperId(),
    PrinterSeries.MOBILE_PRINTER,
  );
  static final MW_145BT = Model._internal2("MW_145BT", 1, MW_140BT);
  static final MW_260 = Model._internal(
    "MW_260",
    2,
    PaperSize.A6.getPaperId(),
    PrinterSeries.MOBILE_PRINTER,
  );
  static final PJ_522 = Model._internal(
    "PJ_522",
    3,
    PaperSize.A4.getPaperId(),
    PrinterSeries.MOBILE_PRINTER,
  );
  static final PJ_523 = Model._internal2("PJ_523", 4, PJ_522);
  static final PJ_520 = Model._internal2("PJ_520", 5, PJ_522);
  static final PJ_560 = Model._internal2("PJ_560", 6, PJ_522);
  static final PJ_562 = Model._internal2("PJ_562", 7, PJ_522);
  static final PJ_563 = Model._internal2("PJ_563", 8, PJ_522);
  static final PJ_622 = Model._internal2("PJ_622", 9, PJ_522);
  static final PJ_623 = Model._internal2("PJ_623", 10, PJ_522);
  static final PJ_662 = Model._internal2("PJ_662", 11, PJ_522);
  static final PJ_663 = Model._internal2("PJ_663", 12, PJ_522);
  static final RJ_4030 = Model._internal(
    "RJ_4030",
    13,
    PaperSize.CUSTOM.getPaperId(),
    PrinterSeries.CUSTOM_PAPER_PRINTER,
  );
  static final RJ_4040 = Model._internal2("RJ_4040", 14, RJ_4030);
  static final RJ_3150 = Model._internal2("RJ_3150", 15, RJ_4030);
  static final RJ_3050 = Model._internal2("RJ_3050", 16, RJ_4030);
  static final QL_580N = Model._internal(
    "QL_580N",
    17,
    QL700.W38.getId(),
    PrinterSeries.QL700_LABEL_PRINTER,
  );
  static final QL_710W = Model._internal2("QL_710W", 18, QL_580N);
  static final QL_720NW = Model._internal2("QL_720NW", 19, QL_580N);
  static final TD_2020 = Model._internal2("TD_2020", 20, RJ_4030);
  static final TD_2120N = Model._internal2("TD_2120N", 21, RJ_4030);
  static final TD_2130N = Model._internal2("TD_2130N", 22, RJ_4030);
  static final PT_E550W = Model._internal(
    "PT_E550W",
    23,
    PT.W24.getId(),
    PrinterSeries.PT_LABEL_PRINTER,
  );
  static final PT_P750W = Model._internal2("PT_P750W", 24, PT_E550W);
  static final TD_4100N = Model._internal2("TD_4100N", 25, RJ_4030);
  static final TD_4000 = Model._internal2("TD_4000", 26, RJ_4030);
  static final PJ_762 = Model._internal2("PJ_762", 27, PJ_522);
  static final PJ_763 = Model._internal2("PJ_763", 28, PJ_522);
  static final PJ_773 = Model._internal2("PJ_773", 29, PJ_522);
  static final PJ_722 = Model._internal2("PJ_722", 30, PJ_522);
  static final PJ_723 = Model._internal2("PJ_723", 31, PJ_522);
  static final PJ_763MFi = Model._internal2("PJ_763MFi", 32, PJ_522);
  static final MW_145MFi = Model._internal2("MW_145MFi", 34, MW_140BT);
  static final MW_260MFi = Model._internal2("MW_260MFi", 35, MW_140BT);
  static final PT_P300BT = Model._internal(
    "PT_P300BT",
    36,
    PT3.W12.getId(),
    PrinterSeries.PT3_LABEL_PRINTER,
  );
  static final PT_E850TKW = Model._internal(
    "PT_E850TKW",
    37,
    PT.W36.getId(),
    PrinterSeries.PT_LABEL_PRINTER,
  );
  static final PT_D800W = Model._internal2("PT_D800W", 38, PT_E850TKW);
  static final PT_P900W = Model._internal2("PT_P900W", 39, PT_E850TKW);
  static final PT_P950NW = Model._internal2("PT_P950NW", 40, PT_E850TKW);
  static final RJ_4030Ai = Model._internal2("RJ_4030Ai", 41, RJ_4030);
  static final PT_E800W = Model._internal2("PT_E800W", 42, PT_E850TKW);
  static final RJ_2030 = Model._internal2("RJ_2030", 45, RJ_4030);
  static final RJ_2050 = Model._internal2("RJ_2050", 46, RJ_4030);
  static final RJ_2140 = Model._internal2("RJ_2140", 47, RJ_4030);
  static final RJ_2150 = Model._internal2("RJ_2150", 48, RJ_4030);
  static final RJ_3050Ai = Model._internal2("RJ_3050Ai", 49, RJ_4030);
  static final RJ_3150Ai = Model._internal2("RJ_3150Ai", 50, RJ_4030);
  static final QL_800 = Model._internal2("QL_800", 51, QL_580N);
  static final QL_810W = Model._internal2("QL_810W", 52, QL_580N);
  static final QL_820NWB = Model._internal2("QL_820NWB", 53, QL_580N);
  static final QL_820NWBc = Model._internal2("QL_820NWBc", 53, QL_580N);
  static final QL_1100 = Model._internal(
    "QL_1100",
    54,
    QL1100.W38.getId(),
    PrinterSeries.QL1100_LABEL_PRINTER,
  );
  static final QL_1110NWB = Model._internal2("QL_1110NWB", 55, QL_1100);
  static final QL_1115NWB = Model._internal(
    "QL_1115NWB",
    56,
    QL1115.W38.getId(),
    PrinterSeries.QL1115_LABEL_PRINTER,
  );
  static final PT_P710BT = Model._internal2("PT_P710BT", 57, PT_E550W);
  static final PT_E500 = Model._internal(
    "PT_E500",
    58,
    PT.W24.getId(),
    PrinterSeries.PT_LABEL_PRINTER,
  );
  static final RJ_4230B = Model._internal2("RJ_4230B", 59, RJ_4030);
  static final RJ_4250WB = Model._internal2("RJ_4250WB", 60, RJ_4030);
  static final TD_4410D = Model._internal2("TD_4410D", 61, TD_4100N);
  static final TD_4420DN = Model._internal2("TD_4420DN", 62, TD_4410D);
  static final TD_4510D = Model._internal2("TD_4510D", 63, TD_4410D);
  static final TD_4520DN = Model._internal2("TD_4520DN", 64, TD_4410D);
  static final TD_4550DNWB = Model._internal2("TD_4550DNWB", 65, TD_4410D);
  static final MW_170 = Model._internal2("MW_170", 66, MW_140BT);
  static final MW_270 = Model._internal2("MW_270", 67, MW_260);
  static final PT_P715eBT = Model._internal2("PT_P715eBT", 69, PT_E550W);
  static final PT_P910BT = Model._internal(
    "PT_P910BT",
    68,
    PT.W36.getId(),
    PrinterSeries.PT_LABEL_PRINTER,
  );
  static final RJ_3230B = Model._internal2("RJ_3230B", 70, RJ_4030);
  static final RJ_3250WB = Model._internal2("RJ_3250WB", 71, RJ_4030);
  static final PT_D410 = Model._internal(
    "PT_D410",
    72,
    PT.W18.getId(),
    PrinterSeries.PT_LABEL_PRINTER,
  );
  static final PT_D460BT = Model._internal2("PT_D460BT", 73, PT_D410);
  static final PT_D610BT = Model._internal(
    "PT_D610BT",
    74,
    PT.W24.getId(),
    PrinterSeries.PT_LABEL_PRINTER,
  );
  static final PJ_822 = Model._internal2("PJ_822", 75, PJ_522);
  static final PJ_823 = Model._internal2("PJ_823", 76, PJ_522);
  static final PJ_862 = Model._internal2("PJ_862", 77, PJ_522);
  static final PJ_863 = Model._internal2("PJ_863", 78, PJ_522);
  static final PJ_883 = Model._internal2("PJ_883", 79, PJ_522);
  static final TD_2030A = Model._internal2("TD_2030A", 80, RJ_4030);
  static final TD_2125N = Model._internal2("TD_2125N", 81, RJ_4030);
  static final TD_2125NWB = Model._internal2("TD_2125NWB", 82, RJ_4030);
  static final TD_2135N = Model._internal2("TD_2135N", 83, RJ_4030);
  static final TD_2135NWB = Model._internal2("TD_2135NWB", 84, RJ_4030);

  static final UNSUPPORTED = Model._internal(
    "UNSUPPORTED",
    255,
    PaperSize.CUSTOM.getPaperId(),
    PrinterSeries.UNSUPPORTED,
  );

  static final _values = [
    MW_140BT,
    MW_145BT,
    MW_260,
    PJ_522,
    PJ_523,
    PJ_520,
    PJ_560,
    PJ_562,
    PJ_563,
    PJ_622,
    PJ_623,
    PJ_662,
    PJ_663,
    RJ_4030,
    RJ_4040,
    RJ_3150,
    RJ_3050,
    QL_580N,
    QL_710W,
    QL_720NW,
    TD_2020,
    TD_2120N,
    TD_2130N,
    PT_E550W,
    PT_P750W,
    TD_4100N,
    TD_4000,
    PJ_762,
    PJ_763,
    PJ_773,
    PJ_722,
    PJ_723,
    PJ_763MFi,
    MW_145MFi,
    MW_260MFi,
    PT_P300BT,
    PT_E850TKW,
    PT_D800W,
    PT_P900W,
    PT_P950NW,
    RJ_4030Ai,
    PT_E800W,
    RJ_2030,
    RJ_2050,
    RJ_2140,
    RJ_2150,
    RJ_3050Ai,
    RJ_3150Ai,
    QL_800,
    QL_810W,
    QL_820NWB,
    QL_820NWBc,
    QL_1100,
    QL_1110NWB,
    QL_1115NWB,
    PT_P710BT,
    PT_E500,
    RJ_4230B,
    RJ_4250WB,
    TD_4410D,
    TD_4420DN,
    TD_4510D,
    TD_4520DN,
    TD_4550DNWB,
    MW_170,
    MW_270,
    PT_P715eBT,
    PT_P910BT,
    RJ_3230B,
    RJ_3250WB,
    PT_D410,
    PT_D460BT,
    PT_D610BT,
    PJ_822,
    PJ_823,
    PJ_862,
    PJ_863,
    PJ_883,
    TD_2030A,
    TD_2125N,
    TD_2125NWB,
    TD_2135N,
    TD_2135NWB,
    UNSUPPORTED,
  ];

  int getId() {
    return _id;
  }

  static int getItemId(index) {
    if (index < 0 || index > _values.length) {
      return UNSUPPORTED.getId();
    }

    return _values[index].getId();
  }

  static Model valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      Model num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return UNSUPPORTED;
  }

  int getDefaultPaper() {
    return this._defaultPaper;
  }

  bool customPaperPrinter() {
    return this._series == PrinterSeries.CUSTOM_PAPER_PRINTER;
  }

  bool labelPrinter() {
    return this._series == PrinterSeries.PT3_LABEL_PRINTER ||
        this._series == PrinterSeries.PT_LABEL_PRINTER ||
        this._series == PrinterSeries.QL1100_LABEL_PRINTER ||
        this._series == PrinterSeries.QL1115_LABEL_PRINTER ||
        this._series == PrinterSeries.QL700_LABEL_PRINTER;
  }

  int getLabelID(int index) {
    if (this._series == PrinterSeries.PT3_LABEL_PRINTER) {
      return PT3.getItemId(index);
    } else if (this._series == PrinterSeries.PT_LABEL_PRINTER) {
      return PT.getItemId(index);
    } else if (this._series == PrinterSeries.QL700_LABEL_PRINTER) {
      return QL700.getItemId(index);
    } else if (this._series == PrinterSeries.QL1100_LABEL_PRINTER) {
      return QL1100.getItemId(index);
    } else {
      return this._series == PrinterSeries.QL1115_LABEL_PRINTER
          ? QL1115.getItemId(index)
          : 255;
    }
  }

  int getLabelOrder(int index) {
    if (this._series == PrinterSeries.PT3_LABEL_PRINTER) {
      return PT3.ordinalFromID(index); //PT3.valueFromID(index).ordinal();
    } else if (this._series == PrinterSeries.PT_LABEL_PRINTER) {
      return PT.ordinalFromID(index); //PT.valueFromID(index).ordinal();
    } else if (this._series == PrinterSeries.QL700_LABEL_PRINTER) {
      return QL700.ordinalFromID(index); //QL700.valueFromID(index).ordinal();
    } else if (this._series == PrinterSeries.QL1100_LABEL_PRINTER) {
      return QL1100.ordinalFromID(index); //QL1100.valueFromID(index).ordinal();
    } else {
      return this._series == PrinterSeries.QL1115_LABEL_PRINTER
          ? QL1115.ordinalFromID(index)
          : 255;
    }
  }

  ALabelName getLabelName(int index) {
    if (this._series == PrinterSeries.PT3_LABEL_PRINTER) {
      return PT3.fromIndex(index);
    } else if (this._series == PrinterSeries.PT_LABEL_PRINTER) {
      return PT.fromIndex(index);
    } else if (this._series == PrinterSeries.QL700_LABEL_PRINTER) {
      return QL700.fromIndex(index);
    } else if (this._series == PrinterSeries.QL1100_LABEL_PRINTER) {
      return QL1100.fromIndex(index);
    } else {
      return this._series == PrinterSeries.QL1115_LABEL_PRINTER
          ? QL1115.fromIndex(index)
          : QL700.UNSUPPORT;
    }
  }

  String getName() {
    return this._name.replaceAll("_", "-");
  }

  static Model fromMap(Map<dynamic, dynamic> map) {
    int id = map["id"];
    //String name = map["name"];
    return Model.valueFromID(id);
  }

  Map<String, dynamic> toMap() {
    return {"id": _id, "name": _name};
  }

  static List<Model> getValues() => List.of(_values);

  @override
  String getDisplayName() => getName();
}

class PrinterSeries {
  final int _id;

  const PrinterSeries._internal(this._id);

  static const CUSTOM_PAPER_PRINTER = PrinterSeries._internal(1);
  static const PT_LABEL_PRINTER = PrinterSeries._internal(2);
  static const PT3_LABEL_PRINTER = PrinterSeries._internal(3);
  static const QL700_LABEL_PRINTER = PrinterSeries._internal(4);
  static const QL1100_LABEL_PRINTER = PrinterSeries._internal(5);
  static const QL1115_LABEL_PRINTER = PrinterSeries._internal(6);
  static const MOBILE_PRINTER = PrinterSeries._internal(7);
  static const UNSUPPORTED = PrinterSeries._internal(8);

  static final List<PrinterSeries> _values = [
    CUSTOM_PAPER_PRINTER,
    PT_LABEL_PRINTER,
    PT3_LABEL_PRINTER,
    QL700_LABEL_PRINTER,
    QL1100_LABEL_PRINTER,
    QL1115_LABEL_PRINTER,
    MOBILE_PRINTER,
    UNSUPPORTED,
  ];

  int getId() {
    return this._id;
  }

  static PrinterSeries valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      PrinterSeries num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return UNSUPPORTED;
  }

  static PrinterSeries fromMap(Map<dynamic, dynamic> map) {
    int id = map["id"];
    return PrinterSeries.valueFromID(id);
  }

  Map<String, dynamic> toMap() {
    return {"id": this._id};
  }
}

class Port {
  final int _id;
  final String _name;

  const Port._internal(this._id, this._name);

  static const USB = Port._internal(1, "USB");
  static const BLUETOOTH = Port._internal(2, "BLUETOOTH");
  static const NET = Port._internal(4, "NET");
  static const BLE = Port._internal(8, "BLE");
  static const FILE = Port._internal(255, "FILE");

  static final _values = [USB, BLUETOOTH, NET, BLE, FILE];

  int getId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  static Port valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      Port num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return USB;
  }

  static Port fromMap(Map<dynamic, dynamic> map) {
    int id = map["id"];
    //String name = map["name"];
    return Port.valueFromID(id);
  }

  Map<String, dynamic> toMap() {
    return {"id": _id, "name": _name};
  }
}

class Orientation {
  final int _id;
  final String _name;

  const Orientation._internal(this._id, this._name);

  static const PORTRAIT = const Orientation._internal(1, "PORTRAIT");
  static const LANDSCAPE = const Orientation._internal(2, "LANDSCAPE");

  static final _values = [PORTRAIT, LANDSCAPE];

  int getId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  static Orientation valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      Orientation num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return PORTRAIT;
  }

  static Orientation fromMap(Map<dynamic, dynamic> map) {
    int id = map["id"];
    //String name = map["name"];
    return Orientation.valueFromID(id);
  }

  Map<String, dynamic> toMap() {
    return {"id": _id, "name": _name};
  }
}

class PrintMode {
  final int _id;
  final String _name;

  const PrintMode._internal(this._id, this._name);

  static const ORIGINAL = PrintMode._internal(1, "ORIGINAL");
  static const FIT_TO_PAGE = PrintMode._internal(2, "FIT_TO_PAGE");
  static const SCALE = PrintMode._internal(3, "SCALE");
  static const FIT_TO_PAPER = PrintMode._internal(4, "FIT_TO_PAPER");

  static final _values = [ORIGINAL, FIT_TO_PAGE, SCALE, FIT_TO_PAPER];

  int getId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  static PrintMode valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      PrintMode num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return FIT_TO_PAPER;
  }

  static PrintMode fromMap(Map<dynamic, dynamic> map) {
    int id = map["id"];
    //String name = map["name"];
    return PrintMode.valueFromID(id);
  }

  Map<String, dynamic> toMap() {
    return {"id": _id, "name": _name};
  }
}

class Halftone {
  final int _id;
  final String _name;

  const Halftone._internal(this._id, this._name);

  static const THRESHOLD = const Halftone._internal(1, "THRESHOLD");
  static const PATTERNDITHER = const Halftone._internal(2, "PATTERNDITHER");
  static const ERRORDIFFUSION = const Halftone._internal(3, "ERRORDIFFUSION");

  static final _values = [THRESHOLD, PATTERNDITHER, ERRORDIFFUSION];

  int getId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  static Halftone valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      Halftone num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return PATTERNDITHER;
  }

  static Halftone fromMap(Map<dynamic, dynamic> map) {
    int id = map["id"];
    //String name = map["name"];
    return Halftone.valueFromID(id);
  }

  Map<String, dynamic> toMap() {
    return {"id": _id, "name": _name};
  }
}

class Align {
  final int _id;
  final String _name;

  const Align._insternal(this._id, this._name);

  static const LEFT = const Align._insternal(1, "LEFT");
  static const CENTER = const Align._insternal(2, "CENTER");
  static const RIGHT = const Align._insternal(3, "RIGHT");

  static final _values = [LEFT, CENTER, RIGHT];

  int getId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  static Align valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      Align num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return LEFT;
  }

  static Align fromMap(Map<dynamic, dynamic> map) {
    int id = map["id"];
    //String name = map["name"];
    return Align.valueFromID(id);
  }

  Map<String, dynamic> toMap() {
    return {"id": _id, "name": _name};
  }
}

class VAlign {
  final int _id;
  final String _name;

  const VAlign._internal(this._id, this._name);

  static const TOP = const VAlign._internal(1, "TOP");
  static const MIDDLE = const VAlign._internal(2, "MIDDLE");
  static const BOTTOM = const VAlign._internal(3, "BOTTOM");

  static final _values = [TOP, MIDDLE, BOTTOM];

  int getId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  static VAlign valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      VAlign num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return TOP;
  }

  static VAlign fromMap(Map<dynamic, dynamic> map) {
    int id = map["id"];
    //String name = map["name"];
    return VAlign.valueFromID(id);
  }

  Map<String, dynamic> toMap() {
    return {"id": _id, "name": _name};
  }
}

class PjRollCase {
  final int _id;
  final String _name;

  const PjRollCase._internal(this._id, this._name);

  static const PJ_ROLLCASE_OFF = PjRollCase._internal(1, "PJ_ROLLCASE_OFF");
  static const PJ_ROLLCASE_ON = PjRollCase._internal(2, "PJ_ROLLCASE_ON");
  static const PJ_ROLLCASE_WITH_ANTICURL = PjRollCase._internal(
    3,
    "PJ_ROLLCASE_WITH_ANTICURL",
  );

  static final _values = [
    PJ_ROLLCASE_OFF,
    PJ_ROLLCASE_ON,
    PJ_ROLLCASE_WITH_ANTICURL,
  ];

  int getId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  static PjRollCase valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      PjRollCase num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return PJ_ROLLCASE_OFF;
  }

  static PjRollCase fromMap(Map<dynamic, dynamic> map) {
    int id = map["id"];
    //String name = map["name"];
    return PjRollCase.valueFromID(id);
  }

  Map<String, dynamic> toMap() {
    return {"id": _id, "name": _name};
  }
}

class PjFeedMode {
  final int _id;
  final String _name;

  const PjFeedMode._internal(this._id, this._name);

  static const PJ_FEED_MODE_FREE = const PjFeedMode._internal(
    1,
    "PJ_FEED_MODE_FREE",
  );
  static const PJ_FEED_MODE_FIXEDPAGE = const PjFeedMode._internal(
    2,
    "PJ_FEED_MODE_FIXEDPAGE",
  );
  static const PJ_FEED_MODE_ENDOFPAGE = const PjFeedMode._internal(
    3,
    "PJ_FEED_MODE_ENDOFPAGE",
  );
  static const PJ_FEED_MODE_ENDOFPAGERETRACT = const PjFeedMode._internal(
    4,
    "PJ_FEED_MODE_ENDOFPAGERETRACT",
  );

  static final _values = [
    PJ_FEED_MODE_FREE,
    PJ_FEED_MODE_FIXEDPAGE,
    PJ_FEED_MODE_ENDOFPAGE,
    PJ_FEED_MODE_ENDOFPAGERETRACT,
  ];

  int getId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  static PjFeedMode valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      PjFeedMode num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return PJ_FEED_MODE_FREE;
  }

  static PjFeedMode fromMap(Map<dynamic, dynamic> map) {
    int id = map["id"];
    //String name = map["name"];
    return PjFeedMode.valueFromID(id);
  }

  Map<String, dynamic> toMap() {
    return {"id": _id, "name": _name};
  }
}

class CheckPrintEnd {
  final int _id;
  final String _name;

  const CheckPrintEnd._internal(this._id, this._name);

  static const CPE_NO_CHECK = const CheckPrintEnd._internal(1, "CPE_NO_CHECK");
  static const CPE_SKIP_LAST = const CheckPrintEnd._internal(
    2,
    "CPE_SKIP_LAST",
  );
  static const CPE_CHECK = const CheckPrintEnd._internal(3, "CPE_CHECK");

  static final _values = [CPE_NO_CHECK, CPE_SKIP_LAST, CPE_CHECK];

  int getId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  static CheckPrintEnd valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      CheckPrintEnd num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return CPE_NO_CHECK;
  }

  static CheckPrintEnd fromMap(Map<dynamic, dynamic> map) {
    int id = map["id"];
    //String name = map["name"];
    return CheckPrintEnd.valueFromID(id);
  }

  Map<String, dynamic> toMap() {
    return {"id": _id, "name": _name};
  }
}

class ErrorCode {
  final int _id;
  final String _name;

  const ErrorCode._internal(this._id, this._name);

  static const ERROR_NONE = ErrorCode._internal(1, "ERROR_NONE");
  static const ERROR_NOT_SAME_MODEL = ErrorCode._internal(
    2,
    "ERROR_NOT_SAME_MODEL",
  );
  static const ERROR_BROTHER_PRINTER_NOT_FOUND = ErrorCode._internal(
    3,
    "ERROR_BROTHER_PRINTER_NOT_FOUND",
  );
  static const ERROR_PAPER_EMPTY = ErrorCode._internal(4, "ERROR_PAPER_EMPTY");
  static const ERROR_BATTERY_EMPTY = ErrorCode._internal(
    5,
    "ERROR_BATTERY_EMPTY",
  );
  static const ERROR_COMMUNICATION_ERROR = ErrorCode._internal(
    6,
    "ERROR_COMMUNICATION_ERROR",
  );
  static const ERROR_OVERHEAT = ErrorCode._internal(7, "ERROR_OVERHEAT");
  static const ERROR_PAPER_JAM = ErrorCode._internal(8, "ERROR_PAPER_JAM");
  static const ERROR_HIGH_VOLTAGE_ADAPTER = ErrorCode._internal(
    9,
    "ERROR_HIGH_VOLTAGE_ADAPTER",
  );
  static const ERROR_CHANGE_CASSETTE = ErrorCode._internal(
    10,
    "ERROR_CHANGE_CASSETTE",
  );
  static const ERROR_FEED_OR_CASSETTE_EMPTY = ErrorCode._internal(
    11,
    "ERROR_FEED_OR_CASSETTE_EMPTY",
  );
  static const ERROR_SYSTEM_ERROR = ErrorCode._internal(
    12,
    "ERROR_SYSTEM_ERROR",
  );
  static const ERROR_NO_CASSETTE = ErrorCode._internal(13, "ERROR_NO_CASSETTE");
  static const ERROR_WRONG_CASSETTE_DIRECT = ErrorCode._internal(
    14,
    "ERROR_WRONG_CASSETTE_DIRECT",
  );
  static const ERROR_CREATE_SOCKET_FAILED = ErrorCode._internal(
    15,
    "ERROR_CREATE_SOCKET_FAILED",
  );
  static const ERROR_CONNECT_SOCKET_FAILED = ErrorCode._internal(
    16,
    "ERROR_CONNECT_SOCKET_FAILED",
  );
  static const ERROR_GET_OUTPUT_STREAM_FAILED = ErrorCode._internal(
    17,
    "ERROR_GET_OUTPUT_STREAM_FAILED",
  );
  static const ERROR_GET_INPUT_STREAM_FAILED = ErrorCode._internal(
    18,
    "ERROR_GET_INPUT_STREAM_FAILED",
  );
  static const ERROR_CLOSE_SOCKET_FAILED = ErrorCode._internal(
    19,
    "ERROR_CLOSE_SOCKET_FAILED",
  );
  static const ERROR_OUT_OF_MEMORY = ErrorCode._internal(
    20,
    "ERROR_OUT_OF_MEMORY",
  );
  static const ERROR_SET_OVER_MARGIN = ErrorCode._internal(
    21,
    "ERROR_SET_OVER_MARGIN",
  );
  static const ERROR_NO_SD_CARD = ErrorCode._internal(22, "ERROR_NO_SD_CARD");
  static const ERROR_FILE_NOT_SUPPORTED = ErrorCode._internal(
    23,
    "ERROR_FILE_NOT_SUPPORTED",
  );
  static const ERROR_EVALUATION_TIMEUP = ErrorCode._internal(
    24,
    "ERROR_EVALUATION_TIMEUP",
  );
  static const ERROR_WRONG_CUSTOM_INFO = ErrorCode._internal(
    25,
    "ERROR_WRONG_CUSTOM_INFO",
  );
  static const ERROR_NO_ADDRESS = ErrorCode._internal(26, "ERROR_NO_ADDRESS");
  static const ERROR_NOT_MATCH_ADDRESS = ErrorCode._internal(
    27,
    "ERROR_NOT_MATCH_ADDRESS",
  );
  static const ERROR_FILE_NOT_FOUND = ErrorCode._internal(
    28,
    "ERROR_FILE_NOT_FOUND",
  );
  static const ERROR_TEMPLATE_FILE_NOT_MATCH_MODEL = ErrorCode._internal(
    29,
    "ERROR_TEMPLATE_FILE_NOT_MATCH_MODEL",
  );
  static const ERROR_TEMPLATE_NOT_TRANS_MODEL = ErrorCode._internal(
    30,
    "ERROR_TEMPLATE_NOT_TRANS_MODEL",
  );
  static const ERROR_COVER_OPEN = ErrorCode._internal(31, "ERROR_COVER_OPEN");
  static const ERROR_WRONG_LABEL = ErrorCode._internal(32, "ERROR_WRONG_LABEL");
  static const ERROR_PORT_NOT_SUPPORTED = ErrorCode._internal(
    33,
    "ERROR_PORT_NOT_SUPPORTED",
  );
  static const ERROR_WRONG_TEMPLATE_KEY = ErrorCode._internal(
    34,
    "ERROR_WRONG_TEMPLATE_KEY",
  );
  static const ERROR_BUSY = ErrorCode._internal(35, "ERROR_BUSY");
  static const ERROR_TEMPLATE_NOT_PRINT_MODEL = ErrorCode._internal(
    36,
    "ERROR_TEMPLATE_NOT_PRINT_MODEL",
  );
  static const ERROR_CANCEL = ErrorCode._internal(37, "ERROR_CANCEL");
  static const ERROR_PRINTER_SETTING_NOT_SUPPORTED = ErrorCode._internal(
    38,
    "ERROR_PRINTER_SETTING_NOT_SUPPORTED",
  );
  static const ERROR_INVALID_PARAMETER = ErrorCode._internal(
    39,
    "ERROR_INVALID_PARAMETER",
  );
  static const ERROR_INTERNAL_ERROR = ErrorCode._internal(
    40,
    "ERROR_INTERNAL_ERROR",
  );
  static const ERROR_TEMPLATE_NOT_CONTROL_MODEL = ErrorCode._internal(
    41,
    "ERROR_TEMPLATE_NOT_CONTROL_MODEL",
  );
  static const ERROR_TEMPLATE_NOT_EXIST = ErrorCode._internal(
    42,
    "ERROR_TEMPLATE_NOT_EXIST",
  );
  static const ERROR_BUFFER_FULL = ErrorCode._internal(44, "ERROR_BUFFER_FULL");
  static const ERROR_TUBE_EMPTY = ErrorCode._internal(45, "ERROR_TUBE_EMPTY");
  static const ERROR_TUBE_RIBBON_EMPTY = ErrorCode._internal(
    46,
    "ERROR_TUBE_RIBBON_EMPTY",
  );
  static const ERROR_UPDATE_FRIM_NOT_SUPPORTED = ErrorCode._internal(
    47,
    "ERROR_UPDATE_FRIM_NOT_SUPPORTED",
  );
  static const ERROR_OS_VERSION_NOT_SUPPORTED = ErrorCode._internal(
    48,
    "ERROR_OS_VERSION_NOT_SUPPORTED",
  );
  static const ERROR_RESOLUTION_MODE = ErrorCode._internal(
    49,
    "ERROR_RESOLUTION_MODE",
  );
  static const ERROR_POWER_CABLE_UNPLUGGING = ErrorCode._internal(
    50,
    "ERROR_POWER_CABLE_UNPLUGGING",
  );
  static const ERROR_BATTERY_TROUBLE = ErrorCode._internal(
    51,
    "ERROR_BATTERY_TROUBLE",
  );
  static const ERROR_UNSUPPORTED_MEDIA = ErrorCode._internal(
    52,
    "ERROR_UNSUPPORTED_MEDIA",
  );
  static const ERROR_TUBE_CUTTER = ErrorCode._internal(53, "ERROR_TUBE_CUTTER");
  static const ERROR_UNSUPPORTED_TWO_COLOR = ErrorCode._internal(
    54,
    "ERROR_UNSUPPORTED_TWO_COLOR",
  );
  static const ERROR_UNSUPPORTED_MONO_COLOR = ErrorCode._internal(
    55,
    "ERROR_UNSUPPORTED_MONO_COLOR",
  );
  static const ERROR_MINIMUM_LENGTH_LIMIT = ErrorCode._internal(
    56,
    "ERROR_MINIMUM_LENGTH_LIMIT",
  );
  static const ERROR_WORKPATH_NOT_SET = ErrorCode._internal(
    57,
    "ERROR_WORKPATH_NOT_SET",
  );
  // Another_Brother specific error. Sent when the Android device does not have storage permissions granted.
  static const ERROR_STORAGE_PERMISSION_NOT_GRANTED = ErrorCode._internal(
    9999,
    "ERROR_STORAGE_PERMISSION_NOT_GRANTED",
  );

  static final _values = [
    ERROR_NONE,
    ERROR_NOT_SAME_MODEL,
    ERROR_BROTHER_PRINTER_NOT_FOUND,
    ERROR_PAPER_EMPTY,
    ERROR_BATTERY_EMPTY,
    ERROR_COMMUNICATION_ERROR,
    ERROR_OVERHEAT,
    ERROR_PAPER_JAM,
    ERROR_HIGH_VOLTAGE_ADAPTER,
    ERROR_CHANGE_CASSETTE,
    ERROR_FEED_OR_CASSETTE_EMPTY,
    ERROR_SYSTEM_ERROR,
    ERROR_NO_CASSETTE,
    ERROR_WRONG_CASSETTE_DIRECT,
    ERROR_CREATE_SOCKET_FAILED,
    ERROR_CONNECT_SOCKET_FAILED,
    ERROR_GET_OUTPUT_STREAM_FAILED,
    ERROR_GET_INPUT_STREAM_FAILED,
    ERROR_CLOSE_SOCKET_FAILED,
    ERROR_OUT_OF_MEMORY,
    ERROR_SET_OVER_MARGIN,
    ERROR_NO_SD_CARD,
    ERROR_FILE_NOT_SUPPORTED,
    ERROR_EVALUATION_TIMEUP,
    ERROR_WRONG_CUSTOM_INFO,
    ERROR_NO_ADDRESS,
    ERROR_NOT_MATCH_ADDRESS,
    ERROR_FILE_NOT_FOUND,
    ERROR_TEMPLATE_FILE_NOT_MATCH_MODEL,
    ERROR_TEMPLATE_NOT_TRANS_MODEL,
    ERROR_COVER_OPEN,
    ERROR_WRONG_LABEL,
    ERROR_PORT_NOT_SUPPORTED,
    ERROR_WRONG_TEMPLATE_KEY,
    ERROR_BUSY,
    ERROR_TEMPLATE_NOT_PRINT_MODEL,
    ERROR_CANCEL,
    ERROR_PRINTER_SETTING_NOT_SUPPORTED,
    ERROR_INVALID_PARAMETER,
    ERROR_INTERNAL_ERROR,
    ERROR_TEMPLATE_NOT_CONTROL_MODEL,
    ERROR_TEMPLATE_NOT_EXIST,
    ERROR_BUFFER_FULL,
    ERROR_TUBE_EMPTY,
    ERROR_TUBE_RIBBON_EMPTY,
    ERROR_UPDATE_FRIM_NOT_SUPPORTED,
    ERROR_OS_VERSION_NOT_SUPPORTED,
    ERROR_RESOLUTION_MODE,
    ERROR_POWER_CABLE_UNPLUGGING,
    ERROR_BATTERY_TROUBLE,
    ERROR_UNSUPPORTED_MEDIA,
    ERROR_TUBE_CUTTER,
    ERROR_UNSUPPORTED_TWO_COLOR,
    ERROR_UNSUPPORTED_MONO_COLOR,
    ERROR_MINIMUM_LENGTH_LIMIT,
    ERROR_WORKPATH_NOT_SET,
    ERROR_STORAGE_PERMISSION_NOT_GRANTED,
  ];

  int getId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  static int getItemId(index) {
    if (index < 0 || index > _values.length) {
      return ERROR_INTERNAL_ERROR.getId();
    }

    return _values[index].getId();
  }

  static ErrorCode valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      ErrorCode num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return ERROR_INTERNAL_ERROR;
  }

  static ErrorCode valueFromName(String name) {
    for (int i = 0; i < _values.length; ++i) {
      ErrorCode num = _values[i];
      if (num.getName() == name) {
        return num;
      }
    }
    return ERROR_INTERNAL_ERROR;
  }

  static int ordinalFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      ErrorCode num = _values[i];
      if (num.getId() == id) {
        return i;
      }
    }
    return -1;
  }

  static ErrorCode fromMap(Map<dynamic, dynamic> map) {
    //int id = map["id"];
    String name = map["name"];
    return ErrorCode.valueFromName(name);
  }

  Map<String, dynamic> toMap() {
    return {"id": _id, "name": _name};
  }

  static List<ErrorCode> getValues() => List.from(_values);
}

class Msg {
  final int _id;

  const Msg._internal(this._id);

  static const MESSAGE_START_COMMUNICATION = Msg._internal(1);
  static const MESSAGE_START_CONNECT = Msg._internal(2);
  static const MESSAGE_END_CONNECTED = Msg._internal(3);
  static const MESSAGE_START_GET_OUTPUT_STREAM = Msg._internal(4);
  static const MESSAGE_END_GET_OUTPUT_STREAM = Msg._internal(5);
  static const MESSAGE_START_GET_INPUT_STREAM = Msg._internal(6);
  static const MESSAGE_END_GET_INPUT_STREAM = Msg._internal(7);
  static const MESSAGE_START_SEND_STATUS_REQUEST = Msg._internal(8);
  static const MESSAGE_END_SEND_STATUS_REQUEST = Msg._internal(9);
  static const MESSAGE_START_READ_PRINTER_STATUS = Msg._internal(10);
  static const MESSAGE_END_READ_PRINTER_STATUS = Msg._internal(11);
  static const MESSAGE_START_CREATE_DATA = Msg._internal(12);
  static const MESSAGE_END_CREATE_DATA = Msg._internal(13);
  static const MESSAGE_START_SEND_DATA = Msg._internal(14);
  static const MESSAGE_END_SEND_DATA = Msg._internal(15);
  static const MESSAGE_START_SEND_TEMPLATE = Msg._internal(16);
  static const MESSAGE_END_SEND_TEMPLATE = Msg._internal(17);
  static const MESSAGE_START_SOCKET_CLOSE = Msg._internal(18);
  static const MESSAGE_END_SOCKET_CLOSE = Msg._internal(19);
  static const MESSAGE_END_COMMUNICATION = Msg._internal(20);
  static const MESSAGE_PRINT_COMPLETE = Msg._internal(21);
  static const MESSAGE_PRINT_ERROR = Msg._internal(22);
  static const MESSAGE_PAPER_EMPTY = Msg._internal(23);
  static const MESSAGE_START_COOLING = Msg._internal(24);
  static const MESSAGE_END_COOLING = Msg._internal(25);
  static const MESSAGE_PREPARATION = Msg._internal(26);
  static const MESSAGE_WAIT_PEEL = Msg._internal(27);
  static const MESSAGE_START_UPDATE_BLUETOOTH_SETTING = Msg._internal(28);
  static const MESSAGE_END_UPDATE_BLUETOOTH_SETTING = Msg._internal(29);
  static const MESSAGE_START_GET_BLUETOOTH_SETTING = Msg._internal(30);
  static const MESSAGE_END_GET_BLUETOOTH_SETTING = Msg._internal(31);
  static const MESSAGE_START_GET_TEMPLATE_LIST = Msg._internal(32);
  static const MESSAGE_END_GET_TEMPLATE_LIST = Msg._internal(33);
  static const MESSAGE_START_REMOVE_TEMPLATE_LIST = Msg._internal(34);
  static const MESSAGE_END_REMOVE_TEMPLATE_LIST = Msg._internal(35);
  static const MESSAGE_CANCEL = Msg._internal(36);
  static const MESSAGE_START_TRANSFER_FIRM = Msg._internal(37);
  static const MESSAGE_END_TRANSFER_FIRM = Msg._internal(38);
  static const MESSAGE_ERROR = Msg._internal(255);

  static final _values = [
    MESSAGE_START_COMMUNICATION,
    MESSAGE_START_CONNECT,
    MESSAGE_END_CONNECTED,
    MESSAGE_START_GET_OUTPUT_STREAM,
    MESSAGE_END_GET_OUTPUT_STREAM,
    MESSAGE_START_GET_INPUT_STREAM,
    MESSAGE_END_GET_INPUT_STREAM,
    MESSAGE_START_SEND_STATUS_REQUEST,
    MESSAGE_END_SEND_STATUS_REQUEST,
    MESSAGE_START_READ_PRINTER_STATUS,
    MESSAGE_END_READ_PRINTER_STATUS,
    MESSAGE_START_CREATE_DATA,
    MESSAGE_END_CREATE_DATA,
    MESSAGE_START_SEND_DATA,
    MESSAGE_END_SEND_DATA,
    MESSAGE_START_SEND_TEMPLATE,
    MESSAGE_END_SEND_TEMPLATE,
    MESSAGE_START_SOCKET_CLOSE,
    MESSAGE_END_SOCKET_CLOSE,
    MESSAGE_END_COMMUNICATION,
    MESSAGE_PRINT_COMPLETE,
    MESSAGE_PRINT_ERROR,
    MESSAGE_PAPER_EMPTY,
    MESSAGE_START_COOLING,
    MESSAGE_END_COOLING,
    MESSAGE_PREPARATION,
    MESSAGE_WAIT_PEEL,
    MESSAGE_START_UPDATE_BLUETOOTH_SETTING,
    MESSAGE_END_UPDATE_BLUETOOTH_SETTING,
    MESSAGE_START_GET_BLUETOOTH_SETTING,
    MESSAGE_END_GET_BLUETOOTH_SETTING,
    MESSAGE_START_GET_TEMPLATE_LIST,
    MESSAGE_END_GET_TEMPLATE_LIST,
    MESSAGE_START_REMOVE_TEMPLATE_LIST,
    MESSAGE_END_REMOVE_TEMPLATE_LIST,
    MESSAGE_CANCEL,
    MESSAGE_START_TRANSFER_FIRM,
    MESSAGE_END_TRANSFER_FIRM,
    MESSAGE_ERROR,
  ];

  int getId() {
    return _id;
  }

  static int getItemId(index) {
    if (index < 0 || index > _values.length) {
      return MESSAGE_ERROR.getId();
    }

    return _values[index].getId();
  }

  static Msg valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      Msg num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return MESSAGE_ERROR;
  }

  static int ordinalFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      Msg num = _values[i];
      if (num.getId() == id) {
        return i;
      }
    }
    return -1;
  }

  static Msg fromMap(Map<dynamic, dynamic> map) {
    int id = map["id"];
    return Msg.valueFromID(id);
  }

  Map<String, dynamic> toMap() {
    return {"id": _id};
  }
}

class PrinterSettingItem {
  final int _id;
  final String _name;
  const PrinterSettingItem._internal(this._id, this._name);

  static const NET_BOOTMODE = PrinterSettingItem._internal(1, "NET_BOOTMODE");
  static const NET_INTERFACE = PrinterSettingItem._internal(2, "NET_INTERFACE");
  static const NET_IPV4_BOOTMETHOD = PrinterSettingItem._internal(
    5,
    "NET_IPV4_BOOTMETHOD",
  );
  static const NET_STATIC_IPV4ADDRESS = PrinterSettingItem._internal(
    6,
    "NET_STATIC_IPV4ADDRESS",
  );
  static const NET_SUBNETMASK = PrinterSettingItem._internal(
    7,
    "NET_SUBNETMASK",
  );
  static const NET_GATEWAY = PrinterSettingItem._internal(8, "NET_GATEWAY");
  static const NET_DNS_IPV4_BOOTMETHOD = PrinterSettingItem._internal(
    9,
    "NET_DNS_IPV4_BOOTMETHOD",
  );
  static const NET_PRIMARY_DNS_IPV4ADDRESS = PrinterSettingItem._internal(
    10,
    "NET_PRIMARY_DNS_IPV4ADDRESS",
  );
  static const NET_SECOND_DNS_IPV4ADDRESS = PrinterSettingItem._internal(
    11,
    "NET_SECOND_DNS_IPV4ADDRESS",
  );
  static const NET_USED_IPV6 = PrinterSettingItem._internal(3, "NET_USED_IPV6");
  static const NET_PRIORITY_IPV6 = PrinterSettingItem._internal(
    4,
    "NET_PRIORITY_IPV6",
  );
  static const NET_IPV6_BOOTMETHOD = PrinterSettingItem._internal(
    12,
    "NET_IPV6_BOOTMETHOD",
  );
  static const NET_STATIC_IPV6ADDRESS = PrinterSettingItem._internal(
    13,
    "NET_STATIC_IPV6ADDRESS",
  );
  static const NET_PRIMARY_DNS_IPV6ADDRESS = PrinterSettingItem._internal(
    14,
    "NET_PRIMARY_DNS_IPV6ADDRESS",
  );
  static const NET_SECOND_DNS_IPV6ADDRESS = PrinterSettingItem._internal(
    15,
    "NET_SECOND_DNS_IPV6ADDRESS",
  );
  static const NET_IPV6ADDRESS_LIST = PrinterSettingItem._internal(
    16,
    "NET_IPV6ADDRESS_LIST",
  );
  static const NET_COMMUNICATION_MODE = PrinterSettingItem._internal(
    17,
    "NET_COMMUNICATION_MODE",
  );
  static const NET_SSID = PrinterSettingItem._internal(18, "NET_SSID");
  static const NET_CHANNEL = PrinterSettingItem._internal(19, "NET_CHANNEL");
  static const NET_AUTHENTICATION_METHOD = PrinterSettingItem._internal(
    20,
    "NET_AUTHENTICATION_METHOD",
  );
  static const NET_ENCRYPTIONMODE = PrinterSettingItem._internal(
    21,
    "NET_ENCRYPTIONMODE",
  );
  static const NET_WEPKEY = PrinterSettingItem._internal(22, "NET_WEPKEY");
  static const NET_PASSPHRASE = PrinterSettingItem._internal(
    23,
    "NET_PASSPHRASE",
  );
  static const NET_USER_ID = PrinterSettingItem._internal(24, "NET_USER_ID");
  static const NET_PASSWORD = PrinterSettingItem._internal(25, "NET_PASSWORD");
  static const NET_NODENAME = PrinterSettingItem._internal(26, "NET_NODENAME");
  static const WIRELESSDIRECT_KEY_CREATE_MODE = PrinterSettingItem._internal(
    27,
    "WIRELESSDIRECT_KEY_CREATE_MODE",
  );
  static const WIRELESSDIRECT_SSID = PrinterSettingItem._internal(
    28,
    "WIRELESSDIRECT_SSID",
  );
  static const WIRELESSDIRECT_NETWORK_KEY = PrinterSettingItem._internal(
    29,
    "WIRELESSDIRECT_NETWORK_KEY",
  );
  static const BT_ISDISCOVERABLE = PrinterSettingItem._internal(
    30,
    "BT_ISDISCOVERABLE",
  );
  static const BT_DEVICENAME = PrinterSettingItem._internal(
    31,
    "BT_DEVICENAME",
  );
  static const BT_BOOTMODE = PrinterSettingItem._internal(34, "BT_BOOTMODE");
  static const PRINT_JPEG_HALFTONE = PrinterSettingItem._internal(
    37,
    "PRINT_JPEG_HALFTONE",
  );
  static const PRINT_JPEG_SCALE = PrinterSettingItem._internal(
    38,
    "PRINT_JPEG_SCALE",
  );
  static const PRINT_DENSITY = PrinterSettingItem._internal(
    39,
    "PRINT_DENSITY",
  );
  static const PRINT_SPEED = PrinterSettingItem._internal(40, "PRINT_SPEED");
  static const PRINTER_POWEROFFTIME = PrinterSettingItem._internal(
    35,
    "PRINTER_POWEROFFTIME",
  );
  static const PRINTER_POWEROFFTIME_BATTERY = PrinterSettingItem._internal(
    36,
    "PRINTER_POWEROFFTIME_BATTERY",
  );
  static const BT_AUTO_CONNECTION = PrinterSettingItem._internal(
    44,
    "BT_AUTO_CONNECTION",
  );
  static const RESET = PrinterSettingItem._internal(254, "RESET");
  static const UNSUPPORTED = PrinterSettingItem._internal(255, "UNSUPPORTED");

  static final _values = [
    NET_BOOTMODE,
    NET_INTERFACE,
    NET_IPV4_BOOTMETHOD,
    NET_STATIC_IPV4ADDRESS,
    NET_SUBNETMASK,
    NET_GATEWAY,
    NET_DNS_IPV4_BOOTMETHOD,
    NET_PRIMARY_DNS_IPV4ADDRESS,
    NET_SECOND_DNS_IPV4ADDRESS,
    NET_USED_IPV6,
    NET_PRIORITY_IPV6,
    NET_IPV6_BOOTMETHOD,
    NET_STATIC_IPV6ADDRESS,
    NET_PRIMARY_DNS_IPV6ADDRESS,
    NET_SECOND_DNS_IPV6ADDRESS,
    NET_IPV6ADDRESS_LIST,
    NET_COMMUNICATION_MODE,
    NET_SSID,
    NET_CHANNEL,
    NET_AUTHENTICATION_METHOD,
    NET_ENCRYPTIONMODE,
    NET_WEPKEY,
    NET_PASSPHRASE,
    NET_USER_ID,
    NET_PASSWORD,
    NET_NODENAME,
    WIRELESSDIRECT_KEY_CREATE_MODE,
    WIRELESSDIRECT_SSID,
    WIRELESSDIRECT_NETWORK_KEY,
    BT_ISDISCOVERABLE,
    BT_DEVICENAME,
    BT_BOOTMODE,
    PRINT_JPEG_HALFTONE,
    PRINT_JPEG_SCALE,
    PRINT_DENSITY,
    PRINT_SPEED,
    PRINTER_POWEROFFTIME,
    PRINTER_POWEROFFTIME_BATTERY,
    BT_AUTO_CONNECTION,
    RESET,
    UNSUPPORTED,
  ];

  int getId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  static int getItemId(index) {
    if (index < 0 || index > _values.length) {
      return UNSUPPORTED.getId();
    }

    return _values[index].getId();
  }

  static PrinterSettingItem valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      PrinterSettingItem num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return UNSUPPORTED;
  }

  static PrinterSettingItem valueFromName(String name) {
    for (int i = 0; i < _values.length; ++i) {
      PrinterSettingItem num = _values[i];
      if (num.getName() == name) {
        return num;
      }
    }
    return UNSUPPORTED;
  }

  static int ordinalFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      PrinterSettingItem num = _values[i];
      if (num.getId() == id) {
        return i;
      }
    }
    return -1;
  }

  static PrinterSettingItem fromMap(Map<dynamic, dynamic> map) {
    //int id = map["id"];
    String name = map["name"];
    return PrinterSettingItem.valueFromName(name);
  }

  Map<String, dynamic> toMap() {
    return {"id": _id, "name": _name};
  }

  @override
  String toString() {
    return _name;
  }
}

class PrintQuality {
  final int _id;
  final String _name;

  const PrintQuality._internal(this._id, this._name);

  static const LOW_RESOLUTION = PrintQuality._internal(1, "LOW_RESOLUTION");
  static const NORMAL = PrintQuality._internal(2, "NORMAL");
  static const DOUBLE_SPEED = PrintQuality._internal(3, "DOUBLE_SPEED");
  static const HIGH_RESOLUTION = PrintQuality._internal(4, "HIGH_RESOLUTION");

  static final _values = [
    LOW_RESOLUTION,
    NORMAL,
    DOUBLE_SPEED,
    HIGH_RESOLUTION,
  ];

  int getId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  static PrintQuality valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      PrintQuality num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return NORMAL;
  }

  static PrintQuality fromMap(Map<dynamic, dynamic> map) {
    int id = map["id"];
    //String name = map["name"];
    return PrintQuality.valueFromID(id);
  }

  Map<String, dynamic> toMap() {
    return {"id": _id, "name": _name};
  }
}

class PjPaperKind {
  final int _id;
  final String _name;

  const PjPaperKind._internal(this._id, this._name);

  static const PJ_ROLL = PjPaperKind._internal(1, "PJ_ROLL");
  static const PJ_CUT_PAPER = PjPaperKind._internal(2, "PJ_CUT_PAPER");

  static final _values = [PJ_ROLL, PJ_CUT_PAPER];

  int getId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  static PjPaperKind valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      PjPaperKind num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return PJ_ROLL;
  }

  static PjPaperKind fromMap(Map<dynamic, dynamic> map) {
    int id = map["id"];
    //String name = map["name"];
    return PjPaperKind.valueFromID(id);
  }

  Map<String, dynamic> toMap() {
    return {"id": _id, "name": _name};
  }
}

class Margin {
  final int top;
  final int left;

  const Margin({this.top = 0, this.left = 0});

  static Margin fromMap(Map<dynamic, dynamic> map) {
    return Margin(top: map["top"], left: map["left"]);
  }

  Map<String, dynamic> toMap() {
    return {"top": top, "left": left};
  }
}

class PrinterInfo {
  Model printerModel = Model.PJ_663;
  Port port;
  String ipAddress;
  String macAddress;
  String _localName;
  String _lastConnectedAddress;
  Orientation orientation;
  int numberOfCopies;
  PrintMode printMode;
  double scaleValue;
  Halftone halftone;
  int thresholdingValue;
  Align align;
  VAlign valign;
  Margin margin;
  bool skipStatusCheck;
  CheckPrintEnd checkPrintEnd;
  String savePrnPath;
  bool overwrite;
  bool enabledTethering;
  bool softFocusing;
  bool trimTapeAfterData;
  bool rawMode;
  PaperSize paperSize;
  String customPaper;
  ACustomPaper? binCustomPaper;

  CustomPaperInfo? customPaperInfo;
  int labelNameIndex;
  ALabelName _labelName;
  bool pjCarbon;
  int pjDensity;
  PjFeedMode pjFeedMode;
  int pjSpeed;
  Align paperPosition;
  int customPaperWidth;
  int customPaperLength;
  int customFeed;
  PjRollCase rollPrinterCase;
  int rjDensity;
  bool rotate180;
  bool peelMode;
  bool isAutoCut;
  bool isCutAtEnd;
  bool isSpecialTape;
  bool isHalfCut;
  bool mode9;
  PrintQuality printQuality;
  bool mirrorPrint;
  TimeoutSetting timeout = new TimeoutSetting();
  bool dashLine;
  bool isLabelEndCut;
  bool isCutMark;
  int labelMargin;
  String workPath;
  PjPaperKind pjPaperKind;
  bool useLegacyHalftoneEngine;
  bool banishMargin;
  bool useCopyCommandInTemplatePrint;

  PrinterInfo({
    Model? printerModel,
    this.port = Port.BLUETOOTH,
    this.ipAddress = "",
    this.macAddress = "",
    localName = "",
    lastConnectedAddress = "",
    this.paperSize = PaperSize.A4,
    this.orientation = Orientation.PORTRAIT,
    this.numberOfCopies = 1,
    this.halftone = Halftone.PATTERNDITHER,
    this.printMode = PrintMode.FIT_TO_PAGE,
    this.align = Align.LEFT,
    this.valign = VAlign.TOP,
    this.margin = const Margin(top: 0, left: 0),
    this.pjCarbon = false,
    this.pjDensity = 5,
    this.pjFeedMode = PjFeedMode.PJ_FEED_MODE_FIXEDPAGE,
    this.customPaperWidth = 0,
    this.customPaperLength = 0,
    this.customFeed = 0,
    this.rjDensity = 0,
    this.rotate180 = false,
    this.peelMode = false,
    this.mirrorPrint = false,
    this.paperPosition = Align.CENTER,
    this.isAutoCut = true,
    this.isCutAtEnd = true,
    this.mode9 = true,
    this.skipStatusCheck = false,
    this.checkPrintEnd = CheckPrintEnd.CPE_CHECK,
    this.rollPrinterCase = PjRollCase.PJ_ROLLCASE_OFF,
    this.pjSpeed = 2,
    this.thresholdingValue = 127,
    //this.timeout = new TimeoutSetting(),
    this.dashLine = false,
    this.savePrnPath = "",
    this.overwrite = true,
    this.isHalfCut = false,
    this.isSpecialTape = false,
    this.labelNameIndex = -1,
    this.customPaper = "",
    this.binCustomPaper = null,
    this.customPaperInfo = null,
    this.isLabelEndCut = false,
    this.printQuality = PrintQuality.NORMAL,
    this.labelMargin = 0,
    this.scaleValue = 1.0,
    this.isCutMark = false,
    this.softFocusing = false,
    this.trimTapeAfterData = false,
    this.enabledTethering = false,
    this.rawMode = false,
    this.workPath = "",
    this.pjPaperKind = PjPaperKind.PJ_CUT_PAPER,
    this.useLegacyHalftoneEngine = false,
    this.banishMargin = false,
    this.useCopyCommandInTemplatePrint = false,
  }) : this.printerModel = printerModel == null ? Model.PJ_663 : printerModel,
       this._lastConnectedAddress = "",
       this._localName = "",
       _labelName = QL700.W62;

  String getLastConnectedAddress() {
    return this._lastConnectedAddress;
  }

  void setLastConnectedAddress(String setAddress) {
    this._lastConnectedAddress = setAddress;
  }

  String getLocalName() {
    return this._localName;
  }

  void setLocalName(String setName) {
    if (setName != this._localName) {
      this._localName = setName;
      this._lastConnectedAddress = "";
    }
  }

  ACustomPaper? getCustomPaper() => binCustomPaper;

  static PrinterInfo fromMap(Map<dynamic, dynamic> map) {
    Model model = Model.fromMap(map["printerModel"]);
    TimeoutSetting timeout = TimeoutSetting.fromMap(map["timeout"]);
    PrinterInfo info = PrinterInfo(
      printerModel: model,
      port: Port.fromMap(map["port"]),
      ipAddress: map["ipAddress"],
      macAddress: map["macAddress"],
      localName: map["localName"],
      lastConnectedAddress: map["lastConnectedAddress"],
      paperSize: PaperSize.fromMap(map["paperSize"]),
      orientation: Orientation.fromMap(map["orientation"]),
      numberOfCopies: map["numberOfCopies"],
      halftone: Halftone.fromMap(map["halftone"]),
      printMode: PrintMode.fromMap(map["printMode"]),
      align: Align.fromMap(map["align"]),
      valign: VAlign.fromMap(map["valign"]),
      margin: Margin.fromMap(map["margin"]),
      pjCarbon: map["pjCarbon"],
      pjDensity: map["pjDensity"],
      pjFeedMode: PjFeedMode.fromMap(map["pjFeedMode"]),
      customPaperWidth: map["customPaperWidth"],
      customPaperLength: map["customPaperLength"],
      customFeed: map["customFeed"],
      rjDensity: map["rjDensity"],
      rotate180: map["rotate180"],
      peelMode: map["peelMode"],
      mirrorPrint: map["mirrorPrint"],
      paperPosition: Align.fromMap(map["paperPosition"]),
      isAutoCut: map["isAutoCut"],
      isCutAtEnd: map["isCutAtEnd"],
      mode9: map["mode9"],
      skipStatusCheck: map["skipStatusCheck"],
      checkPrintEnd: CheckPrintEnd.fromMap(map["checkPrintEnd"]),
      rollPrinterCase: PjRollCase.fromMap(map["rollPrinterCase"]),
      pjSpeed: map["pjSpeed"],
      thresholdingValue: map["thresholdingValue"],
      //this.timeout = new TimeoutSetting(),
      dashLine: map["dashLine"],
      savePrnPath: map["savePrnPath"],
      overwrite: map["overwrite"],
      isHalfCut: map["isHalfCut"],
      isSpecialTape: map["isSpecialTape"],
      labelNameIndex: map["labelNameIndex"],
      customPaper: map["customPaper"],
      //binCustomPaper: map["binCustomPaper"],
      customPaperInfo: CustomPaperInfo.fromMap(map["customPaperInfo"]),
      isLabelEndCut: map["isLabelEndCut"],
      printQuality: PrintQuality.fromMap(map["printQuality"]),
      labelMargin: map["labelMargin"],
      scaleValue: map["scaleValue"],
      isCutMark: map["isCutMark"],
      softFocusing: map["softFocusing"],
      trimTapeAfterData: map["trimTapeAfterData"],
      enabledTethering: map["enabledTethering"],
      rawMode: map["rawMode"],
      workPath: map["workPath"],
      pjPaperKind: PjPaperKind.fromMap(map["pjPaperKind"]),
      useLegacyHalftoneEngine: map["useLegacyHalftoneEngine"],
      banishMargin: map["banishMargin"],
      useCopyCommandInTemplatePrint: map["useCopyCommandInTemplatePrint"],
    );
    info.timeout = timeout;
    return info;
  }

  Map<String, dynamic> toMap() {
    return {
      "printerModel": printerModel.toMap(),
      "port": port.toMap(),
      "ipAddress": ipAddress,
      "macAddress": macAddress,
      "localName": _localName,
      "lastConnectedAddress": _lastConnectedAddress,
      "paperSize": paperSize.toMap(),
      "orientation": orientation.toMap(),
      "numberOfCopies": numberOfCopies,
      "halftone": halftone.toMap(),
      "printMode": printMode.toMap(),
      "align": align.toMap(),
      "valign": valign.toMap(),
      "margin": margin.toMap(),
      "pjCarbon": pjCarbon,
      "pjDensity": pjDensity,
      "pjFeedMode": pjFeedMode.toMap(),
      "customPaperWidth": customPaperWidth,
      "customPaperLength": customPaperLength,
      "customFeed": customFeed,
      "rjDensity": rjDensity,
      "rotate180": rotate180,
      "peelMode": peelMode,
      "mirrorPrint": mirrorPrint,
      "paperPosition": paperPosition.toMap(),
      "isAutoCut": isAutoCut,
      "isCutAtEnd": isCutAtEnd,
      "mode9": mode9,
      "skipStatusCheck": skipStatusCheck,
      "checkPrintEnd": checkPrintEnd.toMap(),
      "rollPrinterCase": rollPrinterCase.toMap(),
      "pjSpeed": pjSpeed,
      "thresholdingValue": thresholdingValue,
      "timeout": timeout.toMap(),
      "dashLine": dashLine,
      "savePrnPath": savePrnPath,
      "overwrite": overwrite,
      "isHalfCut": isHalfCut,
      "isSpecialTape": isSpecialTape,
      "labelNameIndex": labelNameIndex,
      "customPaper": customPaper,
      "binCustomPaper": binCustomPaper != null ? binCustomPaper?.toMap() : null,
      "customPaperInfo": this.customPaperInfo?.toMap(),
      "isLabelEndCut": isLabelEndCut,
      "printQuality": printQuality.toMap(),
      "labelMargin": labelMargin,
      "scaleValue": scaleValue,
      "isCutMark": isCutMark,
      "softFocusing": softFocusing,
      "trimTapeAfterData": trimTapeAfterData,
      "enabledTethering": enabledTethering,
      "rawMode": rawMode,
      "workPath": workPath,
      "pjPaperKind": pjPaperKind.toMap(),
      "useLegacyHalftoneEngine": useLegacyHalftoneEngine,
      "banishMargin": banishMargin,
      "useCopyCommandInTemplatePrint": useCopyCommandInTemplatePrint,
      "labelName": _labelName.toMap(),
    };
  }

  /*
  CustomPaperInfo? getCustomPaperInfo() {
    return this.customPaperInfo;
  }*/
}

class BatteryTernary {
  final int _id;
  final String _name;

  const BatteryTernary._internal(this._id, this._name);

  static const Yes = BatteryTernary._internal(1, "Yes");
  static const No = BatteryTernary._internal(0, "No");
  static const Unknown = BatteryTernary._internal(-1, "Unknown");

  static final _values = [Yes, No, Unknown];

  int getId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  static int getItemId(index) {
    if (index < 0 || index > _values.length) {
      return Unknown.getId();
    }

    return _values[index].getId();
  }

  static BatteryTernary valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      BatteryTernary num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return Unknown;
  }

  static BatteryTernary valueFromName(String name) {
    for (int i = 0; i < _values.length; ++i) {
      BatteryTernary num = _values[i];
      if (num.getName() == name) {
        return num;
      }
    }
    return Unknown;
  }

  static int ordinalFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      BatteryTernary num = _values[i];
      if (num.getId() == id) {
        return i;
      }
    }
    return -1;
  }

  static BatteryTernary fromMap(Map<dynamic, dynamic> map) {
    //int id = map["id"];
    String name = map["name"];
    return BatteryTernary.valueFromName(name);
  }

  Map<String, dynamic> toMap() {
    return {"id": this._id, "name": this._name};
  }
}

class PrinterStatus {
  Uint8List _statusBytes;
  ErrorCode errorCode;

  /** @deprecated */
  int batteryLevel;
  int batteryResidualQuantityLevel;
  int maxOfBatteryResidualQuantityLevel;
  BatteryTernary isACConnected;
  BatteryTernary isBatteryMounted;
  LabelColor labelColor = LabelColor.UNSUPPORT;
  LabelColor labelFontColor = LabelColor.UNSUPPORT;
  int labelId;
  int labelType;

  PrinterStatus({
    Uint8List? statusBytes,
    this.errorCode = ErrorCode.ERROR_NONE,
    this.labelId = -1,
    this.labelType = -1,
    this.isACConnected = BatteryTernary.Unknown,
    this.isBatteryMounted = BatteryTernary.Unknown,
    this.batteryLevel = -1,
    this.batteryResidualQuantityLevel = -1,
    this.maxOfBatteryResidualQuantityLevel = -1,
  }) : this._statusBytes = statusBytes == null
           ? new Uint8List(32)
           : statusBytes;

  ErrorCode getLastError() {
    return this.errorCode;
  }

  Uint8List getStatusBytes() => _statusBytes;

  static PrinterStatus fromMap(Map<dynamic, dynamic> map) {
    return PrinterStatus(
      statusBytes: map["statusBytes"],
      errorCode: ErrorCode.fromMap(map["errorCode"]),
      labelId: map["labelId"],
      labelType: map["labelType"],
      isACConnected: BatteryTernary.fromMap(map["isACConnected"]),
      isBatteryMounted: BatteryTernary.fromMap(map["isBatteryMounted"]),
      batteryLevel: map["batteryLevel"],
      batteryResidualQuantityLevel: map["batteryResidualQuantityLevel"],
      maxOfBatteryResidualQuantityLevel:
          map["maxOfBatteryResidualQuantityLevel"],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      "errorCode": errorCode.toMap(),
      "labelId": labelId,
      "labelType": labelType,
      "isACConnected": isACConnected.toMap(),
      "isBatteryMounted": isBatteryMounted.toMap(),
      "batteryLevel": batteryLevel,
      "batteryResidualQuantityLevel": batteryResidualQuantityLevel,
      "maxOfBatteryResidualQuantityLevel": maxOfBatteryResidualQuantityLevel,
    };
  }

  @override
  String toString() {
    return toMap().toString();
  }
}

class TimeoutSetting {
  int processTimeoutSec = -1;
  int sendTimeoutSec = 90;
  int receiveTimeoutSec = 180;
  int closeWaitMSec = 500;
  int connectionWaitMSec = 500;
  int closeWaitDisusingStatusCheckSec = 3;

  TimeoutSetting({
    this.processTimeoutSec = -1,
    this.sendTimeoutSec = 90,
    this.receiveTimeoutSec = 180,
    this.closeWaitMSec = 500,
    this.connectionWaitMSec = 500,
    this.closeWaitDisusingStatusCheckSec = 3,
  });

  static TimeoutSetting fromMap(Map<dynamic, dynamic> map) {
    return TimeoutSetting(
      processTimeoutSec: map["processTimeoutSec"],
      sendTimeoutSec: map["sendTimeoutSec"],
      receiveTimeoutSec: map["receiveTimeoutSec"],
      closeWaitMSec: map["closeWaitMSec"],
      connectionWaitMSec: map["connectionWaitMSec"],
      closeWaitDisusingStatusCheckSec: map["closeWaitDisusingStatusCheckSec"],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      "processTimeoutSec": processTimeoutSec,
      "sendTimeoutSec": sendTimeoutSec,
      "receiveTimeoutSec": receiveTimeoutSec,
      "closeWaitMSec": closeWaitMSec,
      "connectionWaitMSec": connectionWaitMSec,
      "closeWaitDisusingStatusCheckSec": closeWaitDisusingStatusCheckSec,
    };
  }
}

class PrinterSpec {
  final int seriesId;
  final int modelId;
  final int usdId;
  final int headpin;
  final int tubeHeadpin;
  final int xDpi;
  final int yDpi;
  final bool printerCase;
  final String modelName;

  const PrinterSpec({
    this.modelId = 0,
    this.seriesId = 0,
    this.usdId = 0,
    this.headpin = 0,
    this.xDpi = 0,
    this.yDpi = 0,
    this.printerCase = false,
    this.tubeHeadpin = 0,
    this.modelName = "",
  });

  static PrinterSpec fromMap(Map<dynamic, dynamic> map) {
    return PrinterSpec(
      modelId: map["modelId"],
      seriesId: map["seriesId"],
      usdId: map["usdId"],
      headpin: map["headpin"],
      xDpi: map["xDpi"],
      yDpi: map["yDpi"],
      printerCase: map["printerCase"],
      tubeHeadpin: map["tubeHeadpin"],
      modelName: map["modelName"],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      "modelId": modelId,
      "seriesId": seriesId,
      "usdId": usdId,
      "headpin": headpin,
      "xDpi": xDpi,
      "yDpi": yDpi,
      "printerCase": printerCase,
      "tubeHeadpin": tubeHeadpin,
      "modelName": modelName,
    };
  }
}

class TemplateInfo {
  final int key;
  final int fileSize;
  final int checksum;
  final DateTime modifiedDate;
  final String fileName;
  final int modifiedDateRaw;

  TemplateInfo({
    this.key = 0,
    this.fileSize = 0,
    this.checksum = 0,
    Uint8List? modifiedDate,
    this.fileName = "",
    this.modifiedDateRaw = 0,
  }) : this.modifiedDate = modifiedDate != null
           ? Printer.getDate(modifiedDate)
           : new DateTime(0);

  static TemplateInfo fromMap(Map<dynamic, dynamic> map) {
    return TemplateInfo(
      key: map["key"],
      fileSize: map["fileSize"],
      checksum: map["checksum"],
      modifiedDate: map["modifiedDate"],
      fileName: map["fileName"],
      modifiedDateRaw: map["modifiedDateRaw"],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      "key": key,
      "fileSize": fileSize,
      "checksum": checksum,
      "modifiedDate": modifiedDate,
      "fileName": fileName,
      "modifiedDateRaw": modifiedDateRaw,
    };
  }

  @override
  String toString() {
    return "key $key, fileSize $fileSize, "
        "checksum  $checksum, "
        "modifiedDate $modifiedDate, fileName $fileName, "
        "modifiedDateRaw  $modifiedDateRaw";
  }
}

class Paper {
  int mPaperId;
  double mPaperWidth;
  double mPaperHeight;
  int mImageAreaWidthDot;
  int mImageAreaHeightDot;
  int mPhysicalOffsetXDot;
  int mPhysicalOffsetYDot;
  int mLabelWidth;
  int mLabelLength;
  int mPinOffsetLeft;
  int mPinOffsetRight;
  int mLabelType;
  String mPaperName;
  String mPaperNameInch;
  int mPaperWidthDot;
  int mPaperHeightDot;

  Paper({
    int paperId = 0,
    double paperWidth = 0,
    double paperHeight = 0,
    int paperWidthDot = 0,
    int paperHeightDot = 0,
    int leftMarginDot = 0,
    int rightMarginDot = 0,
    int imageAreaWidthDot = 0,
    int imageAreaHeightDot = 0,
    int labelWidth = 0,
    int labelLength = 0,
    int pinOffsetLeft = 0,
    int pinOffsetRight = 0,
    int labelType = 0,
    String paperName = "",
    String paperNameInch = "",
  }) : this.mPaperId = paperId,
       this.mPaperWidth = paperWidth,
       this.mPaperHeight = paperHeight,
       this.mPhysicalOffsetXDot = leftMarginDot,
       this.mPhysicalOffsetYDot = rightMarginDot,
       this.mImageAreaWidthDot = imageAreaWidthDot,
       this.mImageAreaHeightDot = imageAreaHeightDot,
       this.mLabelWidth = labelWidth,
       this.mLabelLength = labelLength,
       this.mPinOffsetLeft = pinOffsetLeft,
       this.mPinOffsetRight = pinOffsetRight,
       this.mLabelType = labelType,
       this.mPaperName = paperName,
       this.mPaperNameInch = paperNameInch,
       this.mPaperWidthDot = paperWidthDot,
       this.mPaperHeightDot = paperHeightDot;

  static Paper fromMap(Map<dynamic, dynamic> map) {
    return Paper(
      paperId: map["paperId"],
      paperWidth: map["paperWidth"],
      paperHeight: map["paperHeight"],
      paperWidthDot: map["paperWidthDot"],
      paperHeightDot: map["paperHeightDot"],
      leftMarginDot: map["leftMarginDot"],
      rightMarginDot: map["rightMarginDot"],
      imageAreaWidthDot: map["imageAreaWidthDot"],
      imageAreaHeightDot: map["imageAreaHeightDot"],
      labelWidth: map["labelWidth"],
      labelLength: map["labelLength"],
      pinOffsetLeft: map["pinOffsetLeft"],
      pinOffsetRight: map["pinOffsetRight"],
      labelType: map["labelType"],
      paperName: map["paperName"],
      paperNameInch: map["paperNameInch:"],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      "paperId": mPaperId,
      "paperWidth": mPaperWidth,
      "paperHeight": mPaperHeight,
      "paperWidthDot": mPaperWidthDot,
      "paperHeightDot": mPaperHeightDot,
      "leftMarginDot": mPhysicalOffsetXDot,
      "rightMarginDot": mPhysicalOffsetYDot,
      "imageAreaWidthDot": mImageAreaWidthDot,
      "imageAreaHeightDot": mImageAreaHeightDot,
      "labelWidth": mLabelWidth,
      "labelLength": mLabelLength,
      "pinOffsetLeft": mPinOffsetLeft,
      "pinOffsetRight": mPinOffsetRight,
      "labelType": mLabelType,
      "paperName": mPaperName,
      "paperNameInch": mPaperNameInch,
    };
  }
}

class LabelParam {
  int headPinNum = 0;
  int labelWidth;
  int labelLength;
  double paperWidth;
  double paperLength;
  int imageAreaWidth;
  int imageAreaLength;
  int pinOffsetLeft;
  int pinOffsetRight;
  int physicalOffsetX;
  int physicalOffsetY;
  int labelType;
  bool isAutoCut = false;
  bool isEndCut = false;
  bool isHalfCut = false;
  bool isSpecialTape = false;
  bool isCutMark = false;
  int tubeHeadPinNum = 0;
  String paperName;
  String paperNameInch;
  int paperID;

  LabelParam({
    int labelWidth = 0,
    int labelLength = 0,
    double paperWidth = 0,
    double paperLength = 0,
    int imageAreaWidth = 0,
    int imageAreaLength = 0,
    int pinOffsetLeft = 0,
    int pinOffsetRight = 0,
    int physicalOffsetX = 0,
    int physicalOffsetY = 0,
    int labelType = 0,
    int paperID = 0,
    String paperName = "",
    String paperNameInch = "",
  }) : this.labelWidth = labelWidth,
       this.labelLength = labelLength,
       this.paperWidth = paperWidth,
       this.paperLength = paperLength,
       this.imageAreaWidth = imageAreaWidth,
       this.imageAreaLength = imageAreaLength,
       this.pinOffsetLeft = pinOffsetLeft,
       this.pinOffsetRight = pinOffsetRight,
       this.physicalOffsetX = physicalOffsetX,
       this.physicalOffsetY = physicalOffsetY,
       this.labelType = labelType,
       this.paperName = paperName,
       this.paperNameInch = paperNameInch,
       this.paperID = paperID;

  static LabelParam fromMap(Map<dynamic, dynamic> map) {
    return LabelParam(
      labelWidth: map["labelWidth"],
      labelLength: map["labelLength"],
      paperWidth: map["paperWidth"],
      paperLength: map["paperLength"],
      imageAreaWidth: map["imageAreaWidth"],
      imageAreaLength: map["imageAreaLength"],
      pinOffsetLeft: map["pinOffsetLeft"],
      pinOffsetRight: map["pinOffsetRight"],
      physicalOffsetX: map["physicalOffsetX"],
      physicalOffsetY: map["physicalOffsetY"],
      labelType: map["labelType"],
      paperID: map["paperID"],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      "labelWidth": labelWidth,
      "labelLength": labelLength,
      "paperWidth": paperWidth,
      "paperLength": paperLength,
      "imageAreaWidth": imageAreaWidth,
      "imageAreaLength": imageAreaLength,
      "pinOffsetLeft": pinOffsetLeft,
      "pinOffsetRight": pinOffsetRight,
      "physicalOffsetX": physicalOffsetX,
      "physicalOffsetY": physicalOffsetY,
      "labelType": labelType,
      "paperID": paperID,
    };
  }

  @override
  String toString() {
    return "{headPinNum $headPinNum, "
        "labelWidth $labelWidth, "
        "labelLength $labelLength, "
        "paperWidth $paperWidth, "
        "paperLength $paperLength, "
        "imageAreaWidth $imageAreaWidth, "
        "imageAreaLength $imageAreaLength, "
        "pinOffsetLeft $pinOffsetLeft, "
        "pinOffsetRight $pinOffsetRight,"
        "physicalOffsetX $physicalOffsetX, "
        "physicalOffsetY $physicalOffsetY,"
        "labelType $labelType,"
        "isAutoCut $isAutoCut, "
        "isEndCut  $isEndCut,"
        "isHalfCut  $isHalfCut, "
        "isSpecialTape $isSpecialTape,"
        "isCutMark $isCutMark,"
        "tubeHeadPinNum $tubeHeadPinNum, "
        "paperName $paperName, "
        "paperNameInch $paperNameInch, "
        "paperID $paperID}";
  }
}

class HealthStatus {
  final int _id;
  final String _name;
  const HealthStatus._internal(this._id, this._name);

  static const Excellent = HealthStatus._internal(0, "Excellent");
  static const Good = HealthStatus._internal(1, "Good");
  static const ReplaceSoon = HealthStatus._internal(2, "ReplaceSoon");
  static const ReplaceBattery = HealthStatus._internal(3, "ReplaceBattery");
  static const NotInstalled = HealthStatus._internal(4, "NotInstalled");

  static final List<HealthStatus> _values = [
    Excellent,
    Good,
    ReplaceSoon,
    ReplaceBattery,
    NotInstalled,
  ];

  int getId() {
    return _id;
  }

  String getName() {
    return _name;
  }

  static HealthStatus valueFromID(int id) {
    for (int i = 0; i < _values.length; ++i) {
      HealthStatus num = _values[i];
      if (num.getId() == id) {
        return num;
      }
    }
    return NotInstalled;
  }

  static HealthStatus valueFromName(String name) {
    for (int i = 0; i < _values.length; ++i) {
      HealthStatus num = _values[i];
      if (num.getName() == name) {
        return num;
      }
    }
    return NotInstalled;
  }

  static HealthStatus fromMap(Map<dynamic, dynamic> map) {
    //int id = map["id"];
    String name = map["name"];
    return HealthStatus.valueFromName(name);
  }

  Map<String, dynamic> toMap() {
    return {"id": this._id, "name": this._name};
  }

  @override
  String toString() {
    return _name;
  }
}

class BatteryInfo {
  final int batteryChargeLevel;
  final int batteryHealthLevel;
  final HealthStatus batteryHealthStatus;

  BatteryInfo({
    int chargeLevel = -1,
    int healthLevel = -1,
    HealthStatus healthStatus = HealthStatus.NotInstalled,
  }) : this.batteryChargeLevel = chargeLevel,
       this.batteryHealthLevel = healthLevel,
       this.batteryHealthStatus = healthStatus;

  static BatteryInfo fromMap(Map<dynamic, dynamic> map) {
    return BatteryInfo(
      chargeLevel: map["chargeLevel"],
      healthLevel: map["healthLevel"],
      healthStatus: HealthStatus.fromMap(map["healthStatus"]),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      "chargeLevel": this.batteryChargeLevel,
      "healthLevel": this.batteryHealthLevel,
      "healthStatus": this.batteryHealthStatus.toMap(),
    };
  }

  @override
  String toString() {
    return "chargeLevel: $batteryChargeLevel, healthLevel: $batteryHealthLevel, healthStatus: $batteryHealthStatus";
  }
}

class NetPrinter implements ABrotherPrinter {
  String modelName;
  String serNo;
  String ipAddress;
  String macAddress;
  String nodeName;
  String location;

  NetPrinter({
    this.modelName = "",
    this.serNo = "",
    this.ipAddress = "",
    this.macAddress = "",
    this.nodeName = "",
    this.location = "",
  });

  static NetPrinter fromMap(Map<dynamic, dynamic> map) {
    return NetPrinter(
      modelName: map["modelName"],
      serNo: map["serNo"],
      ipAddress: map["ipAddress"],
      macAddress: map["macAddress"],
      nodeName: map["nodeName"],
      location: map["location"],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      "modelName": modelName,
      "serNo": serNo,
      "ipAddress": ipAddress,
      "macAddress": macAddress,
      "nodeName": nodeName,
      "location": location,
    };
  }

  @override
  String toString() {
    return "{modelName: $modelName, serNo: $serNo, ipAddress: $ipAddress, macAddress:$macAddress, nodeName: $nodeName, location: $location}";
  }

  @override
  String getName() => modelName;
}

class PaperKind {
  final String _name;

  const PaperKind._internal(this._name);

  static const ROLL = PaperKind._internal("ROLL");
  static const DIE_CUT = PaperKind._internal("DIE_CUT");
  static const MARKED_ROLL = PaperKind._internal("MARKED_ROLL");

  static final _values = [ROLL, DIE_CUT, MARKED_ROLL];

  static PaperKind fromName(String name) {
    int var2 = _values.length;

    for (int var3 = 0; var3 < var2; ++var3) {
      PaperKind d = _values[var3];
      if (d._name == name) {
        return d;
      }
    }

    return ROLL;
  }

  static PaperKind fromMap(Map<dynamic, dynamic> map) {
    String name = map["name"];
    return PaperKind.fromName(name);
  }

  Map<String, dynamic> toMap() {
    return {"name": _name};
  }

  @override
  String toString() {
    return toMap().toString();
  }
}

class Unit {
  final String _name;
  const Unit._internal(this._name);

  static const Inch = Unit._internal("Inch");
  static const Mm = Unit._internal("Mm");

  static final _values = [Inch, Mm];

  static Unit fromName(String name) {
    int var2 = _values.length;

    for (int var3 = 0; var3 < var2; ++var3) {
      Unit d = _values[var3];
      if (d._name == name) {
        return d;
      }
    }

    return Mm;
  }

  static Unit fromMap(Map<dynamic, dynamic> map) {
    String name = map["name"];
    return Unit.fromName(name);
  }

  Map<String, dynamic> toMap() {
    return {"name": _name};
  }

  @override
  String toString() {
    return toMap().toString();
  }
}

class CustomPaperInfo {
  final Model printerModel;
  final PaperKind paperKind;
  final Unit unit;
  final double tapeWidth;
  final double tapeLength;
  final double rightMargin;
  final double leftMargin;
  final double topMargin;
  final double bottomMargin;
  final double labelPitch;
  final double markPosition;
  final double markHeight;

  CustomPaperInfo._internal(
    this.printerModel,
    this.paperKind,
    this.unit,
    this.tapeWidth,
    this.tapeLength,
    this.rightMargin,
    this.leftMargin,
    this.topMargin,
    this.bottomMargin,
    this.labelPitch,
    this.markPosition,
    this.markHeight,
  );

  static CustomPaperInfo newCustomRollPaper(
    Model printerModel,
    Unit unit,
    double tapeWidth,
    double rightMargin,
    double leftMargin,
    double topMargin,
  ) {
    return new CustomPaperInfo._internal(
      printerModel,
      PaperKind.ROLL,
      unit,
      tapeWidth,
      0.0,
      rightMargin,
      leftMargin,
      topMargin,
      0.0,
      0.0,
      0.0,
      0.0,
    );
  }

  static CustomPaperInfo newCustomDiaCutPaper(
    Model printerModel,
    Unit unit,
    double tapeWidth,
    double tapeLength,
    double rightMargin,
    double leftMargin,
    double topMargin,
    double bottomMargin,
    double labelPitch,
  ) {
    return new CustomPaperInfo._internal(
      printerModel,
      PaperKind.DIE_CUT,
      unit,
      tapeWidth,
      tapeLength,
      rightMargin,
      leftMargin,
      topMargin,
      bottomMargin,
      labelPitch,
      0.0,
      0.0,
    );
  }

  static CustomPaperInfo newCustomMarkRollPaper(
    Model printerModel,
    Unit unit,
    double tapeWidth,
    double tapeLength,
    double rightMargin,
    double leftMargin,
    double topMargin,
    double bottomMargin,
    double markPosition,
    double markHeight,
  ) {
    return new CustomPaperInfo._internal(
      printerModel,
      PaperKind.MARKED_ROLL,
      unit,
      tapeWidth,
      tapeLength,
      rightMargin,
      leftMargin,
      topMargin,
      bottomMargin,
      0.0,
      markPosition,
      markHeight,
    );
  }

  static CustomPaperInfo? fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) {
      return null;
    }

    return CustomPaperInfo._internal(
      Model.fromMap(map["printerModel"]),
      PaperKind.fromMap(map["paperKind"]),
      Unit.fromMap(map["unit"]),
      map["tapeWidth"],
      map["tapeLength"],
      map["rightMargin"],
      map["leftMargin"],
      map["topMargin"],
      map["bottomMargin"],
      map["labelPitch"],
      map["markPosition"],
      map["markHeight"],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      "printerModel": this.printerModel.toMap(),
      "paperKind": this.paperKind.toMap(),
      "unit": this.unit.toMap(),
      "tapeWidth": this.tapeWidth,
      "tapeLength": this.tapeLength,
      "rightMargin": this.rightMargin,
      "leftMargin": this.leftMargin,
      "topMargin": this.topMargin,
      "bottomMargin": this.bottomMargin,
      "labelPitch": this.labelPitch,
      "markPosition": this.markPosition,
      "markHeight": this.markHeight,
    };
  }

  @override
  String toString() {
    return toMap().toString();
  }
}

abstract class ABrotherPrinter {
  String getName();
}

class BLEPrinter implements ABrotherPrinter {
  final String localName;

  BLEPrinter({this.localName = ""});

  static BLEPrinter fromMap(Map<dynamic, dynamic> map) {
    return BLEPrinter(localName: map["localName"]);
  }

  Map<String, dynamic> toMap() {
    return {"localName": localName};
  }

  @override
  String toString() {
    return "{localName: $localName}";
  }

  @override
  int get hashCode => localName.hashCode;

  @override
  bool operator ==(Object other) =>
      other is BLEPrinter && localName == other.localName;

  @override
  String getName() => localName;
}

// TODO Integrate with new API getBluetoothPrinters(List<String> modelNames)
class BluetoothPrinter implements ABrotherPrinter {
  final String modelName;
  final String macAddress;

  BluetoothPrinter({this.modelName = "", this.macAddress = ""});

  static BluetoothPrinter fromMap(Map<dynamic, dynamic> map) {
    return BluetoothPrinter(
      modelName: map["modelName"],
      macAddress: map["macAddress"],
    );
  }

  Map<String, dynamic> toMap() {
    return {"modelName": modelName, "macAddress": macAddress};
  }

  @override
  String toString() {
    return toMap().toString();
  }

  @override
  int get hashCode => macAddress.hashCode;

  @override
  bool operator ==(Object other) =>
      other is BluetoothPrinter && macAddress == other.macAddress;

  @override
  String getName() => modelName;
}

class Printer {
  //static const MethodChannel _channel = const MethodChannel('another_brother');

  static final int QUALITY = 100;
  static String bytePath = "";
  static String byteFilePath = "";
  static PrinterInfo mPrinterInfo = new PrinterInfo();
  static PrinterSpec mSpec = new PrinterSpec();
  static PrinterStatus mResult = new PrinterStatus();
  static bool mCancel = false;

  String mPrinterId = new DateTime.now().millisecondsSinceEpoch.toString();
  Paper mPaper = Paper();
  String charEncode = "";
  native.PttSession? _pttSession;
  native.PrinterSession? _activeSession;
  native.PrinterSession? _runningSession;

  Printer();

  static PrinterInfo getUserPrinterInfo() {
    return mPrinterInfo;
  }

  static void setUserPrinterInfo(PrinterInfo mPrinterInfo) {
    Printer.mPrinterInfo = mPrinterInfo;
    mPrinterInfo._labelName = Printer.mPrinterInfo.printerModel.getLabelName(
      mPrinterInfo.labelNameIndex,
    );
  }

  static DateTime getDate(Uint8List bytes) {
    BigInt bi = _readBytes(bytes);
    int pwdLastSet = bi.toInt();
    int javaTime = pwdLastSet - 116444736000000000;
    javaTime = (javaTime / 10000).toInt();
    return new DateTime(javaTime);
  }

  static BigInt _readBytes(Uint8List bytes) {
    BigInt read(int start, int end) {
      if (end - start <= 4) {
        int result = 0;
        for (int i = end - 1; i >= start; i--) {
          result = result * 256 + bytes[i];
        }
        return new BigInt.from(result);
      }
      int mid = start + ((end - start) >> 1);
      var result =
          read(start, mid) +
          read(mid, end) * (BigInt.one << ((mid - start) * 8));
      return result;
    }

    return read(0, bytes.length);
  }

  /// Print the image file or print data file (.prn) using print settings set by setPrinterInfo.
  ///
  /// [filepath] The image (.jpg/.jpeg, .bmp, .png) file path or print data (.prn) path to be printed.
  Future<PrinterStatus> printFile(String filepath) async {
    return _printFileNative(filepath, mPrinterInfo);
  }

  static Future<String> get platformVersion async {
    throw UnimplementedError("Not yet supported.");
    //final String version = await _channel.invokeMethod('getPlatformVersion');
    //return version;
  }

  // Print the text using print settings.
  Future<PrinterStatus> printText(
    Paragraph paragraph, {
    Offset offset = Offset.zero,
    Color background = const Color(0xFFFFFFFF),
  }) async {
    PictureRecorder recorder = PictureRecorder();
    Canvas c = Canvas(recorder);
    Paint paint = new Paint()..color = background;

    double height = offset.dy + paragraph.height;

    // TODO Move to constant
    if (height < 100) {
      height = 100;
    }

    c.drawRect(Rect.fromLTWH(0, 0, offset.dx + paragraph.width, height), paint);
    c.drawParagraph(paragraph, offset);
    var picture = await recorder.endRecording().toImage(
      offset.dx.toInt() + paragraph.width.toInt(),
      height.toInt(),
    );

    return printImage(picture);
  }

  /// Print the image using print settings set by setPrinterInfo.
  Future<PrinterStatus> printImage(Image image) async {
    return _printImageNative(image, mPrinterInfo);
  }

  /// Print multiple images in a single multi-page session using print settings
  /// set by setPrinterInfo.
  Future<PrinterStatus> printMultiImage(List<Image> images) async {
    return _printMultiImageNative(images, mPrinterInfo);
  }

  /// Print the image files using print settings set by setPrinterInfo.
  Future<PrinterStatus> printFileList(List<String> fileList) async {
    return _printFileListNative(fileList, mPrinterInfo);
  }

  /// Print the specified page of a PDF file using print settings set by setPrinterInfo.
  ///
  /// [filepath] Path to the PDF file to be printed.
  /// [pagenum] 1-based page number to print.
  Future<PrinterStatus> printPdfFile(String filepath, int pagenum) async {
    return _printPdfFileNative(filepath, pagenum, mPrinterInfo);
  }

  /// Get the page count of the specified pdf file. Available on Android 5.0 or later.
  Future<int> getPdfFilePages(String filepath) async {
    return _getPdfFilePagesNative(filepath);
  }

  /// Transfers a P-touch Template file to the printer.
  /// The template file (*.pdz, *.blf) is created by P-touch Transfer Manager,
  /// a Windows application. For Bluetooth and USB transfers, use pdz files.
  /// For all interface, use blf files.
  Future<PrinterStatus> transfer(String filepath) async {
    return _transferNative(filepath, mPrinterInfo);
  }

  Future<PrinterStatus> updateFirm(String filepath) async {
    return _updateFirmNative(filepath, mPrinterInfo);
  }

  /// Send the database data described in .csv format. In addition,
  /// Updates the database for printers that have templates and databases
  /// created and linked by P-touch Editor.
  //
  //.csv data format restrictions :
  //
  //the delimiter is ,(connma) only
  //Alphanumeric & symbol in ASCII only
  //
  // This method is supported by the following printers.
  //
  //PT-E550W
  Future<PrinterStatus> sendDatabase(String filepath) async {
    return _sendDatabaseNative(filepath, mPrinterInfo);
  }

  /// Send the binary file containing the command. Since the status check is
  /// not performed, it is sent even if the printer specified by printerModel
  /// is different from the actually connected printer.
  Future<PrinterStatus> sendBinaryFile(String filepath) async {
    return _sendBinaryFileNative(filepath, mPrinterInfo);
  }

  /// Send the binary data containing the command. Since the status check
  /// is not performed, it is sent even if the printer specified by
  /// printerModel is different from the actually connected printer.
  Future<PrinterStatus> sendBinary(Uint8List data) async {
    return _sendBinaryNative(data, mPrinterInfo);
  }

  Future<String> getFirmVersion() async {
    return _getFirmVersionNative(mPrinterInfo);
  }

  Future<String> getMediaVersion() async {
    return _getMediaVersionNative(mPrinterInfo);
  }

  Future<String> getSerialNumber() async {
    return _getSerialNumberNative(mPrinterInfo);
  }

  Future<int> getBatteryWeak() async {
    return _getBatteryWeakNative(mPrinterInfo);
  }

  Future<int> getBootMode() async {
    return _getBootModeNative(mPrinterInfo);
  }

  Future<String> getFirmFileVer(String filePath) async {
    return _getFirmFileVerNative(filePath, mPrinterInfo);
  }

  Future<String> getMediaFileVer(String filePath) async {
    return _getMediaFileVerNative(filePath, mPrinterInfo);
  }

  /// Removes templates from the printer.
  Future<PrinterStatus> removeTemplate(List<int> keyList) async {
    return _removeTemplateNative(keyList, mPrinterInfo);
  }

  /// Gets a list of the templates that have been downloaded to the printer.
  Future<PrinterStatus> getTemplateList(List<TemplateInfo> outTmplList) async {
    return _getTemplateListNative(outTmplList, mPrinterInfo);
  }

  /// Set PrinterInfo object to specify the printer and print settings.
  Future<bool> setPrinterInfo(PrinterInfo printerInfo) async {
    mPrinterInfo = printerInfo;
    mPrinterInfo._labelName = mPrinterInfo.printerModel.getLabelName(
      mPrinterInfo.labelNameIndex,
    );
    return true;
  }

  /// Get the printer information which is currently set.
  Future<PrinterInfo> getPrinterInfo() async {
    return mPrinterInfo;
  }

  /// Retrieves the printer status.
  Future<PrinterStatus> getPrinterStatus() async {
    return _getPrinterStatusNative(mPrinterInfo);
  }

  /// Update printer settings. See Printer Configurations for available values.
  /// Some settings are not applied until the printer is restarted. Restart
  /// the printer, then confirm the values are properly applied via
  /// getPrinterSettings after the restart.
  Future<PrinterStatus> updatePrinterSettings(
    Map<PrinterSettingItem, String> settings,
  ) async {
    return _updatePrinterSettingsNative(settings, mPrinterInfo);
  }

  /// Get printer settings. See Printer Configurations for available values.
  Future<PrinterStatus> getPrinterSettings(
    List<PrinterSettingItem> keys,
    Map<PrinterSettingItem, String> outValues,
  ) async {
    return _getPrinterSettingsNative(keys, outValues, mPrinterInfo);
  }

  /// Retrieves the system report of the printer like self-print contents.
  /// Available if port is other than Port.NET.
  Future<String> getSystemReport() async {
    return _getSystemReportNative(mPrinterInfo);
  }

  /// Retrieves the battery information of the printer.
  Future<BatteryInfo> getBatteryInfo() async {
    return _getBatteryInfoNative(mPrinterInfo);
  }

  /// Gets Bluetooth settings from the MW series. Refer to BluetoothPreference.
  Future<PrinterStatus> getBluetoothPreference(
    BluetoothPreference btPre,
  ) async {
    return _getBluetoothPreferenceNative(btPre, mPrinterInfo);
  }

  /// Updates Bluetooth settings of the MW series. Refer to BluetoothPreference.
  /// This method does not check if the request has been reflected on the
  /// device. Please check using getBluetoothPreference if needed.
  Future<PrinterStatus> updateBluetoothPreference(
    BluetoothPreference btPre,
  ) async {
    return _updateBluetoothPreferenceNative(btPre, mPrinterInfo);
  }

  /// Start creating the command and print data string for a P-touch Template.
  /// Specify a template and the character encoding.
  /// This function assumes the default P-touch Template settings.
  /// Your application may not be able to print if the printer's settings
  /// differ from the defaults. If necessary, use the P-touch Template
  /// Setting Tool to configure the printer.
  Future<bool> startPTTPrint(int key, String encode) async {
    return _startPTTPrintNative(key, encode, mPrinterInfo);
  }

  /// Replaces the next replaceable text in a P-touch Template.
  /// Text strings are replaced in order of small object number.
  Future<bool> replaceText(String data) async {
    return _replaceTextNative(data, mPrinterInfo);
  }

  /// Replaces the text in an object of a P-touch Template, specified by
  /// its object number.
  Future<bool> replaceTextIndex(String data, int index) async {
    return _replaceTextIndexNative(data, index, mPrinterInfo);
  }

  /// Replaces the text in an object of a P-touch Template,
  /// specified by the object's name.
  Future<bool> replaceTextName(String data, String objectName) async {
    return _replaceTextNameNative(data, objectName, mPrinterInfo);
  }

  /// Transmits command and print data used to print a P-touch Template.
  Future<PrinterStatus> flushPTTPrint() async {
    return _flushPTTPrintNative(mPrinterInfo);
  }

  /// Discover printers of the given model that are connected to the
  /// same network.
  Future<List<NetPrinter>> getNetPrinters(List<String> modelName) async {
    return _getNetPrintersNative(modelName, mPrinterInfo);
  }

  /// Returns the paried printers matching the model name specified.
  Future<List<BluetoothPrinter>> getBluetoothPrinters(
    List<String> modelName,
  ) async {
    return _getBluetoothPrintersNative(modelName, mPrinterInfo);
  }

  Future<NetPrinter> getNetPrinterInfo(String ipAddress) async {
    return _getNetPrinterInfoNative(ipAddress, mPrinterInfo);
  }

  /// Get the detail information of the media (for QL, PT, TD and RJ series)
  /// specified by setPrinterInfo.
  Future<LabelParam> getLabelParam() async {
    return _getLabelParamNative(mPrinterInfo);
  }

  /// Retrieves the label information from the printer.
  /// Available for QL and PT series only.
  Future<LabelInfo> getLabelInfo() async {
    return _getLabelInfoNative(mPrinterInfo);
  }

  /// Discover printers which are connectable via BLE. Available
  /// on Android 5.0 or later.
  Future<List<BLEPrinter>> getBLEPrinters(int timeout) async {
    return _getBlePrintersNative(timeout, mPrinterInfo);
  }

  /// Starts a communication with the printer.
  /// Note: This does not seem to impact whether a print will succeed or not
  /// on the Android side. Printing without calling this will still print.
  Future<bool> startCommunication() async {
    return _startCommunicationNative(mPrinterInfo);
  }

  /// Ends a communication with the printer.
  /// Note: This does not seem to impact printing.
  Future<bool> endCommunication() async {
    return _endCommunicationNative();
  }

  /// Cancel printing. Invalid while sending data.
  Future<bool> cancel() async {
    return _cancelNative();
  }

  Future<List<NetPrinter>> _getNetPrintersNative(
    List<String> modelNames,
    PrinterInfo info,
  ) async {
    // Wi‑Fi SNMP needs several seconds; floor 4s / cap 12s for LAN discovery.
    final waitMsec = info.timeout.connectionWaitMSec > 0
        ? info.timeout.connectionWaitMSec
        : 8000;
    final scanTimeoutSec = (waitMsec / 1000).ceil().clamp(4, 12);
    final scanTimeout = Duration(seconds: scanTimeoutSec);

    native.PrinterDiscoveryService? discoveryService;
    if (UniversalPlatform.isLinux || UniversalPlatform.isWeb) {
      // Note: On Linux, LinuxWifiDiscoveryService uses universal_io for File('/proc/net/arp'),
      // Process.run('avahi-browse'), and InternetAddress, plus raw UDP SNMP port 161
      // sockets from WifiDiscoveryService. On Web (Chrome), conditional export provides
      // the Web stub in linux_printer_adapters_web.dart.
      discoveryService = LinuxWifiDiscoveryService();
    } else if (UniversalPlatform.isAndroid) {
      discoveryService = AndroidWifiDiscoveryService();
    } else if (UniversalPlatform.isIOS) {
      discoveryService = IosWifiDiscoveryService();
    } else if (UniversalPlatform.isWindows) {
      discoveryService = WindowsWifiDiscoveryService();
    } else if (UniversalPlatform.isMacOS) {
      discoveryService = MacosWifiDiscoveryService();
    }

    if (discoveryService == null) {
      developer.log(
        'getNetPrinters: no discovery service for this platform',
        name: 'BrotherNet',
      );
      return <NetPrinter>[];
    }

    try {
      developer.log(
        'getNetPrinters: scan=${scanTimeout.inSeconds}s '
        'filters=$modelNames service=${discoveryService.runtimeType}',
        name: 'BrotherNet',
      );
      final discovered = await discoveryService
          .discover(timeout: scanTimeout)
          .toList();
      developer.log(
        'getNetPrinters: raw discovered=${discovered.length}',
        name: 'BrotherNet',
      );
      final matched = <NetPrinter>[];
      final seenIps = <String>{};

      for (final device in discovered) {
        final nodeName = (device.metadata['nodeName'] as String?) ?? '';
        final serial = (device.metadata['serialNumber'] as String?) ?? '';
        final modelMatches =
            _matchesBluetoothModelFilter(device.modelName, modelNames) ||
            (nodeName.isNotEmpty &&
                _matchesBluetoothModelFilter(nodeName, modelNames));
        // SNMP often returns BRW… hostnames without QL_/RJ_ tokens; still keep
        // obvious Brother LAN hits so the picker is not empty.
        final brotherNetHit = _looksLikeBrotherNetDiscovery(
          modelName: device.modelName,
          nodeName: nodeName,
          serialNumber: serial,
        );
        if (!modelMatches && !brotherNetHit) {
          developer.log(
            'getNetPrinters: drop ${device.modelName} node=$nodeName '
            '(filter miss)',
            name: 'BrotherNet',
          );
          continue;
        }
        final netPrinter = _toAnotherBrotherNetPrinter(device);
        final ipKey = netPrinter.ipAddress.trim();
        if (ipKey.isEmpty || !seenIps.add(ipKey)) {
          continue;
        }
        developer.log('getNetPrinters: keep $netPrinter', name: 'BrotherNet');
        matched.add(netPrinter);
      }
      developer.log(
        'getNetPrinters: matched=${matched.length}',
        name: 'BrotherNet',
      );
      return matched;
    } catch (e, st) {
      developer.log(
        'getNetPrinters failed: $e',
        name: 'BrotherNet',
        error: e,
        stackTrace: st,
      );
      return <NetPrinter>[];
    }
  }

  Future<List<BluetoothPrinter>> _getBluetoothPrintersNative(
    List<String> modelNames,
    PrinterInfo info,
  ) async {
    final scanTimeoutSec = info.timeout.connectionWaitMSec > 0
        ? ((info.timeout.connectionWaitMSec / 1000).ceil().clamp(2, 10))
        : 2;
    final scanTimeout = Duration(seconds: scanTimeoutSec);

    native.PrinterDiscoveryService? discoveryService;
    if (UniversalPlatform.isLinux || UniversalPlatform.isWeb) {
      // Note: On Linux, LinuxBluetoothDiscoveryService uses universal_io's Process.run to query
      // BlueZ `bluetoothctl`. On Web (Chrome), conditional export provides the Web Serial
      // (`navigator.serial`) discovery service in linux_printer_adapters_web.dart.
      discoveryService = LinuxBluetoothDiscoveryService();
    } else if (UniversalPlatform.isAndroid) {
      discoveryService = AndroidBluetoothDiscoveryService();
    } else if (UniversalPlatform.isIOS) {
      discoveryService = IosBluetoothDiscoveryService();
    } else if (UniversalPlatform.isWindows) {
      discoveryService = WindowsBluetoothDiscoveryService();
    } else if (UniversalPlatform.isMacOS) {
      discoveryService = MacosBluetoothDiscoveryService();
    }

    if (discoveryService == null) {
      return <BluetoothPrinter>[];
    }

    try {
      final discovered = await discoveryService
          .discover(timeout: scanTimeout)
          .toList();
      final matched = <BluetoothPrinter>[];
      final iosMfiFallbacks = <BluetoothPrinter>[];
      final seenMacs = <String>{};

      for (final device in discovered) {
        final isWebSerial = device.metadata['webSerial'] == true;
        final metaModelNumber =
            (device.metadata['modelNumber'] as String?)?.trim() ?? '';
        final matchesFilter = isWebSerial ||
            _matchesBluetoothModelFilter(device.modelName, modelNames) ||
            (metaModelNumber.isNotEmpty &&
                _matchesBluetoothModelFilter(metaModelNumber, modelNames));

        if (!matchesFilter) {
          // On iOS, EAAccessoryManager.connectedAccessories only returns
          // actively connected MFi accessories matching Info.plist protocols.
          // If EAAccessory.name is generic (e.g. "Brother" or "Brother MFi Printer")
          // and doesn't explicitly identify as a different Brother model, keep it
          // as a fallback when no exact name match is found.
          if (device.metadata['platform'] == 'ios' &&
              !_matchesDifferentBrotherModel(device.modelName, modelNames)) {
            final macKey = device.identifier.trim().toUpperCase();
            if (macKey.isNotEmpty && seenMacs.add(macKey)) {
              iosMfiFallbacks.add(_toAnotherBrotherBluetoothPrinter(device));
            }
          }
          continue;
        }
        final macKey = device.identifier.trim().toUpperCase();
        if (macKey.isEmpty || !seenMacs.add(macKey)) {
          continue;
        }
        matched.add(_toAnotherBrotherBluetoothPrinter(device));
      }
      if (matched.isNotEmpty) {
        return matched;
      }
      return iosMfiFallbacks;
    } catch (_) {
      return <BluetoothPrinter>[];
    }
  }

  Future<List<BLEPrinter>> _getBlePrintersNative(
    int timeoutMs,
    PrinterInfo info,
  ) async {
    final effectiveMs = timeoutMs > 0
        ? timeoutMs.clamp(1000, 30000)
        : (info.timeout.connectionWaitMSec > 0
              ? info.timeout.connectionWaitMSec.clamp(1000, 30000)
              : 3000);
    final scanTimeout = Duration(milliseconds: effectiveMs);

    native.PrinterDiscoveryService? discoveryService;
    if (UniversalPlatform.isLinux || UniversalPlatform.isWeb) {
      // Note: On Linux, LinuxBleDiscoveryService uses universal_io's Process.run to query
      // BlueZ `bluetoothctl scan le` and `bluetoothctl devices`/`info`. On Web (Chrome),
      // conditional export provides the Web Bluetooth (`navigator.bluetooth`) discovery
      // service in linux_printer_adapters_web.dart.
      discoveryService = LinuxBleDiscoveryService();
    } else if (UniversalPlatform.isAndroid) {
      discoveryService = AndroidBleDiscoveryService();
    } else if (UniversalPlatform.isIOS) {
      discoveryService = IosBleDiscoveryService();
    } else if (UniversalPlatform.isWindows) {
      discoveryService = WindowsBleDiscoveryService();
    } else if (UniversalPlatform.isMacOS) {
      discoveryService = MacosBleDiscoveryService();
    }

    if (discoveryService == null) {
      return <BLEPrinter>[];
    }

    try {
      final discovered = await discoveryService
          .discover(timeout: scanTimeout)
          .toList();

      final targetModelName = info.printerModel != Model.UNSUPPORTED
          ? info.printerModel.getName()
          : '';
      final targetMatches = <BLEPrinter>[];
      final brotherMatches = <BLEPrinter>[];
      final seenNames = <String>{};

      for (final device in discovered) {
        final blePrinter = _toAnotherBrotherBlePrinter(device);
        final nameKey = blePrinter.localName.trim();
        if (nameKey.isEmpty || !seenNames.add(nameKey.toUpperCase())) {
          continue;
        }
        _cacheDiscoveredBlePrinter(device, localName: nameKey);
        final isWebBluetooth = device.metadata['webBluetooth'] == true;
        if (isWebBluetooth ||
            (targetModelName.isNotEmpty &&
                _matchesBluetoothModelFilter(nameKey, <String>[
                  targetModelName,
                ]))) {
          targetMatches.add(blePrinter);
        } else if (_isLikelyBrotherBlePrinterName(nameKey)) {
          brotherMatches.add(blePrinter);
        }
      }

      if (targetMatches.isNotEmpty) {
        return targetMatches;
      }
      return brotherMatches;
    } catch (_) {
      return <BLEPrinter>[];
    }
  }

  Future<PrinterStatus> _printImageNative(Image image, PrinterInfo info) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    final prepared = await _prepareImageForNativePrint(
      image,
      info,
      settings: config.settings,
    );
    if (prepared == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_UNSUPPORTED_MEDIA);
    }

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) => session.printImage(
        prepared.rgbaPixels,
        prepared.width,
        prepared.height,
        config.settings,
      ),
    );
  }

  Future<PrinterStatus> _printMultiImageNative(
    List<Image> images,
    PrinterInfo info,
  ) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    if (images.isEmpty) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_FILE_NOT_SUPPORTED);
    }

    final preparedPages = <native.DecodedRgbaImage>[];
    for (final image in images) {
      final prepared = await _prepareImageForNativePrint(
        image,
        info,
        settings: config.settings,
      );
      if (prepared == null) {
        return PrinterStatus(errorCode: ErrorCode.ERROR_UNSUPPORTED_MEDIA);
      }
      preparedPages.add(prepared);
    }

    final firstPage = preparedPages.first;
    final uniformDimensions = preparedPages.every(
      (page) =>
          page.width == firstPage.width && page.height == firstPage.height,
    );

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) => uniformDimensions
          ? session.printMultiPage(
              preparedPages.map((p) => p.rgbaPixels).toList(growable: false),
              firstPage.width,
              firstPage.height,
              config.settings,
            )
          : session.printDecodedPages(
              preparedPages,
              config.settings,
            ),
    );
  }

  Future<PrinterStatus> _printFileNative(
    String filepath,
    PrinterInfo info,
  ) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) => session.printFile(
        filepath,
        settings: config.settings,
        imageDecoder: (fileBytes, path) =>
            _decodeAndPrepareImageFileForNativePrint(
              fileBytes,
              path,
              info,
              settings: config.settings,
            ),
      ),
    );
  }

  Future<PrinterStatus> _printFileListNative(
    List<String> fileList,
    PrinterInfo info,
  ) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) => session.printFileList(
        fileList,
        settings: config.settings,
        imageDecoder: (fileBytes, path) =>
            _decodeAndPrepareImageFileForNativePrint(
              fileBytes,
              path,
              info,
              settings: config.settings,
            ),
      ),
    );
  }

  Future<PrinterStatus> _printPdfFileNative(
    String filepath,
    int pagenum,
    PrinterInfo info,
  ) async {
    final trimmedPath = filepath.trim();
    if (trimmedPath.isEmpty) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_FILE_NOT_FOUND);
    }
    if (!UniversalPlatform.isWeb && !await File(trimmedPath).exists()) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_FILE_NOT_FOUND);
    }
    if (pagenum < 1) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_FILE_NOT_SUPPORTED);
    }

    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    final paper = _resolveEffectivePaperProfile(config.settings);
    final dpiX = paper.resolutionX > 0 ? paper.resolutionX.toDouble() : 300.0;
    final dpiY = paper.resolutionY > 0 ? paper.resolutionY.toDouble() : dpiX;
    final scaleX = dpiX / 72.0;
    final scaleY = dpiY / 72.0;

    native.DecodedRgbaImage? prepared;
    pdfrx.PdfDocument? doc;
    pdfrx.PdfImage? pdfImage;
    Image? uiImage;
    try {
      await pdfrx.pdfrxFlutterInitialize();
      doc = await pdfrx.PdfDocument.openFile(trimmedPath);
      if (pagenum > doc.pages.length) {
        return PrinterStatus(errorCode: ErrorCode.ERROR_FILE_NOT_SUPPORTED);
      }

      final page = doc.pages[pagenum - 1];
      final renderWidth = (page.width * scaleX).round().clamp(1, 0x7FFF);
      final renderHeight = (page.height * scaleY).round().clamp(1, 0x7FFF);

      pdfImage = await page.render(
        fullWidth: renderWidth.toDouble(),
        fullHeight: renderHeight.toDouble(),
        backgroundColor: 0xFFFFFFFF,
      );
      if (pdfImage == null) {
        return PrinterStatus(errorCode: ErrorCode.ERROR_FILE_NOT_SUPPORTED);
      }

      uiImage = await pdfrx.PdfImageExt(pdfImage).createImage();
      prepared = await _prepareImageForNativePrint(
        uiImage,
        info,
        settings: config.settings,
      );
    } catch (_) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_FILE_NOT_SUPPORTED);
    } finally {
      uiImage?.dispose();
      pdfImage?.dispose();
      await doc?.dispose();
    }

    if (prepared == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_UNSUPPORTED_MEDIA);
    }

    final preparedImage = prepared;
    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) => session.printImage(
        preparedImage.rgbaPixels,
        preparedImage.width,
        preparedImage.height,
        config.settings,
      ),
    );
  }

  Future<int> _getPdfFilePagesNative(String filepath) async {
    final trimmedPath = filepath.trim();
    if (trimmedPath.isEmpty) {
      return 0;
    }

    try {
      final file = File(trimmedPath);
      if (!await file.exists()) {
        return 0;
      }
      final bytes = await file.readAsBytes();
      return _countPdfPagesFromBytes(bytes);
    } catch (_) {
      return 0;
    }
  }

  Future<PrinterStatus> _transferNative(
    String filepath,
    PrinterInfo info,
  ) async {
    return _executeNativePackageFileOperation(
      filepath,
      info,
      transferFile: (session, targetFilePath) =>
          session.transfer(targetFilePath),
    );
  }

  Future<PrinterStatus> _updateFirmNative(
    String filepath,
    PrinterInfo info,
  ) async {
    return _executeNativePackageFileOperation(
      filepath,
      info,
      transferFile: (session, targetFilePath) =>
          session.updateFirm(targetFilePath),
    );
  }

  Future<PrinterStatus> _sendDatabaseNative(
    String filepath,
    PrinterInfo info,
  ) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    final trimmedPath = filepath.trim();
    if (trimmedPath.isEmpty || !await File(trimmedPath).exists()) {
      final status = PrinterStatus(errorCode: ErrorCode.ERROR_FILE_NOT_FOUND);
      mResult = status;
      return status;
    }

    if (!trimmedPath.toLowerCase().endsWith('.csv')) {
      final status = PrinterStatus(
        errorCode: ErrorCode.ERROR_FILE_NOT_SUPPORTED,
      );
      mResult = status;
      return status;
    }

    final String csvContent;
    try {
      csvContent = await File(trimmedPath).readAsString();
    } catch (_) {
      final status = PrinterStatus(
        errorCode: ErrorCode.ERROR_FILE_NOT_SUPPORTED,
      );
      mResult = status;
      return status;
    }

    final isAsciiValid = csvContent.codeUnits.every((c) => c <= 0x7F);
    if (!isAsciiValid) {
      final status = PrinterStatus(
        errorCode: ErrorCode.ERROR_FILE_NOT_SUPPORTED,
      );
      mResult = status;
      return status;
    }

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) async {
        if (!session.transport.isConnected) {
          await session.connect();
        }
        final sentBytes = await native.DatabaseManager(session.transport)
            .sendDatabase(csvContent);
        return native.PrintJobResult(
          isSuccess: true,
          errorCode: native.BrotherErrorCodes.errorNone,
          status: session.lastStatus,
          bytesTransmitted: sentBytes.length,
          stateHistory: session.stateHistory,
        );
      },
    );
  }

  Future<PrinterStatus> _sendBinaryFileNative(
    String filepath,
    PrinterInfo info,
  ) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    final trimmedPath = filepath.trim();
    if (trimmedPath.isEmpty || !await File(trimmedPath).exists()) {
      final status = PrinterStatus(errorCode: ErrorCode.ERROR_FILE_NOT_FOUND);
      mResult = status;
      return status;
    }

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) => session.sendBinaryFile(trimmedPath),
    );
  }

  Future<PrinterStatus> _sendBinaryNative(
    Uint8List data,
    PrinterInfo info,
  ) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) => session.sendBinary(data),
    );
  }

  Future<String> _getFirmVersionNative(PrinterInfo info) async {
    return _executeNativeSessionQuery<String>(
      info,
      fallbackValue: '',
      action: (session, config) =>
          session.getFirmVersion(timeout: config.settings.statusTimeout),
    );
  }

  Future<String> _getMediaVersionNative(PrinterInfo info) async {
    return _executeNativeSessionQuery<String>(
      info,
      fallbackValue: '',
      action: (session, config) =>
          session.getMediaVersion(timeout: config.settings.statusTimeout),
    );
  }

  Future<String> _getSerialNumberNative(PrinterInfo info) async {
    return _executeNativeSessionQuery<String>(
      info,
      fallbackValue: '',
      action: (session, config) =>
          session.getSerialNumber(timeout: config.settings.statusTimeout),
    );
  }

  Future<int> _getBatteryWeakNative(PrinterInfo info) async {
    return _executeNativeSessionQuery<int>(
      info,
      fallbackValue: -1,
      action: (session, config) async {
        final status = await session.checkStatus(
          mode: config.settings.statusParseMode,
          timeout: config.settings.statusTimeout,
        );
        final isWeak = await native.BatteryManager(session.transport)
            .isBatteryWeak(cachedStatus: status);
        return isWeak ? 1 : 0;
      },
    );
  }

  Future<int> _getBootModeNative(PrinterInfo info) async {
    return _executeNativeSessionQuery<int>(
      info,
      fallbackValue: -1,
      action: (session, config) =>
          session.getBootMode(timeout: config.settings.statusTimeout),
    );
  }

  Future<String> _getFirmFileVerNative(
    String filePath,
    PrinterInfo info,
  ) async {
    final trimmedPath = filePath.trim();
    if (trimmedPath.isEmpty || !await File(trimmedPath).exists()) {
      return '';
    }

    if (trimmedPath.toLowerCase().endsWith('.pdz')) {
      try {
        final archiveBytes = await File(trimmedPath).readAsBytes();
        final entries = _extractPdzArchiveEntries(archiveBytes);
        if (entries == null || entries.isEmpty) {
          return '';
        }
        return native.FirmwareAndDeviceManager.extractVersionFromPackageHeader(
          entries.first.bytes,
        );
      } catch (_) {
        return '';
      }
    }

    return native.FirmwareAndDeviceManager.getFirmFileVer(trimmedPath);
  }

  Future<String> _getMediaFileVerNative(
    String filePath,
    PrinterInfo info,
  ) async {
    final trimmedPath = filePath.trim();
    if (trimmedPath.isEmpty || !await File(trimmedPath).exists()) {
      return '';
    }

    if (trimmedPath.toLowerCase().endsWith('.pdz')) {
      try {
        final archiveBytes = await File(trimmedPath).readAsBytes();
        final entries = _extractPdzArchiveEntries(archiveBytes);
        if (entries == null || entries.isEmpty) {
          return '';
        }
        return native.FirmwareAndDeviceManager.extractVersionFromPackageHeader(
          entries.first.bytes,
        );
      } catch (_) {
        return '';
      }
    }

    return native.FirmwareAndDeviceManager.getMediaFileVer(trimmedPath);
  }

  Future<PrinterStatus> _removeTemplateNative(
    List<int> keyList,
    PrinterInfo info,
  ) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) async {
        if (!session.transport.isConnected) {
          await session.connect();
        }
        final sentBytes = await session.removeTemplate(keyList);
        return native.PrintJobResult(
          isSuccess: true,
          errorCode: native.BrotherErrorCodes.errorNone,
          status: session.lastStatus,
          bytesTransmitted: sentBytes.length,
          stateHistory: session.stateHistory,
        );
      },
    );
  }

  Future<PrinterStatus> _getTemplateListNative(
    List<TemplateInfo> outTmplList,
    PrinterInfo info,
  ) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) async {
        final result = await session.getTemplateList(
          timeout: config.settings.statusTimeout,
        );
        for (final tmpl in result.templates) {
          outTmplList.add(_toAnotherBrotherTemplateInfo(tmpl));
        }
        return native.PrintJobResult(
          isSuccess: result.errorCode == native.BrotherErrorCodes.errorNone,
          errorCode: result.errorCode,
          status: session.lastStatus,
          bytesTransmitted: 0,
          stateHistory: session.stateHistory,
        );
      },
    );
  }

  Future<PrinterStatus> _getPrinterStatusNative(PrinterInfo info) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) async {
        final status = await session.checkStatus(
          mode: config.settings.statusParseMode,
          timeout: config.settings.statusTimeout,
        );
        return native.PrintJobResult(
          isSuccess: status.errorCode == native.BrotherErrorCodes.errorNone,
          errorCode: status.errorCode,
          status: status,
          bytesTransmitted: 0,
          stateHistory: session.stateHistory,
        );
      },
    );
  }

  Future<PrinterStatus> _updatePrinterSettingsNative(
    Map<PrinterSettingItem, String> settings,
    PrinterInfo info,
  ) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    final nativeSettings = <native.PrinterSettingItem, String>{};
    bool applyReset = false;

    for (final entry in settings.entries) {
      if (entry.key == PrinterSettingItem.RESET) {
        final v = entry.value.trim().toLowerCase();
        applyReset = v.isEmpty || v == '1' || v == 'true';
        continue;
      }
      final nativeKey = _toNativePrinterSettingItem(entry.key);
      if (nativeKey == null) {
        final status = PrinterStatus(
          errorCode: ErrorCode.ERROR_PRINTER_SETTING_NOT_SUPPORTED,
        );
        mResult = status;
        return status;
      }
      nativeSettings[nativeKey] = entry.value;
    }

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) async {
        final result = await session.updatePrinterSettings(
          nativeSettings,
          applyReset: applyReset,
        );
        return native.PrintJobResult(
          isSuccess: result.errorCode == native.BrotherErrorCodes.errorNone,
          errorCode: result.errorCode,
          status: session.lastStatus,
          bytesTransmitted: result.bytesSent.length,
          stateHistory: session.stateHistory,
        );
      },
    );
  }

  Future<PrinterStatus> _getPrinterSettingsNative(
    List<PrinterSettingItem> keys,
    Map<PrinterSettingItem, String> outValues,
    PrinterInfo info,
  ) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    final nativeKeys = <native.PrinterSettingItem>[];
    for (final key in keys) {
      final nativeKey = _toNativePrinterSettingItem(key);
      if (nativeKey == null) {
        final status = PrinterStatus(
          errorCode: ErrorCode.ERROR_PRINTER_SETTING_NOT_SUPPORTED,
        );
        mResult = status;
        return status;
      }
      nativeKeys.add(nativeKey);
    }

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) async {
        final result = await session.getPrinterSettings(
          nativeKeys,
          timeout: config.settings.statusTimeout,
        );
        result.settings.forEach((nativeKey, value) {
          final mappedKey = _toAnotherBrotherPrinterSettingItem(nativeKey);
          if (mappedKey != PrinterSettingItem.UNSUPPORTED) {
            outValues[mappedKey] = value;
          }
        });
        return native.PrintJobResult(
          isSuccess: result.errorCode == native.BrotherErrorCodes.errorNone,
          errorCode: result.errorCode,
          status: session.lastStatus,
          bytesTransmitted: 0,
          stateHistory: session.stateHistory,
        );
      },
    );
  }

  Future<String> _getSystemReportNative(PrinterInfo info) async {
    if (info.port == Port.NET) {
      return '';
    }
    return _executeNativeSessionQuery<String>(
      info,
      fallbackValue: '',
      action: (session, config) =>
          session.getSystemReport(timeout: config.settings.statusTimeout),
    );
  }

  Future<BatteryInfo> _getBatteryInfoNative(PrinterInfo info) async {
    return _executeNativeSessionQuery<BatteryInfo>(
      info,
      fallbackValue: BatteryInfo(),
      action: (session, config) async {
        final status = await session.checkStatus(
          mode: config.settings.statusParseMode,
          timeout: config.settings.statusTimeout,
        );
        final nativeBattery = await native.BatteryManager(session.transport)
            .queryBatteryInfo(cachedStatus: status);
        return _toAnotherBrotherBatteryInfo(nativeBattery);
      },
    );
  }

  Future<PrinterStatus> _getBluetoothPreferenceNative(
    BluetoothPreference btPre,
    PrinterInfo info,
  ) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) async {
        final result = await session.getBluetoothPreference(
          timeout: config.settings.statusTimeout,
        );
        final mapped = _toAnotherBrotherBluetoothPreference(result.preference);
        btPre.authMode = mapped.authMode;
        btPre.enableSsp = mapped.enableSsp;
        btPre.powerMode = mapped.powerMode;
        return native.PrintJobResult(
          isSuccess: result.errorCode == native.BrotherErrorCodes.errorNone,
          errorCode: result.errorCode,
          status: session.lastStatus,
          bytesTransmitted: 0,
          stateHistory: session.stateHistory,
        );
      },
    );
  }

  Future<PrinterStatus> _updateBluetoothPreferenceNative(
    BluetoothPreference btPre,
    PrinterInfo info,
  ) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    final nativePref = _toNativeBluetoothPreference(btPre);

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) async {
        final result = await session.updateBluetoothPreference(
          nativePref,
          timeout: config.settings.statusTimeout,
        );
        return native.PrintJobResult(
          isSuccess: result.errorCode == native.BrotherErrorCodes.errorNone,
          errorCode: result.errorCode,
          status: session.lastStatus,
          bytesTransmitted: result.bytesSent.length,
          stateHistory: session.stateHistory,
        );
      },
    );
  }

  Future<bool> _startPTTPrintNative(
    int key,
    String encode,
    PrinterInfo info,
  ) async {
    final modelId = _toNativeModelId(info.printerModel);
    if (modelId == native.ModelRegistry.fallbackModelId ||
        !_isNativeTemplatePrintSupported(modelId)) {
      _pttSession = null;
      return false;
    }

    if (key < 1 || key > 999) {
      _pttSession = null;
      return false;
    }

    charEncode = encode.trim().isEmpty ? 'SJIS' : encode;

    final pttSession = native.PttSession();
    try {
      pttSession.initialize(
        key,
        settings: _toNativeTemplatePrintSettings(key, info),
      );
      _pttSession = pttSession;
      return _pttSession?.activeTemplateId == key;
    } catch (_) {
      _pttSession = null;
      return false;
    }
  }

  Future<bool> _replaceTextNative(String data, PrinterInfo info) async {
    final modelId = _toNativeModelId(info.printerModel);
    if (modelId == native.ModelRegistry.fallbackModelId ||
        !_isNativeTemplatePrintSupported(modelId)) {
      return false;
    }

    final pttSession = _pttSession;
    if (pttSession == null || pttSession.activeTemplateId == null) {
      return false;
    }

    try {
      pttSession.replaceTextBytes(_encodeNativePttTextBytes(data, charEncode));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _replaceTextIndexNative(
    String data,
    int index,
    PrinterInfo info,
  ) async {
    final modelId = _toNativeModelId(info.printerModel);
    if (modelId == native.ModelRegistry.fallbackModelId ||
        !_isNativeTemplatePrintSupported(modelId)) {
      return false;
    }

    if (index < 1 || index > 99) {
      return false;
    }

    final pttSession = _pttSession;
    if (pttSession == null || pttSession.activeTemplateId == null) {
      return false;
    }

    try {
      pttSession.replaceTextByIndex(
        index,
        data,
        encoding: _resolveNativePttEncoding(charEncode),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _replaceTextNameNative(
    String data,
    String objectName,
    PrinterInfo info,
  ) async {
    final modelId = _toNativeModelId(info.printerModel);
    if (modelId == native.ModelRegistry.fallbackModelId ||
        !_isNativeTemplatePrintSupported(modelId)) {
      return false;
    }

    if (objectName.isEmpty) {
      return false;
    }

    final pttSession = _pttSession;
    if (pttSession == null || pttSession.activeTemplateId == null) {
      return false;
    }

    try {
      final encoding = _resolveNativePttEncoding(charEncode);
      final objectNameBytes = Uint8List.fromList(encoding.encode(objectName));
      if (objectNameBytes.length > 20) {
        return false;
      }
      pttSession.replaceTextByName(objectName, data, encoding: encoding);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<PrinterStatus> _flushPTTPrintNative(PrinterInfo info) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      final status = PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
      mResult = status;
      return status;
    }

    if (!_isNativeTemplatePrintSupported(config.modelId)) {
      final status = PrinterStatus(
        errorCode: ErrorCode.ERROR_TEMPLATE_NOT_PRINT_MODEL,
      );
      mResult = status;
      return status;
    }

    final pttSession = _pttSession;
    if (pttSession == null || pttSession.activeTemplateId == null) {
      final status = PrinterStatus(
        errorCode: ErrorCode.ERROR_WRONG_TEMPLATE_KEY,
      );
      mResult = status;
      return status;
    }

    final copies =
        (!info.useCopyCommandInTemplatePrint && info.numberOfCopies > 1)
        ? info.numberOfCopies
        : 1;

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) async {
        if (!session.transport.isConnected) {
          await session.connect();
        }
        int totalBytesSent = 0;
        for (int i = 0; i < copies; i++) {
          final sentBytes = await pttSession.print(session.transport);
          totalBytesSent += sentBytes.length;
        }
        return native.PrintJobResult(
          isSuccess: true,
          errorCode: native.BrotherErrorCodes.errorNone,
          status: session.lastStatus,
          bytesTransmitted: totalBytesSent,
          stateHistory: session.stateHistory,
        );
      },
    );
  }

  Future<NetPrinter> _getNetPrinterInfoNative(
    String ipAddress,
    PrinterInfo info,
  ) async {
    final trimmedIp = ipAddress.trim();
    if (trimmedIp.isEmpty) {
      return NetPrinter();
    }

    if (UniversalPlatform.isWeb) {
      // TODO(platform-web): Web does not support raw UDP SNMP port 161 socket queries.
      return NetPrinter(ipAddress: trimmedIp);
    }

    final timeoutSec = info.timeout.connectionWaitMSec > 0
        ? ((info.timeout.connectionWaitMSec / 1000).ceil().clamp(1, 10))
        : 3;

    try {
      final nativeInfo = await native.PrinterSession.getNetPrinterInfo(
        trimmedIp,
        timeout: Duration(seconds: timeoutSec),
      );
      return _toAnotherBrotherNetPrinterFromInfo(nativeInfo);
    } catch (_) {
      return NetPrinter();
    }
  }

  Future<LabelParam> _getLabelParamNative(PrinterInfo info) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return LabelParam();
    }

    final spec = native.PrinterSpec.forModel(config.modelId);
    if (spec.series != native.PrinterSeries.ql &&
        spec.series != native.PrinterSeries.pt &&
        spec.series != native.PrinterSeries.td &&
        spec.series != native.PrinterSeries.rj) {
      return LabelParam();
    }

    if ((spec.series == native.PrinterSeries.rj ||
            spec.series == native.PrinterSeries.td) &&
        (config.settings.customPaperCommandBytes == null ||
            config.settings.customPaperCommandBytes!.isEmpty) &&
        config.settings.customPaperInfo == null) {
      return LabelParam();
    }

    final profile = _resolveEffectivePaperProfile(config.settings);
    return _toAnotherBrotherLabelParam(profile, spec: spec, info: info);
  }

  Future<LabelInfo> _getLabelInfoNative(PrinterInfo info) async {
    final modelId = _toNativeModelId(info.printerModel);
    if (modelId == native.ModelRegistry.fallbackModelId) {
      return LabelInfo();
    }

    final spec = native.PrinterSpec.forModel(modelId);
    if (spec.series != native.PrinterSeries.ql &&
        spec.series != native.PrinterSeries.pt) {
      return LabelInfo();
    }

    return _executeNativeSessionQuery<LabelInfo>(
      info,
      fallbackValue: LabelInfo(),
      action: (session, config) async {
        final status = await session.checkStatus(
          mode: config.settings.statusParseMode,
          timeout: config.settings.statusTimeout,
        );
        return _toAnotherBrotherLabelInfo(status, info, spec: spec);
      },
    );
  }

  Future<bool> _startCommunicationNative(PrinterInfo info) async {
    final existing = _activeSession;
    if (existing != null && existing.transport.isConnected) {
      return true;
    }

    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return false;
    }

    final transport = await _createNativeTransport(
      info,
      modelId: config.modelId,
      settings: config.settings,
    );
    if (transport == null) {
      return false;
    }

    final session = native.PrinterSession(
      transport: transport,
      modelId: config.modelId,
    );

    try {
      await session.connect();
      _activeSession = session;
      return session.transport.isConnected;
    } catch (_) {
      _activeSession = null;
      return false;
    }
  }

  Future<bool> _endCommunicationNative() async {
    final session = _activeSession;
    _activeSession = null;
    if (session == null) {
      return true;
    }

    try {
      await session.disconnect();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _cancelNative() async {
    mCancel = true;
    final targetSession = _runningSession ?? _activeSession;
    if (targetSession != null) {
      try {
        await targetSession.cancel();
      } catch (_) {
        return false;
      }
    }
    return true;
  }

  Future<T> _executeNativeSessionQuery<T>(
    PrinterInfo info, {
    required T fallbackValue,
    required Future<T> Function(
      native.PrinterSession session,
      ({int modelId, native.PrintSettings settings}) config,
    )
    action,
  }) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return fallbackValue;
    }

    final persistentSession = _activeSession;
    final isPersistent =
        persistentSession != null && persistentSession.transport.isConnected;

    final native.PrinterSession session;
    if (isPersistent) {
      session = persistentSession;
    } else {
      final transport = await _createNativeTransport(
        info,
        modelId: config.modelId,
        settings: config.settings,
      );
      if (transport == null) {
        return fallbackValue;
      }
      session = native.PrinterSession(
        transport: transport,
        modelId: config.modelId,
      );
    }

    _runningSession = session;
    try {
      return await action(session, config);
    } catch (_) {
      return fallbackValue;
    } finally {
      if (identical(_runningSession, session)) {
        _runningSession = null;
      }
      if (!isPersistent) {
        try {
          await session.disconnect();
        } catch (_) {}
      }
    }
  }

  Future<PrinterStatus> _executeNativePackageFileOperation(
    String filepath,
    PrinterInfo info, {
    required Future<native.FileTransferResult> Function(
      native.PrinterSession session,
      String targetFilePath,
    )
    transferFile,
  }) async {
    final config = await _createNativePrintConfig(info);
    if (config == null) {
      return PrinterStatus(errorCode: ErrorCode.ERROR_NOT_SAME_MODEL);
    }

    final trimmedPath = filepath.trim();
    if (trimmedPath.isEmpty || !await File(trimmedPath).exists()) {
      final status = PrinterStatus(errorCode: ErrorCode.ERROR_FILE_NOT_FOUND);
      mResult = status;
      return status;
    }

    final lowerPath = trimmedPath.toLowerCase();
    final isPdz = lowerPath.endsWith('.pdz');
    final isPd3OrBlf = lowerPath.endsWith('.pd3') || lowerPath.endsWith('.blf');
    if (!isPdz && !isPd3OrBlf) {
      final status = PrinterStatus(
        errorCode: ErrorCode.ERROR_FILE_NOT_SUPPORTED,
      );
      mResult = status;
      return status;
    }

    return _executeNativePrintSession(
      info,
      config: config,
      action: (session) async {
        if (!isPdz) {
          final txResult = await transferFile(session, trimmedPath);
          return native.PrintJobResult(
            isSuccess: txResult.isSuccess,
            errorCode: txResult.errorCode,
            status: session.lastStatus,
            bytesTransmitted: txResult.bytesTransferred,
            stateHistory: session.stateHistory,
          );
        }

        final archiveBytes = await File(trimmedPath).readAsBytes();
        final entries = _extractPdzArchiveEntries(archiveBytes);
        if (entries == null || entries.isEmpty) {
          return native.PrintJobResult(
            isSuccess: false,
            errorCode: native.BrotherErrorCodes.errorUnsupportedFile,
            status: session.lastStatus,
            bytesTransmitted: 0,
            stateHistory: session.stateHistory,
          );
        }

        final tempDir = await Directory.systemTemp.createTemp(
          'another_brother_pdz_',
        );
        try {
          int totalBytesTransferred = 0;
          for (int i = 0; i < entries.length; i++) {
            final entry = entries[i];
            final sanitizedName = entry.name
                .replaceAll('\\', '/')
                .split('/')
                .last;
            final extractedPath = '${tempDir.path}/${i}_$sanitizedName';
            await File(extractedPath).writeAsBytes(entry.bytes, flush: true);

            final txResult = await transferFile(session, extractedPath);
            totalBytesTransferred += txResult.bytesTransferred;
            if (!txResult.isSuccess) {
              return native.PrintJobResult(
                isSuccess: false,
                errorCode: txResult.errorCode,
                status: session.lastStatus,
                bytesTransmitted: totalBytesTransferred,
                stateHistory: session.stateHistory,
              );
            }
          }

          return native.PrintJobResult(
            isSuccess: true,
            errorCode: native.BrotherErrorCodes.errorNone,
            status: session.lastStatus,
            bytesTransmitted: totalBytesTransferred,
            stateHistory: session.stateHistory,
          );
        } finally {
          try {
            if (await tempDir.exists()) {
              await tempDir.delete(recursive: true);
            }
          } catch (_) {}
        }
      },
    );
  }

  Future<PrinterStatus> _executeNativePrintSession(
    PrinterInfo info, {
    required ({int modelId, native.PrintSettings settings}) config,
    required Future<native.PrintJobResult> Function(
      native.PrinterSession session,
    )
    action,
  }) async {
    final persistentSession = _activeSession;
    final isPersistent =
        persistentSession != null && persistentSession.transport.isConnected;

    final native.PrinterSession session;
    if (isPersistent) {
      session = persistentSession;
    } else {
      final transport = await _createNativeTransport(
        info,
        modelId: config.modelId,
        settings: config.settings,
      );
      if (transport == null) {
        return PrinterStatus(errorCode: _missingTransportErrorCode(info));
      }
      session = native.PrinterSession(
        transport: transport,
        modelId: config.modelId,
      );
    }

    mCancel = false;
    _runningSession = session;
    try {
      final result = await action(session);
      final status = _toAnotherBrotherPrinterStatus(result, info);
      mResult = status;
      return status;
    } catch (e, st) {
      developer.log(
        'native session failed port=${info.port.getName()} '
        'ip=${info.ipAddress} mac=${info.macAddress}: $e',
        name: 'BrotherNet',
        error: e,
        stackTrace: st,
      );
      final status = PrinterStatus(
        errorCode: ErrorCode.ERROR_COMMUNICATION_ERROR,
      );
      mResult = status;
      return status;
    } finally {
      if (identical(_runningSession, session)) {
        _runningSession = null;
      }
      if (!isPersistent) {
        try {
          await session.disconnect();
        } catch (_) {}
      }
    }
  }
}

final Map<String, native.DiscoveredPrinter> _cachedBleDiscoveredPrinters =
    <String, native.DiscoveredPrinter>{};

void _cacheDiscoveredBlePrinter(
  native.DiscoveredPrinter device, {
  required String localName,
}) {
  final nameKey = localName.trim().toUpperCase();
  if (nameKey.isNotEmpty) {
    _cachedBleDiscoveredPrinters[nameKey] = device;
  }
  final macKey = device.identifier.trim().toUpperCase();
  if (macKey.isNotEmpty) {
    _cachedBleDiscoveredPrinters[macKey] = device;
  }
}

native.DiscoveredPrinter? _lookupCachedBlePrinter({
  required String localName,
  required String mac,
}) {
  if (mac.isNotEmpty) {
    final byMac = _cachedBleDiscoveredPrinters[mac.toUpperCase()];
    if (byMac != null) return byMac;
  }
  if (localName.isNotEmpty) {
    final upperName = localName.toUpperCase();
    final exact = _cachedBleDiscoveredPrinters[upperName];
    if (exact != null) return exact;
    for (final entry in _cachedBleDiscoveredPrinters.entries) {
      if (entry.key.contains(upperName) ||
          entry.value.modelName.toUpperCase().contains(upperName)) {
        return entry.value;
      }
    }
  }
  return null;
}

NetPrinter _toAnotherBrotherNetPrinter(native.DiscoveredPrinter discovered) {
  final ip =
      (discovered.metadata['ipAddress'] as String?) ?? discovered.identifier;
  final serNo = (discovered.metadata['serialNumber'] as String?) ?? '';
  var mac = (discovered.metadata['macAddress'] as String?) ?? '';
  final nodeName = (discovered.metadata['nodeName'] as String?) ?? '';
  final location = (discovered.metadata['location'] as String?) ?? '';
  if (mac.trim().isEmpty) {
    mac = _macFromBrotherNodeName(nodeName);
  }
  // App UIs often key Wi‑Fi rows by macAddress; fall back to IP so SNMP-only
  // hits are not filtered out as empty.
  if (mac.trim().isEmpty && ip.trim().isNotEmpty) {
    mac = ip.trim();
  }
  return NetPrinter(
    modelName: discovered.modelName,
    serNo: serNo,
    ipAddress: ip,
    macAddress: mac,
    nodeName: nodeName,
    location: location,
  );
}

String _macFromBrotherNodeName(String nodeName) {
  final upper = nodeName.trim().toUpperCase();
  final match = RegExp(r'BRW([0-9A-F]{12})').firstMatch(upper);
  if (match == null) return '';
  final hex = match.group(1)!;
  return List.generate(6, (i) => hex.substring(i * 2, i * 2 + 2)).join(':');
}

NetPrinter _toAnotherBrotherNetPrinterFromInfo(
  native.NetPrinterInfo nativeInfo,
) {
  return NetPrinter(
    modelName: nativeInfo.modelName,
    serNo: nativeInfo.serNo,
    ipAddress: nativeInfo.ipAddress,
    macAddress: nativeInfo.macAddress,
    nodeName: nativeInfo.nodeName,
    location: nativeInfo.location,
  );
}

LabelParam _toAnotherBrotherLabelParam(
  native.PaperProfile profile, {
  required native.PrinterSpec spec,
  required PrinterInfo info,
}) {
  final isPvcTube =
      spec.series == native.PrinterSeries.pt &&
      profile.paperId >= 29 &&
      profile.paperId <= 36;
  return LabelParam(
      labelWidth: profile.physicalWidthMm,
      labelLength: profile.physicalLengthMm,
      paperWidth: profile.physicalWidthMm.toDouble(),
      paperLength: profile.physicalLengthMm.toDouble(),
      imageAreaWidth: profile.widthDots,
      imageAreaLength: profile.lengthDots,
      pinOffsetLeft: profile.leftPinOffsetDots,
      pinOffsetRight: profile.rightPinOffsetDots,
      physicalOffsetX: profile.marginLeftDots,
      physicalOffsetY: profile.marginTopDots,
      labelType: profile.mediaTypeByte,
      paperID: profile.paperId,
      paperName: profile.paperName,
    )
    ..headPinNum = spec.printHeadPins
    ..tubeHeadPinNum = isPvcTube ? spec.printHeadPins : 0
    ..isAutoCut = info.isAutoCut && spec.autoCutSupported
    ..isEndCut =
        (info.isCutAtEnd || info.isLabelEndCut) && spec.chainPrintSupported
    ..isHalfCut = info.isHalfCut && spec.halfCutSupported
    ..isSpecialTape = info.isSpecialTape
    ..isCutMark = info.isCutMark;
}

LabelColor _resolveNativeStatusLabelColor(native.PrinterStatus status) {
  final raw = status.rawBytes;
  if (raw.length > 24 && raw[24] != 0) {
    final color = LabelColor.valueFromID(raw[24]);
    if (color != LabelColor.UNSUPPORT) {
      return color;
    }
  }
  return LabelColor.WHITE;
}

LabelColor _resolveNativeStatusLabelFontColor(native.PrinterStatus status) {
  final raw = status.rawBytes;
  if (raw.length > 25 && raw[25] != 0) {
    if (raw[25] == 0x81) {
      return LabelColor.RED;
    }
    if (raw[25] == 0x01) {
      return LabelColor.BLACK;
    }
    final color = LabelColor.valueFromID(raw[25]);
    if (color != LabelColor.UNSUPPORT) {
      return color;
    }
  }
  return LabelColor.BLACK;
}

LabelInfo _toAnotherBrotherLabelInfo(
  native.PrinterStatus status,
  PrinterInfo info, {
  required native.PrinterSpec spec,
}) {
  final raw = status.rawBytes;
  final inkColorByte = raw.length > 25 ? raw[25] : 0;
  final detectedPaper = native.PaperDatabase.detectLoadedPaper(
    spec.modelId,
    mediaWidthMm: status.mediaWidthMm,
    mediaLengthMm: status.mediaLengthMm,
    mediaType: status.mediaType,
    inkColorByte: inkColorByte,
  );

  int labelNameIndex = -1;
  if (detectedPaper != null) {
    final order = info.printerModel.getLabelOrder(detectedPaper.paperId);
    if (order >= 0 && order != 255) {
      labelNameIndex = order;
    }
  }

  return LabelInfo(
    labelNameIndex: labelNameIndex,
    isAutoCut: info.isAutoCut && spec.autoCutSupported,
    isEndCut:
        (info.isCutAtEnd || info.isLabelEndCut) && spec.chainPrintSupported,
    isHalfCut: info.isHalfCut && spec.halfCutSupported,
    isSpecialTape: info.isSpecialTape,
    isCutMark: info.isCutMark,
    labelColor: _resolveNativeStatusLabelColor(status),
    labelFontColor: _resolveNativeStatusLabelFontColor(status),
    labelType: status.mediaType,
  );
}

BluetoothPrinter _toAnotherBrotherBluetoothPrinter(
  native.DiscoveredPrinter discovered,
) {
  return BluetoothPrinter(
    modelName: discovered.modelName,
    macAddress: discovered.identifier,
  );
}

BLEPrinter _toAnotherBrotherBlePrinter(native.DiscoveredPrinter discovered) {
  final localName =
      (discovered.metadata['localName'] as String?) ?? discovered.modelName;
  return BLEPrinter(localName: localName.trim());
}

TemplateInfo _toAnotherBrotherTemplateInfo(native.TemplateInfo nativeTemplate) {
  Uint8List? modifiedDateBytes;
  if (nativeTemplate.modifiedDate != null) {
    final filetime =
        (nativeTemplate.modifiedDate!.millisecondsSinceEpoch * 10000) +
        116444736000000000;
    final bd = ByteData(8)..setUint64(0, filetime, Endian.little);
    modifiedDateBytes = bd.buffer.asUint8List();
  } else if (nativeTemplate.rawDateTimeWord != 0) {
    final bd = ByteData(8)
      ..setUint64(0, nativeTemplate.rawDateTimeWord, Endian.big);
    modifiedDateBytes = bd.buffer.asUint8List();
  }

  return TemplateInfo(
    key: nativeTemplate.key,
    fileSize: nativeTemplate.fileSize,
    checksum: nativeTemplate.checksum,
    modifiedDate: modifiedDateBytes,
    fileName: nativeTemplate.name,
    modifiedDateRaw: nativeTemplate.rawDateTimeWord,
  );
}

native.PrinterSettingItem? _toNativePrinterSettingItem(
  PrinterSettingItem item,
) {
  if (item == PrinterSettingItem.NET_BOOTMODE) {
    return native.PrinterSettingItem.netBootMode;
  }
  if (item == PrinterSettingItem.NET_INTERFACE) {
    return native.PrinterSettingItem.netInterface;
  }
  if (item == PrinterSettingItem.NET_USED_IPV6) {
    return native.PrinterSettingItem.netUsedIpv6;
  }
  if (item == PrinterSettingItem.NET_PRIORITY_IPV6) {
    return native.PrinterSettingItem.netPriorityIpv6;
  }
  if (item == PrinterSettingItem.NET_IPV4_BOOTMETHOD) {
    return native.PrinterSettingItem.netIpv4BootMethod;
  }
  if (item == PrinterSettingItem.NET_STATIC_IPV4ADDRESS) {
    return native.PrinterSettingItem.netStaticIpv4Address;
  }
  if (item == PrinterSettingItem.NET_SUBNETMASK) {
    return native.PrinterSettingItem.netSubnetMask;
  }
  if (item == PrinterSettingItem.NET_GATEWAY) {
    return native.PrinterSettingItem.netGateway;
  }
  if (item == PrinterSettingItem.NET_DNS_IPV4_BOOTMETHOD) {
    return native.PrinterSettingItem.netDnsIpv4BootMethod;
  }
  if (item == PrinterSettingItem.NET_PRIMARY_DNS_IPV4ADDRESS) {
    return native.PrinterSettingItem.netPrimaryDnsIpv4Address;
  }
  if (item == PrinterSettingItem.NET_SECOND_DNS_IPV4ADDRESS) {
    return native.PrinterSettingItem.netSecondaryDnsIpv4Address;
  }
  if (item == PrinterSettingItem.NET_IPV6_BOOTMETHOD) {
    return native.PrinterSettingItem.netIpv6BootMethod;
  }
  if (item == PrinterSettingItem.NET_STATIC_IPV6ADDRESS) {
    return native.PrinterSettingItem.netStaticIpv6Address;
  }
  if (item == PrinterSettingItem.NET_PRIMARY_DNS_IPV6ADDRESS) {
    return native.PrinterSettingItem.netPrimaryDnsIpv6Address;
  }
  if (item == PrinterSettingItem.NET_SECOND_DNS_IPV6ADDRESS) {
    return native.PrinterSettingItem.netSecondaryDnsIpv6Address;
  }
  if (item == PrinterSettingItem.NET_IPV6ADDRESS_LIST) {
    return native.PrinterSettingItem.netIpv6AddressList;
  }
  if (item == PrinterSettingItem.NET_COMMUNICATION_MODE) {
    return native.PrinterSettingItem.netCommunicationMode;
  }
  if (item == PrinterSettingItem.NET_SSID) {
    return native.PrinterSettingItem.netSsid;
  }
  if (item == PrinterSettingItem.NET_CHANNEL) {
    return native.PrinterSettingItem.netChannel;
  }
  if (item == PrinterSettingItem.NET_AUTHENTICATION_METHOD) {
    return native.PrinterSettingItem.netAuthenticationMethod;
  }
  if (item == PrinterSettingItem.NET_ENCRYPTIONMODE) {
    return native.PrinterSettingItem.netEncryptionMode;
  }
  if (item == PrinterSettingItem.NET_WEPKEY) {
    return native.PrinterSettingItem.netWepKey;
  }
  if (item == PrinterSettingItem.NET_PASSPHRASE) {
    return native.PrinterSettingItem.netPassphrase;
  }
  if (item == PrinterSettingItem.NET_USER_ID) {
    return native.PrinterSettingItem.netUserId;
  }
  if (item == PrinterSettingItem.NET_PASSWORD) {
    return native.PrinterSettingItem.netPassword;
  }
  if (item == PrinterSettingItem.NET_NODENAME) {
    return native.PrinterSettingItem.netNodeName;
  }
  if (item == PrinterSettingItem.WIRELESSDIRECT_KEY_CREATE_MODE) {
    return native.PrinterSettingItem.wirelessDirectAutoGeneration;
  }
  if (item == PrinterSettingItem.WIRELESSDIRECT_SSID) {
    return native.PrinterSettingItem.wirelessDirectSsid;
  }
  if (item == PrinterSettingItem.WIRELESSDIRECT_NETWORK_KEY) {
    return native.PrinterSettingItem.wirelessDirectKey;
  }
  if (item == PrinterSettingItem.BT_ISDISCOVERABLE) {
    return native.PrinterSettingItem.btIsDiscoverable;
  }
  if (item == PrinterSettingItem.BT_DEVICENAME) {
    return native.PrinterSettingItem.btDeviceName;
  }
  if (item == PrinterSettingItem.BT_BOOTMODE) {
    return native.PrinterSettingItem.btBootMode;
  }
  if (item == PrinterSettingItem.PRINTER_POWEROFFTIME) {
    return native.PrinterSettingItem.powerInactivityTimeAc;
  }
  if (item == PrinterSettingItem.PRINTER_POWEROFFTIME_BATTERY) {
    return native.PrinterSettingItem.powerInactivityTimeBattery;
  }
  if (item == PrinterSettingItem.PRINT_JPEG_HALFTONE) {
    return native.PrinterSettingItem.printJpegHalftone;
  }
  if (item == PrinterSettingItem.PRINT_JPEG_SCALE) {
    return native.PrinterSettingItem.printJpegScale;
  }
  if (item == PrinterSettingItem.PRINT_DENSITY) {
    return native.PrinterSettingItem.printDensity;
  }
  if (item == PrinterSettingItem.PRINT_SPEED) {
    return native.PrinterSettingItem.printSpeed;
  }
  if (item == PrinterSettingItem.BT_AUTO_CONNECTION) {
    return native.PrinterSettingItem.btAutoConnection;
  }
  return null;
}

PrinterSettingItem _toAnotherBrotherPrinterSettingItem(
  native.PrinterSettingItem item,
) {
  switch (item) {
    case native.PrinterSettingItem.netBootMode:
      return PrinterSettingItem.NET_BOOTMODE;
    case native.PrinterSettingItem.netInterface:
      return PrinterSettingItem.NET_INTERFACE;
    case native.PrinterSettingItem.netUsedIpv6:
      return PrinterSettingItem.NET_USED_IPV6;
    case native.PrinterSettingItem.netPriorityIpv6:
      return PrinterSettingItem.NET_PRIORITY_IPV6;
    case native.PrinterSettingItem.netIpv4BootMethod:
      return PrinterSettingItem.NET_IPV4_BOOTMETHOD;
    case native.PrinterSettingItem.netStaticIpv4Address:
      return PrinterSettingItem.NET_STATIC_IPV4ADDRESS;
    case native.PrinterSettingItem.netSubnetMask:
      return PrinterSettingItem.NET_SUBNETMASK;
    case native.PrinterSettingItem.netGateway:
      return PrinterSettingItem.NET_GATEWAY;
    case native.PrinterSettingItem.netDnsIpv4BootMethod:
      return PrinterSettingItem.NET_DNS_IPV4_BOOTMETHOD;
    case native.PrinterSettingItem.netPrimaryDnsIpv4Address:
      return PrinterSettingItem.NET_PRIMARY_DNS_IPV4ADDRESS;
    case native.PrinterSettingItem.netSecondaryDnsIpv4Address:
      return PrinterSettingItem.NET_SECOND_DNS_IPV4ADDRESS;
    case native.PrinterSettingItem.netIpv6BootMethod:
      return PrinterSettingItem.NET_IPV6_BOOTMETHOD;
    case native.PrinterSettingItem.netStaticIpv6Address:
      return PrinterSettingItem.NET_STATIC_IPV6ADDRESS;
    case native.PrinterSettingItem.netPrimaryDnsIpv6Address:
      return PrinterSettingItem.NET_PRIMARY_DNS_IPV6ADDRESS;
    case native.PrinterSettingItem.netSecondaryDnsIpv6Address:
      return PrinterSettingItem.NET_SECOND_DNS_IPV6ADDRESS;
    case native.PrinterSettingItem.netIpv6AddressList:
      return PrinterSettingItem.NET_IPV6ADDRESS_LIST;
    case native.PrinterSettingItem.netCommunicationMode:
      return PrinterSettingItem.NET_COMMUNICATION_MODE;
    case native.PrinterSettingItem.netSsid:
      return PrinterSettingItem.NET_SSID;
    case native.PrinterSettingItem.netChannel:
      return PrinterSettingItem.NET_CHANNEL;
    case native.PrinterSettingItem.netAuthenticationMethod:
      return PrinterSettingItem.NET_AUTHENTICATION_METHOD;
    case native.PrinterSettingItem.netEncryptionMode:
      return PrinterSettingItem.NET_ENCRYPTIONMODE;
    case native.PrinterSettingItem.netWepKey:
      return PrinterSettingItem.NET_WEPKEY;
    case native.PrinterSettingItem.netPassphrase:
      return PrinterSettingItem.NET_PASSPHRASE;
    case native.PrinterSettingItem.netUserId:
      return PrinterSettingItem.NET_USER_ID;
    case native.PrinterSettingItem.netPassword:
      return PrinterSettingItem.NET_PASSWORD;
    case native.PrinterSettingItem.netNodeName:
      return PrinterSettingItem.NET_NODENAME;
    case native.PrinterSettingItem.wirelessDirectAutoGeneration:
      return PrinterSettingItem.WIRELESSDIRECT_KEY_CREATE_MODE;
    case native.PrinterSettingItem.wirelessDirectSsid:
      return PrinterSettingItem.WIRELESSDIRECT_SSID;
    case native.PrinterSettingItem.wirelessDirectKey:
      return PrinterSettingItem.WIRELESSDIRECT_NETWORK_KEY;
    case native.PrinterSettingItem.btIsDiscoverable:
      return PrinterSettingItem.BT_ISDISCOVERABLE;
    case native.PrinterSettingItem.btDeviceName:
      return PrinterSettingItem.BT_DEVICENAME;
    case native.PrinterSettingItem.btBootMode:
      return PrinterSettingItem.BT_BOOTMODE;
    case native.PrinterSettingItem.powerInactivityTimeAc:
      return PrinterSettingItem.PRINTER_POWEROFFTIME;
    case native.PrinterSettingItem.powerInactivityTimeBattery:
      return PrinterSettingItem.PRINTER_POWEROFFTIME_BATTERY;
    case native.PrinterSettingItem.printJpegHalftone:
      return PrinterSettingItem.PRINT_JPEG_HALFTONE;
    case native.PrinterSettingItem.printJpegScale:
      return PrinterSettingItem.PRINT_JPEG_SCALE;
    case native.PrinterSettingItem.printDensity:
      return PrinterSettingItem.PRINT_DENSITY;
    case native.PrinterSettingItem.printSpeed:
      return PrinterSettingItem.PRINT_SPEED;
    case native.PrinterSettingItem.btAutoConnection:
      return PrinterSettingItem.BT_AUTO_CONNECTION;
    default:
      return PrinterSettingItem.UNSUPPORTED;
  }
}

HealthStatus _toAnotherBrotherHealthStatus(native.BatteryHealthStatus status) {
  switch (status) {
    case native.BatteryHealthStatus.excellent:
      return HealthStatus.Excellent;
    case native.BatteryHealthStatus.good:
      return HealthStatus.Good;
    case native.BatteryHealthStatus.soonToReplace:
      return HealthStatus.ReplaceSoon;
    case native.BatteryHealthStatus.replace:
      return HealthStatus.ReplaceBattery;
    case native.BatteryHealthStatus.notInstalled:
      return HealthStatus.NotInstalled;
  }
}

BatteryInfo _toAnotherBrotherBatteryInfo(native.BatteryInfo nativeInfo) {
  return BatteryInfo(
    chargeLevel: nativeInfo.chargeLevelPercent,
    healthLevel: nativeInfo.healthLevel,
    healthStatus: _toAnotherBrotherHealthStatus(nativeInfo.healthStatus),
  );
}

BluetoothPreference _toAnotherBrotherBluetoothPreference(
  native.BluetoothPreference nativePref,
) {
  return BluetoothPreference(
    enableSsp: nativePref.enableSsp != null
        ? SSP.getSsp(nativePref.enableSsp!.code)
        : SSP.NOCHANGE,
    powerMode: nativePref.powerSaveMode != null
        ? PowerSaveMode.getPowerSaveMode(nativePref.powerSaveMode!.code)
        : PowerSaveMode.NOCHANGE,
    authMode: nativePref.authMode != null
        ? AuthMode.getAuthMode(nativePref.authMode!.code)
        : AuthMode.NOCHANGE,
  );
}

native.BluetoothPreference _toNativeBluetoothPreference(
  BluetoothPreference btPre,
) {
  final hasExplicitSsp = btPre.enableSsp != SSP.NOCHANGE;
  final native.BtAuthMode? nativeAuthMode =
      (hasExplicitSsp && btPre.authMode == AuthMode.AUTH_NO_ENC_NO)
      ? null
      : native.BtAuthMode.fromCommand(btPre.authMode.getCommand());

  return native.BluetoothPreference(
    enableSsp: native.BtSsp.fromCommand(btPre.enableSsp.getCommand()),
    powerSaveMode: native.BtPowerSaveMode.fromCommand(
      btPre.powerMode.getCommand(),
    ),
    authMode: nativeAuthMode,
  );
}

bool _isNativeTemplatePrintSupported(int modelId) {
  final spec = native.PrinterSpec.forModel(modelId);
  switch (spec.series) {
    case native.PrinterSeries.ql:
    case native.PrinterSeries.pt:
    case native.PrinterSeries.rj:
    case native.PrinterSeries.td:
    case native.PrinterSeries.pj:
      return true;
    case native.PrinterSeries.mw:
    case native.PrinterSeries.unknown:
      return false;
  }
}

native.TemplatePrintSettings _toNativeTemplatePrintSettings(
  int key,
  PrinterInfo info,
) {
  final copies = (info.useCopyCommandInTemplatePrint && info.numberOfCopies > 0)
      ? info.numberOfCopies
      : 1;
  return native.TemplatePrintSettings(
    templateKey: key,
    copies: copies,
    autoCut: info.isAutoCut,
    halfCut: info.isHalfCut,
    chainPrint: !info.isCutAtEnd && !info.isLabelEndCut,
  );
}

Encoding _resolveNativePttEncoding(String encode) {
  final normalized = encode.trim().toLowerCase();
  if (normalized == 'utf-8' || normalized == 'utf8') {
    return utf8;
  }
  if (normalized == 'us-ascii' || normalized == 'ascii') {
    return ascii;
  }
  if (normalized == 'iso-8859-1' ||
      normalized == 'latin1' ||
      normalized == 'latin-1') {
    return latin1;
  }
  return Encoding.getByName(encode.trim()) ?? utf8;
}

Uint8List _encodeNativePttTextBytes(String text, String encode) {
  final encoding = _resolveNativePttEncoding(encode);
  try {
    return Uint8List.fromList(encoding.encode(text));
  } catch (_) {
    return Uint8List.fromList(utf8.encode(text));
  }
}

bool _isLikelyBrotherBlePrinterName(String localName) {
  final upper = localName.trim().toUpperCase();
  if (upper.isEmpty) return false;
  // Exclude raw MAC-address fallback names (e.g. "DC:0D:30:42:50:EC" or "DC-0D-30-42-50-EC")
  if (RegExp(r'^[0-9A-F]{2}([:-][0-9A-F]{2}){5}$').hasMatch(upper)) {
    return false;
  }
  const brotherPrefixes = <String>[
    'RJ-',
    'RJ_',
    'QL-',
    'QL_',
    'PT-',
    'PT_',
    'TD-',
    'TD_',
    'PJ-',
    'PJ_',
    'MW-',
    'MW_',
    'BROTHER',
  ];
  for (final prefix in brotherPrefixes) {
    if (upper.contains(prefix)) {
      return true;
    }
  }
  final allModelNames = Model.getValues()
      .where((m) => m != Model.UNSUPPORTED)
      .map((m) => m.getName())
      .toList();
  return _matchesBluetoothModelFilter(localName, allModelNames);
}

bool _matchesBluetoothModelFilter(
  String discoveredModelName,
  List<String> targetModelNames,
) {
  final activeFilters = targetModelNames
      .map((m) => m.trim())
      .where((m) => m.isNotEmpty)
      .toList();
  if (activeFilters.isEmpty) {
    return true;
  }

  final discoveredUpper = discoveredModelName.trim().toUpperCase();
  if (discoveredUpper.isEmpty) {
    return false;
  }
  final discoveredHyphenated = discoveredUpper.replaceAll('_', '-');
  final discoveredCompact = discoveredUpper.replaceAll(RegExp(r'[-_\s]'), '');

  for (final rawTarget in activeFilters) {
    final targetUpper = rawTarget.toUpperCase();
    final targetHyphenated = targetUpper.replaceAll('_', '-');
    final targetCompact = targetUpper.replaceAll(RegExp(r'[-_\s]'), '');

    if (discoveredUpper.contains(targetUpper) ||
        discoveredHyphenated.contains(targetHyphenated) ||
        (targetCompact.isNotEmpty &&
            discoveredCompact.contains(targetCompact))) {
      return true;
    }

    // Handle PT models that may advertise without the "PT-" prefix (e.g. "P910BT" for "PT-P910BT").
    if (targetHyphenated.startsWith('PT-') && targetHyphenated.length >= 7) {
      final withoutPtPrefix = targetHyphenated.substring(3);
      if (discoveredHyphenated.contains(withoutPtPrefix)) {
        return true;
      }
    }
  }

  return false;
}

/// True when SNMP/mDNS discovery already identified a Brother LAN printer even
/// if the advertised name is a `BRW…` hostname rather than `QL_810W`.
bool _looksLikeBrotherNetDiscovery({
  required String modelName,
  required String nodeName,
  required String serialNumber,
}) {
  final blob = '$modelName $nodeName'.toUpperCase();
  if (blob.contains('BROTHER') ||
      blob.contains('QL-') ||
      blob.contains('QL_') ||
      blob.contains('RJ-') ||
      blob.contains('RJ_') ||
      blob.contains('PT-') ||
      blob.contains('PT_') ||
      blob.contains('TD-') ||
      blob.contains('PJ-') ||
      blob.contains('BRW')) {
    return true;
  }
  // Brother private SNMP serial OID responses have no model string sometimes.
  return serialNumber.trim().isNotEmpty;
}

bool _matchesDifferentBrotherModel(
  String discoveredModelName,
  List<String> targetModelNames,
) {
  if (_matchesBluetoothModelFilter(discoveredModelName, targetModelNames)) {
    return false;
  }
  final allSpecificModels = Model.getValues()
      .where((m) => m != Model.UNSUPPORTED)
      .map((m) => m.getName())
      .toList();
  return _matchesBluetoothModelFilter(discoveredModelName, allSpecificModels);
}

int _toNativeModelId(Model model) {
  final byName = native.ModelRegistry.findByName(model.getName());
  if (byName != null) {
    return byName.id;
  }
  final id = model.getId();
  if (id >= 0 && id < native.ModelRegistry.models.length) {
    return id;
  }
  return native.ModelRegistry.fallbackModelId;
}

Future<({int modelId, native.PrintSettings settings})?>
_createNativePrintConfig(PrinterInfo info) async {
  final modelId = _toNativeModelId(info.printerModel);
  if (modelId == native.ModelRegistry.fallbackModelId) {
    return null;
  }

  final customPaperBytes = await _loadNativeCustomPaperBytes(info);
  final nativeCustomPaperInfo = _toNativeCustomPaperInfo(
    info,
    modelId: modelId,
  );
  final paperId = _resolveNativePaperId(info, modelId: modelId);
  final settings = _toNativePrintSettings(
    info,
    modelId: modelId,
    paperId: paperId,
    customPaperInfo: nativeCustomPaperInfo,
    customPaperCommandBytes: customPaperBytes,
  );

  return (modelId: modelId, settings: settings);
}

int? _resolveNativePaperId(PrinterInfo info, {required int modelId}) {
  if (info.printerModel.labelPrinter()) {
    if (info.labelNameIndex >= 0) {
      final labelId = info.printerModel.getLabelID(info.labelNameIndex);
      if (labelId != 255) {
        return labelId;
      }
    }
    return info.printerModel.getDefaultPaper();
  }

  final spec = native.PrinterSpec.forModel(modelId);
  if (spec.series == native.PrinterSeries.pj ||
      spec.series == native.PrinterSeries.mw) {
    return info.paperSize.getPaperId();
  }
  if (spec.series == native.PrinterSeries.rj ||
      spec.series == native.PrinterSeries.td) {
    // Avoid returning PaperSize.CUSTOM (254) for RJ/TD printers because 254
    // matches PaperDatabase.pjCustomPaper (PocketJet 2464-dot profile) in
    // PaperDatabase.getLabelParam. Use PaperDatabase.rj102mmRoll.paperId (301)
    // as in another_brother_native/example.
    return native.PaperDatabase.rj102mmRoll.paperId;
  }

  return info.printerModel.getDefaultPaper();
}

native.HalftoneMode _toNativeHalftoneMode(Halftone halftone) {
  if (halftone == Halftone.THRESHOLD) {
    return native.HalftoneMode.binaryThreshold;
  }
  if (halftone == Halftone.ERRORDIFFUSION) {
    return native.HalftoneMode.errorDiffusion;
  }
  return native.HalftoneMode.patternDither;
}

int? _toNativePjFeedModeByte(PjFeedMode feedMode) {
  switch (feedMode.getId()) {
    case 1: // PJ_FEED_MODE_FREE
      return 0x00;
    case 2: // PJ_FEED_MODE_FIXEDPAGE
      return 0x01;
    case 3: // PJ_FEED_MODE_ENDOFPAGE
      return 0x02;
    case 4: // PJ_FEED_MODE_ENDOFPAGERETRACT
      return 0x03;
    default:
      return null;
  }
}

Future<Uint8List?> _loadAssetOrFileBytes(String assetPath) async {
  if (assetPath.isEmpty) return null;
  try {
    final byteData = await rootBundle.load(assetPath);
    return byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );
  } catch (_) {
    final stripped = assetPath.replaceFirst('packages/another_brother/', '');
    for (final candidate in <String>[assetPath, stripped]) {
      final file = File(candidate);
      if (await file.exists()) {
        return await file.readAsBytes();
      }
    }
  }
  return null;
}

Future<Uint8List?> _loadNativeCustomPaperBytes(PrinterInfo info) async {
  final binPaper = info.binCustomPaper;
  if (binPaper != null) {
    final map = binPaper.toMap();
    final assetPath = (map['assetPath'] as String?) ?? '';
    final bytes = await _loadAssetOrFileBytes(assetPath);
    if (bytes != null) return bytes;
  }

  if (info.customPaper.isNotEmpty) {
    final bytes = await _loadAssetOrFileBytes(info.customPaper);
    if (bytes != null) return bytes;
  }

  return null;
}

native.CustomPaperInfo? _toNativeCustomPaperInfo(
  PrinterInfo info, {
  required int modelId,
}) {
  final src = info.customPaperInfo;
  if (src != null) {
    final srcModelId = _toNativeModelId(src.printerModel);
    final effectiveModelId = srcModelId != native.ModelRegistry.fallbackModelId
        ? srcModelId
        : modelId;
    final unit = src.unit == Unit.Inch
        ? native.CustomPaperUnit.inch
        : native.CustomPaperUnit.mm;

    if (src.paperKind == PaperKind.DIE_CUT) {
      return native.CustomPaperInfo.newCustomDieCutPaper(
        effectiveModelId,
        unit,
        src.tapeWidth,
        src.tapeLength,
        src.rightMargin,
        src.leftMargin,
        src.topMargin,
        src.bottomMargin,
        src.labelPitch,
      );
    }
    if (src.paperKind == PaperKind.MARKED_ROLL) {
      return native.CustomPaperInfo.newCustomMarkRollPaper(
        effectiveModelId,
        unit,
        src.tapeWidth,
        src.tapeLength,
        src.rightMargin,
        src.leftMargin,
        src.topMargin,
        src.bottomMargin,
        src.markPosition,
        src.markHeight,
      );
    }
    return native.CustomPaperInfo.newCustomRollPaper(
      effectiveModelId,
      unit,
      src.tapeWidth,
      src.rightMargin,
      src.leftMargin,
      src.topMargin,
    );
  }

  if (info.paperSize == PaperSize.CUSTOM &&
      info.customPaperWidth > 0 &&
      !info.printerModel.labelPrinter()) {
    final spec = native.PrinterSpec.forModel(modelId);
    final dpi = spec.resolutionX.toDouble();
    final widthDots = info.customPaperWidth.clamp(1, spec.maxPrintWidthDots);
    final lengthDots = info.customPaperLength.clamp(0, 0xFFFF);
    final tapeWidthMm = ((widthDots * 25.4) / dpi).round().clamp(1, 255);
    return native.CustomPaperInfo(
      modelId: modelId,
      tapeWidthMm: tapeWidthMm,
      paperWidthInches: widthDots / dpi,
      paperLengthInches: lengthDots / dpi,
      widthDots: widthDots,
      lengthDots: lengthDots,
      marginTopDots: info.customFeed.clamp(0, 0xFFFF),
      paperKind: lengthDots > 0 ? 2 : 1,
    );
  }

  return null;
}

native.PrintSettings _toNativePrintSettings(
  PrinterInfo info, {
  required int modelId,
  required int? paperId,
  required native.CustomPaperInfo? customPaperInfo,
  required Uint8List? customPaperCommandBytes,
}) {
  final spec = native.PrinterSpec.forModel(modelId);
  final isTwoColor = spec.twoColorSupported && paperId == QL700.W62RB.getId();
  final feedMarginDots = info.labelMargin > 0
      ? info.labelMargin
      : (info.customFeed > 0 ? info.customFeed : spec.defaultFeedMarginDots);
  final timeoutSec =
      (info.timeout.receiveTimeoutSec > 0 &&
          info.timeout.receiveTimeoutSec != 180)
      ? info.timeout.receiveTimeoutSec
      : 5;

  return native.PrintSettings(
    modelId: modelId,
    paperId: paperId,
    customPaperInfo: customPaperInfo,
    customPaperCommandBytes: customPaperCommandBytes,
    halftoneMode: _toNativeHalftoneMode(info.halftone),
    binaryThreshold: info.thresholdingValue == 127
        ? 0x80
        : info.thresholdingValue.clamp(0, 255),
    compressPackBits: !info.rawMode,
    // Note: PrinterInfo.mode9 defaults to true in another_brother, whereas
    // PrintSettings.useMode9 in another_brother_native defaults to false and
    // emits ESC ^ 9 frames if enabled. Keep useMode9 false to match the
    // validated another_brother_native example across QL, PT, RJ, TD, and PJ.
    useMode9: false,
    twoColorRedBlack: isTwoColor,
    autoCut: info.isAutoCut,
    halfCut: info.isHalfCut,
    cutAtEnd: info.isCutAtEnd || info.isLabelEndCut,
    specialTape: info.isSpecialTape,
    highResolution: info.printQuality == PrintQuality.HIGH_RESOLUTION,
    mirrorPrint: info.mirrorPrint,
    rotate180: info.rotate180,
    cutPageInterval: 1,
    feedMarginDots: feedMarginDots,
    copies: info.numberOfCopies > 0 ? info.numberOfCopies : 1,
    verifyStatusBeforePrint: !info.skipStatusCheck,
    pollCompletionAfterPrint: !info.skipStatusCheck && info.port != Port.FILE,
    statusTimeout: Duration(seconds: timeoutSec.clamp(1, 30)),
    pjDensity: info.pjDensity.clamp(0, 10),
    pjSpeed: info.pjSpeed.clamp(0, 5),
    pjCarbon2Ply: info.pjCarbon,
    pjDashLine: info.dashLine,
    pjRollPrinterCase: info.rollPrinterCase.getId().clamp(1, 4),
    pjFeedModeByte: _toNativePjFeedModeByte(info.pjFeedMode),
  );
}

native.PaperProfile _resolveEffectivePaperProfile(
  native.PrintSettings settings,
) {
  final spec = native.PrinterSpec.forModel(settings.modelId);
  Uint8List? customBytes = settings.customPaperCommandBytes;
  if ((customBytes == null || customBytes.isEmpty) &&
      settings.customPaperInfo != null) {
    final cpResult = native.CustomPaperCommandBuilder.create(
      settings.customPaperInfo!,
      modelId: settings.modelId,
    );
    if (cpResult.isSuccess && cpResult.commandBytes.isNotEmpty) {
      customBytes = cpResult.commandBytes;
    }
  }
  if (customBytes != null && customBytes.isNotEmpty) {
    final binDef = native.CustomPaperBinParser.tryParse(
      customBytes,
      dpi: spec.resolutionX,
    );
    if (binDef != null) {
      return native.PaperProfile(
        paperId: binDef.paperId,
        enumId: binDef.paperId,
        nativeLabelId: binDef.paperId,
        paperName: binDef.metricDisplayName.isNotEmpty
            ? 'Custom (${binDef.metricDisplayName})'
            : 'CUSTOM_BIN',
        widthDots: binDef.widthDots,
        lengthDots: binDef.lengthDots,
        paperWidthDots: binDef.paperWidthDots,
        paperLengthDots: binDef.paperLengthDots,
        physicalWidthMm: binDef.tapeWidthMm,
        physicalLengthMm: binDef.tapeLengthMm,
        escIzWidthMm: binDef.escIzWidthMm,
        escIzLengthMm: binDef.tapeLengthMm,
        rightPinOffsetDots: binDef.rightPinOffsetDots,
        marginLeftDots: binDef.marginLeftDots,
        marginTopDots: binDef.feedMarginDots,
        feedMarginDots: binDef.feedMarginDots,
        resolutionX: spec.resolutionX,
        resolutionY: spec.resolutionY,
        isDieCut: !binDef.isContinuousRoll,
        isRoll: binDef.isContinuousRoll,
      );
    }
  }
  return native.PaperDatabase.getLabelParam(
    settings.modelId,
    paperId: settings.paperId,
  );
}

Future<native.DecodedRgbaImage?> _prepareImageForNativePrint(
  Image sourceImage,
  PrinterInfo info, {
  required native.PrintSettings settings,
}) async {
  final srcWidth = sourceImage.width;
  final srcHeight = sourceImage.height;
  if (srcWidth <= 0 || srcHeight <= 0) {
    return null;
  }

  final paper = _resolveEffectivePaperProfile(settings);
  final printableWidth = paper.widthDots > 0 ? paper.widthDots : srcWidth;
  final printableLength = paper.lengthDots; // 0 for continuous roll

  final isLandscape = info.orientation == Orientation.LANDSCAPE;
  final orientedWidth = isLandscape ? srcHeight : srcWidth;
  final orientedHeight = isLandscape ? srcWidth : srcHeight;

  double scaleX = 1.0;
  double scaleY = 1.0;

  if (info.printMode == PrintMode.FIT_TO_PAGE ||
      info.printMode == PrintMode.FIT_TO_PAPER) {
    if (printableLength > 0) {
      final sx = printableWidth / orientedWidth;
      final sy = printableLength / orientedHeight;
      final s = sx < sy ? sx : sy;
      scaleX = s;
      scaleY = s;
    } else {
      final s = printableWidth / orientedWidth;
      scaleX = s;
      scaleY = s;
    }
  } else if (info.printMode == PrintMode.SCALE) {
    final s = info.scaleValue > 0 ? info.scaleValue : 1.0;
    scaleX = s;
    scaleY = s;
  }

  final scaledWidth = (orientedWidth * scaleX).round().clamp(1, printableWidth);
  final scaledHeight = (orientedHeight * scaleY).round().clamp(1, 0x7FFF);

  final targetWidth = printableWidth;
  final targetHeight = printableLength > 0 ? printableLength : scaledHeight;

  // Fast path: no orientation change, no scaling, and dimensions already match
  if (!isLandscape &&
      scaledWidth == srcWidth &&
      scaledHeight == srcHeight &&
      targetWidth == srcWidth &&
      targetHeight == srcHeight &&
      info.margin.left == 0 &&
      info.margin.top == 0) {
    final byteData = await sourceImage.toByteData(
      format: ImageByteFormat.rawRgba,
    );
    if (byteData == null) return null;
    return native.DecodedRgbaImage(
      rgbaPixels: byteData.buffer.asUint8List(
        byteData.offsetInBytes,
        byteData.lengthInBytes,
      ),
      width: srcWidth,
      height: srcHeight,
    );
  }

  double dx = info.margin.left.toDouble();
  if (info.align == Align.CENTER) {
    dx += (targetWidth - scaledWidth) / 2.0;
  } else if (info.align == Align.RIGHT) {
    dx += (targetWidth - scaledWidth).toDouble();
  }

  double dy = info.margin.top.toDouble();
  if (printableLength > 0) {
    if (info.valign == VAlign.MIDDLE) {
      dy += (targetHeight - scaledHeight) / 2.0;
    } else if (info.valign == VAlign.BOTTOM) {
      dy += (targetHeight - scaledHeight).toDouble();
    }
  }

  final recorder = PictureRecorder();
  final canvas = Canvas(
    recorder,
    Rect.fromLTWH(0, 0, targetWidth.toDouble(), targetHeight.toDouble()),
  );
  // White background for thermal printing
  canvas.drawRect(
    Rect.fromLTWH(0, 0, targetWidth.toDouble(), targetHeight.toDouble()),
    Paint()..color = const Color(0xFFFFFFFF),
  );

  canvas.save();
  canvas.translate(dx + scaledWidth / 2.0, dy + scaledHeight / 2.0);
  if (isLandscape) {
    // Rotate 90 degrees clockwise to lay landscape content along the tape/page
    canvas.rotate(1.5707963267948966);
    canvas.drawImageRect(
      sourceImage,
      Rect.fromLTWH(0, 0, srcWidth.toDouble(), srcHeight.toDouble()),
      Rect.fromCenter(
        center: Offset.zero,
        width: scaledHeight.toDouble(),
        height: scaledWidth.toDouble(),
      ),
      Paint()..filterQuality = FilterQuality.high,
    );
  } else {
    canvas.drawImageRect(
      sourceImage,
      Rect.fromLTWH(0, 0, srcWidth.toDouble(), srcHeight.toDouble()),
      Rect.fromCenter(
        center: Offset.zero,
        width: scaledWidth.toDouble(),
        height: scaledHeight.toDouble(),
      ),
      Paint()..filterQuality = FilterQuality.high,
    );
  }
  canvas.restore();

  final rendered = await recorder.endRecording().toImage(
    targetWidth,
    targetHeight,
  );
  final byteData = await rendered.toByteData(format: ImageByteFormat.rawRgba);
  if (byteData == null) return null;

  return native.DecodedRgbaImage(
    rgbaPixels: byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    ),
    width: targetWidth,
    height: targetHeight,
  );
}

Future<Image?> _decodeUiImageFromBytes(
  Uint8List fileBytes, {
  String? filePath,
}) async {
  try {
    final codec = await instantiateImageCodec(fileBytes);
    final frame = await codec.getNextFrame();
    return frame.image;
  } catch (_) {
    final decoded = native.PureDartImageDecoder.tryDecode(
      fileBytes,
      filePath: filePath,
    );
    if (decoded == null) {
      return null;
    }
    final completer = Completer<Image>();
    decodeImageFromPixels(
      decoded.rgbaPixels,
      decoded.width,
      decoded.height,
      PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }
}

Future<native.DecodedRgbaImage?> _decodeAndPrepareImageFileForNativePrint(
  Uint8List fileBytes,
  String filePath,
  PrinterInfo info, {
  required native.PrintSettings settings,
}) async {
  final uiImage = await _decodeUiImageFromBytes(fileBytes, filePath: filePath);
  if (uiImage == null) {
    return null;
  }
  return _prepareImageForNativePrint(uiImage, info, settings: settings);
}

bool _isSupportedPdzEntryName(String entryName) {
  final lower = entryName.trim().toLowerCase();
  if (lower.isEmpty || lower.endsWith('/') || lower.endsWith('\\')) {
    return false;
  }
  return lower.endsWith('.pd3') || lower.endsWith('.blf');
}

Uint8List? _decompressZipEntryBytes(
  Uint8List archiveBytes, {
  required int method,
  required int dataStart,
  required int compressedSize,
}) {
  if (dataStart < 0 ||
      compressedSize < 0 ||
      dataStart + compressedSize > archiveBytes.length) {
    return null;
  }
  final slice = Uint8List.sublistView(
    archiveBytes,
    dataStart,
    dataStart + compressedSize,
  );
  if (method == 0) {
    return Uint8List.fromList(slice);
  }
  if (method == 8) {
    try {
      return Uint8List.fromList(ZLibCodec(raw: true).decode(slice));
    } catch (_) {
      return null;
    }
  }
  return null;
}

/// Extracts `.pd3` / `.blf` entries from a `.pdz` (PKZIP) template archive.
/// Returns `null` if [archiveBytes] is not a valid ZIP archive.
List<({String name, Uint8List bytes})>? _extractPdzArchiveEntries(
  Uint8List archiveBytes,
) {
  if (archiveBytes.length < 30 ||
      archiveBytes[0] != 0x50 ||
      archiveBytes[1] != 0x4B ||
      archiveBytes[2] != 0x03 ||
      archiveBytes[3] != 0x04) {
    return null;
  }

  final bd = ByteData.sublistView(archiveBytes);
  final entries = <({String name, Uint8List bytes})>[];

  // 1. Try locating End of Central Directory (EOCD: 0x06054B50) from the end of the file
  int eocdOffset = -1;
  final minEocdSearch = (archiveBytes.length - 65557).clamp(
    0,
    archiveBytes.length,
  );
  for (int i = archiveBytes.length - 22; i >= minEocdSearch; i--) {
    if (bd.getUint32(i, Endian.little) == 0x06054B50) {
      eocdOffset = i;
      break;
    }
  }

  if (eocdOffset >= 0) {
    final totalEntries = bd.getUint16(eocdOffset + 10, Endian.little);
    int cdPos = bd.getUint32(eocdOffset + 16, Endian.little);

    for (int idx = 0; idx < totalEntries; idx++) {
      if (cdPos + 46 > archiveBytes.length ||
          bd.getUint32(cdPos, Endian.little) != 0x02014B50) {
        return null;
      }
      final method = bd.getUint16(cdPos + 10, Endian.little);
      final compSize = bd.getUint32(cdPos + 20, Endian.little);
      final nameLen = bd.getUint16(cdPos + 28, Endian.little);
      final extraLen = bd.getUint16(cdPos + 30, Endian.little);
      final commentLen = bd.getUint16(cdPos + 32, Endian.little);
      final localHeaderOffset = bd.getUint32(cdPos + 42, Endian.little);

      if (cdPos + 46 + nameLen + extraLen + commentLen > archiveBytes.length ||
          localHeaderOffset + 30 > archiveBytes.length ||
          bd.getUint32(localHeaderOffset, Endian.little) != 0x04034B50) {
        return null;
      }

      final name = String.fromCharCodes(
        Uint8List.sublistView(archiveBytes, cdPos + 46, cdPos + 46 + nameLen),
      );
      cdPos += 46 + nameLen + extraLen + commentLen;

      if (!_isSupportedPdzEntryName(name)) {
        continue;
      }

      final localNameLen = bd.getUint16(localHeaderOffset + 26, Endian.little);
      final localExtraLen = bd.getUint16(localHeaderOffset + 28, Endian.little);
      final dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen;
      final decompressed = _decompressZipEntryBytes(
        archiveBytes,
        method: method,
        dataStart: dataStart,
        compressedSize: compSize,
      );
      if (decompressed == null) {
        return null;
      }
      entries.add((name: name, bytes: decompressed));
    }

    return entries;
  }

  // 2. Fallback: sequential Local File Header scan (0x04034B50)
  int offset = 0;
  while (offset + 30 <= archiveBytes.length &&
      bd.getUint32(offset, Endian.little) == 0x04034B50) {
    final flags = bd.getUint16(offset + 6, Endian.little);
    if ((flags & 0x08) != 0) {
      // Data descriptor without Central Directory cannot determine compressed size reliably
      return null;
    }
    final method = bd.getUint16(offset + 8, Endian.little);
    final compSize = bd.getUint32(offset + 18, Endian.little);
    final nameLen = bd.getUint16(offset + 26, Endian.little);
    final extraLen = bd.getUint16(offset + 28, Endian.little);
    final dataStart = offset + 30 + nameLen + extraLen;
    if (dataStart + compSize > archiveBytes.length) {
      return null;
    }

    final name = String.fromCharCodes(
      Uint8List.sublistView(archiveBytes, offset + 30, offset + 30 + nameLen),
    );
    if (_isSupportedPdzEntryName(name)) {
      final decompressed = _decompressZipEntryBytes(
        archiveBytes,
        method: method,
        dataStart: dataStart,
        compressedSize: compSize,
      );
      if (decompressed == null) {
        return null;
      }
      entries.add((name: name, bytes: decompressed));
    }
    offset = dataStart + compSize;
  }

  return entries;
}

Uint8List? _decompressPdfFlateStream(Uint8List rawStreamBytes) {
  List<Uint8List> candidates = <Uint8List>[rawStreamBytes];
  int trimmedEnd = rawStreamBytes.length;
  while (trimmedEnd > 0 &&
      (rawStreamBytes[trimmedEnd - 1] == 0x0A ||
          rawStreamBytes[trimmedEnd - 1] == 0x0D)) {
    trimmedEnd--;
  }
  if (trimmedEnd != rawStreamBytes.length && trimmedEnd > 0) {
    candidates.add(Uint8List.sublistView(rawStreamBytes, 0, trimmedEnd));
  }

  for (final candidate in candidates) {
    try {
      return Uint8List.fromList(ZLibCodec().decode(candidate));
    } catch (_) {
      try {
        return Uint8List.fromList(ZLibCodec(raw: true).decode(candidate));
      } catch (_) {}
    }
  }
  return null;
}

/// Pure-Dart PDF page count parser supporting PDF 1.0–2.0:
/// - Uncompressed indirect objects (`N G obj ... endobj`)
/// - Compressed object streams (`/Type /ObjStm` with `/FlateDecode`)
/// - Incremental PDF updates (later object definitions override earlier ones)
/// - `/Root` -> `/Catalog` -> `/Pages` -> `/Count` (direct or indirect `N G R`)
/// - Linearized PDF `/Linearized` `/N` header and leaf `/Type /Page` fallback
int _countPdfPagesFromBytes(Uint8List pdfBytes) {
  if (pdfBytes.length < 8) {
    return 0;
  }

  // Per PDF spec (ISO 32000-1), "%PDF-" header must appear within the first 1024 bytes.
  final headerScanLimit = (pdfBytes.length < 1024 ? pdfBytes.length : 1024) - 5;
  bool hasPdfHeader = false;
  for (int i = 0; i <= headerScanLimit; i++) {
    if (pdfBytes[i] == 0x25 && // '%'
        pdfBytes[i + 1] == 0x50 && // 'P'
        pdfBytes[i + 2] == 0x44 && // 'D'
        pdfBytes[i + 3] == 0x46 && // 'F'
        pdfBytes[i + 4] == 0x2D) {
      // '-'
      hasPdfHeader = true;
      break;
    }
  }
  if (!hasPdfHeader) {
    return 0;
  }

  // Latin-1 preserves 1:1 byte-to-character indices so regex match offsets match pdfBytes indices.
  final content = String.fromCharCodes(pdfBytes);
  final objects = <int, String>{};

  final objHeaderRegex = RegExp(r'(?:^|[\r\n\s])(\d+)\s+(\d+)\s+obj\b');
  final endObjRegex = RegExp(r'\bendobj\b');
  final streamStartRegex = RegExp(r'\bstream(?:\r\n|\n|\r)');
  final streamEndRegex = RegExp(r'\bendstream\b');
  final objStmTypeRegex = RegExp(r'/Type\s*/ObjStm\b');
  final flateRegex = RegExp(
    r'/Filter\s*(?:/FlateDecode|\[\s*/FlateDecode\s*\])',
  );
  final nCountRegex = RegExp(r'/N\s+(\d+)\b');
  final firstOffsetRegex = RegExp(r'/First\s+(\d+)\b');

  for (final match in objHeaderRegex.allMatches(content)) {
    final objNum = int.tryParse(match.group(1)!);
    if (objNum == null) continue;

    final bodyStart = match.end;
    final endObjMatch = endObjRegex.firstMatch(content.substring(bodyStart));
    final bodyEnd = endObjMatch != null
        ? bodyStart + endObjMatch.start
        : content.length;
    final rawObjBody = content.substring(bodyStart, bodyEnd);

    final streamStartMatch = streamStartRegex.firstMatch(rawObjBody);
    if (streamStartMatch == null) {
      objects[objNum] = rawObjBody.trim();
      continue;
    }

    final dictPart = rawObjBody.substring(0, streamStartMatch.start).trim();
    objects[objNum] = dictPart;

    if (objStmTypeRegex.hasMatch(dictPart) && flateRegex.hasMatch(dictPart)) {
      final nMatch = nCountRegex.firstMatch(dictPart);
      final firstMatch = firstOffsetRegex.firstMatch(dictPart);
      final nObjects = nMatch != null ? int.tryParse(nMatch.group(1)!) : null;
      final firstOffset = firstMatch != null
          ? int.tryParse(firstMatch.group(1)!)
          : null;
      if (nObjects == null ||
          firstOffset == null ||
          nObjects <= 0 ||
          firstOffset < 0) {
        continue;
      }

      final streamDataStartInObj = streamStartMatch.end;
      final afterStreamStart = rawObjBody.substring(streamDataStartInObj);
      final streamEndMatch = streamEndRegex.firstMatch(afterStreamStart);
      if (streamEndMatch == null) continue;

      final absStreamStart = bodyStart + streamDataStartInObj;
      final absStreamEnd = absStreamStart + streamEndMatch.start;
      if (absStreamStart < 0 ||
          absStreamEnd <= absStreamStart ||
          absStreamEnd > pdfBytes.length) {
        continue;
      }

      final compressedSlice = Uint8List.sublistView(
        pdfBytes,
        absStreamStart,
        absStreamEnd,
      );
      final decompressed = _decompressPdfFlateStream(compressedSlice);
      if (decompressed == null || firstOffset > decompressed.length) {
        continue;
      }

      final decompressedStr = String.fromCharCodes(decompressed);
      final headerStr = decompressedStr.substring(0, firstOffset);
      final headerNums = RegExp(r'\d+')
          .allMatches(headerStr)
          .map((m) => int.parse(m.group(0)!))
          .toList();

      for (int i = 0; i < nObjects && (2 * i + 1) < headerNums.length; i++) {
        final innerObjNum = headerNums[2 * i];
        final relStart = headerNums[2 * i + 1];
        final absInnerStart = firstOffset + relStart;
        final absInnerEnd =
            (i + 1 < nObjects && (2 * (i + 1) + 1) < headerNums.length)
            ? (firstOffset + headerNums[2 * (i + 1) + 1])
            : decompressedStr.length;
        if (absInnerStart >= firstOffset &&
            absInnerStart <= absInnerEnd &&
            absInnerEnd <= decompressedStr.length) {
          objects[innerObjNum] = decompressedStr
              .substring(absInnerStart, absInnerEnd)
              .trim();
        }
      }
    }
  }

  final intOnlyRegex = RegExp(r'^\s*(\d+)\s*$');
  final refValueRegex = RegExp(r'^(\d+)\s+\d+\s+R$');
  final countEntryRegex = RegExp(r'/Count\s+(\d+\s+\d+\s+R|\d+)\b');

  int? resolveIntOrRef(String rawToken) {
    final trimmed = rawToken.trim();
    final refMatch = refValueRegex.firstMatch(trimmed);
    if (refMatch != null) {
      final targetObjNum = int.tryParse(refMatch.group(1)!);
      if (targetObjNum == null) return null;
      final targetBody = objects[targetObjNum];
      if (targetBody == null) return null;
      final intMatch = intOnlyRegex.firstMatch(targetBody);
      return intMatch != null ? int.tryParse(intMatch.group(1)!) : null;
    }
    return int.tryParse(trimmed);
  }

  int? extractCountFromPagesObject(String pagesBody) {
    final countMatch = countEntryRegex.firstMatch(pagesBody);
    if (countMatch == null) return null;
    return resolveIntOrRef(countMatch.group(1)!);
  }

  // 1. Resolve via latest /Root -> /Catalog -> /Pages -> /Count
  final rootRefRegex = RegExp(r'/Root\s+(\d+)\s+\d+\s+R\b');
  final pagesRefRegex = RegExp(r'/Pages\s+(\d+)\s+\d+\s+R\b');
  final catalogTypeRegex = RegExp(r'/Type\s*/Catalog\b');
  final pagesTypeRegex = RegExp(r'/Type\s*/Pages\b');

  final candidateCatalogIds = <int>[];
  final rootMatches = rootRefRegex.allMatches(content).toList();
  for (int i = rootMatches.length - 1; i >= 0; i--) {
    final rootId = int.tryParse(rootMatches[i].group(1)!);
    if (rootId != null && !candidateCatalogIds.contains(rootId)) {
      candidateCatalogIds.add(rootId);
    }
  }
  for (final entry in objects.entries) {
    if (catalogTypeRegex.hasMatch(entry.value) &&
        !candidateCatalogIds.contains(entry.key)) {
      candidateCatalogIds.add(entry.key);
    }
  }

  for (final catalogId in candidateCatalogIds) {
    final catalogBody = objects[catalogId];
    if (catalogBody == null) continue;
    final pagesRefMatch = pagesRefRegex.firstMatch(catalogBody);
    if (pagesRefMatch == null) continue;
    final pagesObjId = int.tryParse(pagesRefMatch.group(1)!);
    if (pagesObjId == null) continue;
    final pagesBody = objects[pagesObjId];
    if (pagesBody == null) continue;
    final count = extractCountFromPagesObject(pagesBody);
    if (count != null && count > 0) {
      return count;
    }
  }

  // 2. Fallback: Check all parsed /Type /Pages objects and take the maximum /Count
  // (the root /Pages node always holds the total count of all descendant pages).
  int maxPagesCount = 0;
  for (final objBody in objects.values) {
    if (pagesTypeRegex.hasMatch(objBody)) {
      final count = extractCountFromPagesObject(objBody);
      if (count != null && count > maxPagesCount) {
        maxPagesCount = count;
      }
    }
  }
  if (maxPagesCount > 0) {
    return maxPagesCount;
  }

  // 3. Fallback: Check Linearized PDF header dictionary (/Linearized ... /N <numPages>)
  final linearizedRegex = RegExp(r'/Linearized\s+\d+');
  for (final objBody in objects.values) {
    if (linearizedRegex.hasMatch(objBody)) {
      final nMatch = nCountRegex.firstMatch(objBody);
      final nPages = nMatch != null ? int.tryParse(nMatch.group(1)!) : null;
      if (nPages != null && nPages > 0) {
        return nPages;
      }
    }
  }

  // 4. Fallback: Count leaf /Type /Page (excluding /Pages) objects
  final leafPageRegex = RegExp(r'/Type\s*/Page\b(?![A-Za-z])');
  int leafPageCount = 0;
  for (final objBody in objects.values) {
    if (leafPageRegex.hasMatch(objBody)) {
      leafPageCount++;
    }
  }
  return leafPageCount;
}

ErrorCode _missingTransportErrorCode(PrinterInfo info) {
  if (info.port == Port.NET && info.ipAddress.trim().isEmpty) {
    return ErrorCode.ERROR_NO_ADDRESS;
  }
  if (info.port == Port.BLUETOOTH &&
      info.macAddress.trim().isEmpty &&
      info.getLastConnectedAddress().trim().isEmpty) {
    return ErrorCode.ERROR_NO_ADDRESS;
  }
  if (info.port == Port.BLE &&
      info.getLocalName().trim().isEmpty &&
      info.macAddress.trim().isEmpty &&
      info.getLastConnectedAddress().trim().isEmpty) {
    return ErrorCode.ERROR_NO_ADDRESS;
  }
  if (info.port == Port.FILE &&
      info.savePrnPath.trim().isEmpty &&
      info.workPath.trim().isEmpty) {
    return ErrorCode.ERROR_WORKPATH_NOT_SET;
  }
  return ErrorCode.ERROR_BROTHER_PRINTER_NOT_FOUND;
}

ErrorCode _toAnotherBrotherErrorCode(int nativeErrorCode) {
  return ErrorCode.valueFromID(nativeErrorCode);
}

PrinterStatus _toAnotherBrotherPrinterStatus(
  native.PrintJobResult result,
  PrinterInfo info,
) {
  final nativeStatus = result.status;
  final errorCode = result.isSuccess
      ? ErrorCode.ERROR_NONE
      : _toAnotherBrotherErrorCode(result.errorCode);

  if (nativeStatus == null) {
    return PrinterStatus(errorCode: errorCode);
  }

  final battery = nativeStatus.battery;
  final isAcConnected = battery.batteryState == 1
      ? BatteryTernary.Yes
      : BatteryTernary.No;
  final isBatteryMounted = battery.rawLevel == 0xFF
      ? BatteryTernary.No
      : BatteryTernary.Yes;

  final detectedPaper = native.PaperDatabase.detectLoadedPaper(
    _toNativeModelId(info.printerModel),
    mediaWidthMm: nativeStatus.mediaWidthMm,
    mediaLengthMm: nativeStatus.mediaLengthMm,
    mediaType: nativeStatus.mediaType,
    inkColorByte: nativeStatus.rawBytes.length > 25
        ? nativeStatus.rawBytes[25]
        : 0,
  );
  final resolvedLabelId =
      detectedPaper?.paperId ??
      (info.labelNameIndex >= 0
          ? info.printerModel.getLabelID(info.labelNameIndex)
          : -1);

  return PrinterStatus(
    statusBytes: nativeStatus.rawBytes,
    errorCode: errorCode,
    labelId: resolvedLabelId,
    labelType: nativeStatus.mediaType,
    isACConnected: isAcConnected,
    isBatteryMounted: isBatteryMounted,
    batteryLevel: battery.transformedLevel1,
    batteryResidualQuantityLevel: battery.rawLevel,
    maxOfBatteryResidualQuantityLevel: 4,
  );
}

Future<native.PrinterTransport?> _createNativeTransport(
  PrinterInfo info, {
  required int modelId,
  required native.PrintSettings settings,
}) async {
  final connectTimeoutSec = info.timeout.connectionWaitMSec > 0
      ? ((info.timeout.connectionWaitMSec / 1000).ceil().clamp(2, 30))
      : 5;
  final connectTimeout = Duration(seconds: connectTimeoutSec);

  if (info.port == Port.NET) {
    final host = info.ipAddress.trim().split(':').first;
    if (host.isEmpty) return null;
    final paper = _resolveEffectivePaperProfile(settings);
    // Uses another_brother_native's cross-platform WifiPrinterTransport
    // (TCP port 9100 via universal_io + SNMPv1 UDP port 161 status queries).
    // Note: Raw TCP/UDP sockets are not available on Web (UniversalPlatform.isWeb).
    if (UniversalPlatform.isWeb) {
      // TODO(platform-web): Web does not support raw TCP port 9100 or UDP port 161 sockets.
      return null;
    }
    developer.log(
      'WifiPrinterTransport host=$host:9100 timeout=${connectTimeout.inSeconds}s',
      name: 'BrotherNet',
    );
    return native.WifiPrinterTransport(
      host: host,
      port: 9100,
      connectTimeout: connectTimeout,
      fallbackReadyStatus: _buildFallbackReadyStatusPacket(
        modelId: modelId,
        paper: paper,
        twoColorRedBlack: settings.twoColorRedBlack,
      ),
    );
  }

  if (info.port == Port.BLUETOOTH) {
    final mac = info.macAddress.trim().isNotEmpty
        ? info.macAddress.trim()
        : info.getLastConnectedAddress().trim();
    if (mac.isEmpty) return null;

    if (UniversalPlatform.isLinux || UniversalPlatform.isWeb) {
      // Note: On Linux, LinuxRfcommEndpointDelegate uses dart:ffi and Linux AF_BLUETOOTH
      // kernel sockets (libc.so.6). On Web (Chrome), conditional export provides the
      // Web Serial API (`navigator.serial`) delegate in linux_printer_delegates_web.dart.
      return native.SerialStreamPrinterTransport(
        endpoint: LinuxRfcommEndpointDelegate(macAddress: mac),
      );
    } else if (UniversalPlatform.isAndroid) {
      return native.SerialStreamPrinterTransport(
        endpoint: AndroidRfcommEndpointDelegate(macAddress: mac),
      );
    } else if (UniversalPlatform.isIOS) {
      return native.SerialStreamPrinterTransport(
        endpoint: IosRfcommEndpointDelegate(macAddress: mac),
      );
    } else if (UniversalPlatform.isWindows) {
      return native.SerialStreamPrinterTransport(
        endpoint: WindowsRfcommEndpointDelegate(macAddress: mac),
      );
    } else if (UniversalPlatform.isMacOS) {
      return native.SerialStreamPrinterTransport(
        endpoint: MacosRfcommEndpointDelegate(macAddress: mac),
      );
    }
    return null;
  }

  if (info.port == Port.BLE) {
    final localName = info.getLocalName().trim();
    final mac = info.macAddress.trim().isNotEmpty
        ? info.macAddress.trim()
        : info.getLastConnectedAddress().trim();
    if (localName.isEmpty && mac.isEmpty) return null;

    if (UniversalPlatform.isLinux || UniversalPlatform.isWeb) {
      // Note: On Linux, LinuxBleGattDeviceDelegate uses Linux BlueZ D-Bus (busctl / bluetoothctl).
      // On Web (Chrome), conditional export provides the Web Bluetooth GATT
      // (`navigator.bluetooth`) delegate in linux_printer_delegates_web.dart.
      native.DiscoveredPrinter? matched = _lookupCachedBlePrinter(
        localName: localName,
        mac: mac,
      );
      if (matched == null && (mac.isEmpty || localName.isNotEmpty)) {
        try {
          final discovered = await LinuxBleDiscoveryService()
              .discover(timeout: connectTimeout)
              .toList();
          for (final d in discovered) {
            final dLocalName =
                (d.metadata['localName'] as String?) ?? d.modelName;
            _cacheDiscoveredBlePrinter(d, localName: dLocalName);
            final nameMatch =
                localName.isNotEmpty &&
                (dLocalName.toUpperCase().contains(localName.toUpperCase()) ||
                    d.modelName.toUpperCase().contains(
                      localName.toUpperCase(),
                    ));
            final macMatch =
                mac.isNotEmpty &&
                d.identifier.toUpperCase() == mac.toUpperCase();
            if (macMatch || nameMatch || d.metadata['webBluetooth'] == true) {
              matched = d;
              break;
            }
          }
        } catch (_) {}
      }

      final LinuxBleGattDeviceDelegate bleDelegate;
      if (matched != null) {
        bleDelegate = LinuxBleGattDeviceDelegate.fromDiscovered(matched);
      } else {
        bleDelegate = LinuxBleGattDeviceDelegate(
          macAddress: mac.isNotEmpty ? mac : localName,
          localName: localName.isNotEmpty ? localName : null,
        );
      }
      return native.BlePrinterTransport(device: bleDelegate, mtuChunkSize: 500);
    } else if (UniversalPlatform.isAndroid) {
      native.DiscoveredPrinter? matched = _lookupCachedBlePrinter(
        localName: localName,
        mac: mac,
      );
      if (matched == null && (mac.isEmpty || localName.isNotEmpty)) {
        try {
          final discovered = await AndroidBleDiscoveryService()
              .discover(timeout: connectTimeout)
              .toList();
          for (final d in discovered) {
            final dLocalName =
                (d.metadata['localName'] as String?) ?? d.modelName;
            _cacheDiscoveredBlePrinter(d, localName: dLocalName);
            final nameMatch =
                localName.isNotEmpty &&
                (dLocalName.toUpperCase().contains(localName.toUpperCase()) ||
                    d.modelName.toUpperCase().contains(
                      localName.toUpperCase(),
                    ));
            final macMatch =
                mac.isNotEmpty &&
                d.identifier.toUpperCase() == mac.toUpperCase();
            if (macMatch || nameMatch) {
              matched = d;
              break;
            }
          }
        } catch (_) {}
      }

      final AndroidBleGattDeviceDelegate bleDelegate;
      if (matched != null) {
        bleDelegate = AndroidBleGattDeviceDelegate.fromDiscovered(matched);
      } else {
        bleDelegate = AndroidBleGattDeviceDelegate(
          macAddress: mac.isNotEmpty ? mac : localName,
          localName: localName.isNotEmpty ? localName : null,
        );
      }
      return native.BlePrinterTransport(device: bleDelegate, mtuChunkSize: 500);
    } else if (UniversalPlatform.isIOS) {
      native.DiscoveredPrinter? matched = _lookupCachedBlePrinter(
        localName: localName,
        mac: mac,
      );
      if (matched == null && (mac.isEmpty || localName.isNotEmpty)) {
        try {
          final discovered = await IosBleDiscoveryService()
              .discover(timeout: connectTimeout)
              .toList();
          for (final d in discovered) {
            final dLocalName =
                (d.metadata['localName'] as String?) ?? d.modelName;
            _cacheDiscoveredBlePrinter(d, localName: dLocalName);
            final nameMatch =
                localName.isNotEmpty &&
                (dLocalName.toUpperCase().contains(localName.toUpperCase()) ||
                    d.modelName.toUpperCase().contains(
                      localName.toUpperCase(),
                    ));
            final macMatch =
                mac.isNotEmpty &&
                d.identifier.toUpperCase() == mac.toUpperCase();
            if (macMatch || nameMatch) {
              matched = d;
              break;
            }
          }
        } catch (_) {}
      }

      final IosBleGattDeviceDelegate bleDelegate;
      if (matched != null) {
        bleDelegate = IosBleGattDeviceDelegate.fromDiscovered(matched);
      } else {
        bleDelegate = IosBleGattDeviceDelegate(
          macAddress: mac.isNotEmpty ? mac : localName,
          localName: localName.isNotEmpty ? localName : null,
        );
      }
      return AdaptiveMtuBlePrinterTransport(device: bleDelegate);
    } else if (UniversalPlatform.isWindows) {
      native.DiscoveredPrinter? matched = _lookupCachedBlePrinter(
        localName: localName,
        mac: mac,
      );
      if (matched == null && (mac.isEmpty || localName.isNotEmpty)) {
        try {
          final discovered = await WindowsBleDiscoveryService()
              .discover(timeout: connectTimeout)
              .toList();
          for (final d in discovered) {
            final dLocalName =
                (d.metadata['localName'] as String?) ?? d.modelName;
            _cacheDiscoveredBlePrinter(d, localName: dLocalName);
            final nameMatch =
                localName.isNotEmpty &&
                (dLocalName.toUpperCase().contains(localName.toUpperCase()) ||
                    d.modelName.toUpperCase().contains(
                      localName.toUpperCase(),
                    ));
            final macMatch =
                mac.isNotEmpty &&
                d.identifier.toUpperCase() == mac.toUpperCase();
            if (macMatch || nameMatch) {
              matched = d;
              break;
            }
          }
        } catch (_) {}
      }

      final WindowsBleGattDeviceDelegate bleDelegate;
      if (matched != null) {
        bleDelegate = WindowsBleGattDeviceDelegate.fromDiscovered(matched);
      } else {
        bleDelegate = WindowsBleGattDeviceDelegate(
          macAddress: mac.isNotEmpty ? mac : localName,
          localName: localName.isNotEmpty ? localName : null,
        );
      }
      return native.BlePrinterTransport(device: bleDelegate, mtuChunkSize: 500);
    } else if (UniversalPlatform.isMacOS) {
      native.DiscoveredPrinter? matched = _lookupCachedBlePrinter(
        localName: localName,
        mac: mac,
      );
      if (matched == null && (mac.isEmpty || localName.isNotEmpty)) {
        try {
          final discovered = await MacosBleDiscoveryService()
              .discover(timeout: connectTimeout)
              .toList();
          for (final d in discovered) {
            final dLocalName =
                (d.metadata['localName'] as String?) ?? d.modelName;
            _cacheDiscoveredBlePrinter(d, localName: dLocalName);
            final nameMatch =
                localName.isNotEmpty &&
                (dLocalName.toUpperCase().contains(localName.toUpperCase()) ||
                    d.modelName.toUpperCase().contains(
                      localName.toUpperCase(),
                    ));
            final macMatch =
                mac.isNotEmpty &&
                d.identifier.toUpperCase() == mac.toUpperCase();
            if (macMatch || nameMatch) {
              matched = d;
              break;
            }
          }
        } catch (_) {}
      }

      final MacosBleGattDeviceDelegate bleDelegate;
      if (matched != null) {
        bleDelegate = MacosBleGattDeviceDelegate.fromDiscovered(matched);
      } else {
        bleDelegate = MacosBleGattDeviceDelegate(
          macAddress: mac.isNotEmpty ? mac : localName,
          localName: localName.isNotEmpty ? localName : null,
        );
      }
      return native.BlePrinterTransport(device: bleDelegate, mtuChunkSize: 500);
    }
    return null;
  }

  if (info.port == Port.USB) {
    if (UniversalPlatform.isLinux || UniversalPlatform.isWeb) {
      // Note: On Linux, LinuxUsbDiscoveryService and LinuxUsbDeviceDelegate use Linux sysfs/usbfs
      // (/dev/bus/usb/* and /dev/usb/lp*) and dart:ffi ioctl calls. On Web (Chrome),
      // conditional export provides the WebUSB (`navigator.usb`) discovery service and
      // bulk transfer delegate in linux_printer_adapters_web.dart / linux_printer_delegates_web.dart.
      final discovered = await LinuxUsbDiscoveryService()
          .discover(timeout: connectTimeout)
          .toList();
      if (discovered.isEmpty) return null;

      final targetName = info.printerModel.getName().toUpperCase();
      final selected = discovered.firstWhere(
        (d) => d.modelName.toUpperCase().contains(targetName),
        orElse: () => discovered.first,
      );
      return native.UsbPrinterTransport(
        device: LinuxUsbDeviceDelegate.fromDiscovered(selected),
      );
    } else if (UniversalPlatform.isAndroid) {
      final discovered = await AndroidUsbDiscoveryService()
          .discover(timeout: connectTimeout)
          .toList();
      if (discovered.isEmpty) return null;

      final targetName = info.printerModel.getName().toUpperCase();
      final selected = discovered.firstWhere(
        (d) => d.modelName.toUpperCase().contains(targetName),
        orElse: () => discovered.first,
      );
      return native.UsbPrinterTransport(
        device: AndroidUsbDeviceDelegate.fromDiscovered(selected),
      );
    } else if (UniversalPlatform.isIOS) {
      final discovered = await IosUsbDiscoveryService()
          .discover(timeout: connectTimeout)
          .toList();
      if (discovered.isEmpty) return null;

      final targetName = info.printerModel.getName().toUpperCase();
      final selected = discovered.firstWhere(
        (d) => d.modelName.toUpperCase().contains(targetName),
        orElse: () => discovered.first,
      );
      return native.UsbPrinterTransport(
        device: IosUsbDeviceDelegate.fromDiscovered(selected),
      );
    } else if (UniversalPlatform.isWindows) {
      final discovered = await WindowsUsbDiscoveryService()
          .discover(timeout: connectTimeout)
          .toList();
      if (discovered.isEmpty) return null;

      final targetName = info.printerModel.getName().toUpperCase();
      final selected = discovered.firstWhere(
        (d) => d.modelName.toUpperCase().contains(targetName),
        orElse: () => discovered.first,
      );
      final paper = _resolveEffectivePaperProfile(settings);
      return native.UsbPrinterTransport(
        device: WindowsUsbDeviceDelegate.fromDiscovered(
          selected,
          fallbackReadyStatus: _buildFallbackReadyStatusPacket(
            modelId: modelId,
            paper: paper,
            twoColorRedBlack: settings.twoColorRedBlack,
          ),
        ),
      );
    } else if (UniversalPlatform.isMacOS) {
      final discovered = await MacosUsbDiscoveryService()
          .discover(timeout: connectTimeout)
          .toList();
      if (discovered.isEmpty) return null;

      final targetName = info.printerModel.getName().toUpperCase();
      final selected = discovered.firstWhere(
        (d) => d.modelName.toUpperCase().contains(targetName),
        orElse: () => discovered.first,
      );
      return native.UsbPrinterTransport(
        device: MacosUsbDeviceDelegate.fromDiscovered(selected),
      );
    }
    return null;
  }

  if (info.port == Port.FILE) {
    final outPath = info.savePrnPath.trim().isNotEmpty
        ? info.savePrnPath.trim()
        : (info.workPath.trim().isNotEmpty
              ? '${info.workPath.trim()}/output.prn'
              : '');
    if (outPath.isEmpty) return null;
    final paper = _resolveEffectivePaperProfile(settings);
    return _FilePrinterTransport(
      filePath: outPath,
      overwrite: info.overwrite,
      readyStatusPacket: _buildFallbackReadyStatusPacket(
        modelId: modelId,
        paper: paper,
        twoColorRedBlack: settings.twoColorRedBlack,
      ),
    );
  }

  return null;
}

Uint8List _buildFallbackReadyStatusPacket({
  required int modelId,
  required native.PaperProfile paper,
  bool twoColorRedBlack = false,
}) {
  final codes = _statusSeriesAndModelBytesForModelId(modelId);
  final pkt = Uint8List(32)
    ..[0] = 0x80
    ..[1] = 0x20
    ..[2] =
        0x42 // 'B'
    ..[3] = codes.seriesByte
    ..[4] = codes.modelByte
    ..[9] = 0x04
    ..[10] = paper.escIzWidthMm & 0xFF
    ..[11] = twoColorRedBlack ? 0x81 : (paper.mediaTypeByte & 0xFF)
    ..[17] = paper.physicalLengthMm & 0xFF
    ..[18] = 0x00
    ..[25] = twoColorRedBlack ? 0x81 : 0x01;
  if (paper.paperId >= 29 && paper.paperId <= 36) {
    // PVC tube ready indicators
    pkt[27] = 1;
    pkt[28] = 1;
    pkt[29] = 3;
  }
  return pkt;
}

({int seriesByte, int modelByte}) _statusSeriesAndModelBytesForModelId(
  int modelId,
) {
  final ptIdx = native.ModelRegistry.ptModelTable.indexOf(modelId);
  if (ptIdx >= 0) {
    return (seriesByte: 0x30, modelByte: (ptIdx - 0x9A) & 0xFF);
  }
  final mwIdx = native.ModelRegistry.mwModelTable.indexOf(modelId);
  if (mwIdx >= 0) {
    return (seriesByte: 0x32, modelByte: (mwIdx + 0x33) & 0xFF);
  }
  final qlIdx = native.ModelRegistry.qlModelTable.indexOf(modelId);
  if (qlIdx >= 0) {
    return (seriesByte: 0x34, modelByte: (qlIdx + 0x33) & 0xFF);
  }
  if (modelId == 54) {
    // QL-1100 is USB-only in qlModelTable, use QL-1110NWB status signature for fallback status packets
    return (seriesByte: 0x34, modelByte: 0x44);
  }
  final tdIdx = native.ModelRegistry.tdModelTable.indexOf(modelId);
  if (tdIdx >= 0) {
    return (seriesByte: 0x35, modelByte: (tdIdx + 0x31) & 0xFF);
  }
  final pjIdx = native.ModelRegistry.pjModelTable.indexOf(modelId);
  if (pjIdx >= 0) {
    return (seriesByte: 0x36, modelByte: (pjIdx + 0x35) & 0xFF);
  }
  final rjIdx = native.ModelRegistry.rjModelTable.indexOf(modelId);
  if (rjIdx >= 0) {
    return (seriesByte: 0x37, modelByte: (rjIdx + 0x31) & 0xFF);
  }
  final info = native.ModelRegistry.byId(modelId);
  return (seriesByte: info.series.seriesByte, modelByte: 0x33);
}

/// File output transport (`Port.FILE`) writing generated PRN bytes to disk via `universal_io`.
class _FilePrinterTransport implements native.PrinterTransport {
  final String filePath;
  final bool overwrite;
  final Uint8List readyStatusPacket;
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  final StreamController<Uint8List> _readController =
      StreamController<Uint8List>.broadcast();
  final List<int> _pendingIncoming = <int>[];
  bool _connected = false;

  _FilePrinterTransport({
    required this.filePath,
    required this.overwrite,
    required this.readyStatusPacket,
  });

  @override
  bool get isConnected => _connected;

  @override
  Stream<Uint8List> get readStream => _readController.stream;

  @override
  Future<void> connect() async {
    _buffer.clear();
    _connected = true;
  }

  @override
  Future<void> write(Uint8List data) async {
    if (!_connected) {
      throw StateError('File transport is not connected');
    }
    if (data.length == 3 &&
        data[0] == 0x1B &&
        data[1] == 0x69 &&
        data[2] == 0x53) {
      _pendingIncoming.addAll(readyStatusPacket);
      _readController.add(readyStatusPacket);
      return;
    }
    _buffer.add(data);
  }

  @override
  Future<Uint8List> readExact(
    int count, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (count <= 0) return Uint8List(0);
    if (_pendingIncoming.length >= count) {
      final res = Uint8List.fromList(_pendingIncoming.sublist(0, count));
      _pendingIncoming.removeRange(0, count);
      return res;
    }
    return readyStatusPacket;
  }

  @override
  Future<void> disconnect() async {
    if (_connected) {
      final bytes = _buffer.takeBytes();
      if (bytes.isNotEmpty) {
        final file = File(filePath);
        await file.parent.create(recursive: true);
        await file.writeAsBytes(
          bytes,
          mode: overwrite ? FileMode.write : FileMode.append,
        );
      }
    }
    _connected = false;
  }
}

/// BLE transport that forwards the full outgoing buffer directly to a
/// [native.BleGattDeviceDelegate] whose `writeCharacteristic` handles live MTU
/// slicing (such as [IosBleGattDeviceDelegate]), avoiding 500-byte intermediate
/// boundary remainder packets.
class AdaptiveMtuBlePrinterTransport extends native.BlePrinterTransport {
  AdaptiveMtuBlePrinterTransport({required super.device})
      : super(mtuChunkSize: 500);

  @override
  Future<void> write(Uint8List data) async {
    if (!device.isConnected) {
      throw StateError('BLE transport not connected');
    }
    if (data.isEmpty) return;
    await device.writeCharacteristic(data, withoutResponse: true);
  }
}
