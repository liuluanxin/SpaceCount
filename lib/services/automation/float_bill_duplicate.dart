import '../../ai/core/bill_info.dart';
import '../../data/db.dart';
import '../import/import_duplicate.dart';

/// 小悬浮重复双击时，跳过当前账本里已经记下的账单。
///
/// 先按导入同一套指纹匹配：类型、金额、发生时间到秒、备注、不计收支。
/// 识别结果如果落在处理时刻附近，说明画面上没有读到具体时间，再按同一天、
/// 同类型、同金额、同备注、同不计收支标记跳过，避免同一屏再记一次。
({List<BillInfo> kept, int skipped}) skipExistingFloatBills(
  List<BillInfo> incoming,
  Iterable<Transaction> existing, {
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final remaining = existingImportDuplicateCounts(existing);
  final loose = <String, int>{};
  for (final tx in existing) {
    final key = _looseKey(
      type: tx.type,
      amount: tx.amount,
      happenedAt: tx.happenedAt,
      note: tx.note,
      excludeFromStats: tx.excludeFromStats,
    );
    loose[key] = (loose[key] ?? 0) + 1;
  }

  final kept = <BillInfo>[];
  var skipped = 0;
  for (final bill in incoming) {
    final type = _typeName(bill);
    final amount = (bill.amount ?? 0).abs();
    final happenedAt = bill.time ?? clock;
    final exact = importDuplicateKey(
      type: type,
      amount: amount,
      happenedAt: happenedAt,
      note: bill.note,
      excludeFromStats: bill.excludeFromStats,
    );
    final exactCount = remaining[exact] ?? 0;
    if (exactCount > 0) {
      remaining[exact] = exactCount - 1;
      skipped++;
      continue;
    }
    final usedFallbackTime =
        happenedAt.difference(clock).abs() <= const Duration(seconds: 5);
    if (usedFallbackTime) {
      final key = _looseKey(
        type: type,
        amount: amount,
        happenedAt: happenedAt,
        note: bill.note,
        excludeFromStats: bill.excludeFromStats,
      );
      final looseCount = loose[key] ?? 0;
      if (looseCount > 0) {
        loose[key] = looseCount - 1;
        skipped++;
        continue;
      }
    }
    kept.add(bill);
  }
  return (kept: kept, skipped: skipped);
}

String _typeName(BillInfo bill) {
  switch (bill.type) {
    case BillType.income:
      return 'income';
    case BillType.transfer:
      return 'transfer';
    case BillType.expense:
    case null:
      return 'expense';
  }
}

String _looseKey({
  required String type,
  required double amount,
  required DateTime happenedAt,
  String? note,
  required bool excludeFromStats,
}) {
  final local = happenedAt.toLocal();
  final cents = (amount * 100).round();
  return '$type|$cents|${local.year}-${local.month}-${local.day}|${(note ?? '').trim()}|$excludeFromStats';
}
