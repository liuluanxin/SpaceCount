import 'package:beecount/data/db.dart';
import 'package:beecount/services/data_import_service.dart';
import 'package:beecount/services/import/import_overlap.dart';
import 'package:flutter_test/flutter_test.dart';

Transaction _tx({
  required int id,
  required double amount,
  required DateTime happenedAt,
  required String note,
  int? accountId,
}) {
  return Transaction(
    id: id,
    ledgerId: 1,
    type: 'expense',
    amount: amount,
    happenedAt: happenedAt,
    note: note,
    accountId: accountId,
    excludeFromStats: false,
    excludeFromBudget: false,
  );
}

void main() {
  test('银行扣款和支付宝记录金额相同且同一天时默认跳过银行这一笔', () {
    final existing = [
      _tx(
        id: 1,
        amount: 28.2,
        happenedAt: DateTime(2026, 12, 16, 12, 20),
        note: '工作日午餐',
        accountId: 2,
      ),
    ];
    final incoming = [
      ImportTransaction(
        type: 'expense',
        amount: 28.20,
        happenedAt: DateTime(2026, 12, 16, 12, 21),
        note: '支付宝-公司楼下快餐',
        accountName: '工商银行',
      ),
      ImportTransaction(
        type: 'expense',
        amount: 3200,
        happenedAt: DateTime(2026, 12, 1, 9, 12),
        note: '房租',
        accountName: '工商银行',
      ),
    ];

    final matches = findImportOverlaps(
      incoming: incoming,
      existing: existing,
      accountNames: const {2: '余额宝'},
    );
    expect(matches, hasLength(1));
    expect(matches.single.kind, ImportOverlapKind.highConfidence);
    expect(matches.single.defaultChoice, ImportOverlapChoice.skipIncoming);

    final applied = applyImportOverlapChoices(
      incoming: incoming,
      matches: matches,
      choices: const {},
    );
    expect(applied.skipped, 1);
    expect(applied.kept, hasLength(1));
    expect(applied.kept.single.note, '房租');
  });

  test('支付宝余额支付对上同金额银行记录时不默认删除银行扣款', () {
    final existing = [
      _tx(
        id: 9,
        amount: 18,
        happenedAt: DateTime(2026, 12, 20, 8, 5),
        note: '地铁',
        accountId: 4,
      ),
    ];
    final incoming = [
      ImportTransaction(
        type: 'expense',
        amount: 18,
        happenedAt: DateTime(2026, 12, 20, 8, 6),
        note: '公交',
        accountName: '余额宝',
      ),
    ];
    final matches = findImportOverlaps(
      incoming: incoming,
      existing: existing,
      accountNames: const {4: '工商银行'},
    );
    expect(matches.single.kind, ImportOverlapKind.needsConfirm);
    expect(matches.single.defaultChoice, isNull);
    final kept = applyImportOverlapChoices(
      incoming: incoming,
      matches: matches,
      choices: const {0: ImportOverlapChoice.keepBoth},
    );
    expect(kept.deleteExistingIds, isEmpty);
    expect(kept.kept, hasLength(1));
  });

  test('同一天两笔同金额且对不上支付渠道时需要确认', () {
    final existing = [
      _tx(
        id: 1,
        amount: 35,
        happenedAt: DateTime(2026, 12, 18, 19, 10),
        note: '超市购物',
        accountId: 2,
      ),
      _tx(
        id: 2,
        amount: 35,
        happenedAt: DateTime(2026, 12, 18, 20, 5),
        note: '便利店',
        accountId: 3,
      ),
    ];
    final incoming = [
      ImportTransaction(
        type: 'expense',
        amount: 35,
        happenedAt: DateTime(2026, 12, 18, 19, 40),
        note: '消费',
        accountName: '工商银行',
      ),
    ];
    final matches = findImportOverlaps(
      incoming: incoming,
      existing: existing,
      accountNames: const {2: '余额宝', 3: '现金'},
    );
    expect(matches.single.kind, ImportOverlapKind.needsConfirm);
    expect(matches.single.defaultChoice, isNull);

    final kept = applyImportOverlapChoices(
      incoming: incoming,
      matches: matches,
      choices: const {0: ImportOverlapChoice.keepBoth},
    );
    expect(kept.kept, hasLength(1));
    expect(kept.skipped, 0);
  });
}
