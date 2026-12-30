import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart';

import 'file_reader.dart';
import 'pdf_bank_statement.dart';
import 'pdf_bill_table.dart';

const _passwordError = 4;

class PdfBillExtract {
  const PdfBillExtract({required this.csv, required this.preamble});
  final String csv;
  final String preamble;
}

/// 从带文字层的账单 PDF 提取表格，并转成现有导入流程使用的 CSV 文本。
class PdfBillReader {
  static PDFium? _pdfium;
  static var _initialized = false;

  static Future<String> extractCsv(
    Uint8List bytes, {
    String? password,
  }) async =>
      (await extractBill(bytes, password: password)).csv;

  static Future<PdfBillExtract> extractBill(
    Uint8List bytes, {
    String? password,
  }) async {
    if (bytes.isEmpty) {
      throw const ImportFileException(ImportFileProblem.pdfUnrecognized);
    }

    final pdfium = _pdfium ??= getPdfium();
    if (!_initialized) {
      pdfium.FPDF_InitLibrary();
      _initialized = true;
    }

    final data = calloc<Uint8>(bytes.length);
    data.asTypedList(bytes.length).setAll(0, bytes);
    Pointer<Char> passwordPtr = nullptr;
    FPDF_DOCUMENT document = nullptr;
    try {
      if (password != null && password.isNotEmpty) {
        passwordPtr = password.toNativeUtf8().cast<Char>();
      }
      document = pdfium.FPDF_LoadMemDocument(
        data.cast<Void>(),
        bytes.length,
        passwordPtr,
      );
      if (document == nullptr) {
        final error = pdfium.FPDF_GetLastError();
        if (error == _passwordError) {
          throw const ImportFileException(ImportFileProblem.pdfPassword);
        }
        throw const ImportFileException(ImportFileProblem.pdfUnrecognized);
      }

      final rows = <List<String>>[];
      var textChars = 0;
      final pageCount = pdfium.FPDF_GetPageCount(document);
      for (var pageIndex = 0; pageIndex < pageCount; pageIndex++) {
        final page = pdfium.FPDF_LoadPage(document, pageIndex);
        if (page == nullptr) continue;
        final textPage = pdfium.FPDFText_LoadPage(page);
        try {
          if (textPage == nullptr) continue;
          final cells = _cellsOnPage(pdfium, textPage);
          textChars += cells.fold<int>(
            0,
            (sum, cell) => sum + cell.text.replaceAll(RegExp(r'\s+'), '').length,
          );
          rows.addAll(pdfCellsToRows(cells));
        } finally {
          if (textPage != nullptr) pdfium.FPDFText_ClosePage(textPage);
          pdfium.FPDF_ClosePage(page);
        }
      }

      if (textChars < 12) {
        throw const ImportFileException(ImportFileProblem.pdfNoText);
      }
      final table = normalizePdfBillTable(trimPdfBillTable(rows));
      if (table.length < 2) {
        throw const ImportFileException(ImportFileProblem.pdfUnrecognized);
      }
      return PdfBillExtract(
        csv: pdfRowsToCsv([
          table.first,
          ...table.skip(1).where((row) =>
              !_looksLikeRepeatedHeader(row) &&
              !looksLikeRepeatedBankHeader(row)),
        ]),
        preamble: pdfBillPreamble(rows),
      );
    } finally {
      if (document != nullptr) pdfium.FPDF_CloseDocument(document);
      if (passwordPtr != nullptr) calloc.free(passwordPtr);
      calloc.free(data);
    }
  }

  static List<PdfBillCell> _cellsOnPage(PDFium pdfium, FPDF_TEXTPAGE textPage) {
    final count = pdfium.FPDFText_CountChars(textPage);
    final left = calloc<Double>();
    final right = calloc<Double>();
    final bottom = calloc<Double>();
    final top = calloc<Double>();
    final cells = <PdfBillCell>[];
    final buffer = StringBuffer();
    double? cellLeft;
    double? cellRight;
    double? cellTop;
    double? cellBottom;

    void flush() {
      final text = buffer.toString().trim();
      if (text.isNotEmpty &&
          cellLeft != null &&
          cellRight != null &&
          cellTop != null &&
          cellBottom != null) {
        cells.add(PdfBillCell(
          text: text,
          left: cellLeft!,
          top: cellTop!,
          right: cellRight!,
          bottom: cellBottom!,
        ));
      }
      buffer.clear();
      cellLeft = null;
      cellRight = null;
      cellTop = null;
      cellBottom = null;
    }

    try {
      for (var index = 0; index < count; index++) {
        final code = pdfium.FPDFText_GetUnicode(textPage, index);
        if (code == 0 || code == 10 || code == 13) {
          flush();
          continue;
        }
        final char = String.fromCharCode(code);
        final boxed = pdfium.FPDFText_GetCharBox(
              textPage,
              index,
              left,
              right,
              bottom,
              top,
            ) !=
            0;
        if (!boxed) {
          if (char.trim().isEmpty) flush();
          continue;
        }
        if (char.trim().isEmpty) {
          flush();
          continue;
        }
        final charLeft = left.value;
        final charRight = right.value;
        final charTop = top.value;
        final charBottom = bottom.value;
        if (cellRight != null &&
            (charLeft - cellRight! > 3.5 ||
                (charTop - cellTop!).abs() > 3 ||
                (charBottom - cellBottom!).abs() > 3)) {
          flush();
        }
        buffer.write(char);
        cellLeft ??= charLeft;
        cellRight = charRight;
        cellTop = cellTop == null
            ? charTop
            : (charTop > cellTop! ? charTop : cellTop);
        cellBottom = cellBottom == null
            ? charBottom
            : (charBottom < cellBottom! ? charBottom : cellBottom);
      }
      flush();
    } finally {
      calloc.free(left);
      calloc.free(right);
      calloc.free(bottom);
      calloc.free(top);
    }
    return cells;
  }

  static bool _looksLikeRepeatedHeader(List<String> row) {
    final text = row.join(' ');
    return text.contains('交易时间') ||
        text.contains('商品说明') ||
        (text.contains('金额') && text.contains('收/支'));
  }
}
