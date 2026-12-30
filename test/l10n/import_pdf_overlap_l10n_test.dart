import 'package:beecount/l10n/app_localizations_en.dart';
import 'package:beecount/l10n/app_localizations_zh.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PDF 导入和重叠核对文案覆盖简中、繁中和英文', () {
    final zh = AppLocalizationsZh();
    final tw = AppLocalizationsZhTw();
    final en = AppLocalizationsEn();

    expect(zh.importPdfReading, '正在识别 PDF…');
    expect(tw.importPdfReading, '正在識別 PDF…');
    expect(en.importPdfReading, 'Reading PDF…');
    expect(zh.importOverlapTitle, '核对重叠');
    expect(tw.importOverlapTitle, '核對重疊');
    expect(en.importOverlapTitle, 'Review overlaps');
    expect(zh.importSelectCsvFile, contains('PDF'));
    expect(tw.importSelectCsvFile, contains('PDF'));
    expect(en.importSelectCsvFile, contains('PDF'));
    expect(zh.importSkippedOverlaps(2), contains('2'));
    expect(tw.importSkippedOverlaps(2), contains('2'));
    expect(en.importSkippedOverlaps(2), contains('2'));
  });
}
