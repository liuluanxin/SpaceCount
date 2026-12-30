import 'package:beecount/services/import/import_bill_type.dart';
import 'package:beecount/services/import/parsers/generic_parser.dart';
import 'package:beecount/services/import/pdf_bank_statement.dart';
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

  test('银行流水表会合并换行摘要，并把 D/C 转成支出和收入', () {
    final table = normalizePdfBillTable([
      ['序号', '交易日期', '交易时间', '交易类型', '借贷状态', '交易金额', '余额', '对方账号', '对方户名', '交易地点', '摘要'],
      ['Serial', 'Trans Date', 'Trans Time', 'Trading Type', 'Dr/Cr', 'Trans Amt', 'Balance', 'Payment Account', 'Payment Receipt', 'Trading Place', 'Abstract'],
      ['1', '2026-01-01', '08:34:05', '网上支付', 'D', '200.00', '100.00', '10001', '示例支付', '示例支付', '订单说明'],
      ['续行摘要'],
      ['2', '2026-01-01', '08:34:08', '支付退款', 'C', '200.00', '300.00', '10001', '示例支付', '示例支付', '退款'],
      ['3', '2026-01-01', '00:44:35', '网上支付', 'D', '3.75', '296.25', '10002', '示例商户', '示例商户', '支付宝-消费'],
    ]);
    expect(table.first, ['日期', '类型', '金额', '分类', '备注', '余额']);
    expect(table, hasLength(4));
    expect(table[1], [
      '2026-01-01 08:34:05',
      '支出',
      '200.00',
      '网上支付',
      '订单说明续行摘要 示例支付',
      '100.00'
    ]);
    expect(table[2][1], '收入');
    expect(table[3][4], contains('支付宝'));

    final mapping = GenericBillParser().mapColumns(const [
      '序号',
      '交易日期',
      '交易时间',
      '交易类型',
      '借贷状态',
      '交易金额',
      '余额',
      '对方账号',
      '对方户名',
      '交易地点',
      '摘要',
    ]);
    expect(mapping['date'], 1);
    expect(mapping['category'], 3);
    expect(mapping['type'], 4);
    expect(mapping['amount'], 5);
    expect(mapping['note'], 8);
    expect(resolveImportBillType('D').type, 'expense');
    expect(resolveImportBillType('C').type, 'income');
    expect(resolveImportBillType('D').excludeFromStats, isFalse);
  });

  test('支付宝 PDF 表不会被银行流水整理改写', () {
    const table = [
      ['交易时间', '商品说明', '收/支', '金额'],
      ['2026-12-15 16:00:00', '余额宝收益', '不计收支', '3.21'],
    ];
    expect(normalizePdfBillTable(table), table);
  });

  test('对方户名为空时，换行摘要会并回备注', () {
    final table = normalizePdfBillTable([
      ['序号', '交易日期', '交易时间', '交易类型', '借贷状态', '交易金额', '余额', '对方账号', '对方户名', '交易地点', '摘要'],
      ['1', '2026-01-02', '09:00:00', '网上支付', 'D', '12.00', '88.00', '', '', '', '订单'],
      ['说明'],
    ]);
    expect(table, hasLength(2));
    expect(table[1][4], '订单说明');
  });

  test('完整银行流水分页眉、英文表头、千分位余额和页脚都按流水列对应', () {
    final table = normalizePdfBillTable([
      ['交通银行个人客户交易清单'],
      ['账号/卡号', '打印时间'],
      [
        '序号',
        '交易日期',
        '交易时间',
        '交易类型',
        '借贷状态',
        '交易金额',
        '余额',
        '对方账号',
        '对方户名',
        '交易地点',
        '摘要'
      ],
      [
        'Serial',
        'TransDate',
        'TransTime',
        'TradingType',
        'DcFlg',
        'TransAmt',
        'Balance',
        'PaymentReceiptAccount',
        'PaymentReceipt',
        'TradingPlace',
        'Abstract'
      ],
      [
        '1',
        '2026-10-22',
        '10:27:02',
        '网上支付',
        'D',
        '20.85',
        '1,200.00',
        '10001',
        '示例支付公司',
        '示例地点',
        '交易商户:示例超市'
      ],
      ['订单说明续行'],
      [
        '2',
        '2026-10-23',
        '23:18:23',
        '网上支付',
        'C',
        '1.38',
        '1,201.38',
        '10002',
        '示例软件公司',
        '示例软件',
        '退款说明'
      ],
      ['打印完毕'],
      ['借方发生额汇总:34.92'],
      ['贷方发生额汇总:0.00'],
    ]);
    expect(table, hasLength(3));
    expect(table[1], [
      '2026-10-22 10:27:02',
      '支出',
      '20.85',
      '网上支付',
      '交易商户:示例超市订单说明续行 示例支付公司',
      '1200.00'
    ]);
    expect(table[2][1], '收入');
    expect(table[2][4], '退款说明 示例软件公司');
    expect(table[2][5], '1201.38');
    expect(table.join(), isNot(contains('打印完毕')));
    expect(table.join(), isNot(contains('发生额汇总')));
  });

  test('摘要换行即使带日期，也不能改掉交易类型分类', () {
    final table = normalizePdfBillTable([
      ['序号', '交易日期', '交易时间', '交易类型', '借贷状态', '交易金额', '余额', '对方账号', '对方户名', '交易地点', '摘要'],
      ['1', '2026-10-22', '10:27:02', '网上支付', 'D', '20.85', '1200.00', '10001', '示例支付', '示例地点', '摘要第一行'],
      ['', '', '', '摘要误入分类', '', '', '', '', '户名续行', '', '订单日期2026-10-22续行'],
      ['2', '2026-10-23', '23:18:23', '网上支付', 'C', '1.38', '1201.38', '10002', '示例软件', '示例软件', '退款'],
    ]);
    expect(table, hasLength(3));
    expect(table[1][3], '网上支付');
    expect(table[2][3], '网上支付');
    expect(table[1][4], contains('订单日期2026-10-22续行'));
    expect(table[1][4], contains('户名续行'));
    expect(table[1][4], contains('摘要误入分类'));
    expect(
      table.skip(1).map((row) => row[3]).toSet(),
      {'网上支付'},
    );
  });

  test('银行流水分类映射只保留交易类型，不把摘要换行当成新分类', () {
    final table = normalizePdfBillTable([
      ['序号', '交易日期', '交易时间', '交易类型', '借贷状态', '交易金额', '余额', '对方账号', '对方户名', '交易地点', '摘要'],
      ['1', '2026-01-01', '08:34:05', '网上支付', 'D', '200.00', '100.00', '10001', '示例支付', '示例地点', '[交易类型:快捷支付]订单说明第一行'],
      ['', '', '', '', '', '', '', '', '示例支付续行', '', '交易说明:示例超市续行日期2026-01-01'],
      ['2', '2026-01-02', '23:18:23', '支付退款', 'C', '1.38', '101.38', '10002', '示例软件', '示例软件', '[交易类型:退款]退款说明'],
    ]);
    expect(table.skip(1).map((row) => row[3]).toList(), ['网上支付', '支付退款']);
    expect(table[1][4], contains('交易说明:示例超市续行日期2026-01-01'));
    expect(table[1][4], contains('示例支付续行'));
  });
}
