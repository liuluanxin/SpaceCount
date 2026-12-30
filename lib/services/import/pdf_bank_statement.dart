import 'import_overlap.dart';

/// 把银行流水 PDF 还原出的表格整理成现有导入页能映射的列。
List<List<String>> normalizePdfBillTable(List<List<String>> rows) {
  if (rows.isEmpty) return rows;
  var table = [
    for (final row in rows) [...row],
  ];
  if (table.length > 1 && _looksLikeEnglishBankHeader(table[1])) {
    table = [table.first, ...table.skip(2)];
  }
  table = _mergeWrappedBankRows(table);
  if (!_isBankStatementHeader(table.first)) return table;
  return _rewriteBankStatement(table);
}

bool looksLikeRepeatedBankHeader(List<String> row) {
  final text = row.join(' ');
  return _looksLikeEnglishBankHeader(row) ||
      (_hasAny(text, const ['交易日期']) &&
          _hasAny(text, const ['借贷状态', '借貸狀態']));
}

bool _isBankStatementHeader(List<String> header) {
  final text = header.join(' ');
  return _hasAny(text, const ['交易日期']) &&
      _hasAny(text, const ['交易时间', '交易時間']) &&
      _hasAny(text, const ['借贷状态', '借貸狀態']) &&
      _hasAny(text, const ['交易金额', '交易金額']);
}

bool _looksLikeEnglishBankHeader(List<String> row) {
  final text = row.join(' ').toLowerCase();
  return text.contains('serial') && text.contains('trans date');
}

List<List<String>> _mergeWrappedBankRows(List<List<String>> rows) {
  if (rows.isEmpty || !_isBankStatementHeader(rows.first)) return rows;
  final merged = <List<String>>[rows.first];
  final summaryIndex = _columnIndex(rows.first, const ['摘要']);
  for (final row in rows.skip(1)) {
    if (_looksLikeEnglishBankHeader(row) || _rowHasDate(row) || merged.length == 1) {
      merged.add([...row]);
      continue;
    }
    final previous = merged.last;
    final extra = row.where((cell) => cell.trim().isNotEmpty).join('');
    if (extra.isEmpty) continue;
    final index = summaryIndex >= 0 && summaryIndex < previous.length
        ? summaryIndex
        : previous.length - 1;
    if (index < 0) {
      previous.add(extra);
    } else {
      previous[index] = '${previous[index]}$extra';
    }
  }
  return merged;
}

List<List<String>> _rewriteBankStatement(List<List<String>> table) {
  final header = table.first;
  final dateIndex = _columnIndex(header, const ['交易日期']);
  final timeIndex = _columnIndex(header, const ['交易时间', '交易時間']);
  final typeIndex = _columnIndex(header, const ['交易类型', '交易類型']);
  final flagIndex = _columnIndex(header, const ['借贷状态', '借貸狀態']);
  final amountIndex = _columnIndex(header, const ['交易金额', '交易金額']);
  final payeeIndex = _columnIndex(header, const ['对方户名', '對方戶名']);
  final summaryIndex = _columnIndex(header, const ['摘要']);
  final balanceIndex = _columnIndex(header, const ['余额', '餘額']);
  return [
    const ['日期', '类型', '金额', '分类', '备注', '余额'],
    for (final row in table.skip(1))
      if (_rowHasDate(row))
        [
          _combineDateTime(_cell(row, dateIndex), _cell(row, timeIndex)),
          _bankType(_cell(row, flagIndex)),
          _cell(row, amountIndex),
          _cell(row, typeIndex),
          _bankNote(_cell(row, payeeIndex), _cell(row, summaryIndex)),
          _cell(row, balanceIndex),
        ],
  ];
}

String _combineDateTime(String date, String time) {
  if (date.isEmpty) return time;
  if (time.isEmpty) return date;
  return '$date $time';
}

String _bankType(String flag) {
  final value = flag.trim().toUpperCase();
  if (value == 'C' || value == 'CR' || value == 'CREDIT' || value == '贷' || value == '貸') {
    return '收入';
  }
  if (value == 'D' || value == 'DR' || value == 'DEBIT' || value == '借') {
    return '支出';
  }
  return flag;
}

String _bankNote(String payee, String summary) {
  if (payee.isEmpty) return summary;
  if (!looksLikePaymentChannel(payee) && looksLikePaymentChannel(summary)) {
    return '$payee $summary';
  }
  return payee;
}

int _columnIndex(List<String> header, List<String> names) {
  return header.indexWhere((cell) => names.any(cell.contains));
}

bool _hasAny(String text, List<String> names) => names.any(text.contains);

String _cell(List<String> row, int index) {
  if (index < 0 || index >= row.length) return '';
  return row[index].trim();
}

bool _rowHasDate(List<String> row) {
  final date = RegExp(r'\d{4}-\d{2}-\d{2}');
  return row.any((cell) => date.hasMatch(cell));
}
