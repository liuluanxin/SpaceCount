import 'package:beecount/services/import/pdf_bill_table.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PDF 文字块按行还原后能找出支付宝表头和收益行', () {
    final rows = pdfCellsToRows(const [
      PdfBillCell(text: '电子客户回单', left: 40, top: 760, right: 160, bottom: 748),
      PdfBillCell(text: '交易时间', left: 40, top: 700, right: 100, bottom: 688),
      PdfBillCell(text: '商品说明', left: 180, top: 700, right: 240, bottom: 688),
      PdfBillCell(text: '收/支', left: 300, top: 700, right: 340, bottom: 688),
      PdfBillCell(text: '金额', left: 380, top: 700, right: 410, bottom: 688),
      PdfBillCell(
          text: '2026-12-15 16:00:00',
          left: 40,
          top: 670,
          right: 150,
          bottom: 658),
      PdfBillCell(text: '余额宝收益', left: 180, top: 670, right: 240, bottom: 658),
      PdfBillCell(text: '不计收支', left: 300, top: 670, right: 350, bottom: 658),
      PdfBillCell(text: '3.21', left: 380, top: 670, right: 410, bottom: 658),
    ]);
    final table = trimPdfBillTable(rows);
    expect(table.first, ['交易时间', '商品说明', '收/支', '金额']);
    expect(table[1][1], '余额宝收益');
    expect(table[1][2], '不计收支');
    expect(pdfRowsToCsv(table), contains('余额宝收益'));
  });
}
