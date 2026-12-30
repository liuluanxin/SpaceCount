/// 账单「收/支」列的导入结果。未知类型也写入账本，并用 excludeFromStats 标成不计收支。
class ImportBillType {
  const ImportBillType({
    required this.type,
    required this.excludeFromStats,
  });

  final String type;
  final bool excludeFromStats;
}

ImportBillType resolveImportBillType(
  String? raw, {
  String? category,
  String? note,
}) {
  final typeStr = (raw ?? 'expense').trim().toLowerCase();
  if (_isIncome(typeStr)) {
    return const ImportBillType(type: 'income', excludeFromStats: false);
  }
  if (_isExpense(typeStr)) {
    return const ImportBillType(type: 'expense', excludeFromStats: false);
  }
  if (typeStr == '转账' || typeStr == '轉帳' || typeStr == 'transfer') {
    return const ImportBillType(type: 'transfer', excludeFromStats: false);
  }

  final hint = '${category ?? ''} ${note ?? ''}';
  final incomeLike = hint.contains('收益') ||
      hint.contains('利息') ||
      hint.contains('退款');
  return ImportBillType(
    type: incomeLike ? 'income' : 'expense',
    excludeFromStats: true,
  );
}

bool _isIncome(String typeStr) =>
    typeStr == '收入' ||
    typeStr == '收' ||
    typeStr == '入账' ||
    typeStr == '进账' ||
    typeStr == '入帳' ||
    typeStr == '進帳' ||
    typeStr == 'income' ||
    typeStr == 'revenue' ||
    typeStr == 'earning' ||
    typeStr == 'c' ||
    typeStr == 'cr' ||
    typeStr == 'credit' ||
    typeStr == '贷' ||
    typeStr == '貸';

bool _isExpense(String typeStr) =>
    typeStr == '支出' ||
    typeStr == '支' ||
    typeStr == '出账' ||
    typeStr == '消费' ||
    typeStr == '花费' ||
    typeStr == '出帳' ||
    typeStr == '消費' ||
    typeStr == '花費' ||
    typeStr == 'expense' ||
    typeStr == 'spending' ||
    typeStr == 'expenditure' ||
    typeStr == 'd' ||
    typeStr == 'dr' ||
    typeStr == 'debit' ||
    typeStr == '借';
