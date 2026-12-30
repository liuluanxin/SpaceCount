import '../../data/db.dart';
import '../data_import_service.dart';

/// 同一账本内判断导入流水是否已存在。
/// 使用类型、金额、发生时间和备注；同一文件里原本就重复的两笔，会按已有数量逐笔跳过。
String importDuplicateKey({
  required String type,
  required double amount,
  required DateTime happenedAt,
  String? note,
  bool excludeFromStats = false,
}) {
  final local = happenedAt.toLocal();
  final stamp = DateTime(
    local.year,
    local.month,
    local.day,
    local.hour,
    local.minute,
    local.second,
  );
  final cents = (amount * 100).round();
  return '$type|$cents|${stamp.millisecondsSinceEpoch}|${(note ?? '').trim()}|$excludeFromStats';
}

Map<String, int> existingImportDuplicateCounts(Iterable<Transaction> existing) {
  final counts = <String, int>{};
  for (final tx in existing) {
    final key = importDuplicateKey(
      type: tx.type,
      amount: tx.amount,
      happenedAt: tx.happenedAt,
      note: tx.note,
      excludeFromStats: tx.excludeFromStats,
    );
    counts[key] = (counts[key] ?? 0) + 1;
  }
  return counts;
}

/// 返回仍需写入的交易，以及因账本中已有相同记录而跳过的数量。
({List<ImportTransaction> kept, int skipped}) skipExistingImportDuplicates(
  List<ImportTransaction> incoming,
  Iterable<Transaction> existing,
) {
  final remaining = existingImportDuplicateCounts(existing);
  final kept = <ImportTransaction>[];
  var skipped = 0;
  for (final tx in incoming) {
    final key = importDuplicateKey(
      type: tx.type,
      amount: tx.amount,
      happenedAt: tx.happenedAt,
      note: tx.note,
      excludeFromStats: tx.excludeFromStats,
    );
    final count = remaining[key] ?? 0;
    if (count > 0) {
      remaining[key] = count - 1;
      skipped++;
    } else {
      kept.add(tx);
    }
  }
  return (kept: kept, skipped: skipped);
}
