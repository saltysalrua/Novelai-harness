import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/widgets/resizable_three_split_view.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ConfigService Layout Persistence Tests', () {
    test('split widths default and save/load', () async {
      final configService = ConfigService.forTesting();
      final defaults = await configService.loadStudioBootPrefs(
        const AppConfig(),
      );
      expect(defaults.splitLeftWidth, 320.0);
      expect(defaults.splitRightWidth, 400.0);

      await configService.saveSplitWidths(350.0, 450.0);
      final loaded = await configService.loadStudioBootPrefs(const AppConfig());
      expect(loaded.splitLeftWidth, 350.0);
      expect(loaded.splitRightWidth, 450.0);
    });

    test('sidebar active tab save/load', () async {
      final configService = ConfigService.forTesting();
      final defaults = await configService.loadStudioBootPrefs(
        const AppConfig(),
      );
      expect(defaults.sidebarActiveTab, 'parameters');

      await configService.saveSidebarActiveTab('prompts');
      final loaded = await configService.loadStudioBootPrefs(const AppConfig());
      expect(loaded.sidebarActiveTab, 'prompts');
    });

    test('prompt tabbed mode and active tab save/load', () async {
      final configService = ConfigService.forTesting();
      final defaults = await configService.loadStudioBootPrefs(
        const AppConfig(),
      );
      expect(defaults.promptTabbedMode, isFalse);
      expect(defaults.promptActiveTab, 0);

      await configService.savePromptTabbedMode(true);
      await configService.savePromptActiveTab(1);

      final loaded = await configService.loadStudioBootPrefs(const AppConfig());
      expect(loaded.promptTabbedMode, isTrue);
      expect(loaded.promptActiveTab, 1);
    });

    test('deck active tab and canvas history open save/load', () async {
      final configService = ConfigService.forTesting();
      final defaults = await configService.loadStudioBootPrefs(
        const AppConfig(),
      );
      expect(defaults.deckActiveTab, 0);
      expect(defaults.canvasHistoryOpen, isFalse);
      expect(defaults.leftSidebarCollapsed, isFalse);
      expect(defaults.resolutionRatioMpMode, isFalse);
      expect(defaults.resolutionOpusFreeLocked, isNull);

      await configService.saveDeckActiveTab(1);
      await configService.saveCanvasHistoryOpen(true);
      await configService.saveLeftSidebarCollapsed(true);
      await configService.saveResolutionRatioMpMode(true);
      await configService.saveResolutionOpusFreeLocked(false);

      final loaded = await configService.loadStudioBootPrefs(const AppConfig());
      expect(loaded.deckActiveTab, 1);
      expect(loaded.canvasHistoryOpen, isTrue);
      expect(loaded.leftSidebarCollapsed, isTrue);
      expect(loaded.resolutionRatioMpMode, isTrue);
      expect(loaded.resolutionOpusFreeLocked, isFalse);
    });

    test('prompt field heights default and save/load', () async {
      final configService = ConfigService.forTesting();
      final defaults = await configService.loadStudioBootPrefs(
        const AppConfig(),
      );
      expect(defaults.promptStacked, 116.0);
      expect(defaults.negativeStacked, 92.0);
      expect(defaults.promptTabbed, 212.0);
      expect(defaults.negativeTabbed, 212.0);
      expect(defaults.prefixHeight, 88.0);
      expect(defaults.suffixHeight, 64.0);
      expect(defaults.characterPromptHeight, 72.0);
      expect(defaults.characterNegativeHeight, 56.0);

      await configService.savePromptFieldHeights(
        promptStacked: 150.0,
        negativeStacked: 120.0,
        promptTabbed: 280.0,
        negativeTabbed: 260.0,
        prefix: 110.0,
        suffix: 90.0,
        characterPrompt: 100.0,
        characterNegative: 80.0,
      );

      final loaded = await configService.loadStudioBootPrefs(const AppConfig());
      expect(loaded.promptStacked, 150.0);
      expect(loaded.negativeStacked, 120.0);
      expect(loaded.promptTabbed, 280.0);
      expect(loaded.negativeTabbed, 260.0);
      expect(loaded.prefixHeight, 110.0);
      expect(loaded.suffixHeight, 90.0);
      expect(loaded.characterPromptHeight, 100.0);
      expect(loaded.characterNegativeHeight, 80.0);
    });

    test('chat draft default and save/load', () async {
      final configService = ConfigService.forTesting();
      final defaults = await configService.loadStudioBootPrefs(
        const AppConfig(),
      );
      expect(defaults.chatDraft, '');

      await configService.saveChatDraft('test chat draft构思');
      final loaded = await configService.loadStudioBootPrefs(const AppConfig());
      expect(loaded.chatDraft, 'test chat draft构思');
    });
  });

  group('StudioViewModel Layout State Tests', () {
    test('loads persisted layout on init', () async {
      SharedPreferences.setMockInitialValues({
        'novelai_layout_split_left_width': 360.0,
        'novelai_layout_split_right_width': 440.0,
        'novelai_layout_sidebar_active_tab': 'prompts',
        'novelai_layout_prompt_tabbed_mode': true,
        'novelai_layout_prompt_active_tab': 1,
        'novelai_layout_deck_active_tab': 1,
        'novelai_layout_canvas_history_open': true,
        'novelai_layout_left_sidebar_collapsed': true,
        'novelai_layout_resolution_ratio_mp_mode': true,
        'novelai_layout_resolution_opus_free_locked': false,
        'novelai_layout_prompt_height_stacked': 140.0,
        'novelai_layout_negative_height_stacked': 110.0,
        'novelai_layout_prompt_height_tabbed': 260.0,
        'novelai_layout_negative_height_tabbed': 250.0,
        'novelai_layout_prefix_height': 105.0,
        'novelai_layout_suffix_height': 85.0,
        'novelai_layout_char_prompt_height': 95.0,
        'novelai_layout_char_negative_height': 75.0,
        'novelai_chat_draft': 'draft message',
      });

      final vm = StudioViewModel();
      await vm.init();

      expect(vm.layout.splitLeftWidth, 360.0);
      expect(vm.layout.splitRightWidth, 440.0);
      expect(vm.layout.activeSidebarTab, StudioSidebarTab.prompts);
      expect(vm.layout.promptTabbedMode, isTrue);
      expect(vm.layout.promptActiveTab, 1);
      expect(vm.layout.deckActiveTab, 1);
      expect(vm.layout.canvasHistoryOpen, isTrue);
      expect(vm.layout.isLeftSidebarCollapsed, isTrue);
      expect(vm.layout.resolutionRatioMpMode, isTrue);
      expect(vm.layout.resolutionOpusFreeLocked, isFalse);
      expect(vm.layout.promptHeightStacked, 140.0);
      expect(vm.layout.negativePromptHeightStacked, 110.0);
      expect(vm.layout.promptHeightTabbed, 260.0);
      expect(vm.layout.negativePromptHeightTabbed, 250.0);
      expect(vm.layout.prefixPromptHeight, 105.0);
      expect(vm.layout.suffixPromptHeight, 85.0);
      expect(vm.layout.characterPromptHeight, 95.0);
      expect(vm.layout.characterNegativePromptHeight, 75.0);
      expect(vm.chat.chatDraft, 'draft message');
    });

    test('updates layout and saves to SharedPreferences', () async {
      final vm = StudioViewModel();
      await vm.init();

      vm.layout.updateSplitWidths(340.0, 420.0);
      vm.layout.setActiveSidebarTab(StudioSidebarTab.prompts);
      vm.layout.setPromptTabbedMode(true);
      vm.layout.setPromptActiveTab(1);
      vm.layout.setDeckActiveTab(1);
      vm.layout.setCanvasHistoryOpen(true);
      vm.layout.setLeftSidebarCollapsed(true);
      vm.layout.setResolutionRatioMpMode(true);
      vm.layout.setResolutionOpusFreeLocked(true);
      vm.layout.updatePromptHeightStacked(160.0);
      vm.layout.updateNegativePromptHeightStacked(130.0);
      vm.layout.updatePromptHeightTabbed(300.0);
      vm.layout.updateNegativePromptHeightTabbed(290.0);
      vm.layout.updatePrefixPromptHeight(120.0);
      vm.layout.updateSuffixPromptHeight(95.0);
      vm.layout.updateCharacterPromptHeight(115.0);
      vm.layout.updateCharacterNegativePromptHeight(85.0);
      vm.chat.updateChatDraft('updated draft message');

      expect(vm.layout.splitLeftWidth, 340.0);
      expect(vm.layout.splitRightWidth, 420.0);
      expect(vm.layout.activeSidebarTab, StudioSidebarTab.prompts);
      expect(vm.layout.promptTabbedMode, isTrue);
      expect(vm.layout.promptActiveTab, 1);
      expect(vm.layout.deckActiveTab, 1);
      expect(vm.layout.canvasHistoryOpen, isTrue);
      expect(vm.layout.isLeftSidebarCollapsed, isTrue);
      expect(vm.layout.resolutionRatioMpMode, isTrue);
      expect(vm.layout.resolutionOpusFreeLocked, isTrue);
      expect(vm.layout.promptHeightStacked, 160.0);
      expect(vm.layout.negativePromptHeightStacked, 130.0);
      expect(vm.layout.promptHeightTabbed, 300.0);
      expect(vm.layout.negativePromptHeightTabbed, 290.0);
      expect(vm.layout.prefixPromptHeight, 120.0);
      expect(vm.layout.suffixPromptHeight, 95.0);
      expect(vm.layout.characterPromptHeight, 115.0);
      expect(vm.layout.characterNegativePromptHeight, 85.0);
      expect(vm.chat.chatDraft, 'updated draft message');

      // 分割线、高度与对话草稿各自冲刷尚未到期的防抖落盘
      await vm.layout.flushPendingLayoutSave();
      await vm.chat.flushChatDraftIfDirty();

      // 验证重启后新建 ViewModel 加载保存的布局
      final restartedVm = StudioViewModel();
      await restartedVm.init();

      expect(restartedVm.layout.splitLeftWidth, 340.0);
      expect(restartedVm.layout.splitRightWidth, 420.0);
      expect(restartedVm.layout.activeSidebarTab, StudioSidebarTab.prompts);
      expect(restartedVm.layout.promptTabbedMode, isTrue);
      expect(restartedVm.layout.promptActiveTab, 1);
      expect(restartedVm.layout.deckActiveTab, 1);
      expect(restartedVm.layout.canvasHistoryOpen, isTrue);
      expect(restartedVm.layout.isLeftSidebarCollapsed, isTrue);
      expect(restartedVm.layout.resolutionRatioMpMode, isTrue);
      expect(restartedVm.layout.resolutionOpusFreeLocked, isTrue);
      expect(restartedVm.layout.promptHeightStacked, 160.0);
      expect(restartedVm.layout.negativePromptHeightStacked, 130.0);
      expect(restartedVm.layout.promptHeightTabbed, 300.0);
      expect(restartedVm.layout.negativePromptHeightTabbed, 290.0);
      expect(restartedVm.layout.prefixPromptHeight, 120.0);
      expect(restartedVm.layout.suffixPromptHeight, 95.0);
      expect(restartedVm.layout.characterPromptHeight, 115.0);
      expect(restartedVm.layout.characterNegativePromptHeight, 85.0);
      expect(restartedVm.chat.chatDraft, 'updated draft message');
    });

    test('setActiveSidebarTab auto-expands collapsed left sidebar', () async {
      final vm = StudioViewModel();
      await vm.init();

      vm.layout.toggleLeftSidebarCollapsed();
      expect(vm.layout.isLeftSidebarCollapsed, isTrue);

      vm.layout.setActiveSidebarTab(StudioSidebarTab.inpaint);
      expect(vm.layout.activeSidebarTab, StudioSidebarTab.inpaint);
      expect(vm.layout.isLeftSidebarCollapsed, isFalse);

      // 停留在同一 Tab 再次切入（例如发送当前图到修复）时同样应自动展开
      vm.layout.setLeftSidebarCollapsed(true);
      vm.layout.setActiveSidebarTab(StudioSidebarTab.inpaint);
      expect(vm.layout.isLeftSidebarCollapsed, isFalse);
    });
  });

  group('ResizableThreeSplitView Layout Widget Tests', () {
    testWidgets('dragging divider calls onWidthsChanged callback', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      double changedLeft = 0;
      double changedRight = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: ResizableThreeSplitView(
              initialLeftWidth: 320.0,
              initialRightWidth: 400.0,
              onWidthsChanged: (left, right) {
                changedLeft = left;
                changedRight = right;
              },
              leftChild: const Text('Left'),
              centerChild: const Text('Center'),
              rightChild: const Text('Right'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final splitDividers = find.byType(GestureDetector);
      expect(splitDividers, findsWidgets);

      await tester.drag(splitDividers.first, const Offset(30, 0));
      await tester.pumpAndSettle();

      expect(changedLeft, greaterThan(320.0));
      expect(changedRight, 400.0);
    });
  });
}
