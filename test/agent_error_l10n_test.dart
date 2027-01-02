import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_mention.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/notification_history_service.dart';
import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/features/studio/view_models/slash_command_dispatcher.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ScriptedErrorProvider extends LlmProvider {
  _ScriptedErrorProvider(this._turns);

  final List<List<HarnessEvent>> _turns;
  int _call = 0;

  @override
  String get modelId => 'mock-model';

  @override
  Stream<HarnessEvent> streamChat({
    required List<AgentMessage> messages,
    List<AgentTool> tools = const [],
    double temperature = 0.7,
    String? promptCacheKey,
  }) async* {
    final idx = _call < _turns.length ? _call : _turns.length - 1;
    _call++;
    for (final event in _turns[idx]) {
      yield event;
    }
  }
}

class _StubChatHost implements ChatSessionHost {
  _StubChatHost(this._l10n);

  final AppLocalizations _l10n;
  final List<String> reportedErrors = [];

  @override
  AppConfig get config => const AppConfig();

  @override
  NaiGenerationParams get params => const NaiGenerationParams(prompt: '');

  @override
  AppLocalizations get l10n => _l10n;

  @override
  PromptLibraryMentionIndex get promptLibraryMentionIndex =>
      PromptLibraryMentionIndex.empty;

  @override
  ThinkingEffort get currentThinkingEffort => ThinkingEffort.none;

  @override
  void setThinkingEffortQuietly(ThinkingEffort effort) {}

  @override
  void rebuildHarnessAndTools() {}

  @override
  void updateParams(NaiGenerationParams newParams) {}

  @override
  void setStatusMessage(String? message) {}

  @override
  void clearErrorMessage() {}

  @override
  void reportError(
    String message, {
    AppNoticeSource source = AppNoticeSource.agent,
    bool notify = true,
  }) {
    reportedErrors.add(message);
  }

  @override
  String displayNameForModelKey(String key) => key;

  @override
  Future<void> recordSessionTombstones(Iterable<String> sessionIds) async {}

  @override
  Future<SlashDispatchResult> dispatchSlashCommand(String command) async =>
      const SlashDispatchResult.notHandled();

  @override
  void requestGlobalNotify() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'English Studio localizes missing-provider error without an account',
    () async {
      SharedPreferences.setMockInitialValues({
        'novelai_locale_preference': 'en',
        'novelai_enable_tag_dictionary_auto_update': false,
        'novelai_enable_image_persistence': false,
        'llm_api_key': '',
      });
      final sessionDirectory = Directory.systemTemp.createTempSync(
        'agent_error_l10n_',
      );
      final viewModel = StudioViewModel(
        sessionLogBaseDir: sessionDirectory.path,
      );
      addTearDown(() async {
        await viewModel.flushPendingSaves();
        viewModel.dispose();
        if (sessionDirectory.existsSync()) {
          sessionDirectory.deleteSync(recursive: true);
        }
      });
      await viewModel.init();

      await viewModel.chat.sendChatMessage('Hello');

      expect(
        viewModel.errorMessage,
        'No LLM provider is configured. Add a provider and API key in Settings.',
      );
      expect(
        viewModel.chat.lastModelError?.message,
        'No LLM provider is configured. Add a provider and API key in Settings.',
      );
      viewModel.chat.dismissModelError();
      expect(viewModel.chat.lastModelError, isNull);
    },
  );

  test(
    'ChatSessionController records final model error with retry history and clears on next successful turn',
    () async {
      SharedPreferences.setMockInitialValues({});
      final provider = _ScriptedErrorProvider([
        const [ErrorEvent('HTTP 429 rate limited', transient: true)],
        const [ErrorEvent('HTTP 502 bad gateway', transient: true)],
        const [ErrorEvent('HTTP 503 service unavailable', transient: true)],
        [ContentDeltaEvent('恢复正常')],
      ]);
      final harness = AgentHarness(
        tools: ToolRegistry(),
        provider: provider,
        providerLabel: 'MockProvider',
        maxRetryAttempts: 3,
        retryBaseDelay: Duration.zero,
      );
      final host = _StubChatHost(lookupAppLocalizations(const Locale('zh')));
      final controller = ChatSessionController(
        host: host,
        harness: harness,
        sessionLog: SessionLogService(),
        usageLedger: UsageLedgerService(),
        configService: ConfigService.forTesting(),
      );
      addTearDown(() {
        controller.dispose();
        harness.dispose();
      });

      await controller.sendChatMessage('测试失败');

      final err = controller.lastModelError;
      expect(err, isNotNull);
      expect(err!.modelLabel, 'MockProvider/mock-model');
      expect(err.message, contains('HTTP 503 service unavailable'));
      expect(err.attemptReasons, [
        '#1: HTTP 429 rate limited',
        '#2: HTTP 502 bad gateway',
      ]);

      await controller.sendChatMessage('再次发送');
      expect(controller.lastModelError, isNull);
    },
  );

  test(
    'typed app errors localize while external provider details stay verbatim',
    () {
      final l10n = lookupAppLocalizations(const Locale('en'));

      expect(
        localizeHarnessError(
          l10n,
          const ErrorEvent(
            '上下文超过安全窗口',
            code: HarnessErrorCode.contextWindowInsufficient,
          ),
        ),
        contains("context is still over the model's safe window"),
      );
      expect(
        localizeHarnessError(
          l10n,
          const ErrorEvent('模型请求失败', code: HarnessErrorCode.modelRequestFailed),
        ),
        'The model request failed. Check the provider and model settings, then try again.',
      );

      const providerDetail =
          'LLM API response error (HTTP 400): protocol_error: invalid role';
      expect(
        localizeHarnessError(l10n, const ErrorEvent(providerDetail)),
        providerDetail,
      );
    },
  );

  test(
    'ChatSessionController surfaces errors on queued follow-up turn after initial turn succeeds',
    () async {
      SharedPreferences.setMockInitialValues({});
      late AgentHarness harness;
      var turnIndex = 0;
      final provider = _CallbackStreamProvider((messages) async* {
        final idx = turnIndex++;
        if (idx == 0) {
          harness.enqueueFollowUp('queued follow-up');
          yield ContentDeltaEvent('第一轮成功');
        } else if (idx == 1) {
          yield const ErrorEvent('HTTP 429 rate limited', transient: true);
        } else {
          yield const ErrorEvent('HTTP 500 upstream failure', transient: false);
        }
      });
      harness = AgentHarness(
        tools: ToolRegistry(),
        provider: provider,
        providerLabel: 'MockProvider',
        maxRetryAttempts: 3,
        retryBaseDelay: Duration.zero,
      );
      final host = _StubChatHost(lookupAppLocalizations(const Locale('zh')));
      final controller = ChatSessionController(
        host: host,
        harness: harness,
        sessionLog: SessionLogService(),
        usageLedger: UsageLedgerService(),
        configService: ConfigService.forTesting(),
      );
      addTearDown(() {
        controller.dispose();
        harness.dispose();
      });

      await controller.sendChatMessage('首轮消息');

      final err = controller.lastModelError;
      expect(err, isNotNull);
      expect(err!.message, contains('HTTP 500 upstream failure'));
      expect(err.attemptReasons, ['#1: HTTP 429 rate limited']);
      expect(host.reportedErrors, isNotEmpty);
      expect(host.reportedErrors.last, contains('HTTP 500 upstream failure'));
    },
  );

  test(
    'ChatSessionController surfaces errors on queued steering turn and preserves its retry reasons',
    () async {
      SharedPreferences.setMockInitialValues({});
      late AgentHarness harness;
      var turnIndex = 0;
      final provider = _CallbackStreamProvider((messages) async* {
        final idx = turnIndex++;
        if (idx == 0) {
          harness.enqueueSteering('请改一下方向');
          yield ContentDeltaEvent('首轮回答');
        } else if (idx == 1) {
          yield const ErrorEvent('HTTP 502 bad gateway', transient: true);
        } else {
          yield const ErrorEvent('HTTP 400 bad request', transient: false);
        }
      });
      harness = AgentHarness(
        tools: ToolRegistry(),
        provider: provider,
        providerLabel: 'MockProvider',
        maxRetryAttempts: 3,
        retryBaseDelay: Duration.zero,
      );
      final host = _StubChatHost(lookupAppLocalizations(const Locale('zh')));
      final controller = ChatSessionController(
        host: host,
        harness: harness,
        sessionLog: SessionLogService(),
        usageLedger: UsageLedgerService(),
        configService: ConfigService.forTesting(),
      );
      addTearDown(() {
        controller.dispose();
        harness.dispose();
      });

      await controller.sendChatMessage('初始请求');

      final err = controller.lastModelError;
      expect(err, isNotNull);
      expect(err!.message, contains('HTTP 400 bad request'));
      expect(err.attemptReasons, ['#1: HTTP 502 bad gateway']);
      expect(host.reportedErrors, isNotEmpty);
    },
  );

  test(
    'ChatSessionController surfaces pre-turn ErrorEvent even after an earlier TurnEndEvent',
    () async {
      SharedPreferences.setMockInitialValues({});
      final provider = _ScriptedErrorProvider([
        [
          ContentDeltaEvent('第一轮成功'),
          TurnEndEvent(
            AgentMessage(id: 'm1', role: AgentRole.assistant, content: '第一轮成功'),
          ),
          const ErrorEvent('pre-turn compaction failed', transient: false),
        ],
      ]);
      final harness = AgentHarness(
        tools: ToolRegistry(),
        provider: provider,
        providerLabel: 'MockProvider',
      );
      final host = _StubChatHost(lookupAppLocalizations(const Locale('zh')));
      final controller = ChatSessionController(
        host: host,
        harness: harness,
        sessionLog: SessionLogService(),
        usageLedger: UsageLedgerService(),
        configService: ConfigService.forTesting(),
      );
      addTearDown(() {
        controller.dispose();
        harness.dispose();
      });

      await controller.sendChatMessage('测试前序错误');

      expect(controller.lastModelError, isNotNull);
      expect(
        controller.lastModelError!.message,
        contains('pre-turn compaction failed'),
      );
      expect(host.reportedErrors, isNotEmpty);
    },
  );
}

class _CallbackStreamProvider extends LlmProvider {
  _CallbackStreamProvider(this._handler);

  final Stream<HarnessEvent> Function(List<AgentMessage> messages) _handler;

  @override
  String get modelId => 'mock-model';

  @override
  Stream<HarnessEvent> streamChat({
    required List<AgentMessage> messages,
    List<AgentTool> tools = const [],
    double temperature = 0.7,
    String? promptCacheKey,
  }) => _handler(messages);
}
