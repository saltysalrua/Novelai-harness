import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/tools/tool_arg_helpers.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/tools/studio_params_tool.dart';

void main() {
  group('buildStudioParamsReport', () {
    test('包含全部关键字段与 Opus 状态', () {
      final report = buildStudioParamsReport(
        const NaiGenerationParams(prompt: '1girl', steps: 28),
      );

      expect(report, contains('正向提示词: 1girl'));
      expect(report, contains('负向提示词: (空)'));
      expect(report, contains('绘图模型:'));
      expect(report, contains('画面尺寸:'));
      expect(report, contains('采样步数: 28 步'));
      expect(report, contains('CFG 强度:'));
      expect(report, contains('采样算法:'));
      expect(report, contains('噪声调度:'));
      expect(report, contains('质量标签:'));
      expect(report, contains('随机种子: 随机 (-1)'));
      // 默认 832x1216@28 在免费区间内: 显示精确点数预估
      expect(report, contains('点数预估: 符合 Opus 免费区间 (0 Anlas；无订阅 30 Anlas)'));
    });

    test('自定义标题生效 (区分工具查询与 /params 指令场景)', () {
      final report = buildStudioParamsReport(
        const NaiGenerationParams(prompt: ''),
        title: '工作台当前生图参数：',
      );

      expect(report.startsWith('工作台当前生图参数：'), isTrue);
      expect(report, contains('正向提示词: (空)'));
    });

    test('节约档报表展示实际发出的锁定参数', () {
      final report = buildStudioParamsReport(
        const NaiGenerationParams(
          prompt: '1girl',
          model: NaiModel.v5Full,
          effort: NaiEffort.medium,
          steps: 28,
          sampler: NaiSampler.kEuler,
          cfgRescale: 0.3,
        ),
      );

      expect(report, contains('nai-diffusion-5-full-medium'));
      expect(report, contains('算力: 节约'));
      expect(report, contains('采样步数: 14 步'));
      expect(report, contains('Euler Ancestral'));
      expect(report, contains('Rescale: 0.0'));
    });

    test('长提示词在全量报表中省略重复正文并仅输出自动附加前后缀', () {
      final longPrompt = List.generate(25, (i) => 'detailed_tag_$i').join(', ');
      final reportWithQuality = buildStudioParamsReport(
        NaiGenerationParams(
          prompt: longPrompt,
          negativePrompt: '',
          qualityToggle: true,
          qualityPreset: 'Standard',
        ),
      );
      expect(reportWithQuality, contains('原始正向提示词: $longPrompt'));
      expect(reportWithQuality, contains('最终正向提示词: (在原始正向提示词基础上自动附加 后缀'));
      expect(
        RegExp(RegExp.escape(longPrompt)).allMatches(reportWithQuality).length,
        equals(1),
      );

      final reportSame = buildStudioParamsReport(
        NaiGenerationParams(
          prompt: longPrompt,
          negativePrompt: longPrompt,
          qualityToggle: false,
          ucPresetKey: 'None',
        ),
      );
      expect(reportSame, contains('最终正向提示词: (与原始正向提示词一致，已省略重复输出)'));
      expect(reportSame, contains('最终负向提示词: (与原始负向提示词一致，已省略重复输出)'));
    });
  });

  group('NovelAiUpdateParamsTool effort locks', () {
    test('节约档拒绝改写步数、采样器、重缩放和排除词', () async {
      var state = const NaiGenerationParams(
        prompt: '1girl',
        model: NaiModel.v5Full,
        effort: NaiEffort.medium,
        steps: 28,
        scale: 7,
        cfgRescale: 0.2,
        sampler: NaiSampler.kEuler,
        negativePrompt: 'blur',
      );
      final tool = NovelAiUpdateParamsTool(
        getCurrentParams: () => state,
        onUpdateParams: (value) => state = value,
      );

      final locked = await tool.execute('lock', {
        'steps': 40,
        'sampler': 'k_euler',
        'cfg_rescale': 0.8,
        'negative_prompt': 'hat',
        'scale': 8.5,
      });

      expect(locked.isError, isFalse);
      expect(locked.content, contains('CFG Scale: 8.5'));
      expect(locked.content, contains('节约档'));
      expect(state.steps, equals(28));
      expect(state.sampler, equals(NaiSampler.kEuler));
      expect(state.cfgRescale, equals(0.2));
      expect(state.negativePrompt, equals('blur'));
      expect(state.scale, equals(8.5));
      expect(state.toApiPayload()['parameters']['steps'], equals(14));
      expect(
        AnlasCalculator.estimateGenerationCost(params: state, isOpus: false),
        equals(
          AnlasCalculator.calculateFromValues(
            width: state.width,
            height: state.height,
            steps: 14,
            nSamples: state.nSamples,
            model: state.model,
          ),
        ),
      );
    });
  });

  group('NovelAiUpdateParamsTool quality presets', () {
    for (final off in ['Off', 'None']) {
      test(
        '$off disables quality text and request metadata together',
        () async {
          var state = const NaiGenerationParams(
            prompt: '1girl, manga',
            model: NaiModel.v5Full,
            qualityToggle: true,
            qualityPreset: 'Standard',
          );
          final tool = NovelAiUpdateParamsTool(
            getCurrentParams: () => state,
            onUpdateParams: (value) => state = value,
          );

          await tool.execute('quality-off', {'quality_preset': off});

          expect(state.effectivePrompt, '1girl, manga');
          final payload = state.toApiPayload();
          final parameters = payload['parameters'] as Map<String, dynamic>;
          expect(payload['input'], '1girl, manga');
          expect(parameters['qualityPresetId'], 'none');
          expect(parameters['tag_hint_qt'], 0);
          final report =
              await NovelAiGetStudioParamsTool(
                getCurrentParams: () => state,
              ).execute('quality-state', {
                'keys': ['quality_preset'],
              });
          expect(report.content, contains('质量标签: Off'));
        },
      );
    }

    test(
      'selecting a quality preset re-enables its effective suffix',
      () async {
        var state = const NaiGenerationParams(
          prompt: '1girl, manga',
          model: NaiModel.v5Full,
          qualityToggle: false,
          qualityPreset: 'Standard',
        );
        final tool = NovelAiUpdateParamsTool(
          getCurrentParams: () => state,
          onUpdateParams: (value) => state = value,
        );
        await tool.execute('quality-light', {'quality_preset': 'Light'});

        expect(state.effectivePrompt, contains('amazing quality'));
        expect(state.effectivePrompt, isNot(contains('masterpiece')));
        final parameters =
            state.toApiPayload()['parameters'] as Map<String, dynamic>;
        expect(parameters['qualityPresetId'], 'light');
        expect(parameters['tag_hint_qt'], 3);
      },
    );

    test(
      'a locked quality setting cannot disable the effective preset',
      () async {
        var state = const NaiGenerationParams(
          prompt: '1girl, manga',
          model: NaiModel.v5Full,
        );
        final before = state.effectivePrompt;
        final tool = NovelAiUpdateParamsTool(
          getCurrentParams: () => state,
          onUpdateParams: (value) => state = value,
          permissionChecker: (key) => key != PresetParamKeys.qualityPreset,
        );
        final result = await tool.execute('locked', {'quality_preset': 'Off'});
        expect(result.isError, isTrue);
        expect(state.effectivePrompt, before);
        expect(state.qualityToggle, isTrue);
      },
    );

    test(
      'tool_arg_helpers and ToolResult.error safely coerce loosely typed args',
      () async {
        expect(parseTextArg(['  a ', 42, '']), 'a, 42');
        expect(parseIntArg(' 28 ', 10), 28);
        expect(parseIntArg('bad', 10), 10);
        expect(parseIntArg('NaN', 10), 10);
        expect(parseIntArg('Infinity', 10), 10);
        expect(parseIntArg('-Infinity', 10), 10);
        expect(parseDoubleArg(' 5.5 ', 1.0), 5.5);
        expect(parseDoubleArg(double.nan, 1.0), 1.0);
        expect(parseBoolArg('true', false), isTrue);
        expect(parseBoolArg('0', true), isFalse);
        expect(parseBoolArg('unknown', true), isTrue);

        const err = ToolResult.error(
          toolCallId: 'c1',
          toolName: 'test_tool',
          content: 'boom',
        );
        expect(err.toolCallId, 'c1');
        expect(err.toolName, 'test_tool');
        expect(err.content, 'boom');
        expect(err.isError, isTrue);

        var state = const NaiGenerationParams(
          prompt: 'initial',
          model: NaiModel.v45Full,
        );
        final tool = NovelAiUpdateParamsTool(
          getCurrentParams: () => state,
          onUpdateParams: (value) => state = value,
        );
        final result = await tool.execute('coerced', {
          'width': '1024',
          'height': '832',
          'steps': '24',
          'scale': '6.5',
          'cfg_rescale': '0.25',
          'character_ai_position': 'false',
        });
        expect(result.isError, isFalse);
        expect(state.width, 1024);
        expect(state.height, 832);
        expect(state.steps, 24);
        expect(state.scale, 6.5);
        expect(state.cfgRescale, 0.25);
        expect(state.characterAiPosition, isFalse);
      },
    );
  });

  group('ResolutionMath & ResolutionEntry', () {
    test('solve enforces 64px alignment and bounds across aspect ratios', () {
      for (final preset in ResolutionMath.uiAspectPresets) {
        for (final mp in const [0.5, 1.0, 1.5, 2.0, 3.1]) {
          final solved = ResolutionMath.solve(
            aspectRatio: preset.w / preset.h,
            targetMegapixels: mp,
          );
          expect(solved.width % 64, 0);
          expect(solved.height % 64, 0);
          expect(solved.width, inInclusiveRange(64, 2048));
          expect(solved.height, inInclusiveRange(64, 2048));
          final targetRatio = preset.w / preset.h;
          final actualRatio = solved.width / solved.height;
          expect(
            (actualRatio - targetRatio).abs() / targetRatio,
            lessThan(0.12),
          );
        }
      }
    });

    test('solve with clampToOpusFree never exceeds 1,048,576 pixels', () {
      for (final ratioStr in const [
        '1:1',
        '16:9',
        '9:16',
        '2:3',
        '21:9',
        '1:8',
      ]) {
        final ratio = ResolutionMath.parseAspectRatio(ratioStr)!;
        final solved = ResolutionMath.solve(
          aspectRatio: ratio,
          targetMegapixels: 2.5,
          clampToOpusFree: true,
        );
        expect(solved.width % 64, 0);
        expect(solved.height % 64, 0);
        expect(
          solved.width * solved.height,
          lessThanOrEqualTo(ResolutionMath.opusFreeMaxPixels),
        );
      }
    });

    test('parseAspectRatio and formatAspectAndMp round-trip cleanly', () {
      expect(ResolutionMath.parseAspectRatio('16:9'), closeTo(16 / 9, 1e-6));
      expect(ResolutionMath.parseAspectRatio('16：9'), closeTo(16 / 9, 1e-6));
      expect(ResolutionMath.parseAspectRatio('3/4'), closeTo(0.75, 1e-6));
      expect(ResolutionMath.parseAspectRatio('1.5'), closeTo(1.5, 1e-6));
      expect(ResolutionMath.parseAspectRatio('bad'), isNull);
      expect(ResolutionMath.splitAspectRatio(960, 1088), (w: '15', h: '17'));
      expect(ResolutionMath.splitAspectRatio(1024, 1024), (w: '1', h: '1'));
      expect(ResolutionMath.formatAspectAndMp(832, 1216), '13:19 · 1.01 MP');
      expect(ResolutionMath.formatAspectAndMp(1024, 1024), '1:1 · 1.05 MP');
    });
  });

  group('Studio params tools resolution ratio & favorites linkage', () {
    test('update_studio_parameters solves aspect_ratio + megapixels', () async {
      var state = const NaiGenerationParams(
        prompt: 'test',
        width: 832,
        height: 1216,
      );
      final recents = <(int, int)>[];
      final tool = NovelAiUpdateParamsTool(
        getCurrentParams: () => state,
        onUpdateParams: (next) => state = next,
        getDefaultOpusFreeMode: () => true,
        onRecordRecentResolution: (w, h) async => recents.add((w, h)),
      );

      final freeRes = await tool.execute('r1', {
        'aspect_ratio': '16:9',
        'megapixels': 1.5,
      });
      expect(freeRes.isError, isFalse);
      expect(state.width % 64, 0);
      expect(state.height % 64, 0);
      expect(
        state.width * state.height,
        lessThanOrEqualTo(ResolutionMath.opusFreeMaxPixels),
      );
      expect(freeRes.content, contains('Opus 免费'));
      expect(recents, [(state.width, state.height)]);

      final paidRes = await tool.execute('r2', {
        'aspect_ratio': '16:9',
        'megapixels': 2.0,
        'keep_opus_free': false,
      });
      expect(paidRes.isError, isFalse);
      expect(
        state.width * state.height,
        greaterThan(ResolutionMath.opusFreeMaxPixels),
      );
      expect(paidRes.content, contains('需点数'));
    });

    test(
      'favorite_resolution add / use / remove and get_studio_parameters readback',
      () async {
        var state = const NaiGenerationParams(
          prompt: 'test',
          width: 832,
          height: 1216,
        );
        final favorites = <ResolutionEntry>[];

        final updateTool = NovelAiUpdateParamsTool(
          getCurrentParams: () => state,
          onUpdateParams: (next) => state = next,
          getFavoriteResolutions: () => List.unmodifiable(favorites),
          onUpsertFavoriteResolution:
              ({required width, required height, String? label}) async {
                final entry = ResolutionEntry(
                  width: width,
                  height: height,
                  label: label ?? '',
                  isFavorite: true,
                );
                favorites.removeWhere(
                  (e) => e.width == width && e.height == height,
                );
                favorites.insert(0, entry);
                return entry;
              },
          onRemoveFavoriteResolution: (w, h) async {
            final before = favorites.length;
            favorites.removeWhere((e) => e.width == w && e.height == h);
            return favorites.length != before;
          },
        );

        final addRes = await updateTool.execute('f1', {
          'aspect_ratio': '9:16',
          'megapixels': 1.0,
          'keep_opus_free': true,
          'favorite_resolution': {'action': 'add', 'label': '手机壁纸'},
        });
        expect(addRes.isError, isFalse);
        expect(favorites, hasLength(1));
        expect(favorites.first.label, '手机壁纸');
        final savedW = favorites.first.width;
        final savedH = favorites.first.height;

        state = state.copyWith(width: 1024, height: 1024);

        final getTool = NovelAiGetStudioParamsTool(
          getCurrentParams: () => state,
          getFavoriteResolutions: () => List.unmodifiable(favorites),
        );
        final readRes = await getTool.execute('f2', {
          'keys': ['resolution', 'favorite_resolutions'],
        });
        expect(readRes.isError, isFalse);
        expect(readRes.content, contains('1024x1024 (1:1 · 1.05 MP)'));
        expect(readRes.content, contains('手机壁纸 · ${savedW}x$savedH'));

        final useRes = await updateTool.execute('f3', {
          'favorite_resolution': {'action': 'use', 'label': '手机壁纸'},
        });
        expect(useRes.isError, isFalse);
        expect(state.width, savedW);
        expect(state.height, savedH);

        final removeRes = await updateTool.execute('f4', {
          'favorite_resolution': {'action': 'remove', 'label': '手机壁纸'},
        });
        expect(removeRes.isError, isFalse);
        expect(favorites, isEmpty);
      },
    );
  });
}
