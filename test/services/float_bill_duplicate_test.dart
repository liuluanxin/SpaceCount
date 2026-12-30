import 'package:beecount/ai/core/bill_info.dart';
import 'package:beecount/data/db.dart';
import 'package:beecount/services/automation/float_bill_duplicate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final happenedAt = DateTime(2026, 12, 1, 8, 10);

  test('同一屏已经记下的账单会跳过，包括不计收支', () {
    final existing = [
      _tx(
        type: 'expense',
        amount: 12,
        happenedAt: happenedAt,
        note: '街角早餐铺',
      ),
      _tx(
        type: 'income',
        amount: 3.21,
        happenedAt: DateTime(2026, 12, 15, 9),
        note: '余额宝收益',
        excludeFromStats: true,
      ),
    ];
    final result = skipExistingFloatBills([
      BillInfo(
        amount: -12,
        time: happenedAt,
        note: '街角早餐铺',
        type: BillType.expense,
      ),
      BillInfo(
        amount: 3.21,
        time: DateTime(2026, 12, 15, 9),
        note: '余额宝收益',
        type: BillType.income,
        excludeFromStats: true,
      ),
      BillInfo(
        amount: -4,
        time: DateTime(2026, 12, 1, 8, 42),
        note: '地铁出行',
        type: BillType.expense,
      ),
    ], existing);

    expect(result.skipped, 2);
    expect(result.kept, hasLength(1));
    expect(result.kept.single.note, '地铁出行');
  });

  test('识别时间落在当前时刻时，同一天同金额同备注也不重复写入', () {
    final now = DateTime(2026, 12, 30, 14, 28);
    final result = skipExistingFloatBills(
      [
        BillInfo(
          amount: -12,
          time: now,
          note: '街角早餐铺',
          type: BillType.expense,
        ),
      ],
      [
        _tx(
          type: 'expense',
          amount: 12,
          happenedAt: DateTime(2026, 12, 30, 8, 10),
          note: '街角早餐铺',
        ),
      ],
      now: now,
    );
    expect(result.skipped, 1);
    expect(result.kept, isEmpty);
  });
}

Transaction _tx({
  required String type,
  required double amount,
  required DateTime happenedAt,
  String? note,
  bool excludeFromStats = false,
}) {
  return Transaction(
    id: 1,
    ledgerId: 1,
    type: type,
    amount: amount,
    happenedAt: happenedAt,
    note: note,
    excludeFromStats: excludeFromStats,
    excludeFromBudget: false,
  );
}
