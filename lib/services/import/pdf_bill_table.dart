/// PDF 文字块。坐标使用 PDF 页面坐标，原点在左下。
class PdfBillCell {
  const PdfBillCell({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  double get centerY => (top + bottom) / 2;
}

/// 把 PDF 文字块按行、按列还原成表格。
List<List<String>> pdfCellsToRows(List<PdfBillCell> cells) {
  final usable = cells
      .where((cell) => cell.text.trim().isNotEmpty)
      .toList()
    ..sort((a, b) {
      final byTop = b.centerY.compareTo(a.centerY);
      if (byTop != 0) return byTop;
      return a.left.compareTo(b.left);
    });
  if (usable.isEmpty) return const [];

  final rows = <List<PdfBillCell>>[];
  for (final cell in usable) {
    if (rows.isEmpty) {
      rows.add([cell]);
      continue;
    }
    final row = rows.last;
    final rowCenter =
        row.map((item) => item.centerY).reduce((a, b) => a + b) / row.length;
    final tolerance = row
            .map((item) => (item.top - item.bottom).abs())
            .fold<double>(0, (a, b) => a > b ? a : b) *
        0.7;
    if ((cell.centerY - rowCenter).abs() <= (tolerance < 4 ? 4 : tolerance)) {
      row.add(cell);
    } else {
      rows.add([cell]);
    }
  }

  return [
    for (final row in rows)
      _mergeRow(row..sort((a, b) => a.left.compareTo(b.left))),
  ];
}

List<String> _mergeRow(List<PdfBillCell> row) {
  final cells = <String>[];
  PdfBillCell? previous;
  final buffer = StringBuffer();
  for (final cell in row) {
    final text = cell.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) continue;
    if (previous != null && cell.left - previous.right <= 6) {
      buffer.write(text);
    } else {
      if (buffer.isNotEmpty) cells.add(buffer.toString());
      buffer
        ..clear()
        ..write(text);
    }
    previous = cell;
  }
  if (buffer.isNotEmpty) cells.add(buffer.toString());
  return cells;
}

/// 表头前的说明文字。银行名称通常写在这里，整理表格时会被丢掉。
String pdfBillPreamble(List<List<String>> rows) {
  final headerIndex = rows.indexWhere(_looksLikeBillHeader);
  final slice = headerIndex < 0 ? rows : rows.take(headerIndex);
  final text = slice.map((row) => row.join(' ')).join('\n').trim();
  if (text.isNotEmpty) return text;
  return rows.map((row) => row.join(' ')).join('\n');
}

/// 从还原后的表格里找出账单表头，并丢掉表头前的说明行。
List<List<String>> trimPdfBillTable(List<List<String>> rows) {
  final headerIndex = rows.indexWhere(_looksLikeBillHeader);
  if (headerIndex < 0) return const [];
  return rows.sublist(headerIndex).where((row) => row.any((cell) => cell.trim().isNotEmpty)).toList();
}

bool _looksLikeBillHeader(List<String> row) {
  final text = row.join(' ');
  final hits = [
    '交易时间',
    '交易日期',
    '日期',
    '金额',
    '收/支',
    '收支',
    '商品说明',
    '商品',
    '摘要',
    '交易对方',
  ].where(text.contains).length;
  return hits >= 2;
}

String pdfRowsToCsv(List<List<String>> rows) {
  return rows.map((row) => row.map(_csvCell).join(',')).join('\n');
}

String _csvCell(String value) {
  if (value.contains(',') || value.contains('"') || value.contains('\n')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}
