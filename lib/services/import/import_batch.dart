import '../../data/db.dart';

class ImportBatch {
  const ImportBatch({
    required this.id,
    required this.ledgerId,
    required this.source,
    required this.fileName,
    required this.importedAt,
    this.accountId,
  });
  final int id;
  final int ledgerId;
  final String source;
  final String fileName;
  final DateTime importedAt;
  final int? accountId;
}

enum ImportOrigin { alipay, wechat, bank, generic }

const importBatchManual = -1;

const _bankAliases = <String, List<String>>{
  '工商银行': ['中国工商银行', '工商银行', 'icbc'],
  '建设银行': ['中国建设银行', '建设银行', 'ccb'],
  '农业银行': ['中国农业银行', '农业银行', 'abc'],
  '中国银行': ['中国银行', 'boc'],
  '交通银行': ['交通银行', 'bocom', 'bankcomm'],
  '招商银行': ['招商银行', 'cmb'],
  '邮储银行': ['中国邮政储蓄银行', '邮储银行', '邮政储蓄', 'psbc'],
  '浦发银行': ['上海浦东发展银行', '浦发银行', 'spdb'],
  '中信银行': ['中信银行', 'citic'],
  '民生银行': ['中国民生银行', '民生银行', 'cmbc'],
  '兴业银行': ['兴业银行', 'cib'],
  '光大银行': ['中国光大银行', '光大银行', 'ceb'],
  '平安银行': ['平安银行', 'pab'],
  '华夏银行': ['华夏银行', 'hxb'],
  '广发银行': ['广发银行', 'cgb'],
  '北京银行': ['北京银行'],
  '上海银行': ['上海银行'],
  '宁波银行': ['宁波银行'],
};

ImportOrigin detectImportOrigin({
  required String billType,
  required List<List<String>> rows,
  required int headerRow,
  String pdfPreamble = '',
}) {
  if (_looksLikeBankStatement(rows, headerRow) ||
      detectBankName(pdfPreamble) != null) {
    return ImportOrigin.bank;
  }
  return switch (billType) {
    'alipay' => ImportOrigin.alipay,
    'wechat' => ImportOrigin.wechat,
    _ => ImportOrigin.generic,
  };
}

bool _looksLikeBankStatement(List<List<String>> rows, int headerRow) {
  if (rows.isEmpty || headerRow < 0 || headerRow >= rows.length) return false;
  final header = rows[headerRow].map((cell) => cell.trim()).join(' ');
  final rewritten = header.contains('日期') &&
      header.contains('类型') &&
      header.contains('金额') &&
      header.contains('备注');
  final raw = header.contains('交易日期') &&
      (header.contains('借贷状态') || header.contains('借貸狀態'));
  return rewritten || raw;
}

String? detectBankName(String text) {
  final source = text.toLowerCase();
  if (source.trim().isEmpty) return null;
  final hits = <String>{};
  for (final entry in _bankAliases.entries) {
    if (entry.value.any((alias) => _aliasHit(source, alias))) {
      hits.add(entry.key);
    }
  }
  return hits.length == 1 ? hits.single : null;
}

Account? matchBankAccount(String? bankName, List<Account> accounts) {
  if (bankName == null || bankName.isEmpty) return null;
  final aliases = _bankAliases[bankName] ?? [bankName];
  final matched = accounts.where((account) {
    final haystack =
        '${account.name} ${account.bankName ?? ''}'.toLowerCase();
    return aliases.any((alias) => haystack.contains(alias.toLowerCase())) ||
        haystack.contains(bankName.toLowerCase());
  }).toList();
  return matched.length == 1 ? matched.single : null;
}

double? statementEndingBalance({
  required List<List<String>> rows,
  required int headerRow,
  required bool hasHeader,
}) {
  if (!hasHeader || rows.isEmpty || headerRow < 0 || headerRow >= rows.length) {
    return null;
  }
  final headers = rows[headerRow];
  final balanceIndex = headers.indexWhere((header) {
    final text = header.trim();
    return text.contains('余额') ||
        text.contains('餘額') ||
        text.toLowerCase() == 'balance';
  });
  if (balanceIndex < 0) return null;
  final dateIndex = headers.indexWhere((header) {
    final text = header.trim();
    return text.contains('日期') || text.toLowerCase().contains('date');
  });
  DateTime? latest;
  double? latestBalance;
  var order = 0;
  var latestOrder = -1;
  for (final row in rows.skip(headerRow + 1)) {
    if (balanceIndex >= row.length) continue;
    final balance = _parseAmount(row[balanceIndex]);
    if (balance == null) continue;
    final happenedAt = dateIndex >= 0 && dateIndex < row.length
        ? DateTime.tryParse(row[dateIndex].trim().replaceFirst(' ', 'T'))
        : null;
    final newer = latest == null ||
        (happenedAt != null &&
            (latest.isBefore(happenedAt) ||
                (latest.isAtSameMomentAs(happenedAt) && order > latestOrder))) ||
        (happenedAt == null && latestBalance != null && order > latestOrder);
    if (newer) {
      latest = happenedAt ?? latest;
      latestBalance = balance;
      latestOrder = order;
    }
    order++;
  }
  return latestBalance;
}

String formatImportBatchTime(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(time.month)}-${two(time.day)} ${two(time.hour)}:${two(time.minute)}';
}

bool _aliasHit(String source, String alias) {
  final needle = alias.toLowerCase();
  if (RegExp(r'^[a-z0-9]+$').hasMatch(needle)) {
    return RegExp(
      '(?:^|[^a-z0-9])${RegExp.escape(needle)}(?:[^a-z0-9]|\$)',
    ).hasMatch(source);
  }
  return source.contains(needle);
}

double? _parseAmount(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'[¥￥$,\s]'), '');
  if (cleaned.isEmpty) return null;
  return double.tryParse(cleaned);
}
