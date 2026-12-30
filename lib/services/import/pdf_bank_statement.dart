/// 把银行流水 PDF 还原出的表格整理成现有导入页能映射的列。
List<List<String>> normalizePdfBillTable(List<List<String>> rows) {
  if (rows.isEmpty) return rows;
  var table = [
    for (final row in rows) [...row],
  ];
  table = _dropBankNoiseRows(table);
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
  final text = row.join(' ').toLowerCase().replaceAll(RegExp(r'\s+'), '');
  return text.contains('serial') && text.contains('transdate');
}

bool _looksLikeBankFooter(List<String> row) {
  final text = row.join('');
  return _hasAny(text, const [
    '打印完毕',
    '打印完畢',
    '发生额汇总',
    '發生額匯總',
    '借方发生额',
    '贷方发生额',
    '借方發生額',
    '貸方發生額',
    '扫码验真',
    '掃碼驗真',
  ]);
}

List<List<String>> _dropBankNoiseRows(List<List<String>> rows) {
  if (rows.isEmpty) return rows;
  final headerIndex = rows.indexWhere(_isBankStatementHeader);
  if (headerIndex < 0) return rows;
  return [
    rows[headerIndex],
    for (final row in rows.skip(headerIndex + 1))
      if (!_looksLikeEnglishBankHeader(row) &&
          !_looksLikeBankFooter(row) &&
          !looksLikeRepeatedBankHeader(row))
        row,
  ];
}

List<List<String>> _mergeWrappedBankRows(List<List<String>> rows) {
  if (rows.isEmpty || !_isBankStatementHeader(rows.first)) return rows;
  final header = rows.first;
  final dateIndex = _columnIndex(header, const ['交易日期']);
  final wrapIndexes = {
    _columnIndex(header, const ['对方户名', '對方戶名']),
    _columnIndex(header, const ['交易地点', '交易地點']),
    _columnIndex(header, const ['摘要']),
  }..remove(-1);
  final summaryIndex = _columnIndex(header, const ['摘要']);
  final merged = <List<String>>[header];
  for (final row in rows.skip(1)) {
    if (_rowHasStatementDate(row, dateIndex) || merged.length == 1) {
      merged.add([...row]);
      continue;
    }
    final previous = merged.last;
    if (!_rowHasStatementDate(previous, dateIndex)) continue;
    if (row.length == previous.length) {
      final leftovers = <String>[];
      for (var i = 0; i < row.length; i++) {
        final extra = row[i].trim();
        if (extra.isEmpty) continue;
        if (wrapIndexes.contains(i)) {
          previous[i] = previous[i].trim().isEmpty
              ? extra
              : '${previous[i].trim()}$extra';
        } else {
          leftovers.add(extra);
        }
      }
      if (leftovers.isNotEmpty) {
        final index = summaryIndex >= 0 && summaryIndex < previous.length
            ? summaryIndex
            : previous.length - 1;
        if (index >= 0) {
          previous[index] = '${previous[index]}${leftovers.join()}';
        }
      }
      continue;
    }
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
  final placeIndex = _columnIndex(header, const ['交易地点', '交易地點']);
  final summaryIndex = _columnIndex(header, const ['摘要']);
  final balanceIndex = _columnIndex(header, const ['余额', '餘額']);
  return [
    const ['日期', '类型', '金额', '分类', '备注', '余额'],
    for (final row in table.skip(1))
      if (_rowHasStatementDate(row, dateIndex))
        [
          _combineDateTime(_cell(row, dateIndex), _cell(row, timeIndex)),
          _bankType(_cell(row, flagIndex)),
          _plainAmount(_cell(row, amountIndex)),
          _cell(row, typeIndex),
          _bankNote(
            _cell(row, payeeIndex),
            _cell(row, placeIndex),
            _cell(row, summaryIndex),
          ),
          _plainAmount(_cell(row, balanceIndex)),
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

String _bankNote(String payee, String place, String summary) {
  final parts = <String>[];
  void add(String value) {
    final text = value.trim();
    if (text.isEmpty) return;
    if (parts.any((part) => part == text || part.contains(text))) return;
    parts.add(text);
  }

  add(summary);
  add(payee);
  if (parts.isEmpty) add(place);
  return parts.join(' ');
}

String _plainAmount(String raw) => raw.replaceAll(',', '').trim();

int _columnIndex(List<String> header, List<String> names) {
  return header.indexWhere((cell) => names.any(cell.contains));
}

bool _hasAny(String text, List<String> names) => names.any(text.contains);

String _cell(List<String> row, int index) {
  if (index < 0 || index >= row.length) return '';
  return row[index].trim();
}

bool _rowHasStatementDate(List<String> row, int dateIndex) {
  return _looksLikeDate(_cell(row, dateIndex));
}

bool _looksLikeDate(String value) =>
    RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(value);
