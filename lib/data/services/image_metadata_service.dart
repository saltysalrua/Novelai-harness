import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/bounded_decompression.dart';
import 'package:novelai_harness/data/services/export_image_decoder.dart';
import 'package:novelai_harness/data/services/png_isolate_codec.dart';
import 'package:pasteboard/pasteboard.dart';

part 'image_metadata_png_codec.dart';

/// 图像元数据提取、剔除与水印合成服务
class ImageMetadataService {
  static const String _magicStealth = 'stealth_pngcomp';
  static const int _maxStealthDecodePixels = 0x1000000;
  static const int _maxStealthMetadataBytes = 4 * 1024 * 1024;

  /// 从系统剪贴板读取图片字节 (优先读取文件路径以保留完整 PNG Chunks 与隐写元数据，其次读取纯位图)
  static Future<(Uint8List?, String?)> readClipboardImageAsync() async {
    try {
      // 1. 优先检查文件路径 (保留 100% 原始 PNG 文本块与 Alpha LSB 元数据)
      final files = await Pasteboard.files();
      if (files.isNotEmpty) {
        final filePath = files.first;
        final file = File(filePath);
        if (await file.exists()) {
          final ext = filePath.toLowerCase();
          if (ext.endsWith('.png') ||
              ext.endsWith('.jpg') ||
              ext.endsWith('.jpeg') ||
              ext.endsWith('.webp')) {
            final bytes = await file.readAsBytes();
            if (bytes.isNotEmpty) {
              final fileName = filePath.split(Platform.pathSeparator).last;
              return (bytes, fileName);
            }
          }
        }
      }

      // 2. 其次读取剪贴板纯位图数据
      final imgBytes = await Pasteboard.image;
      if (imgBytes != null && imgBytes.isNotEmpty) {
        return (imgBytes, '剪贴板图片.png');
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'ImageMetadataService',
        operation: 'readClipboardImageAsync',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return (null, null);
  }

  /// 检查是否为有效的 PNG 文件头
  static bool isPngHeader(Uint8List bytes) => PngIsolateCodec.isPng(bytes);

  // ==================== 1. 元数据提取 ====================

  /// 从图像字节中解析元数据 (PNG Chunks + Alpha LSB Stealth)
  static Future<ImageMetadataResult?> parseMetadataAsync(
    Uint8List bytes,
  ) async {
    return runIsolated(_parseMetadataIsolate, IsolateBytes(bytes));
  }

  /// 同步从图像字节中解析元数据
  static ImageMetadataResult? parseMetadata(Uint8List bytes) {
    if (!isPngHeader(bytes)) {
      // 尝试使用通用图片解码读取文本标签
      return _tryParseNonPng(bytes);
    }

    final textData = extractPngTextData(bytes);

    // 1. 优先尝试解析 PNG 文本块中的元数据
    final fromText = _decodeFromTextData(textData);
    if (fromText != null && fromText.hasData) {
      return fromText;
    }

    // 2. 尝试从 NovelAI stealth_pngcomp (Alpha 通道 LSB 隐写数据) 中提取
    final stealthText = extractStealthMetadataText(bytes);
    if (stealthText != null && stealthText.isNotEmpty) {
      final fromStealth = _decodeFromSingleJson(stealthText);
      if (fromStealth != null && fromStealth.hasData) {
        return fromStealth;
      }
    }

    return null;
  }

  static ImageMetadataResult? _tryParseNonPng(Uint8List bytes) {
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded != null && decoded.textData != null) {
        return _decodeFromTextData(decoded.textData!);
      }
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'ImageMetadataService',
        operation: 'parseNonPngMetadata',
        error: e,
        stackTrace: st,
      );
    }
    return null;
  }

  /// 提取 PNG 文本块数据，同时支持 Latin-1 tEXt、UTF-8 iTXt 与 zTXt
  static Map<String, String> extractPngTextData(Uint8List bytes) {
    if (!isPngHeader(bytes)) return const {};
    final chunks = PngIsolateCodec.chunks(bytes);
    final result = <String, String>{};

    for (final chunk in chunks) {
      final entry = switch (chunk.type) {
        'tEXt' => _ImageMetadataPngCodec._decodeTextChunk(chunk.data),
        'iTXt' => _ImageMetadataPngCodec._decodeInternationalTextChunk(
          chunk.data,
        ),
        'zTXt' => _ImageMetadataPngCodec._decodeCompressedTextChunk(chunk.data),
        _ => null,
      };
      if (entry != null) {
        result[entry.$1] = entry.$2;
      }
    }
    return result;
  }

  /// 从 NovelAI stealth_pngcomp alpha LSB 数据中提取元数据 JSON
  static String? extractStealthMetadataText(Uint8List imageBytes) {
    try {
      final image = img.decodeImage(imageBytes);
      if (image == null ||
          image.width * image.height > _maxStealthDecodePixels) {
        return null;
      }

      final magicBytes = utf8.encode(_magicStealth);
      final headerBytes = _readAlphaLsbBytes(image, magicBytes.length + 4);
      if (headerBytes == null || headerBytes.length < magicBytes.length + 4) {
        return null;
      }

      for (var i = 0; i < magicBytes.length; i++) {
        if (headerBytes[i] != magicBytes[i]) {
          return null;
        }
      }

      final lengthData = ByteData.sublistView(
        Uint8List.fromList(headerBytes.sublist(magicBytes.length)),
      );
      final bitLength = lengthData.getInt32(0);
      if (bitLength <= 0 || bitLength > image.width * image.height) return null;

      final byteLength = (bitLength + 7) ~/ 8;
      final payload = _readAlphaLsbBytes(
        image,
        byteLength,
        bitOffset: (magicBytes.length + 4) * 8,
      );
      if (payload == null) return null;

      final decoded = BoundedDecompression.gunzip(
        payload,
        maxBytes: _maxStealthMetadataBytes,
      );
      return utf8.decode(decoded);
    } catch (_) {
      return null;
    }
  }

  static List<int>? _readAlphaLsbBytes(
    img.Image image,
    int byteCount, {
    int bitOffset = 0,
  }) {
    final totalBits = byteCount * 8;
    final capacityBits = image.width * image.height;
    if (bitOffset < 0 || bitOffset + totalBits > capacityBits) {
      return null;
    }

    final output = List<int>.filled(byteCount, 0);
    for (var bitIndex = 0; bitIndex < totalBits; bitIndex++) {
      final absoluteBit = bitOffset + bitIndex;
      final x = absoluteBit ~/ image.height;
      final y = absoluteBit % image.height;
      if (x >= image.width) return null;

      final bit = image.getPixel(x, y).a.toInt() & 1;
      output[bitIndex ~/ 8] |= bit << (7 - (bitIndex % 8));
    }
    return output;
  }

  // ==================== 2. 元数据格式解码器 ====================

  static ImageMetadataResult? _decodeFromTextData(
    Map<String, String> textData,
  ) {
    // 1. NovelAI parser
    final naiResult = _parseNovelAi(textData);
    if (naiResult != null) return naiResult;

    // 2. WebUI / A1111 parser
    final webUiResult = _parseWebUi(textData);
    if (webUiResult != null) return webUiResult;

    // 3. ComfyUI parser
    final comfyResult = _parseComfyUi(textData);
    if (comfyResult != null) return comfyResult;

    // 4. InvokeAI parser
    final invokeResult = _parseInvokeAi(textData);
    if (invokeResult != null) return invokeResult;

    // 5. Generic JSON
    for (final entry in textData.entries) {
      if (entry.value.trim().startsWith('{')) {
        final parsed = _decodeFromSingleJson(entry.value);
        if (parsed != null) return parsed;
      }
    }

    return null;
  }

  static ImageMetadataResult? _parseNovelAi(Map<String, String> textData) {
    final fieldsToTry = [
      'Comment',
      'parameters',
      'nai',
      'novelai',
      'Description',
    ];
    for (final field in fieldsToTry) {
      final text = textData[field];
      if (text == null || text.isEmpty) continue;
      final parsed = _decodeFromSingleJson(
        text,
        softwareFallback: textData['Software'] ?? 'NovelAI',
        sourceFallback: textData['Source'],
      );
      if (parsed != null && parsed.hasData) return parsed;
    }

    // 处理纯文本 Description / prompt 场景 (非 JSON 格式的导出)
    if (textData.containsKey('Software') ||
        textData.containsKey('Source') ||
        textData.containsKey('Title') ||
        textData.containsKey('Description')) {
      final prompt = textData['Description'] ?? textData['prompt'] ?? '';
      if (prompt.isNotEmpty) {
        return ImageMetadataResult(
          prompt: prompt,
          software: textData['Software'] ?? 'NovelAI',
          source: textData['Source'],
          model: textData['Source'],
          rawJson: jsonEncode(textData),
        );
      }
    }

    return null;
  }

  static ImageMetadataResult? _decodeFromSingleJson(
    String text, {
    String softwareFallback = 'NovelAI',
    String? sourceFallback,
  }) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);

      // 处理嵌套 Comment 字段
      if (map.containsKey('Comment') && map['Comment'] is String) {
        final nested = _decodeFromSingleJson(
          map['Comment'] as String,
          softwareFallback: map['Software'] as String? ?? softwareFallback,
          sourceFallback: map['Source'] as String? ?? sourceFallback,
        );
        if (nested != null) return nested;
      }

      var prompt = map['prompt'] as String? ?? '';
      var negativePrompt =
          map['uc'] as String? ?? map['negative_prompt'] as String? ?? '';
      final seed =
          (map['seed'] as num?)?.toInt() ??
          (map['noise_seed'] as num?)?.toInt();
      final sampler = map['sampler'] as String?;
      final steps = (map['steps'] as num?)?.toInt();
      final scale =
          (map['scale'] as num?)?.toDouble() ??
          (map['cfg_scale'] as num?)?.toDouble();
      final cfgRescale = (map['cfg_rescale'] as num?)?.toDouble();
      final width = (map['width'] as num?)?.toInt();
      final height = (map['height'] as num?)?.toInt();
      final noiseSchedule = map['noise_schedule'] as String?;

      // ---- 结构化预设提示解析 (本程序字段 + 官方 V5 数字提示双兼容) ----
      // tag_hint_qt: 0=关 1=Standard 3=Light；tag_hint_uc_preset: 0=None
      // 2=Heavy 3=Light 4=Human Focus 5=Furry Focus (官网新数字提示)
      final tagHintQt = (map['tag_hint_qt'] as num?)?.toInt();
      final tagHintUc = (map['tag_hint_uc_preset'] as num?)?.toInt();
      final qualityToggle =
          (map['qualityToggle'] as bool?) ??
          (map['quality_toggle'] as bool?) ??
          (tagHintQt != null ? tagHintQt != 0 : null);
      final qualityPreset =
          map['qualityPreset'] as String? ??
          switch (tagHintQt) {
            1 => 'Standard',
            3 => 'Light',
            _ => null,
          };
      // 旧版官方 uc_preset 是请求 int 字段 (0=Heavy 1=Light 2=Human Focus
      // 3=None 7=Furry Focus)，与 tag_hint 数字提示是两套编码，优先新提示
      final ucPreset =
          map['ucPreset'] as String? ??
          switch (tagHintUc) {
            0 => 'None',
            2 => 'Heavy',
            3 => 'Light',
            4 => 'Human Focus',
            5 => 'Furry Focus',
            _ => switch ((map['uc_preset'] as num?)?.toInt()) {
              0 => 'Heavy',
              1 => 'Light',
              2 => 'Human Focus',
              3 => 'None',
              7 => 'Furry Focus',
              _ => null,
            },
          };
      final transparentBg =
          map['tag_hint_transparent_background'] as bool? ??
          map['transparent_background'] as bool?;

      // 解析多角色提示词 (本程序 characterPrompts / 官方 v4_prompt 正负向 char_captions)
      final characterPrompts = <String>[];
      final characterNegativePrompts = <String>[];
      if (map['characterPrompts'] case final List<Object?> rawCharPrompts) {
        for (final item in rawCharPrompts) {
          if (item case final Map<Object?, Object?> charMap) {
            final p = charMap['prompt'] as String? ?? '';
            final uc = charMap['uc'] as String? ?? '';
            if (p.isNotEmpty) characterPrompts.add(p);
            if (uc.isNotEmpty) characterNegativePrompts.add(uc);
          }
        }
      } else if (map['v4_prompt'] case final Map<Object?, Object?> v4) {
        if (v4['caption'] case final Map<Object?, Object?> caption) {
          if (caption['char_captions'] case final List<Object?> charCaptions) {
            for (final item in charCaptions) {
              if (item case final Map<Object?, Object?> capMap) {
                final p = capMap['char_caption'] as String? ?? '';
                if (p.isNotEmpty) characterPrompts.add(p);
              }
            }
          }
        }
        if (map['v4_negative_prompt'] case final Map<Object?, Object?> v4Neg) {
          if (v4Neg['caption'] case final Map<Object?, Object?> negCaption) {
            if (negCaption['char_captions']
                case final List<Object?> negCaptions) {
              for (final item in negCaptions) {
                if (item case final Map<Object?, Object?> capMap) {
                  final uc = capMap['char_caption'] as String? ?? '';
                  if (uc.isNotEmpty) characterNegativePrompts.add(uc);
                }
              }
            }
          }
        }
      }

      // 模型来源解析
      final source =
          sourceFallback ??
          map['Source'] as String? ??
          map['source'] as String?;
      String? model = map['model'] as String?;
      if (model == null || model.isEmpty) {
        if (source != null && source.isNotEmpty) {
          final sLower = source.toLowerCase();
          if (sLower.contains('v5') || sLower.contains('5')) {
            model = 'nai-diffusion-5-full';
          } else if (sLower.contains('v4.5') ||
              sLower.contains('4.5') ||
              sLower.contains('4-5')) {
            model = 'nai-diffusion-4.5-full';
          } else if (sLower.contains('v4') || sLower.contains('4')) {
            model = 'nai-diffusion-4-full';
          } else if (sLower.contains('furry')) {
            model = 'nai-diffusion-furry-3';
          } else if (sLower.contains('v3') || sLower.contains('3')) {
            model = 'nai-diffusion-3';
          } else {
            model = source;
          }
        }
      }

      // ---- 反向剥离质量词 / UC 预设 / nsfw 前置，还原基础提示词 ----
      // Comment 携带的是完整生效文本 (本程序与官网一致)，一键填入前必须
      // 还原为工作台的基础文本，否则会与质量词开关叠加重复。
      final naiModel = model != null ? NaiModel.fromId(model) : null;
      if (naiModel != null) {
        // 官网 V5 Auto Text：先剥离自动注入的 teXt: 段 (内容与引号提取一致才剥)，
        // 再剥质量词后缀；顺序与官网注入顺序 (质量词 → teXt:) 相反。
        // stripGeneratedBlock 自带 teXt: 标记校验，无标记时原样返回。
        prompt = NovelAiAutoText.stripGeneratedBlock(
          prompt,
          characters: [
            for (final p in characterPrompts)
              (prompt: p, centerX: 0.5, centerY: 0.5),
          ],
        );
        if (qualityToggle == true && qualityPreset != null) {
          final qualityTags = NovelAiQualityTagsHelper.getQualityTags(
            naiModel,
            qualityPreset,
          );
          prompt = NovelAiPromptText.stripTrailingTagSegmentsTextAware(
            prompt,
            qualityTags,
            supportsTextRendering: naiModel.isV4OrAbove,
          );
        }
        if (transparentBg == true) {
          prompt = NovelAiPromptText.stripTrailingTagSegmentsTextAware(
            prompt,
            'transparent background',
            supportsTextRendering: naiModel.supportsTextRendering,
          );
        }
        if (ucPreset != null) {
          // 官方 UC 预设启用且正向词无 nsfw 时会前置 'nsfw, '，先剥掉再剥预设文本
          if (ucPreset != 'None' &&
              !NovelAiPromptText.containsNsfwTag(prompt)) {
            negativePrompt = NovelAiPromptText.stripLeadingTagSegments(
              negativePrompt,
              'nsfw',
            );
          }
          final ucText = NovelAiUndesiredContentHelper.getUndesiredContent(
            naiModel,
            ucPreset,
          );
          negativePrompt = NovelAiPromptText.stripLeadingTagSegments(
            negativePrompt,
            ucText,
          );
        }
      }

      return ImageMetadataResult(
        prompt: prompt,
        negativePrompt: negativePrompt,
        seed: seed,
        sampler: sampler,
        steps: steps,
        scale: scale,
        cfgRescale: cfgRescale,
        width: width,
        height: height,
        model: model,
        noiseSchedule: noiseSchedule,
        qualityToggle: qualityToggle,
        qualityPreset: qualityPreset,
        ucPreset: ucPreset,
        transparentBackground: transparentBg,
        software: map['Software'] as String? ?? softwareFallback,
        source: source,
        characterPrompts: characterPrompts,
        characterNegativePrompts: characterNegativePrompts,
        rawJson: text,
      );
    } catch (_) {
      return null;
    }
  }

  static ImageMetadataResult? _parseWebUi(Map<String, String> textData) {
    final fields = [
      'parameters',
      'SD:parameters',
      'Description',
      'description',
    ];
    for (final field in fields) {
      final text = textData[field];
      if (text == null || text.isEmpty) continue;
      if (!text.contains('Steps:') && !text.contains('Sampler:')) continue;

      String? prompt;
      String? negativePrompt;

      final negIndex = text.indexOf('Negative prompt:');
      if (negIndex != -1) {
        prompt = text.substring(0, negIndex).trim();
        final remaining = text.substring(negIndex + 'Negative prompt:'.length);
        final stepsIndex = remaining.indexOf('Steps:');
        if (stepsIndex != -1) {
          negativePrompt = remaining.substring(0, stepsIndex).trim();
        }
      } else {
        final stepsIndex = text.indexOf('Steps:');
        if (stepsIndex != -1) {
          prompt = text.substring(0, stepsIndex).trim();
        }
      }

      final params = _parsePlainTextKeyValues(text);
      return ImageMetadataResult(
        prompt: prompt ?? '',
        negativePrompt: negativePrompt ?? '',
        seed: params['seed'] as int?,
        sampler: params['sampler'] as String?,
        steps: params['steps'] as int?,
        scale: params['cfg_scale'] as double?,
        width: params['width'] as int?,
        height: params['height'] as int?,
        model: params['model'] as String?,
        software: 'Stable Diffusion WebUI',
        rawJson: text,
      );
    }
    return null;
  }

  static ImageMetadataResult? _parseComfyUi(Map<String, String> textData) {
    final promptJson = textData['prompt'];
    if (promptJson == null || promptJson.isEmpty) return null;

    try {
      final decoded = jsonDecode(promptJson);
      if (decoded is! Map) return null;

      String? positive;
      String? negative;
      String? sampler;
      int? steps;
      double? cfg;
      int? seed;

      for (final value in decoded.values) {
        if (value is! Map) continue;
        final classType = value['class_type'] as String?;
        final inputs = switch (value['inputs']) {
          final Map<Object?, Object?> map => map,
          _ => null,
        };

        if (classType?.contains('KSampler') == true && inputs != null) {
          sampler = inputs['sampler_name'] as String?;
          steps = (inputs['steps'] as num?)?.toInt();
          cfg = (inputs['cfg'] as num?)?.toDouble();
          seed =
              (inputs['seed'] as num?)?.toInt() ??
              (inputs['noise_seed'] as num?)?.toInt();
        }

        if (classType?.contains('CLIPTextEncode') == true && inputs != null) {
          final text = inputs['text'] as String?;
          if (text != null && text.isNotEmpty) {
            if (positive == null) {
              positive = text;
            } else {
              negative = text;
            }
          }
        }
      }

      if (positive != null || sampler != null || steps != null) {
        return ImageMetadataResult(
          prompt: positive ?? '',
          negativePrompt: negative ?? '',
          seed: seed,
          sampler: sampler,
          steps: steps,
          scale: cfg,
          software: 'ComfyUI',
          rawJson: promptJson,
        );
      }
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'ImageMetadataService',
        operation: 'parseComfyUiMetadata',
        error: e,
        stackTrace: st,
      );
    }
    return null;
  }

  static ImageMetadataResult? _parseInvokeAi(Map<String, String> textData) {
    final sd = textData['sd-metadata'];
    if (sd == null || sd.isEmpty) return null;

    try {
      final decoded = jsonDecode(sd);
      if (decoded is! Map<Object?, Object?>) return null;
      final image = switch (decoded['image']) {
        final Map<Object?, Object?> map => map,
        _ => null,
      };
      if (image == null) return null;

      final promptList = image['prompt'] as List<Object?>?;
      final pos =
          promptList
              ?.map(
                (p) =>
                    p is Map<Object?, Object?> ? p['prompt'] as String? : null,
              )
              .join(', ') ??
          '';
      final negPromptMap = image['negative_prompt'];
      final neg = negPromptMap is Map<Object?, Object?>
          ? negPromptMap['prompt'] as String? ?? ''
          : '';

      return ImageMetadataResult(
        prompt: pos,
        negativePrompt: neg,
        seed: image['seed'] as int?,
        sampler: image['sampler'] as String?,
        steps: image['steps'] as int?,
        scale: (image['cfg_scale'] as num?)?.toDouble(),
        width: image['width'] as int?,
        height: image['height'] as int?,
        model: image['model'] as String?,
        software: 'InvokeAI',
        rawJson: sd,
      );
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'ImageMetadataService',
        operation: 'parseInvokeAiMetadata',
        error: e,
        stackTrace: st,
      );
    }
    return null;
  }

  static Map<String, dynamic> _parsePlainTextKeyValues(String text) {
    final result = <String, dynamic>{};
    final stepsIdx = text.indexOf('Steps:');
    final paramsSection = stepsIdx != -1 ? text.substring(stepsIdx) : text;

    final regex = RegExp(r'(?:^|[,\n])\s*([^:\n]+?)\s*:\s*([^,\n]+)');
    for (final m in regex.allMatches(paramsSection)) {
      final key = m.group(1)?.trim().toLowerCase();
      final val = m.group(2)?.trim();
      if (key == null || val == null) continue;

      if (key == 'steps') result['steps'] = int.tryParse(val);
      if (key == 'sampler') result['sampler'] = val;
      if (key == 'cfg scale' || key == 'cfg') {
        result['cfg_scale'] = double.tryParse(val);
      }
      if (key == 'seed') result['seed'] = int.tryParse(val);
      if (key == 'size') {
        final parts = val.split('x');
        if (parts.length == 2) {
          result['width'] = int.tryParse(parts[0].trim());
          result['height'] = int.tryParse(parts[1].trim());
        }
      }
      if (key == 'model') result['model'] = val;
    }
    return result;
  }

  // ==================== 2.5 嵌入 NovelAI 生成元数据 ====================

  static Uint8List embedNovelAiMetadata({
    required Uint8List pngBytes,
    required NaiGenerationParams params,
    required int seed,
  }) => _ImageMetadataPngCodec.embedNovelAiMetadata(
    pngBytes: pngBytes,
    params: params,
    seed: seed,
  );

  static Future<Uint8List> stripPngMetadataAsync(Uint8List bytes) =>
      runIsolated(_stripMetadataIsolate, IsolateBytes(bytes));

  static bool pngMayHaveAlpha(Uint8List bytes) =>
      PngIsolateCodec.mayHaveAlpha(bytes);

  static void clearAlphaLsbInPlace(Uint8List rgba) {
    for (var i = 3; i < rgba.length; i += 4) {
      rgba[i] &= 0xFE;
    }
  }

  /// NovelAI 不透明图用 254/255 携带隐写。返回 true 时编码器可丢弃整个 Alpha；
  /// 存在真实透明像素时保留通道并只清最低位。
  static bool stripStealthAlpha(Uint8List rgba) {
    for (var i = 3; i < rgba.length; i += 4) {
      if (rgba[i] < 254) {
        clearAlphaLsbInPlace(rgba);
        return false;
      }
    }
    return true;
  }

  static Uint8List stripPngTextChunks(Uint8List bytes) =>
      PngIsolateCodec.stripTextChunks(bytes);

  static Uint8List stripPngMetadata(Uint8List bytes) =>
      _ImageMetadataPngCodec.stripPngMetadata(bytes);
}
