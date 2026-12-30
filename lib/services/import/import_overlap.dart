import '../../data/db.dart';
import '../data_import_service.dart';
import 'import_duplicate.dart';

enum ImportOverlapKind { highConfidence, needsConfirm }

enum ImportOverlapChoice { skipIncoming, keepBoth, replaceExisting }

class ImportOverlapMatch {
  const ImportOverlapMatch({
    required this.incomingIndex,
    required this.incoming,
    required this.existing,
    required this.kind,
    required this.defaultChoice,
  });

  final int incomingIndex;
  final ImportTransaction incoming;
  final List<Transaction> existing;
  final ImportOverlapKind kind;
  final ImportOverlapChoice? defaultChoice;
}

const _paymentMarks = [
  '支付宝',
  '支付寶',
  'alipay',
  '微信',
  'wechat',
  '财付通',
  '財付通',
  '余额宝',
  '餘額寶',
];

bool looksLikePaymentChannel(String text) {
  final value = text.toLowerCase();
  return _paymentMarks.any(value.contains);
}

String overlapBlob({
  String? note,
  String? account,
  String? category,
}) =>
    '${note ?? ''} ${account ?? ''} ${category ?? ''}';

/// 找出银行流水和账本里支付宝、微信记录可能是同一笔的候选。
/// 完全相同的记录应先按原有去重规则排除。
List<ImportOverlapMatch> findImportOverlaps({
  required List<ImportTransaction> incoming,
  required List<Transaction> existing,
  required Map<int, String> accountNames,
}) {
  final existingCounts = existingImportDuplicateCounts(existing);
  final matches = <ImportOverlapMatch>[];
  for (var i = 0; i < incoming.length; i++) {
    final tx = incoming[i];
    final exact = importDuplicateKey(
      type: tx.type,
      amount: tx.amount,
      happenedAt: tx.happenedAt,
      note: tx.note,
      excludeFromStats: tx.excludeFromStats,
    );
    final exactCount = existingCounts[exact] ?? 0;
    if (exactCount > 0) {
      existingCounts[exact] = exactCount - 1;
      continue;
    }

    final candidates = existing.where((row) {
      if (row.type != tx.type) return false;
      if ((row.amount * 100).round() != (tx.amount * 100).round()) return false;
      final left = row.happenedAt.toLocal();
      final right = tx.happenedAt.toLocal();
      return left.year == right.year &&
          left.month == right.month &&
          left.day == right.day;
    }).toList();
    if (candidates.isEmpty) continue;

    final incomingNote = tx.note ?? '';
    final incomingAccount = tx.accountName ?? '';
    final only = candidates.length == 1 ? candidates.single : null;
    final existingAccount =
        only == null ? '' : (accountNames[only.accountId] ?? '');
    final existingNote = only?.note ?? '';

    ImportOverlapKind kind = ImportOverlapKind.needsConfirm;
    ImportOverlapChoice? choice;
    if (only != null &&
        _timesClose(only.happenedAt, tx.happenedAt) &&
        _ledgerLooksLikePayment(existingNote, existingAccount) &&
        _incomingLooksLikeBankDebit(incomingNote, incomingAccount)) {
      // 银行摘要里写「支付宝-商户」时，仍按银行扣款处理。
      kind = ImportOverlapKind.highConfidence;
      choice = ImportOverlapChoice.skipIncoming;
    } else if (only != null &&
        _timesClose(only.happenedAt, tx.happenedAt) &&
        _incomingLooksLikePaymentBill(incomingNote, incomingAccount) &&
        _ledgerLooksLikeBankDebit(existingNote, existingAccount)) {
      kind = ImportOverlapKind.highConfidence;
      choice = ImportOverlapChoice.replaceExisting;
    }

    matches.add(ImportOverlapMatch(
      incomingIndex: i,
      incoming: tx,
      existing: candidates,
      kind: kind,
      defaultChoice: choice,
    ));
  }
  return matches;
}

bool _looksLikeBankAccount(String text) {
  final value = text.toLowerCase();
  return value.contains('银行') ||
      value.contains('銀行') ||
      value.contains('bank');
}

bool _ledgerLooksLikePayment(String note, String account) {
  if (_looksLikeBankAccount(account)) return false;
  return looksLikePaymentChannel('$note $account');
}

bool _incomingLooksLikeBankDebit(String note, String account) {
  if (_looksLikeBankAccount(account)) {
    return looksLikePaymentChannel(note) || looksLikePaymentChannel(account);
  }
  return _looksLikeBankAccount(note) && looksLikePaymentChannel(note);
}

bool _incomingLooksLikePaymentBill(String note, String account) {
  if (_looksLikeBankAccount(account) || _looksLikeBankAccount(note)) {
    return false;
  }
  return looksLikePaymentChannel('$note $account');
}

bool _ledgerLooksLikeBankDebit(String note, String account) {
  return _looksLikeBankAccount(account) && looksLikePaymentChannel(note);
}

/// 两边都有具体时刻时，相差超过 3 小时就不算高把握。只有日期时按同一天判断。
bool _timesClose(DateTime left, DateTime right) {
  final a = left.toLocal();
  final b = right.toLocal();
  final leftDatedOnly = a.hour == 0 && a.minute == 0 && a.second == 0;
  final rightDatedOnly = b.hour == 0 && b.minute == 0 && b.second == 0;
  if (leftDatedOnly || rightDatedOnly) return true;
  return a.difference(b).abs() <= const Duration(hours: 3);
}

({List<ImportTransaction> kept, List<int> deleteExistingIds, int skipped})
    applyImportOverlapChoices({
  required List<ImportTransaction> incoming,
  required List<ImportOverlapMatch> matches,
  required Map<int, ImportOverlapChoice> choices,
}) {
  final skip = <int>{};
  final deleteIds = <int>{};
  var skipped = 0;
  for (final match in matches) {
    final choice = choices[match.incomingIndex] ?? match.defaultChoice;
    if (choice == null || choice == ImportOverlapChoice.keepBoth) continue;
    if (choice == ImportOverlapChoice.skipIncoming) {
      skip.add(match.incomingIndex);
      skipped++;
    } else if (choice == ImportOverlapChoice.replaceExisting) {
      for (final row in match.existing) {
        deleteIds.add(row.id);
      }
      skipped += match.existing.length;
    }
  }
  return (
    kept: [
      for (var i = 0; i < incoming.length; i++)
        if (!skip.contains(i)) incoming[i],
    ],
    deleteExistingIds: deleteIds.toList(),
    skipped: skipped,
  );
}
