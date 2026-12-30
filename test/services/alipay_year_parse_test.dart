import 'dart:io';

import 'package:beecount/services/import/csv_parser.dart';
import 'package:beecount/services/import/file_reader.dart';
import 'package:beecount/services/import/parsers/alipay_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('一年份合成支付宝 GBK 账单可以解码并识别表头', () {
    final file = File('.docs/qa/alipay-year/alipay_record_2026_year_gbk.csv');
    expect(file.existsSync(), isTrue);
    final text = FileReaderService.decodeBytes(file.readAsBytesSync());
    expect(text.contains('交易时间'), isTrue);
    expect(text.contains('商品说明'), isTrue);
    final rows = CsvParser.parse(text);
    final parser = AlipayBillParser();
    expect(parser.validateBillType(rows), isTrue);
    final header = parser.findHeaderRow(rows);
    expect(header, greaterThan(0));
    final mapping = parser.mapColumns(rows[header]);
    expect(mapping['date'], isNotNull);
    expect(mapping['amount'], isNotNull);
    expect(mapping['type'], isNotNull);
    expect(rows.length - header - 1, 2330);
  });
}
