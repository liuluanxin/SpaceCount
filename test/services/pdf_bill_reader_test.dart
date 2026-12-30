import 'dart:convert';
import 'dart:typed_data';

import 'package:beecount/services/import/file_reader.dart';
import 'package:beecount/services/import/pdf_bill_reader.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _textPdf(String content) {
  final stream = 'BT /F1 12 Tf 40 700 Td ($content) Tj ET';
  final objects = <String>[
    '1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n',
    '2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n',
    '3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >> endobj\n',
    '4 0 obj << /Length ${stream.length} >> stream\n$stream\nendstream endobj\n',
    '5 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj\n',
  ];
  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[0];
  for (final object in objects) {
    offsets.add(utf8.encode(buffer.toString()).length);
    buffer.write(object);
  }
  final xref = utf8.encode(buffer.toString()).length;
  buffer.write('xref\n0 ${objects.length + 1}\n');
  buffer.write('0000000000 65535 f \n');
  for (var i = 1; i < offsets.length; i++) {
    buffer.write('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer.write(
      'trailer << /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return Uint8List.fromList(utf8.encode(buffer.toString()));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('没有表格的文字 PDF 不会当成账单导入', () async {
    expect(
      () => PdfBillReader.extractCsv(_textPdf('hello statement')),
      throwsA(isA<ImportFileException>().having(
        (error) => error.problem,
        'problem',
        ImportFileProblem.pdfUnrecognized,
      )),
    );
  });

  test('没有文字的 PDF 提示扫描件', () async {
    expect(
      () => PdfBillReader.extractCsv(_textPdf('')),
      throwsA(isA<ImportFileException>().having(
        (error) => error.problem,
        'problem',
        ImportFileProblem.pdfNoText,
      )),
    );
  });
}
