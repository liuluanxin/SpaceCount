import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../l10n/app_localizations.dart';
import 'package:beecount_ui/beecount_ui.dart';
import '../../../../utils/xlsx_reader.dart';
import '../../../../services/import/file_reader.dart';
import '../../../../services/import/pdf_bill_reader.dart';
import '../../import_confirm_page.dart';
import 'import_source.dart';
import '../../../shared/scaffold/widgets/page_scaffold.dart';
import 'package:beecount_business_ui/transaction_import.dart';

class ImportControls extends ConsumerStatefulWidget {
  const ImportControls({super.key});

  @override
  ConsumerState<ImportControls> createState() => _ImportControlsState();
}

class _ImportControlsState extends ConsumerState<ImportControls> {
  final _controller = TextEditingController();
  final bool _hasHeader = true;
  PlatformFile? _picked;
  bool _reading = false;
  double? _readProgress; // 0~1
  bool _cancelRead = false;
  BillSourceType _billType = BillSourceType.generic; // 默认通用CSV
  String _pdfPreamble = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return V4PageScaffold(
        body: Column(children: [
      BeePageHeader(title: l.importTitle, leading: const BackButton()),
      Expanded(
          child: Stack(children: [
        BeePageBody(children: [
          BeeImportSteps(labels: [
            l.importChooseFile,
            l.importConfirmMapping,
            l.importCategoryMapping
          ], current: 0),
          BeeImportSection(
              description: l.importSelectCsvFile,
              child: BeeImportSourcePicker<BillSourceType>(
                  label: l.importBillType,
                  value: _billType,
                  options: [
                    BeeImportOption(
                        BillSourceType.generic, l.importBillTypeGeneric),
                    BeeImportOption(
                        BillSourceType.alipay, l.importBillTypeAlipay),
                    BeeImportOption(
                        BillSourceType.wechat, l.importBillTypeWechat),
                  ],
                  onChanged: _reading
                      ? null
                      : (value) => setState(() => _billType = value))),
          BeeImportSection(
              child: BeeImportFileChoice(
                  fileName: _picked?.name ?? l.importNoFileSelected,
                  chooseLabel: l.importChooseFile,
                  description: 'CSV · TSV · TXT · XLSX · PDF',
                  onChoose: _reading ? null : _pickFile)),
          if (_picked == null)
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(l.importHint,
                    style: TextStyle(
                        fontSize: 12,
                        height: 1.6,
                        color: Theme.of(context).hintColor))),
        ]),
        if (_reading)
          Positioned.fill(
              child: ColoredBox(
                  color: Colors.black.withValues(alpha: .4),
                  child: Center(
                      child: SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 340),
                              child: BeeSurface(
                                  child: BeeImportStatusPanel(
                                      title: (_picked?.name.toLowerCase().endsWith('.pdf') ?? false)
                                          ? l.importPdfReading
                                          : l.importReading,
                                      message: _readProgress == null
                                          ? l.importPreparing
                                          : '${((_readProgress ?? 0) * 100).clamp(0, 100).toStringAsFixed(0)}%',
                                      progress: _readProgress,
                                      actions: [
                                    BeeButton(
                                        label: l.commonCancel,
                                        kind: BeeButtonKind.quiet,
                                        onPressed: () =>
                                            setState(() => _cancelRead = true))
                                  ]))))))),
      ])),
    ]));
  }

  Future<void> _onImport() async {
    String csvText = _controller.text.trim();
    if (_picked != null) {
      csvText = await _readFileStreaming(_picked!);
      if (!mounted) return;
    } else {
      _pdfPreamble = '';
    }
    if (csvText.isEmpty) return; // 可能读取被取消
    if (!mounted) return;
    // 跳转到确认映射页，批量导入在新页面执行
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ImportConfirmPage(
          csvText: csvText,
          hasHeader: _hasHeader,
          billType: _billType,
          fileName: _picked?.name,
          pdfPreamble: _pdfPreamble,
        ),
      ),
    );
    if (!mounted) return;
  }

  Future<void> _pickFile() async {
    try {
      // 先清掉上一次缓存，并等清理结束，避免刚选中的文件被异步删掉。
      try {
        await FilePicker.platform.clearTemporaryFiles();
      } catch (_) {}
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv', 'tsv', 'txt', 'xlsx', 'pdf'],
        allowMultiple: false,
        // 手机端走缓存路径读取。withData 会再把整文件读进内存，选完文件后容易在“读取文件中”被系统杀掉。
        withData: kIsWeb,
      );
      if (!context.mounted) return;
      if (res != null && res.files.isNotEmpty) {
        setState(() => _picked = res.files.first);
        // 选中即进入确认页
        await _onImport();
        if (!context.mounted) return;
      }
    } catch (e) {
      if (!mounted) return;
      showBeeToast(context,
          AppLocalizations.of(context).importFileOpenError(e.toString()),
          tone: BeeTone.error);
    }
  }

  // 流式读取文件并显示进度（State 内部方法，可使用 setState）
  Future<String> _readFileStreaming(PlatformFile picked) async {
    if (!mounted) return '';

    setState(() {
      _reading = true;
      _readProgress = 0;
      _cancelRead = false;
    });

    String? pdfPassword;
    try {
      while (true) {
        try {
          final text = await FileReaderService.readFile(
            picked,
            onProgress: (progress) {
              if (_cancelRead) return;
              if (mounted) {
                setState(() {
                  _readProgress = progress;
                });
              }
            },
            xlsxConverter: (bytes) {
              try {
                return XlsxReader.convertXlsxToCSV(bytes);
              } catch (e) {
                if (mounted) {
                  showBeeToast(context, _readErrorText(e), tone: BeeTone.error);
                }
                return '';
              }
            },
            pdfConverter: (bytes) async {
              final extracted = await PdfBillReader.extractBill(bytes,
                  password: pdfPassword);
              _pdfPreamble = extracted.preamble;
              return extracted.csv;
            },
          );
          if (mounted) {
            setState(() {
              _reading = false;
              _readProgress = null;
            });
          }
          return text;
        } on ImportFileException catch (error) {
          if (error.problem != ImportFileProblem.pdfPassword || !mounted) {
            rethrow;
          }
          final entered = await _askPdfPassword(wrong: pdfPassword != null);
          if (entered == null) {
            if (mounted) {
              setState(() {
                _reading = false;
                _readProgress = null;
              });
            }
            return '';
          }
          pdfPassword = entered;
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _reading = false;
          _readProgress = null;
        });
        showBeeToast(context, _readErrorText(e), tone: BeeTone.error);
      }
      return '';
    }
  }

  Future<String?> _askPdfPassword({required bool wrong}) async {
    final l = AppLocalizations.of(context);
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => BeeDialog(
        showClose: false,
        title: Text(l.importPdfPasswordTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.importPdfPasswordHint),
            if (wrong) ...[
              const SizedBox(height: 8),
              Text(l.importPdfPasswordWrong),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              obscureText: true,
              decoration: InputDecoration(hintText: l.importPdfPasswordTitle),
            ),
          ],
        ),
        actions: [
          BeeButton(
            label: l.commonCancel,
            kind: BeeButtonKind.secondary,
            onPressed: () => Navigator.pop(ctx),
          ),
          BeeButton(
            label: l.importPdfPasswordContinue,
            onPressed: () => Navigator.pop(ctx, controller.text),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  String _readErrorText(Object error) {
    final l = AppLocalizations.of(context);
    if (error is ImportFileException) {
      switch (error.problem) {
        case ImportFileProblem.tooLarge:
          return l.importFileTooLarge(FileReaderService.maxImportMegabytes);
        case ImportFileProblem.archive:
          return l.importFileIsArchive;
        case ImportFileProblem.pdfPassword:
          return l.importPdfPasswordWrong;
        case ImportFileProblem.pdfNoText:
          return l.importPdfNoText;
        case ImportFileProblem.pdfUnrecognized:
          return l.importPdfUnrecognized;
      }
    }
    return l.importFileReadError(error.toString());
  }
}

// 预览组件已移除
