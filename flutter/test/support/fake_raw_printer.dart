// POS Settings opens on the receipt-printer panel, which asks the computer's
// print system for its printers. Under `flutter test` no platform answers
// that call, so the panel's spinner runs forever and every pumpAndSettle on
// the page times out. Tests that open POS Settings inject this instead.

import 'dart:typed_data';

import 'package:client/core/printing/raw_printer.dart';

/// A computer with no printers: the list answers at once, and nothing prints.
class NoPrintersRawPrinter implements RawPrinter {
  const NoPrintersRawPrinter();

  @override
  Future<List<RawPrinterInfo>> printers() async => const [];

  @override
  Future<void> send(String printerId, Uint8List bytes, {required String job}) =>
      throw const PrinterException('No printer in tests.');
}
