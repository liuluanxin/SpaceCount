import 'package:beecount/services/import/import_bill_type.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('收入支出转账保持原方向，不计收支和未知类型也解析为可导入记录', () {
    expect(resolveImportBillType('支出').type, 'expense');
    expect(resolveImportBillType('支出').excludeFromStats, isFalse);
    expect(resolveImportBillType('收入').type, 'income');
    expect(resolveImportBillType('转账').type, 'transfer');

    final yieldTx = resolveImportBillType('不计收支', note: '余额宝收益');
    expect(yieldTx.type, 'income');
    expect(yieldTx.excludeFromStats, isTrue);

    final neutral = resolveImportBillType('不计收支', note: '余额宝');
    expect(neutral.type, 'expense');
    expect(neutral.excludeFromStats, isTrue);

    final unknown = resolveImportBillType('/');
    expect(unknown.excludeFromStats, isTrue);
  });
}
