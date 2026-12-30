import 'package:beecount/data/db.dart';
import 'package:beecount/services/data_import_service.dart';
import 'package:beecount/services/import/import_duplicate.dart';
import 'package:flutter_test/flutter_test.dart';

Transaction _tx({
  required int id,
  required String type,
  required double amount,
  required DateTime happenedAt,
  String? note,
}) {
  return Transaction(
    id: id,
    ledgerId: 1,
    type: type,
    amount: amount,
    happenedAt: happenedAt,
    note: note,
    excludeFromStats: false,
    excludeFromBudget: false,
  );
}

void main() {
  test('同一时间金额类型和备注视为重复，文件内多出来的相同行仍保留', () {
    final happenedAt = DateTime(2026, 10, 20, 12, 30, 45);
    final existing = [
      _tx(
        id: 1,
        type: 'expense',
        amount: 32.5,
        happenedAt: happenedAt,
        note: '午餐',
      ),
    ];
    final incoming = [
      ImportTransaction(
        type: 'expense',
        amount: 32.50,
        happenedAt: happenedAt,
        note: ' 午餐 ',
      ),
      ImportTransaction(
        type: 'expense',
        amount: 32.50,
        happenedAt: happenedAt,
        note: '午餐',
      ),
      ImportTransaction(
        type: 'income',
        amount: 32.50,
        happenedAt: happenedAt,
        note: '午餐',
      ),
    ];

    final result = skipExistingImportDuplicates(incoming, existing);
    expect(result.skipped, 1);
    expect(result.kept, hasLength(2));
    expect(result.kept.first.note, '午餐');
    expect(result.kept.last.type, 'income');
  });
}
