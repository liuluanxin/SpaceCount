import 'package:beecount/data/db.dart';
import 'package:beecount/data/repositories/local/local_repository.dart';
import 'package:beecount/services/data_import_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  late BeeDatabase db;
  late LocalRepository repo;
  late DataImportService service;

  setUp(() {
    db = BeeDatabase.forTesting(NativeDatabase.memory());
    repo = LocalRepository(db);
    service = DataImportService();
  });

  tearDown(() async => db.close());

  test('再次导入同一批账单时跳过已存在流水，云端恢复路径仍全部写入', () async {
    await db.customStatement(
        "INSERT INTO ledgers (id, name, currency) VALUES (1, 'L', 'CNY')");

    final batch = ImportData(transactions: [
      ImportTransaction(
        type: 'expense',
        amount: 18.6,
        happenedAt: DateTime(2026, 3, 2, 8, 15, 0),
        note: '早餐',
      ),
      ImportTransaction(
        type: 'income',
        amount: 100,
        happenedAt: DateTime(2026, 3, 2, 18, 0, 0),
        note: '报销',
      ),
    ]);

    final first = await service.importData(
      repo,
      1,
      batch,
      skipExistingDuplicates: true,
    );
    expect(first.inserted, 2);
    expect(first.skippedDuplicates, 0);

    final second = await service.importData(
      repo,
      1,
      batch,
      skipExistingDuplicates: true,
    );
    expect(second.inserted, 0);
    expect(second.skippedDuplicates, 2);
    expect(await repo.getTransactionsByLedger(1), hasLength(2));

    final restored = await service.importData(repo, 1, batch);
    expect(restored.inserted, 2);
    expect(restored.skippedDuplicates, 0);
    expect(await repo.getTransactionsByLedger(1), hasLength(4));
  });
}
