import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/core/prompt_builder.dart';
import '../../ai/providers/ai_provider_config.dart';
import '../../ai/providers/ai_provider_manager.dart';
import '../../providers.dart';
import '../../providers/ai_chat_providers.dart';
import '../../utils/app_localizations_resolver.dart';
import '../billing/post_processor.dart';
import '../data/tag_seed_service.dart';
import '../system/logger_service.dart';
import 'float_bill_duplicate.dart';

enum FloatBillCaptureStatus {
  saved,
  skipped,
  empty,
  noLedger,
  aiMissing,
  failed,
}

class FloatBillCaptureOutcome {
  const FloatBillCaptureOutcome({
    required this.status,
    this.savedCount = 0,
    this.skippedCount = 0,
  });

  final FloatBillCaptureStatus status;
  final int savedCount;
  final int skippedCount;
}

/// 识别当前屏幕截图，并把可见账单写入当前账本。
class FloatBillCaptureService {
  FloatBillCaptureService(this._container);

  final ProviderContainer _container;
  bool _busy = false;

  Future<FloatBillCaptureOutcome> capture(String imagePath) async {
    if (_busy) {
      return const FloatBillCaptureOutcome(status: FloatBillCaptureStatus.failed);
    }
    _busy = true;
    try {
      final file = File(imagePath);
      if (!await file.exists() || await file.length() == 0) {
        return const FloatBillCaptureOutcome(
            status: FloatBillCaptureStatus.failed);
      }
      if (!await AIProviderManager.isCapabilityConfigured(
          AICapabilityType.vision)) {
        return const FloatBillCaptureOutcome(
            status: FloatBillCaptureStatus.aiMissing);
      }
      final ledgerId = await _resolveLedgerId();
      if (ledgerId == null) {
        return const FloatBillCaptureOutcome(
            status: FloatBillCaptureStatus.noLedger);
      }

      final bookkeeper = _container.read(aiBookkeeperProvider);
      final bills = await bookkeeper.extractImageBills(
        image: file,
        ledgerId: ledgerId,
        billGuard: PromptBuilder.billGuardForVisiblePage,
      );
      if (bills.isEmpty) {
        return const FloatBillCaptureOutcome(
            status: FloatBillCaptureStatus.empty);
      }

      final repo = _container.read(repositoryProvider);
      final existing = await repo.getTransactionsByLedger(ledgerId);
      final filtered = skipExistingFloatBills(bills, existing);
      if (filtered.kept.isEmpty) {
        return FloatBillCaptureOutcome(
          status: FloatBillCaptureStatus.skipped,
          skippedCount: filtered.skipped,
        );
      }

      final result = await bookkeeper.persistBills(
        bills: filtered.kept,
        ledgerId: ledgerId,
        billingTypes: const [
          TagSeedService.billingTypeImage,
          TagSeedService.billingTypeAi,
        ],
        l10n: resolveAppLocalizations(null),
      );
      if (!result.success) {
        return const FloatBillCaptureOutcome(
            status: FloatBillCaptureStatus.failed);
      }
      _container.read(statsRefreshProvider.notifier).state++;
      await PostProcessor.runC(_container, ledgerId: ledgerId, tags: true);
      return FloatBillCaptureOutcome(
        status: FloatBillCaptureStatus.saved,
        savedCount: result.savedCount,
        skippedCount: filtered.skipped,
      );
    } catch (error, stack) {
      logger.error('FloatBill', '识别当前页失败', error, stack);
      return const FloatBillCaptureOutcome(status: FloatBillCaptureStatus.failed);
    } finally {
      _busy = false;
    }
  }

  Future<int?> _resolveLedgerId() async {
    try {
      final ledgerId = _container.read(currentLedgerIdProvider);
      return ledgerId;
    } catch (_) {}
    final repo = _container.read(repositoryProvider);
    final ledgers = await repo.getAllLedgers();
    if (ledgers.isEmpty) return null;
    return ledgers.first.id;
  }
}
