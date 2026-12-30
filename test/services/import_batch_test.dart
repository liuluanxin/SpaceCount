import 'package:beecount/data/db.dart';
import 'package:beecount/services/import/import_batch.dart';
import 'package:flutter_test/flutter_test.dart';

Account _account(int id, String name, {String? bankName}) => Account(
      id: id,
      ledgerId: 1,
      name: name,
      type: 'bank',
      currency: 'CNY',
      initialBalance: 0,
      sortOrder: 0,
      hidden: false,
      bankName: bankName,
    );

void main() {
  test('PDF 前言能识别银行，并且只匹配一个账户', () {
    expect(detectBankName('中国工商银行 账户明细'), '工商银行');
    expect(detectBankName('交通银行个人客户交易清单 BocomPersonalAccountDetails'), '交通银行');
    expect(detectBankName('中国银行 交易明细'), '中国银行');
    expect(detectBankName('招商银行 交易明细 工商银行'), isNull);
    final matched = matchBankAccount('工商银行', [
      _account(1, '工商银行'),
      _account(2, '余额宝'),
      _account(3, '现金'),
    ]);
    expect(matched?.name, '工商银行');
    expect(
        matchBankAccount('工商银行', [
          _account(1, '工商银行储蓄'),
          _account(2, '工商银行工资'),
        ]),
        isNull);
  });

  test('流水最后余额取时间最晚的一笔，倒序排列也能对上', () {
    final balance = statementEndingBalance(
      headerRow: 0,
      hasHeader: true,
      rows: const [
        ['日期', '类型', '金额', '分类', '备注', '余额'],
        ['2026-01-02 09:00:00', '支出', '12.00', '网上支付', '示例', '1,200.00'],
        ['2026-01-01 08:34:05', '支出', '23.60', '网上支付', '示例', '1,223.60'],
      ],
    );
    expect(balance, 1200.00);
  });

  test('银行流水改写表会识别为银行流水来源', () {
    expect(
      detectImportOrigin(
        billType: 'generic',
        headerRow: 0,
        rows: const [
          ['日期', '类型', '金额', '分类', '备注', '余额'],
          ['2026-01-01 08:34:05', '支出', '23.60', '网上支付', '示例', '972.65'],
        ],
      ),
      ImportOrigin.bank,
    );
    expect(
      detectImportOrigin(
        billType: 'alipay',
        headerRow: 0,
        rows: const [
          ['交易时间', '商品说明', '收/支', '金额'],
        ],
      ),
      ImportOrigin.alipay,
    );
  });
}
