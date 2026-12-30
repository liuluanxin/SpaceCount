import 'package:beecount/data/db.dart';
import 'package:beecount/data/repositories/local/local_repository.dart';
import 'package:beecount/services/data_import_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('银行流水导入后只把对上的账户改成最后余额，其他账户不动', () async {
    SharedPreferences.setMockInitialValues({});
    final db = BeeDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = LocalRepository(db);
    await db.customStatement(
        "INSERT INTO ledgers(id,name,currency) VALUES(1,'生活','CNY')");
    final bank = await repo.createAccount(
        ledgerId: 1, name: '工商银行', type: 'bank', initialBalance: 100);
    final alipay = await repo.createAccount(
        ledgerId: 1, name: '余额宝', initialBalance: 120);
    final cash =
        await repo.createAccount(ledgerId: 1, name: '现金', initialBalance: 72);
    await repo.addTransaction(
        ledgerId: 1,
        type: 'expense',
        amount: 28,
        accountId: cash,
        happenedAt: DateTime(2026, 12, 16, 12, 20),
        note: '手动午饭');
    final batch = await repo.createImportBatch(
        ledgerId: 1,
        source: 'bank',
        fileName: '银行流水.pdf',
        importedAt: DateTime(2026, 12, 30, 18, 31),
        accountId: bank);
    await dataImportService.importData(
      repo,
      1,
      ImportData(accounts: const [
        ImportAccount(name: '工商银行', type: 'bank'),
      ], transactions: [
        ImportTransaction(
          type: 'expense',
          amount: 23.6,
          happenedAt: DateTime(2026, 1, 1, 11, 34),
          note: '示例超市',
          accountName: '工商银行',
          categoryName: '网上支付',
          categoryKind: 'expense',
        ),
      ]),
      importBatchId: batch,
    );
    await repo.setAccountBalance(
      ledgerId: 1,
      accountId: bank,
      targetBalance: 972.65,
      createBalanceAdjustment: false,
    );

    expect(await repo.getAccountBalance(bank), 972.65);
    expect(await repo.getAccountBalance(alipay), 120);
    expect(await repo.getAccountBalance(cash), 44);
    final imported = (await repo.getTransactionsByLedger(1))
        .singleWhere((tx) => tx.note == '示例超市');
    expect(imported.importBatchId, batch);
    final manual = (await repo.getTransactionsByLedger(1))
        .singleWhere((tx) => tx.note == '手动午饭');
    expect(manual.importBatchId, isNull);
    expect(await repo.listImportBatches(1), hasLength(1));
  });
}
