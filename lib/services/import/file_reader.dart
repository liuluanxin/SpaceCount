import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:gbk_codec/gbk_codec.dart';

/// 文件读取进度回调
typedef ProgressCallback = void Function(double progress);

/// 导入文件无法安全读取时的原因。
enum ImportFileProblem {
  tooLarge,
  archive,
  pdfPassword,
  pdfNoText,
  pdfUnrecognized,
}

/// 导入文件读取失败。界面据此显示可理解的提示，而不是让进程退出。
class ImportFileException implements Exception {
  const ImportFileException(this.problem);

  final ImportFileProblem problem;

  @override
  String toString() => 'ImportFileException($problem)';
}

/// 文件读取服务
class FileReaderService {
  /// 单次导入允许读入的最大字节数。超过后提示拆分，避免整文件解码时内存耗尽。
  static const int maxImportMegabytes = 32;
  static const int maxImportBytes = maxImportMegabytes * 1024 * 1024;

  /// 读取文件内容为文本
  ///
  /// 支持:
  /// - CSV 文件 (自动检测编码: UTF-8, GBK, UTF-16)
  /// - XLSX 文件 (需要提供 xlsxConverter)
  ///
  /// [file] 要读取的文件
  /// [onProgress] 进度回调 (0.0 - 1.0)
  /// [xlsxConverter] XLSX 转 CSV 的转换器函数
  static Future<String> readFile(
    PlatformFile file, {
    ProgressCallback? onProgress,
    String Function(Uint8List)? xlsxConverter,
    Future<String> Function(Uint8List)? pdfConverter,
  }) async {
    // 检查文件扩展名
    final fileName = file.name.toLowerCase();
    final isXlsx = fileName.endsWith('.xlsx');
    final isPdf = fileName.endsWith('.pdf');

    final bytes = await _loadBytes(file, onProgress: onProgress);
    if (bytes.isEmpty) return '';

    if (!isXlsx && !isPdf && _looksLikeZip(bytes)) {
      throw const ImportFileException(ImportFileProblem.archive);
    }

    // 转换为文本
    if (isXlsx) {
      if (xlsxConverter == null) {
        throw ArgumentError('xlsxConverter is required for XLSX files');
      }
      return xlsxConverter(bytes);
    }
    if (isPdf) {
      if (pdfConverter == null) {
        throw ArgumentError('pdfConverter is required for PDF files');
      }
      return pdfConverter(bytes);
    }
    return Isolate.run(() => decodeBytes(bytes));
  }

  static Future<Uint8List> _loadBytes(
    PlatformFile file, {
    ProgressCallback? onProgress,
  }) async {
    final path = file.path;
    if (path != null && path.isNotEmpty) {
      final fromPath = await _readFileWithProgress(
        path,
        onProgress: onProgress,
      );
      if (fromPath.isNotEmpty) return fromPath;
    }

    final data = file.bytes;
    if (data == null || data.isEmpty) return Uint8List(0);
    if (data.length > maxImportBytes) {
      throw const ImportFileException(ImportFileProblem.tooLarge);
    }
    onProgress?.call(1);
    return data;
  }

  /// 按块读入紧凑字节数组，避免把每个字节装进普通整数列表。
  static Future<Uint8List> _readFileWithProgress(
    String filePath, {
    ProgressCallback? onProgress,
  }) async {
    final file = File(filePath);
    final exists = await file.exists();
    if (!exists) return Uint8List(0);

    final length = await file.length();
    if (length > maxImportBytes) {
      throw const ImportFileException(ImportFileProblem.tooLarge);
    }
    if (length == 0) return Uint8List(0);

    const int chunkSize = 256 * 1024; // 256KB
    final out = Uint8List(length);
    final raf = await file.open();

    try {
      var offset = 0;
      while (offset < length) {
        final toRead =
            (length - offset) < chunkSize ? (length - offset) : chunkSize;
        final chunk = await raf.read(toRead);
        if (chunk.isEmpty) break;

        out.setRange(offset, offset + chunk.length, chunk);
        offset += chunk.length;

        if (onProgress != null) {
          onProgress(offset / length);
        }

        await Future<void>.delayed(Duration.zero);
      }
      if (offset == length) return out;
      return Uint8List.sublistView(out, 0, offset);
    } finally {
      await raf.close();
    }
  }

  static bool _looksLikeZip(Uint8List bytes) {
    if (bytes.length < 4) return false;
    if (bytes[0] != 0x50 || bytes[1] != 0x4b) return false;
    final third = bytes[2];
    return third == 0x03 || third == 0x05 || third == 0x07;
  }

  /// 解码字节为文本，自动识别编码
  ///
  /// 支持的编码:
  /// - UTF-16 (LE/BE with BOM)
  /// - UTF-8 (with/without BOM)
  /// - GBK (中文)
  /// - Latin1 (兜底)
  static String decodeBytes(List<int> bytes) {
    if (bytes.length >= 2) {
      // UTF-16 LE BOM FF FE
      if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
        try {
          final codeUnits = <int>[];
          for (int i = 2; i + 1 < bytes.length; i += 2) {
            codeUnits.add(bytes[i] | (bytes[i + 1] << 8));
          }
          return String.fromCharCodes(codeUnits);
        } catch (_) {}
      }
      // UTF-16 BE BOM FE FF
      if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
        try {
          final codeUnits = <int>[];
          for (int i = 2; i + 1 < bytes.length; i += 2) {
            codeUnits.add((bytes[i] << 8) | bytes[i + 1]);
          }
          return String.fromCharCodes(codeUnits);
        } catch (_) {}
      }
    }

    // UTF-8 BOM
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }

    // 尝试 UTF-8 解码
    try {
      final utfText = utf8.decode(bytes, allowMalformed: false);
      // 检测是否有乱码字符 (Unicode replacement character U+FFFD)
      if (!utfText.contains('\uFFFD')) {
        return utfText;
      }
    } catch (_) {
      // UTF-8 解码失败，继续尝试 GBK
    }

    // 尝试 GBK 解码（支付宝旧版本 Windows 导出常用）
    try {
      final gbkText = gbk_bytes.decode(bytes);
      // 简单检测：如果包含常见中文字符，认为GBK解码成功
      if (_containsChineseCharacters(gbkText)) {
        return gbkText;
      }
    } catch (_) {
      // GBK 解码失败
    }

    // 兜底：使用 allowMalformed 的 UTF-8
    try {
      return utf8.decode(bytes, allowMalformed: true);
    } catch (_) {
      // 最后的兜底 latin1
      return latin1.decode(bytes);
    }
  }

  /// 检测文本中是否包含中文字符
  static bool _containsChineseCharacters(String text) {
    // 检查常见汉字范围 (基本汉字: U+4E00-U+9FFF)
    final chineseRegex = RegExp(r'[\u4E00-\u9FFF]');
    return chineseRegex.hasMatch(text);
  }
}
