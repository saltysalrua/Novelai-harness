import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh'),
  ];

  /// No description provided for @settingsStreaming.
  ///
  /// In zh, this message translates to:
  /// **'流式输出'**
  String get settingsStreaming;

  /// No description provided for @settingsPromptToolUse.
  ///
  /// In zh, this message translates to:
  /// **'提示词工具调用'**
  String get settingsPromptToolUse;

  /// No description provided for @chatStopOutput.
  ///
  /// In zh, this message translates to:
  /// **'停止输出 (Esc)'**
  String get chatStopOutput;

  /// No description provided for @chatStopOutputMobile.
  ///
  /// In zh, this message translates to:
  /// **'停止输出'**
  String get chatStopOutputMobile;

  /// No description provided for @chatContextTitle.
  ///
  /// In zh, this message translates to:
  /// **'上下文与用量'**
  String get chatContextTitle;

  /// No description provided for @chatContextEstimate.
  ///
  /// In zh, this message translates to:
  /// **'上下文 ≈{tokens} / {window}'**
  String chatContextEstimate(int tokens, int window);

  /// No description provided for @chatContextNotes.
  ///
  /// In zh, this message translates to:
  /// **'笔记 {count}'**
  String chatContextNotes(int count);

  /// No description provided for @chatContextCompacting.
  ///
  /// In zh, this message translates to:
  /// **'后台压缩中'**
  String get chatContextCompacting;

  /// No description provided for @chatContextFailed.
  ///
  /// In zh, this message translates to:
  /// **'压缩失败'**
  String get chatContextFailed;

  /// No description provided for @chatContextWindowSection.
  ///
  /// In zh, this message translates to:
  /// **'当前上下文'**
  String get chatContextWindowSection;

  /// No description provided for @chatUsageInputLabel.
  ///
  /// In zh, this message translates to:
  /// **'输入'**
  String get chatUsageInputLabel;

  /// No description provided for @chatUsageInputInclCacheLabel.
  ///
  /// In zh, this message translates to:
  /// **'输入（含缓存）'**
  String get chatUsageInputInclCacheLabel;

  /// No description provided for @chatUsageOutputLabel.
  ///
  /// In zh, this message translates to:
  /// **'输出'**
  String get chatUsageOutputLabel;

  /// No description provided for @chatUsageCacheLabel.
  ///
  /// In zh, this message translates to:
  /// **'缓存读'**
  String get chatUsageCacheLabel;

  /// No description provided for @chatUsageCacheReadInclLabel.
  ///
  /// In zh, this message translates to:
  /// **'其中缓存读'**
  String get chatUsageCacheReadInclLabel;

  /// No description provided for @chatUsageCacheWriteInclLabel.
  ///
  /// In zh, this message translates to:
  /// **'其中缓存写'**
  String get chatUsageCacheWriteInclLabel;

  /// No description provided for @chatUsageCacheShareOfInput.
  ///
  /// In zh, this message translates to:
  /// **'占输入 {rate}%'**
  String chatUsageCacheShareOfInput(String rate);

  /// No description provided for @chatUsageCachePartialTooltip.
  ///
  /// In zh, this message translates to:
  /// **'部分请求未返回缓存读数，暂不统计总占比'**
  String get chatUsageCachePartialTooltip;

  /// No description provided for @chatUsageTotalLabel.
  ///
  /// In zh, this message translates to:
  /// **'总计'**
  String get chatUsageTotalLabel;

  /// No description provided for @chatUsageCacheSection.
  ///
  /// In zh, this message translates to:
  /// **'连续对话缓存命中'**
  String get chatUsageCacheSection;

  /// No description provided for @chatUsageCacheActiveTurns.
  ///
  /// In zh, this message translates to:
  /// **'{count} 轮连续请求'**
  String chatUsageCacheActiveTurns(int count);

  /// No description provided for @chatUsageCacheActiveTooltip.
  ///
  /// In zh, this message translates to:
  /// **'仅统计 5 分钟内同模型的连续请求，不含首轮冷启动与超时失效轮次'**
  String get chatUsageCacheActiveTooltip;

  /// No description provided for @chatUsageCacheMissedTokens.
  ///
  /// In zh, this message translates to:
  /// **'未命中 {tokens}'**
  String chatUsageCacheMissedTokens(String tokens);

  /// No description provided for @chatUsageByModelLabel.
  ///
  /// In zh, this message translates to:
  /// **'按模型'**
  String get chatUsageByModelLabel;

  /// No description provided for @chatUsageSourceModel.
  ///
  /// In zh, this message translates to:
  /// **'统计模型：{model}'**
  String chatUsageSourceModel(String model);

  /// No description provided for @sessionManage.
  ///
  /// In zh, this message translates to:
  /// **'批量管理'**
  String get sessionManage;

  /// No description provided for @sessionSelectAll.
  ///
  /// In zh, this message translates to:
  /// **'全选搜索结果'**
  String get sessionSelectAll;

  /// No description provided for @sessionSelectedCount.
  ///
  /// In zh, this message translates to:
  /// **'已选 {count} 项'**
  String sessionSelectedCount(int count);

  /// No description provided for @sessionDeleteBatchConfirm.
  ///
  /// In zh, this message translates to:
  /// **'删除选中的 {count} 个会话？此操作无法撤销。'**
  String sessionDeleteBatchConfirm(int count);

  /// No description provided for @generateImage.
  ///
  /// In zh, this message translates to:
  /// **'生成图片'**
  String get generateImage;

  /// No description provided for @startInpaint.
  ///
  /// In zh, this message translates to:
  /// **'开始修复'**
  String get startInpaint;

  /// No description provided for @startAiEdit.
  ///
  /// In zh, this message translates to:
  /// **'开始 AI 编辑'**
  String get startAiEdit;

  /// No description provided for @abortGeneration.
  ///
  /// In zh, this message translates to:
  /// **'终止生成'**
  String get abortGeneration;

  /// No description provided for @opusFree.
  ///
  /// In zh, this message translates to:
  /// **'Opus 免费'**
  String get opusFree;

  /// No description provided for @v5Stamina.
  ///
  /// In zh, this message translates to:
  /// **'V5 体力'**
  String get v5Stamina;

  /// No description provided for @tabParameters.
  ///
  /// In zh, this message translates to:
  /// **'参数设置'**
  String get tabParameters;

  /// No description provided for @tabPrompts.
  ///
  /// In zh, this message translates to:
  /// **'提示词'**
  String get tabPrompts;

  /// No description provided for @tabLibrary.
  ///
  /// In zh, this message translates to:
  /// **'词库'**
  String get tabLibrary;

  /// No description provided for @history.
  ///
  /// In zh, this message translates to:
  /// **'历史记录'**
  String get history;

  /// No description provided for @settings.
  ///
  /// In zh, this message translates to:
  /// **'设置'**
  String get settings;

  /// No description provided for @save.
  ///
  /// In zh, this message translates to:
  /// **'保存'**
  String get save;

  /// No description provided for @cancel.
  ///
  /// In zh, this message translates to:
  /// **'取消'**
  String get cancel;

  /// No description provided for @confirm.
  ///
  /// In zh, this message translates to:
  /// **'确定'**
  String get confirm;

  /// No description provided for @clear.
  ///
  /// In zh, this message translates to:
  /// **'清空'**
  String get clear;

  /// No description provided for @delete.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get delete;

  /// No description provided for @copy.
  ///
  /// In zh, this message translates to:
  /// **'复制'**
  String get copy;

  /// No description provided for @close.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get close;

  /// No description provided for @import.
  ///
  /// In zh, this message translates to:
  /// **'导入'**
  String get import;

  /// No description provided for @settingsSectionAppearance.
  ///
  /// In zh, this message translates to:
  /// **'外观'**
  String get settingsSectionAppearance;

  /// No description provided for @settingsThemeMode.
  ///
  /// In zh, this message translates to:
  /// **'主题模式'**
  String get settingsThemeMode;

  /// No description provided for @themeModeSystem.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get themeModeSystem;

  /// No description provided for @themeModeLight.
  ///
  /// In zh, this message translates to:
  /// **'亮色'**
  String get themeModeLight;

  /// No description provided for @themeModeDark.
  ///
  /// In zh, this message translates to:
  /// **'深色'**
  String get themeModeDark;

  /// No description provided for @settingsAccentSource.
  ///
  /// In zh, this message translates to:
  /// **'强调色'**
  String get settingsAccentSource;

  /// No description provided for @accentModeSystem.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get accentModeSystem;

  /// No description provided for @accentModeDefault.
  ///
  /// In zh, this message translates to:
  /// **'经典蓝'**
  String get accentModeDefault;

  /// No description provided for @accentModeAdaptive.
  ///
  /// In zh, this message translates to:
  /// **'跟随图片'**
  String get accentModeAdaptive;

  /// No description provided for @accentModeManual.
  ///
  /// In zh, this message translates to:
  /// **'手动'**
  String get accentModeManual;

  /// No description provided for @settingsAccentVariant.
  ///
  /// In zh, this message translates to:
  /// **'取色方案'**
  String get settingsAccentVariant;

  /// No description provided for @accentVariantTonalSpot.
  ///
  /// In zh, this message translates to:
  /// **'色调点（默认）'**
  String get accentVariantTonalSpot;

  /// No description provided for @accentVariantVibrant.
  ///
  /// In zh, this message translates to:
  /// **'鲜艳'**
  String get accentVariantVibrant;

  /// No description provided for @accentVariantExpressive.
  ///
  /// In zh, this message translates to:
  /// **'表现力'**
  String get accentVariantExpressive;

  /// No description provided for @accentVariantContent.
  ///
  /// In zh, this message translates to:
  /// **'内容保真'**
  String get accentVariantContent;

  /// No description provided for @accentVariantNeutral.
  ///
  /// In zh, this message translates to:
  /// **'中性'**
  String get accentVariantNeutral;

  /// No description provided for @accentVariantMonochrome.
  ///
  /// In zh, this message translates to:
  /// **'单色'**
  String get accentVariantMonochrome;

  /// No description provided for @accentVariantRainbow.
  ///
  /// In zh, this message translates to:
  /// **'彩虹'**
  String get accentVariantRainbow;

  /// No description provided for @accentVariantFruitSalad.
  ///
  /// In zh, this message translates to:
  /// **'水果沙拉'**
  String get accentVariantFruitSalad;

  /// No description provided for @settingsAccentSeed.
  ///
  /// In zh, this message translates to:
  /// **'种子色'**
  String get settingsAccentSeed;

  /// No description provided for @settingsBackgroundMode.
  ///
  /// In zh, this message translates to:
  /// **'背景色'**
  String get settingsBackgroundMode;

  /// No description provided for @backgroundModeFollowAccent.
  ///
  /// In zh, this message translates to:
  /// **'跟随强调色'**
  String get backgroundModeFollowAccent;

  /// No description provided for @backgroundModeClassic.
  ///
  /// In zh, this message translates to:
  /// **'经典灰白'**
  String get backgroundModeClassic;

  /// No description provided for @settingsBackgroundLightColor.
  ///
  /// In zh, this message translates to:
  /// **'亮色背景'**
  String get settingsBackgroundLightColor;

  /// No description provided for @settingsBackgroundDarkColor.
  ///
  /// In zh, this message translates to:
  /// **'深色背景'**
  String get settingsBackgroundDarkColor;

  /// No description provided for @settingsBackgroundColor.
  ///
  /// In zh, this message translates to:
  /// **'画布背景色'**
  String get settingsBackgroundColor;

  /// No description provided for @settingsShadowIntensity.
  ///
  /// In zh, this message translates to:
  /// **'界面阴影'**
  String get settingsShadowIntensity;

  /// No description provided for @shadowIntensitySubtle.
  ///
  /// In zh, this message translates to:
  /// **'轻柔'**
  String get shadowIntensitySubtle;

  /// No description provided for @shadowIntensityElevated.
  ///
  /// In zh, this message translates to:
  /// **'立体'**
  String get shadowIntensityElevated;

  /// No description provided for @settingsSurfaceBorders.
  ///
  /// In zh, this message translates to:
  /// **'界面描边'**
  String get settingsSurfaceBorders;

  /// No description provided for @settingsGlassEffect.
  ///
  /// In zh, this message translates to:
  /// **'玻璃效果'**
  String get settingsGlassEffect;

  /// No description provided for @settingsReduceMotion.
  ///
  /// In zh, this message translates to:
  /// **'减少动画'**
  String get settingsReduceMotion;

  /// No description provided for @settingsDisableHaptics.
  ///
  /// In zh, this message translates to:
  /// **'关闭振动'**
  String get settingsDisableHaptics;

  /// No description provided for @colorPickerTitle.
  ///
  /// In zh, this message translates to:
  /// **'选择颜色'**
  String get colorPickerTitle;

  /// No description provided for @colorPickerHue.
  ///
  /// In zh, this message translates to:
  /// **'色相'**
  String get colorPickerHue;

  /// No description provided for @colorPickerSaturation.
  ///
  /// In zh, this message translates to:
  /// **'饱和度'**
  String get colorPickerSaturation;

  /// No description provided for @colorPickerBrightness.
  ///
  /// In zh, this message translates to:
  /// **'明度'**
  String get colorPickerBrightness;

  /// No description provided for @colorPickerPresets.
  ///
  /// In zh, this message translates to:
  /// **'预设颜色'**
  String get colorPickerPresets;

  /// No description provided for @colorPickerHexInvalid.
  ///
  /// In zh, this message translates to:
  /// **'色值格式无效，请输入 #RRGGBB'**
  String get colorPickerHexInvalid;

  /// No description provided for @settingsLanguage.
  ///
  /// In zh, this message translates to:
  /// **'语言'**
  String get settingsLanguage;

  /// No description provided for @localeChinese.
  ///
  /// In zh, this message translates to:
  /// **'中文'**
  String get localeChinese;

  /// No description provided for @localeEnglish.
  ///
  /// In zh, this message translates to:
  /// **'English'**
  String get localeEnglish;

  /// No description provided for @settingsUiZoom.
  ///
  /// In zh, this message translates to:
  /// **'界面缩放'**
  String get settingsUiZoom;

  /// No description provided for @settingsSectionNovelaiService.
  ///
  /// In zh, this message translates to:
  /// **'NovelAI 服务'**
  String get settingsSectionNovelaiService;

  /// No description provided for @settingsAddApiKey.
  ///
  /// In zh, this message translates to:
  /// **'添加 Key'**
  String get settingsAddApiKey;

  /// No description provided for @settingsApiKeyNameHint.
  ///
  /// In zh, this message translates to:
  /// **'备注名（选填）'**
  String get settingsApiKeyNameHint;

  /// No description provided for @settingsApiKeyActiveBadge.
  ///
  /// In zh, this message translates to:
  /// **'当前'**
  String get settingsApiKeyActiveBadge;

  /// No description provided for @settingsApiKeyDefaultLabel.
  ///
  /// In zh, this message translates to:
  /// **'账号 {index}'**
  String settingsApiKeyDefaultLabel(int index);

  /// No description provided for @settingsApiKeySetActiveTooltip.
  ///
  /// In zh, this message translates to:
  /// **'切换为此 Key'**
  String get settingsApiKeySetActiveTooltip;

  /// No description provided for @settingsApiKeyDeleteTooltip.
  ///
  /// In zh, this message translates to:
  /// **'删除 Key'**
  String get settingsApiKeyDeleteTooltip;

  /// No description provided for @settingsFetchAllAccountInfo.
  ///
  /// In zh, this message translates to:
  /// **'刷新点数与体力'**
  String get settingsFetchAllAccountInfo;

  /// No description provided for @settingsApiKeyFetchFailed.
  ///
  /// In zh, this message translates to:
  /// **'获取失败'**
  String get settingsApiKeyFetchFailed;

  /// No description provided for @settingsSectionWebSearch.
  ///
  /// In zh, this message translates to:
  /// **'网络搜索'**
  String get settingsSectionWebSearch;

  /// No description provided for @settingsAnySearchKeyTitle.
  ///
  /// In zh, this message translates to:
  /// **'AnySearch API Key'**
  String get settingsAnySearchKeyTitle;

  /// No description provided for @settingsImageSaveTemplateTitle.
  ///
  /// In zh, this message translates to:
  /// **'图片命名模板'**
  String get settingsImageSaveTemplateTitle;

  /// No description provided for @settingsImageSaveTemplatePreview.
  ///
  /// In zh, this message translates to:
  /// **'路径示例（相对于存储目录）'**
  String get settingsImageSaveTemplatePreview;

  /// No description provided for @settingsImageSaveInsertMacro.
  ///
  /// In zh, this message translates to:
  /// **'插入宏'**
  String get settingsImageSaveInsertMacro;

  /// No description provided for @settingsImageSavePreset.
  ///
  /// In zh, this message translates to:
  /// **'套用示例'**
  String get settingsImageSavePreset;

  /// No description provided for @settingsImageSaveDefault.
  ///
  /// In zh, this message translates to:
  /// **'默认'**
  String get settingsImageSaveDefault;

  /// No description provided for @settingsImageSaveByDate.
  ///
  /// In zh, this message translates to:
  /// **'按日期'**
  String get settingsImageSaveByDate;

  /// No description provided for @settingsImageSaveByModel.
  ///
  /// In zh, this message translates to:
  /// **'按月份与模型'**
  String get settingsImageSaveByModel;

  /// No description provided for @settingsImageSaveInvalidMacro.
  ///
  /// In zh, this message translates to:
  /// **'宏名称或日期格式无效，或花括号未配对。请从“插入宏”选择。'**
  String get settingsImageSaveInvalidMacro;

  /// No description provided for @settingsImageSaveInvalidPath.
  ///
  /// In zh, this message translates to:
  /// **'请使用相对路径；不能含空目录、..、绝对路径、非法字符或使用 cache / board_refs 根子目录。'**
  String get settingsImageSaveInvalidPath;

  /// No description provided for @settingsImageSaveTooLong.
  ///
  /// In zh, this message translates to:
  /// **'模板最多 512 个字符，最多 7 层子目录。'**
  String get settingsImageSaveTooLong;

  /// No description provided for @settingsSaveDirTitle.
  ///
  /// In zh, this message translates to:
  /// **'本地存储目录'**
  String get settingsSaveDirTitle;

  /// No description provided for @settingsAndroidSaveDirSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'图片与历史保存在应用私有目录，重启后保留。长按图片选择保存到文件夹可写入公共 Pictures 目录；开启同步导出到系统图库后自动保存也会写入。卸载应用会删除应用内图片。'**
  String get settingsAndroidSaveDirSubtitle;

  /// No description provided for @settingsSaveDirHint.
  ///
  /// In zh, this message translates to:
  /// **'存储路径...'**
  String get settingsSaveDirHint;

  /// No description provided for @settingsChooseButton.
  ///
  /// In zh, this message translates to:
  /// **'选择'**
  String get settingsChooseButton;

  /// No description provided for @settingsAutoSaveTitle.
  ///
  /// In zh, this message translates to:
  /// **'自动保存生成图片'**
  String get settingsAutoSaveTitle;

  /// No description provided for @settingsGalleryExportTitle.
  ///
  /// In zh, this message translates to:
  /// **'同步导出到系统图库'**
  String get settingsGalleryExportTitle;

  /// No description provided for @settingsExportFolderTitle.
  ///
  /// In zh, this message translates to:
  /// **'导出文件夹'**
  String get settingsExportFolderTitle;

  /// No description provided for @settingsExportFolderNone.
  ///
  /// In zh, this message translates to:
  /// **'未选择，默认写入系统图库 Pictures/NovelAI'**
  String get settingsExportFolderNone;

  /// No description provided for @settingsExportFolderSelected.
  ///
  /// In zh, this message translates to:
  /// **'已选择：{name}'**
  String settingsExportFolderSelected(Object name);

  /// No description provided for @settingsExportFolderClear.
  ///
  /// In zh, this message translates to:
  /// **'清除'**
  String get settingsExportFolderClear;

  /// No description provided for @settingsStreamPreviewTitle.
  ///
  /// In zh, this message translates to:
  /// **'实时生图预览'**
  String get settingsStreamPreviewTitle;

  /// No description provided for @settingsImagePersistenceTitle.
  ///
  /// In zh, this message translates to:
  /// **'重启后保留图片历史'**
  String get settingsImagePersistenceTitle;

  /// No description provided for @settingsMaxImagesTitle.
  ///
  /// In zh, this message translates to:
  /// **'历史图片保留上限'**
  String get settingsMaxImagesTitle;

  /// No description provided for @settingsImageCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 张'**
  String settingsImageCount(int count);

  /// No description provided for @settingsSectionTagAutocomplete.
  ///
  /// In zh, this message translates to:
  /// **'Danbooru 标签补全'**
  String get settingsSectionTagAutocomplete;

  /// No description provided for @settingsTagAutocompleteTitle.
  ///
  /// In zh, this message translates to:
  /// **'标签自动补全'**
  String get settingsTagAutocompleteTitle;

  /// No description provided for @settingsDictUpdateTitle.
  ///
  /// In zh, this message translates to:
  /// **'词库在线更新'**
  String get settingsDictUpdateTitle;

  /// No description provided for @settingsDictUpdateNowButton.
  ///
  /// In zh, this message translates to:
  /// **'立即更新'**
  String get settingsDictUpdateNowButton;

  /// No description provided for @settingsDictAutoCheckTitle.
  ///
  /// In zh, this message translates to:
  /// **'启动时自动检查更新'**
  String get settingsDictAutoCheckTitle;

  /// No description provided for @settingsTagTranslationsTitle.
  ///
  /// In zh, this message translates to:
  /// **'显示标签中文释义'**
  String get settingsTagTranslationsTitle;

  /// No description provided for @settingsTagColorsTitle.
  ///
  /// In zh, this message translates to:
  /// **'标签分类着色高亮'**
  String get settingsTagColorsTitle;

  /// No description provided for @dictOnlineInfo.
  ///
  /// In zh, this message translates to:
  /// **'在线词库 {count} 条 · 更新于 {date}'**
  String dictOnlineInfo(int count, String date);

  /// No description provided for @dictBuiltinInfo.
  ///
  /// In zh, this message translates to:
  /// **'内置词库 {count} 条'**
  String dictBuiltinInfo(int count);

  /// No description provided for @dictBuiltinLoading.
  ///
  /// In zh, this message translates to:
  /// **'内置词库 (加载中)'**
  String get dictBuiltinLoading;

  /// No description provided for @settingsSectionProtection.
  ///
  /// In zh, this message translates to:
  /// **'保护'**
  String get settingsSectionProtection;

  /// No description provided for @settingsOpusTitle.
  ///
  /// In zh, this message translates to:
  /// **'Opus 免点数保护'**
  String get settingsOpusTitle;

  /// No description provided for @dictUpdateFailed.
  ///
  /// In zh, this message translates to:
  /// **'更新失败: {error}'**
  String dictUpdateFailed(String error);

  /// No description provided for @settingsModelSettings.
  ///
  /// In zh, this message translates to:
  /// **'模型设置'**
  String get settingsModelSettings;

  /// No description provided for @settingsDeleteModel.
  ///
  /// In zh, this message translates to:
  /// **'删除模型'**
  String get settingsDeleteModel;

  /// No description provided for @settingsModelBadgeThinking.
  ///
  /// In zh, this message translates to:
  /// **'思考'**
  String get settingsModelBadgeThinking;

  /// No description provided for @settingsModelBadgeMultimodal.
  ///
  /// In zh, this message translates to:
  /// **'多模态'**
  String get settingsModelBadgeMultimodal;

  /// No description provided for @settingsModelBadgeImageOutput.
  ///
  /// In zh, this message translates to:
  /// **'绘图'**
  String get settingsModelBadgeImageOutput;

  /// No description provided for @settingsModelBadgeContext.
  ///
  /// In zh, this message translates to:
  /// **'{tokens} 上下文'**
  String settingsModelBadgeContext(String tokens);

  /// No description provided for @settingsAddModel.
  ///
  /// In zh, this message translates to:
  /// **'添加模型'**
  String get settingsAddModel;

  /// No description provided for @settingsModelIdEmptyError.
  ///
  /// In zh, this message translates to:
  /// **'模型 ID 不能为空'**
  String get settingsModelIdEmptyError;

  /// No description provided for @settingsModelDisplayName.
  ///
  /// In zh, this message translates to:
  /// **'显示名称'**
  String get settingsModelDisplayName;

  /// No description provided for @settingsModelDisplayNameHint.
  ///
  /// In zh, this message translates to:
  /// **'如 DeepSeek R1'**
  String get settingsModelDisplayNameHint;

  /// No description provided for @settingsModelId.
  ///
  /// In zh, this message translates to:
  /// **'模型 ID'**
  String get settingsModelId;

  /// No description provided for @settingsModelIdHint.
  ///
  /// In zh, this message translates to:
  /// **'发送给 API 的模型标识'**
  String get settingsModelIdHint;

  /// No description provided for @settingsModelTemperature.
  ///
  /// In zh, this message translates to:
  /// **'温度'**
  String get settingsModelTemperature;

  /// No description provided for @settingsModelReasoning.
  ///
  /// In zh, this message translates to:
  /// **'深度思考'**
  String get settingsModelReasoning;

  /// No description provided for @settingsModelThinkingEffort.
  ///
  /// In zh, this message translates to:
  /// **'思考等级'**
  String get settingsModelThinkingEffort;

  /// No description provided for @settingsModelMultimodal.
  ///
  /// In zh, this message translates to:
  /// **'多模态 (图像输入)'**
  String get settingsModelMultimodal;

  /// No description provided for @settingsModelImageOutput.
  ///
  /// In zh, this message translates to:
  /// **'图像输出'**
  String get settingsModelImageOutput;

  /// No description provided for @settingsModelContextWindow.
  ///
  /// In zh, this message translates to:
  /// **'上下文窗口 (tokens)'**
  String get settingsModelContextWindow;

  /// No description provided for @settingsModelMaxTokens.
  ///
  /// In zh, this message translates to:
  /// **'最大输出 (tokens)'**
  String get settingsModelMaxTokens;

  /// No description provided for @settingsAdd.
  ///
  /// In zh, this message translates to:
  /// **'添加'**
  String get settingsAdd;

  /// No description provided for @settingsCustomProviderDefaultName.
  ///
  /// In zh, this message translates to:
  /// **'自定义供应商'**
  String get settingsCustomProviderDefaultName;

  /// No description provided for @settingsNewProviderDefaultName.
  ///
  /// In zh, this message translates to:
  /// **'新供应商 {index}'**
  String settingsNewProviderDefaultName(int index);

  /// No description provided for @settingsFetchModelsEnterBaseUrl.
  ///
  /// In zh, this message translates to:
  /// **'请先填写有效的 API 基础 URL'**
  String get settingsFetchModelsEnterBaseUrl;

  /// No description provided for @settingsFetchModelsSuccess.
  ///
  /// In zh, this message translates to:
  /// **'已获取 {count} 个模型'**
  String settingsFetchModelsSuccess(int count);

  /// No description provided for @settingsFetchModelsSuccessWithEnriched.
  ///
  /// In zh, this message translates to:
  /// **'已获取 {count} 个模型，其中 {enrichedCount} 个已补全 models.dev 参数信息'**
  String settingsFetchModelsSuccessWithEnriched(int count, int enrichedCount);

  /// No description provided for @settingsEndpointUrlNotConfigured.
  ///
  /// In zh, this message translates to:
  /// **'未配置 URL'**
  String get settingsEndpointUrlNotConfigured;

  /// No description provided for @settingsSectionModels.
  ///
  /// In zh, this message translates to:
  /// **'模型列表'**
  String get settingsSectionModels;

  /// No description provided for @settingsSectionImageEdit.
  ///
  /// In zh, this message translates to:
  /// **'AI 图像编辑'**
  String get settingsSectionImageEdit;

  /// No description provided for @settingsDeleteCurrentProviderTooltip.
  ///
  /// In zh, this message translates to:
  /// **'删除当前供应商'**
  String get settingsDeleteCurrentProviderTooltip;

  /// No description provided for @settingsProviderName.
  ///
  /// In zh, this message translates to:
  /// **'供应商名称'**
  String get settingsProviderName;

  /// No description provided for @settingsProviderNameHint.
  ///
  /// In zh, this message translates to:
  /// **'如 DeepSeek / OpenAI / 本地 Ollama'**
  String get settingsProviderNameHint;

  /// No description provided for @settingsApiEndpointAndProtocol.
  ///
  /// In zh, this message translates to:
  /// **'API 接口与协议'**
  String get settingsApiEndpointAndProtocol;

  /// No description provided for @settingsLlmApiKeyTitle.
  ///
  /// In zh, this message translates to:
  /// **'LLM API Key'**
  String get settingsLlmApiKeyTitle;

  /// No description provided for @settingsThinkingParamFormat.
  ///
  /// In zh, this message translates to:
  /// **'思考参数格式'**
  String get settingsThinkingParamFormat;

  /// No description provided for @settingsFetchingModels.
  ///
  /// In zh, this message translates to:
  /// **'获取中...'**
  String get settingsFetchingModels;

  /// No description provided for @settingsFetchModelsOnline.
  ///
  /// In zh, this message translates to:
  /// **'在线获取模型'**
  String get settingsFetchModelsOnline;

  /// No description provided for @settingsImageEditModelTitle.
  ///
  /// In zh, this message translates to:
  /// **'图像模型'**
  String get settingsImageEditModelTitle;

  /// No description provided for @settingsDropdownNoModelSelected.
  ///
  /// In zh, this message translates to:
  /// **'未选择模型'**
  String get settingsDropdownNoModelSelected;

  /// No description provided for @settingsImageEditUnrecognizedModel.
  ///
  /// In zh, this message translates to:
  /// **'{modelId}（未识别为图像模型）'**
  String settingsImageEditUnrecognizedModel(String modelId);

  /// No description provided for @settingsSearchModelHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索模型名称或 ID'**
  String get settingsSearchModelHint;

  /// No description provided for @settingsModelSortDefault.
  ///
  /// In zh, this message translates to:
  /// **'原始顺序'**
  String get settingsModelSortDefault;

  /// No description provided for @settingsModelSortNameAsc.
  ///
  /// In zh, this message translates to:
  /// **'名称 A-Z'**
  String get settingsModelSortNameAsc;

  /// No description provided for @settingsModelSortNameDesc.
  ///
  /// In zh, this message translates to:
  /// **'名称 Z-A'**
  String get settingsModelSortNameDesc;

  /// No description provided for @settingsModelSortContextDesc.
  ///
  /// In zh, this message translates to:
  /// **'上下文从大到小'**
  String get settingsModelSortContextDesc;

  /// No description provided for @settingsModelSortMaxTokensDesc.
  ///
  /// In zh, this message translates to:
  /// **'最大输出从大到小'**
  String get settingsModelSortMaxTokensDesc;

  /// No description provided for @settingsModelSortThinkingFirst.
  ///
  /// In zh, this message translates to:
  /// **'思考优先'**
  String get settingsModelSortThinkingFirst;

  /// No description provided for @settingsModelSortMultimodalFirst.
  ///
  /// In zh, this message translates to:
  /// **'多模态优先'**
  String get settingsModelSortMultimodalFirst;

  /// No description provided for @settingsModelSortImageOutputFirst.
  ///
  /// In zh, this message translates to:
  /// **'图像模型优先'**
  String get settingsModelSortImageOutputFirst;

  /// No description provided for @settingsFilterImageOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅图像模型'**
  String get settingsFilterImageOnly;

  /// No description provided for @settingsFilterImageOnlyTooltip.
  ///
  /// In zh, this message translates to:
  /// **'仅显示支持图像输出的模型'**
  String get settingsFilterImageOnlyTooltip;

  /// No description provided for @settingsModelCount.
  ///
  /// In zh, this message translates to:
  /// **'{current} / {total} 个模型'**
  String settingsModelCount(int current, int total);

  /// No description provided for @settingsNoModelsInProvider.
  ///
  /// In zh, this message translates to:
  /// **'当前供应商暂无模型'**
  String get settingsNoModelsInProvider;

  /// No description provided for @settingsNoMatchingImageModels.
  ///
  /// In zh, this message translates to:
  /// **'当前供应商暂无支持生图的模型'**
  String get settingsNoMatchingImageModels;

  /// No description provided for @settingsExportFolderPickFailed.
  ///
  /// In zh, this message translates to:
  /// **'选择导出文件夹失败'**
  String get settingsExportFolderPickFailed;

  /// No description provided for @settingsNoMatchingModels.
  ///
  /// In zh, this message translates to:
  /// **'没有匹配 \"{query}\" 的模型'**
  String settingsNoMatchingModels(String query);

  /// No description provided for @settingsBadgeBuiltin.
  ///
  /// In zh, this message translates to:
  /// **'内置'**
  String get settingsBadgeBuiltin;

  /// No description provided for @settingsSectionPresetProfile.
  ///
  /// In zh, this message translates to:
  /// **'预设信息与系统提示词'**
  String get settingsSectionPresetProfile;

  /// No description provided for @settingsSectionAvailableSkills.
  ///
  /// In zh, this message translates to:
  /// **'可用技能'**
  String get settingsSectionAvailableSkills;

  /// No description provided for @settingsSectionEnabledTools.
  ///
  /// In zh, this message translates to:
  /// **'启用的工具'**
  String get settingsSectionEnabledTools;

  /// No description provided for @settingsSectionModifiableParams.
  ///
  /// In zh, this message translates to:
  /// **'可修改的参数'**
  String get settingsSectionModifiableParams;

  /// No description provided for @presetBadgeActiveDefault.
  ///
  /// In zh, this message translates to:
  /// **'当前默认'**
  String get presetBadgeActiveDefault;

  /// No description provided for @presetSetAsActiveDefault.
  ///
  /// In zh, this message translates to:
  /// **'设为当前默认'**
  String get presetSetAsActiveDefault;

  /// No description provided for @presetDeleteTooltip.
  ///
  /// In zh, this message translates to:
  /// **'删除此预设'**
  String get presetDeleteTooltip;

  /// No description provided for @presetDefaultCustomName.
  ///
  /// In zh, this message translates to:
  /// **'自定义预设'**
  String get presetDefaultCustomName;

  /// No description provided for @presetNewName.
  ///
  /// In zh, this message translates to:
  /// **'新预设 {index}'**
  String presetNewName(int index);

  /// No description provided for @presetNewDescription.
  ///
  /// In zh, this message translates to:
  /// **'自定义 Agent 预设描述'**
  String get presetNewDescription;

  /// No description provided for @presetNewSystemPrompt.
  ///
  /// In zh, this message translates to:
  /// **'你是由 SaltToast 驱动的绘画创作助手。'**
  String get presetNewSystemPrompt;

  /// No description provided for @presetDuplicateName.
  ///
  /// In zh, this message translates to:
  /// **'{name} (副本)'**
  String presetDuplicateName(String name);

  /// No description provided for @presetExportSkillSuccess.
  ///
  /// In zh, this message translates to:
  /// **'已导出技能包 {name}'**
  String presetExportSkillSuccess(String name);

  /// No description provided for @presetBuiltinNotice.
  ///
  /// In zh, this message translates to:
  /// **'内置预设为出厂定义，每次启动以代码为准自动刷新，不支持直接修改。需要定制请先点击「复制」生成副本。'**
  String get presetBuiltinNotice;

  /// No description provided for @presetDisplayName.
  ///
  /// In zh, this message translates to:
  /// **'预设显示名称'**
  String get presetDisplayName;

  /// No description provided for @presetDisplayNameHint.
  ///
  /// In zh, this message translates to:
  /// **'如 NovelAI 绘图助手'**
  String get presetDisplayNameHint;

  /// No description provided for @presetDescription.
  ///
  /// In zh, this message translates to:
  /// **'预设描述'**
  String get presetDescription;

  /// No description provided for @presetDescriptionHint.
  ///
  /// In zh, this message translates to:
  /// **'如：支持自然语言与标签构词、参数调节...'**
  String get presetDescriptionHint;

  /// No description provided for @presetSystemPrompt.
  ///
  /// In zh, this message translates to:
  /// **'系统提示词'**
  String get presetSystemPrompt;

  /// No description provided for @presetSystemPromptHint.
  ///
  /// In zh, this message translates to:
  /// **'输入 AI 助手的核心人设与工作流指引...'**
  String get presetSystemPromptHint;

  /// No description provided for @presetParamPrompt.
  ///
  /// In zh, this message translates to:
  /// **'提示词'**
  String get presetParamPrompt;

  /// No description provided for @presetParamWidth.
  ///
  /// In zh, this message translates to:
  /// **'宽度'**
  String get presetParamWidth;

  /// No description provided for @presetParamHeight.
  ///
  /// In zh, this message translates to:
  /// **'高度'**
  String get presetParamHeight;

  /// No description provided for @presetParamScale.
  ///
  /// In zh, this message translates to:
  /// **'提示词引导'**
  String get presetParamScale;

  /// No description provided for @presetParamCfgRescale.
  ///
  /// In zh, this message translates to:
  /// **'CFG Rescale'**
  String get presetParamCfgRescale;

  /// No description provided for @presetParamQualityPreset.
  ///
  /// In zh, this message translates to:
  /// **'质量标签'**
  String get presetParamQualityPreset;

  /// No description provided for @presetParamCharacterAiPosition.
  ///
  /// In zh, this message translates to:
  /// **'角色定位模式'**
  String get presetParamCharacterAiPosition;

  /// No description provided for @skillTooltipExport.
  ///
  /// In zh, this message translates to:
  /// **'导出技能包 (.zip)'**
  String get skillTooltipExport;

  /// No description provided for @skillTooltipEdit.
  ///
  /// In zh, this message translates to:
  /// **'查看与编辑技能'**
  String get skillTooltipEdit;

  /// No description provided for @skillTooltipDelete.
  ///
  /// In zh, this message translates to:
  /// **'删除技能'**
  String get skillTooltipDelete;

  /// No description provided for @skillNoDescription.
  ///
  /// In zh, this message translates to:
  /// **'暂无描述'**
  String get skillNoDescription;

  /// No description provided for @skillDialogImportTitle.
  ///
  /// In zh, this message translates to:
  /// **'导入技能'**
  String get skillDialogImportTitle;

  /// No description provided for @skillDialogNewTitle.
  ///
  /// In zh, this message translates to:
  /// **'新建技能'**
  String get skillDialogNewTitle;

  /// No description provided for @skillDialogEditTitle.
  ///
  /// In zh, this message translates to:
  /// **'编辑技能 ({name})'**
  String skillDialogEditTitle(String name);

  /// No description provided for @skillEditorTabStructured.
  ///
  /// In zh, this message translates to:
  /// **'结构化编辑'**
  String get skillEditorTabStructured;

  /// No description provided for @skillEditorTabRaw.
  ///
  /// In zh, this message translates to:
  /// **'SKILL.md 源码'**
  String get skillEditorTabRaw;

  /// No description provided for @skillCopySkillMd.
  ///
  /// In zh, this message translates to:
  /// **'复制 SKILL.md'**
  String get skillCopySkillMd;

  /// No description provided for @skillCopySuccess.
  ///
  /// In zh, this message translates to:
  /// **'已复制标准 SKILL.md 内容至剪贴板'**
  String get skillCopySuccess;

  /// No description provided for @skillSave.
  ///
  /// In zh, this message translates to:
  /// **'保存技能'**
  String get skillSave;

  /// No description provided for @skillFieldIdHint.
  ///
  /// In zh, this message translates to:
  /// **'如 v5-architect'**
  String get skillFieldIdHint;

  /// No description provided for @skillFieldNameHint.
  ///
  /// In zh, this message translates to:
  /// **'如 NovelAI 提示词与排版'**
  String get skillFieldNameHint;

  /// No description provided for @skillFieldDescription.
  ///
  /// In zh, this message translates to:
  /// **'技能描述'**
  String get skillFieldDescription;

  /// No description provided for @skillFieldDescriptionHint.
  ///
  /// In zh, this message translates to:
  /// **'简要说明该技能擅长处理的任务场景...'**
  String get skillFieldDescriptionHint;

  /// No description provided for @skillFieldPrompt.
  ///
  /// In zh, this message translates to:
  /// **'技能指令'**
  String get skillFieldPrompt;

  /// No description provided for @skillFieldDisableInvocation.
  ///
  /// In zh, this message translates to:
  /// **'禁止自动调用'**
  String get skillFieldDisableInvocation;

  /// No description provided for @skillFieldPromptHint.
  ///
  /// In zh, this message translates to:
  /// **'输入该技能加载后生效的完整提示词与规范...'**
  String get skillFieldPromptHint;

  /// No description provided for @skillImportFile.
  ///
  /// In zh, this message translates to:
  /// **'选择文件 (.zip / .skill / .md)'**
  String get skillImportFile;

  /// No description provided for @skillImportFolder.
  ///
  /// In zh, this message translates to:
  /// **'选择技能文件夹'**
  String get skillImportFolder;

  /// No description provided for @skillImportPaste.
  ///
  /// In zh, this message translates to:
  /// **'粘贴 SKILL.md'**
  String get skillImportPaste;

  /// No description provided for @skillPackageFiles.
  ///
  /// In zh, this message translates to:
  /// **'配套文件：{count} 个'**
  String skillPackageFiles(int count);

  /// No description provided for @skillDuplicateId.
  ///
  /// In zh, this message translates to:
  /// **'技能标识 {id} 已存在，请修改标识后再导入。'**
  String skillDuplicateId(String id);

  /// No description provided for @skillOperationFailed.
  ///
  /// In zh, this message translates to:
  /// **'技能操作失败：{error}'**
  String skillOperationFailed(String error);

  /// No description provided for @skillImportedEnableHint.
  ///
  /// In zh, this message translates to:
  /// **'技能已导入。内置预设只读，请复制预设后勾选此技能。'**
  String get skillImportedEnableHint;

  /// No description provided for @skillIdEmptyError.
  ///
  /// In zh, this message translates to:
  /// **'技能标识不能为空'**
  String get skillIdEmptyError;

  /// No description provided for @toolTooltipEdit.
  ///
  /// In zh, this message translates to:
  /// **'编辑工具'**
  String get toolTooltipEdit;

  /// No description provided for @toolTooltipInspectSchema.
  ///
  /// In zh, this message translates to:
  /// **'查看 Schema'**
  String get toolTooltipInspectSchema;

  /// No description provided for @toolNoDescription.
  ///
  /// In zh, this message translates to:
  /// **'暂无工具描述'**
  String get toolNoDescription;

  /// No description provided for @toolDialogSchemaTitle.
  ///
  /// In zh, this message translates to:
  /// **'工具 Schema ({label})'**
  String toolDialogSchemaTitle(String label);

  /// No description provided for @toolDialogNewTitle.
  ///
  /// In zh, this message translates to:
  /// **'新建自定义工具'**
  String get toolDialogNewTitle;

  /// No description provided for @toolDialogEditTitle.
  ///
  /// In zh, this message translates to:
  /// **'编辑自定义工具 ({label})'**
  String toolDialogEditTitle(String label);

  /// No description provided for @toolFieldId.
  ///
  /// In zh, this message translates to:
  /// **'标识'**
  String get toolFieldId;

  /// No description provided for @toolFieldIdHint.
  ///
  /// In zh, this message translates to:
  /// **'如 custom_tool'**
  String get toolFieldIdHint;

  /// No description provided for @toolFieldName.
  ///
  /// In zh, this message translates to:
  /// **'名称'**
  String get toolFieldName;

  /// No description provided for @toolFieldNameHint.
  ///
  /// In zh, this message translates to:
  /// **'如 自定义工具'**
  String get toolFieldNameHint;

  /// No description provided for @toolFieldDescription.
  ///
  /// In zh, this message translates to:
  /// **'工具描述'**
  String get toolFieldDescription;

  /// No description provided for @toolFieldDescriptionHint.
  ///
  /// In zh, this message translates to:
  /// **'清楚描述该工具的作用与使用时机...'**
  String get toolFieldDescriptionHint;

  /// No description provided for @toolFieldSchema.
  ///
  /// In zh, this message translates to:
  /// **'参数 Schema'**
  String get toolFieldSchema;

  /// No description provided for @toolCopySchema.
  ///
  /// In zh, this message translates to:
  /// **'复制 Schema'**
  String get toolCopySchema;

  /// No description provided for @toolCopySchemaSuccess.
  ///
  /// In zh, this message translates to:
  /// **'已复制 Schema JSON 至剪贴板'**
  String get toolCopySchemaSuccess;

  /// No description provided for @toolFieldOutputTemplate.
  ///
  /// In zh, this message translates to:
  /// **'输出模板'**
  String get toolFieldOutputTemplate;

  /// No description provided for @toolFieldOutputTemplateHint.
  ///
  /// In zh, this message translates to:
  /// **'如：执行完成，结果：{placeholder}'**
  String toolFieldOutputTemplateHint(String placeholder);

  /// No description provided for @toolSave.
  ///
  /// In zh, this message translates to:
  /// **'保存工具'**
  String get toolSave;

  /// No description provided for @toolNameEmptyError.
  ///
  /// In zh, this message translates to:
  /// **'工具名称不能为空'**
  String get toolNameEmptyError;

  /// No description provided for @toolSchemaParseError.
  ///
  /// In zh, this message translates to:
  /// **'Schema JSON 解析失败: {error}'**
  String toolSchemaParseError(String error);

  /// No description provided for @settingsSaveButton.
  ///
  /// In zh, this message translates to:
  /// **'保存设置'**
  String get settingsSaveButton;

  /// No description provided for @settingsSectionModelAndSampler.
  ///
  /// In zh, this message translates to:
  /// **'模型与采样器'**
  String get settingsSectionModelAndSampler;

  /// No description provided for @settingsDefaultModelTitle.
  ///
  /// In zh, this message translates to:
  /// **'默认生图模型'**
  String get settingsDefaultModelTitle;

  /// No description provided for @settingsDefaultSamplerTitle.
  ///
  /// In zh, this message translates to:
  /// **'默认采样器'**
  String get settingsDefaultSamplerTitle;

  /// No description provided for @settingsDefaultNoiseScheduleTitle.
  ///
  /// In zh, this message translates to:
  /// **'默认噪声调度'**
  String get settingsDefaultNoiseScheduleTitle;

  /// No description provided for @settingsSectionDefaultStepsAndScale.
  ///
  /// In zh, this message translates to:
  /// **'默认步数与提示词引导'**
  String get settingsSectionDefaultStepsAndScale;

  /// No description provided for @settingsDefaultStepsTitle.
  ///
  /// In zh, this message translates to:
  /// **'步数'**
  String get settingsDefaultStepsTitle;

  /// No description provided for @settingsDefaultScaleTitle.
  ///
  /// In zh, this message translates to:
  /// **'提示词引导'**
  String get settingsDefaultScaleTitle;

  /// No description provided for @settingsSectionAgentLoop.
  ///
  /// In zh, this message translates to:
  /// **'执行限制'**
  String get settingsSectionAgentLoop;

  /// No description provided for @settingsAgentMaxRetriesTitle.
  ///
  /// In zh, this message translates to:
  /// **'错误自动重试次数'**
  String get settingsAgentMaxRetriesTitle;

  /// No description provided for @settingsSectionUsageBill.
  ///
  /// In zh, this message translates to:
  /// **'用量账单'**
  String get settingsSectionUsageBill;

  /// No description provided for @billPeriodToday.
  ///
  /// In zh, this message translates to:
  /// **'今天'**
  String get billPeriodToday;

  /// No description provided for @billPeriodLast7Days.
  ///
  /// In zh, this message translates to:
  /// **'近 7 天'**
  String get billPeriodLast7Days;

  /// No description provided for @billPeriodLast30Days.
  ///
  /// In zh, this message translates to:
  /// **'近 30 天'**
  String get billPeriodLast30Days;

  /// No description provided for @billEmptyRecords.
  ///
  /// In zh, this message translates to:
  /// **'该周期内暂无用量记录'**
  String get billEmptyRecords;

  /// No description provided for @billTableHeaderRequests.
  ///
  /// In zh, this message translates to:
  /// **'请求数'**
  String get billTableHeaderRequests;

  /// No description provided for @billTableHeaderOutput.
  ///
  /// In zh, this message translates to:
  /// **'输出'**
  String get billTableHeaderOutput;

  /// No description provided for @billTableHeaderCacheRead.
  ///
  /// In zh, this message translates to:
  /// **'缓存读'**
  String get billTableHeaderCacheRead;

  /// No description provided for @billTableHeaderHitRate.
  ///
  /// In zh, this message translates to:
  /// **'命中率'**
  String get billTableHeaderHitRate;

  /// No description provided for @billTableHeaderTotal.
  ///
  /// In zh, this message translates to:
  /// **'总计'**
  String get billTableHeaderTotal;

  /// No description provided for @billTabModelUsage.
  ///
  /// In zh, this message translates to:
  /// **'模型用量'**
  String get billTabModelUsage;

  /// No description provided for @billTabImageStats.
  ///
  /// In zh, this message translates to:
  /// **'生图统计'**
  String get billTabImageStats;

  /// No description provided for @billFilterAllProviders.
  ///
  /// In zh, this message translates to:
  /// **'全部供应商'**
  String get billFilterAllProviders;

  /// No description provided for @billFilterAllSources.
  ///
  /// In zh, this message translates to:
  /// **'全部来源'**
  String get billFilterAllSources;

  /// No description provided for @billFilterSearchHint.
  ///
  /// In zh, this message translates to:
  /// **'筛选模型…'**
  String get billFilterSearchHint;

  /// No description provided for @billFilterEmptyRecords.
  ///
  /// In zh, this message translates to:
  /// **'当前筛选条件下无记录'**
  String get billFilterEmptyRecords;

  /// No description provided for @billFilterReset.
  ///
  /// In zh, this message translates to:
  /// **'重置筛选'**
  String get billFilterReset;

  /// No description provided for @billMetricEstimatedCost.
  ///
  /// In zh, this message translates to:
  /// **'预估金额'**
  String get billMetricEstimatedCost;

  /// No description provided for @billMetricUnpricedCount.
  ///
  /// In zh, this message translates to:
  /// **'含 {count} 项未定价'**
  String billMetricUnpricedCount(int count);

  /// No description provided for @billMetricTotalTokens.
  ///
  /// In zh, this message translates to:
  /// **'总 Token'**
  String get billMetricTotalTokens;

  /// No description provided for @billMetricCacheHitRate.
  ///
  /// In zh, this message translates to:
  /// **'缓存命中率'**
  String get billMetricCacheHitRate;

  /// No description provided for @billCacheHitUnreportedReason.
  ///
  /// In zh, this message translates to:
  /// **'未报告缓存读数，已按 0% 命中计入'**
  String get billCacheHitUnreportedReason;

  /// No description provided for @billCacheHitPartialReason.
  ///
  /// In zh, this message translates to:
  /// **'部分请求未报告缓存读数，未报告部分已按 0% 命中计入'**
  String get billCacheHitPartialReason;

  /// No description provided for @billMetricImageTotal.
  ///
  /// In zh, this message translates to:
  /// **'总生图数'**
  String get billMetricImageTotal;

  /// No description provided for @billMetricImageOpusFree.
  ///
  /// In zh, this message translates to:
  /// **'Opus 免费'**
  String get billMetricImageOpusFree;

  /// No description provided for @billMetricImagePaidOrOther.
  ///
  /// In zh, this message translates to:
  /// **'其他 / 需点数'**
  String get billMetricImagePaidOrOther;

  /// No description provided for @billMetricImageTopSource.
  ///
  /// In zh, this message translates to:
  /// **'主要来源'**
  String get billMetricImageTopSource;

  /// No description provided for @billTableHeaderCost.
  ///
  /// In zh, this message translates to:
  /// **'金额'**
  String get billTableHeaderCost;

  /// No description provided for @billTableHeaderSource.
  ///
  /// In zh, this message translates to:
  /// **'来源'**
  String get billTableHeaderSource;

  /// No description provided for @billTableHeaderCount.
  ///
  /// In zh, this message translates to:
  /// **'次数'**
  String get billTableHeaderCount;

  /// No description provided for @billTableHeaderShare.
  ///
  /// In zh, this message translates to:
  /// **'占比'**
  String get billTableHeaderShare;

  /// No description provided for @billCostUnpriced.
  ///
  /// In zh, this message translates to:
  /// **'未定价'**
  String get billCostUnpriced;

  /// No description provided for @billImageEmptyRecords.
  ///
  /// In zh, this message translates to:
  /// **'该周期内暂无生图记录'**
  String get billImageEmptyRecords;

  /// No description provided for @billImageSourceInpaint.
  ///
  /// In zh, this message translates to:
  /// **'局部修复'**
  String get billImageSourceInpaint;

  /// No description provided for @billImageSourceUpscale.
  ///
  /// In zh, this message translates to:
  /// **'官方超分'**
  String get billImageSourceUpscale;

  /// No description provided for @billImageSourcePreview.
  ///
  /// In zh, this message translates to:
  /// **'词库预览'**
  String get billImageSourcePreview;

  /// No description provided for @billImageCountUnit.
  ///
  /// In zh, this message translates to:
  /// **'{count} 张'**
  String billImageCountUnit(int count);

  /// No description provided for @paramsSectionModel.
  ///
  /// In zh, this message translates to:
  /// **'模型'**
  String get paramsSectionModel;

  /// No description provided for @paramsEffort.
  ///
  /// In zh, this message translates to:
  /// **'算力'**
  String get paramsEffort;

  /// No description provided for @paramsEffortHigh.
  ///
  /// In zh, this message translates to:
  /// **'高'**
  String get paramsEffortHigh;

  /// No description provided for @paramsEffortMedium.
  ///
  /// In zh, this message translates to:
  /// **'中'**
  String get paramsEffortMedium;

  /// No description provided for @paramsEffortMediumHint.
  ///
  /// In zh, this message translates to:
  /// **'锁定 14 步与 Euler Ancestral，不支持调整提示词引导重缩放及自定义负面提示词；正向提示词中的负权重仍可用。'**
  String get paramsEffortMediumHint;

  /// No description provided for @promptsMediumUcLocked.
  ///
  /// In zh, this message translates to:
  /// **'中算力档使用固定负面提示词预设。此处内容会保留，切回高算力档后恢复。'**
  String get promptsMediumUcLocked;

  /// No description provided for @paramsSteps.
  ///
  /// In zh, this message translates to:
  /// **'步数'**
  String get paramsSteps;

  /// No description provided for @paramsPromptGuidance.
  ///
  /// In zh, this message translates to:
  /// **'提示词引导强度'**
  String get paramsPromptGuidance;

  /// No description provided for @paramsSectionSeed.
  ///
  /// In zh, this message translates to:
  /// **'种子'**
  String get paramsSectionSeed;

  /// No description provided for @paramsSeedHint.
  ///
  /// In zh, this message translates to:
  /// **'输入种子'**
  String get paramsSeedHint;

  /// No description provided for @paramsSeedTooltip.
  ///
  /// In zh, this message translates to:
  /// **'种子设置 ({mode} · {timing})'**
  String paramsSeedTooltip(String mode, String timing);

  /// No description provided for @paramsSeedModeRandomShort.
  ///
  /// In zh, this message translates to:
  /// **'随机'**
  String get paramsSeedModeRandomShort;

  /// No description provided for @paramsSeedModeIncreaseShort.
  ///
  /// In zh, this message translates to:
  /// **'递增'**
  String get paramsSeedModeIncreaseShort;

  /// No description provided for @paramsSeedModeFixedShort.
  ///
  /// In zh, this message translates to:
  /// **'固定'**
  String get paramsSeedModeFixedShort;

  /// No description provided for @paramsSeedTimingBefore.
  ///
  /// In zh, this message translates to:
  /// **'生成前'**
  String get paramsSeedTimingBefore;

  /// No description provided for @paramsSeedTimingAfter.
  ///
  /// In zh, this message translates to:
  /// **'生成后'**
  String get paramsSeedTimingAfter;

  /// No description provided for @paramsSectionSampler.
  ///
  /// In zh, this message translates to:
  /// **'采样器'**
  String get paramsSectionSampler;

  /// No description provided for @paramsSeedModeGroup.
  ///
  /// In zh, this message translates to:
  /// **'种子模式'**
  String get paramsSeedModeGroup;

  /// No description provided for @paramsSeedTimingGroup.
  ///
  /// In zh, this message translates to:
  /// **'更新时机'**
  String get paramsSeedTimingGroup;

  /// No description provided for @paramsSeedRandomizeNow.
  ///
  /// In zh, this message translates to:
  /// **'立即随机种子'**
  String get paramsSeedRandomizeNow;

  /// No description provided for @paramsSeedResetRandom.
  ///
  /// In zh, this message translates to:
  /// **'清空重置为随机 (-1)'**
  String get paramsSeedResetRandom;

  /// No description provided for @paramsSectionAdvanced.
  ///
  /// In zh, this message translates to:
  /// **'高级设置'**
  String get paramsSectionAdvanced;

  /// No description provided for @paramsPromptGuidanceRescale.
  ///
  /// In zh, this message translates to:
  /// **'提示词引导重缩放'**
  String get paramsPromptGuidanceRescale;

  /// No description provided for @paramsSectionNoiseSchedule.
  ///
  /// In zh, this message translates to:
  /// **'噪声调度'**
  String get paramsSectionNoiseSchedule;

  /// No description provided for @paramsStripMetadata.
  ///
  /// In zh, this message translates to:
  /// **'删除元数据'**
  String get paramsStripMetadata;

  /// No description provided for @paramsAddWatermark.
  ///
  /// In zh, this message translates to:
  /// **'添加水印'**
  String get paramsAddWatermark;

  /// No description provided for @paramsKeepOriginalImage.
  ///
  /// In zh, this message translates to:
  /// **'保持原图像'**
  String get paramsKeepOriginalImage;

  /// No description provided for @resolutionTitle.
  ///
  /// In zh, this message translates to:
  /// **'分辨率'**
  String get resolutionTitle;

  /// No description provided for @resolutionOrientationLandscape.
  ///
  /// In zh, this message translates to:
  /// **'横向'**
  String get resolutionOrientationLandscape;

  /// No description provided for @resolutionOrientationPortrait.
  ///
  /// In zh, this message translates to:
  /// **'纵向'**
  String get resolutionOrientationPortrait;

  /// No description provided for @resolutionOrientationSquare.
  ///
  /// In zh, this message translates to:
  /// **'正方形'**
  String get resolutionOrientationSquare;

  /// No description provided for @resolutionOrientationSquareDisabled.
  ///
  /// In zh, this message translates to:
  /// **'正方形（Wallpaper 暂无 1:1 比例）'**
  String get resolutionOrientationSquareDisabled;

  /// No description provided for @resolutionSwapTooltip.
  ///
  /// In zh, this message translates to:
  /// **'交换宽高'**
  String get resolutionSwapTooltip;

  /// No description provided for @watermarkPickImageFailed.
  ///
  /// In zh, this message translates to:
  /// **'选择图片失败: {error}'**
  String watermarkPickImageFailed(String error);

  /// No description provided for @watermarkPositionTopLeft.
  ///
  /// In zh, this message translates to:
  /// **'左上'**
  String get watermarkPositionTopLeft;

  /// No description provided for @watermarkPositionTopRight.
  ///
  /// In zh, this message translates to:
  /// **'右上'**
  String get watermarkPositionTopRight;

  /// No description provided for @watermarkPositionCenter.
  ///
  /// In zh, this message translates to:
  /// **'居中'**
  String get watermarkPositionCenter;

  /// No description provided for @watermarkPositionBottomLeft.
  ///
  /// In zh, this message translates to:
  /// **'左下'**
  String get watermarkPositionBottomLeft;

  /// No description provided for @watermarkPositionBottomRight.
  ///
  /// In zh, this message translates to:
  /// **'右下'**
  String get watermarkPositionBottomRight;

  /// No description provided for @watermarkSmartPositionApplied.
  ///
  /// In zh, this message translates to:
  /// **'已自动放置到细节最少的区域'**
  String get watermarkSmartPositionApplied;

  /// No description provided for @watermarkSmartPositionNoImage.
  ///
  /// In zh, this message translates to:
  /// **'画板暂无图片，无法智能选位'**
  String get watermarkSmartPositionNoImage;

  /// No description provided for @watermarkPositionTitle.
  ///
  /// In zh, this message translates to:
  /// **'位置'**
  String get watermarkPositionTitle;

  /// No description provided for @watermarkSmartPositionTooltip.
  ///
  /// In zh, this message translates to:
  /// **'智能选位：分析当前画板图像，把水印放到细节最少的区域'**
  String get watermarkSmartPositionTooltip;

  /// No description provided for @watermarkPositionPillTooltip.
  ///
  /// In zh, this message translates to:
  /// **'在画板上拖动定位水印 (或按 ESC 退出)'**
  String get watermarkPositionPillTooltip;

  /// No description provided for @watermarkPositionPillLabel.
  ///
  /// In zh, this message translates to:
  /// **'位置: {position}'**
  String watermarkPositionPillLabel(String position);

  /// No description provided for @watermarkAutoPosition.
  ///
  /// In zh, this message translates to:
  /// **'自动选位'**
  String get watermarkAutoPosition;

  /// No description provided for @watermarkAutoContrast.
  ///
  /// In zh, this message translates to:
  /// **'自动对比度'**
  String get watermarkAutoContrast;

  /// No description provided for @watermarkScalePercent.
  ///
  /// In zh, this message translates to:
  /// **'缩放 (%)'**
  String get watermarkScalePercent;

  /// No description provided for @watermarkOpacityPercent.
  ///
  /// In zh, this message translates to:
  /// **'不透明度 (%)'**
  String get watermarkOpacityPercent;

  /// No description provided for @watermarkMarginPercent.
  ///
  /// In zh, this message translates to:
  /// **'边距比例 (%)'**
  String get watermarkMarginPercent;

  /// No description provided for @watermarkBlindTitle.
  ///
  /// In zh, this message translates to:
  /// **'盲水印'**
  String get watermarkBlindTitle;

  /// No description provided for @watermarkBlindSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'不可见数字水印，可在元数据弹窗中提取'**
  String get watermarkBlindSubtitle;

  /// No description provided for @watermarkBlindTextHint.
  ///
  /// In zh, this message translates to:
  /// **'签名 / 版权信息文本'**
  String get watermarkBlindTextHint;

  /// No description provided for @watermarkBlindStrength.
  ///
  /// In zh, this message translates to:
  /// **'强度'**
  String get watermarkBlindStrength;

  /// No description provided for @watermarkLoadedImage.
  ///
  /// In zh, this message translates to:
  /// **'已加载水印图片'**
  String get watermarkLoadedImage;

  /// No description provided for @watermarkChangeImageTooltip.
  ///
  /// In zh, this message translates to:
  /// **'更换图片'**
  String get watermarkChangeImageTooltip;

  /// No description provided for @watermarkClearImageTooltip.
  ///
  /// In zh, this message translates to:
  /// **'清除水印图片'**
  String get watermarkClearImageTooltip;

  /// No description provided for @watermarkSelectLocalImage.
  ///
  /// In zh, this message translates to:
  /// **'点击选择本地水印图片 (PNG/JPG)'**
  String get watermarkSelectLocalImage;

  /// No description provided for @watermarkOverlayScale.
  ///
  /// In zh, this message translates to:
  /// **'缩放: {scale}%'**
  String watermarkOverlayScale(String scale);

  /// No description provided for @watermarkOverlayPosition.
  ///
  /// In zh, this message translates to:
  /// **'位置: {x}%, {y}%'**
  String watermarkOverlayPosition(int x, int y);

  /// No description provided for @promptsPageTitle.
  ///
  /// In zh, this message translates to:
  /// **'提示词管理'**
  String get promptsPageTitle;

  /// No description provided for @promptsCorePromptHint.
  ///
  /// In zh, this message translates to:
  /// **'输入标签或自然语言描述，如：1girl, solo, silver hair, masterpiece...'**
  String get promptsCorePromptHint;

  /// No description provided for @promptsSwitchToTabbedMode.
  ///
  /// In zh, this message translates to:
  /// **'切换为标签页模式'**
  String get promptsSwitchToTabbedMode;

  /// No description provided for @promptsCustomUndesiredHint.
  ///
  /// In zh, this message translates to:
  /// **'输入自定义负面提示词，如：bad hands, blurry, extra limbs...'**
  String get promptsCustomUndesiredHint;

  /// No description provided for @promptsSwitchToStackedMode.
  ///
  /// In zh, this message translates to:
  /// **'切换为上下排列模式'**
  String get promptsSwitchToStackedMode;

  /// No description provided for @promptsTabbedPromptHint.
  ///
  /// In zh, this message translates to:
  /// **'输入标签或自然语言描述，如：1girl, solo, silver hair...'**
  String get promptsTabbedPromptHint;

  /// No description provided for @promptsTabbedUndesiredHint.
  ///
  /// In zh, this message translates to:
  /// **'排除不需要的特征与缺陷，如: lowres, bad anatomy, bad hands...'**
  String get promptsTabbedUndesiredHint;

  /// No description provided for @promptsResizePromptTooltip.
  ///
  /// In zh, this message translates to:
  /// **'拖动调整提示词输入区高度 (双击重置)'**
  String get promptsResizePromptTooltip;

  /// No description provided for @promptsIncreaseWeightTooltip.
  ///
  /// In zh, this message translates to:
  /// **'增加标签数值权重 (Ctrl+↑，格式 x.x::tag::)'**
  String get promptsIncreaseWeightTooltip;

  /// No description provided for @promptsDecreaseWeightTooltip.
  ///
  /// In zh, this message translates to:
  /// **'降低标签数值权重 (Ctrl+↓，格式 x.x::tag::)'**
  String get promptsDecreaseWeightTooltip;

  /// No description provided for @promptsToggleDisabledTooltip.
  ///
  /// In zh, this message translates to:
  /// **'切换禁用状态 (Ctrl+/)'**
  String get promptsToggleDisabledTooltip;

  /// No description provided for @promptsFormatTooltip.
  ///
  /// In zh, this message translates to:
  /// **'格式化与SD语法转换 (Ctrl+Shift+F)'**
  String get promptsFormatTooltip;

  /// No description provided for @promptsTagBrowserTooltip.
  ///
  /// In zh, this message translates to:
  /// **'打开 Danbooru 标签库'**
  String get promptsTagBrowserTooltip;

  /// No description provided for @charPromptDeckTabCharacter.
  ///
  /// In zh, this message translates to:
  /// **'多角色提示词'**
  String get charPromptDeckTabCharacter;

  /// No description provided for @charPromptDeckTabAffixes.
  ///
  /// In zh, this message translates to:
  /// **'固定词缀'**
  String get charPromptDeckTabAffixes;

  /// No description provided for @charPromptEnabled.
  ///
  /// In zh, this message translates to:
  /// **'已启用'**
  String get charPromptEnabled;

  /// No description provided for @charPromptDisabled.
  ///
  /// In zh, this message translates to:
  /// **'已停用'**
  String get charPromptDisabled;

  /// No description provided for @charPromptPositionAi.
  ///
  /// In zh, this message translates to:
  /// **'AI 自动'**
  String get charPromptPositionAi;

  /// No description provided for @charPromptUnsupportedModel.
  ///
  /// In zh, this message translates to:
  /// **'当前模型不支持角色提示词 (仅 V4 及以上模型生效)，下方配置将保留但不会参与生成。'**
  String get charPromptUnsupportedModel;

  /// No description provided for @charPromptEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'暂无独立角色提示词'**
  String get charPromptEmptyTitle;

  /// No description provided for @charPromptEmptyDescription.
  ///
  /// In zh, this message translates to:
  /// **'点击右上角「添加角色」分别配置每个角色的提示词与位置'**
  String get charPromptEmptyDescription;

  /// No description provided for @charPromptExitCanvasEditTooltip.
  ///
  /// In zh, this message translates to:
  /// **'退出画板位置编辑'**
  String get charPromptExitCanvasEditTooltip;

  /// No description provided for @charPromptEnterCanvasEditTooltip.
  ///
  /// In zh, this message translates to:
  /// **'在中间画板编辑角色位置'**
  String get charPromptEnterCanvasEditTooltip;

  /// No description provided for @charPromptCanvasEditing.
  ///
  /// In zh, this message translates to:
  /// **'编辑中'**
  String get charPromptCanvasEditing;

  /// No description provided for @charPromptCanvasEdit.
  ///
  /// In zh, this message translates to:
  /// **'画板编辑'**
  String get charPromptCanvasEdit;

  /// No description provided for @charPromptAddCharacter.
  ///
  /// In zh, this message translates to:
  /// **'添加角色'**
  String get charPromptAddCharacter;

  /// No description provided for @charPromptAddFemaleTooltip.
  ///
  /// In zh, this message translates to:
  /// **'添加女角色 (初始提示词 girl)'**
  String get charPromptAddFemaleTooltip;

  /// No description provided for @charPromptAddMaleTooltip.
  ///
  /// In zh, this message translates to:
  /// **'添加男角色 (初始提示词 boy)'**
  String get charPromptAddMaleTooltip;

  /// No description provided for @charPromptAddOtherTooltip.
  ///
  /// In zh, this message translates to:
  /// **'添加其他角色 (初始提示词留空)'**
  String get charPromptAddOtherTooltip;

  /// No description provided for @charPromptLimitReached.
  ///
  /// In zh, this message translates to:
  /// **'已达上限'**
  String get charPromptLimitReached;

  /// No description provided for @charPromptGenderFemale.
  ///
  /// In zh, this message translates to:
  /// **'女'**
  String get charPromptGenderFemale;

  /// No description provided for @charPromptGenderMale.
  ///
  /// In zh, this message translates to:
  /// **'男'**
  String get charPromptGenderMale;

  /// No description provided for @charPromptGenderOther.
  ///
  /// In zh, this message translates to:
  /// **'其他'**
  String get charPromptGenderOther;

  /// No description provided for @charPromptDefaultName.
  ///
  /// In zh, this message translates to:
  /// **'角色 {index}'**
  String charPromptDefaultName(int index);

  /// No description provided for @charPromptNameHint.
  ///
  /// In zh, this message translates to:
  /// **'角色名称 (可选)'**
  String get charPromptNameHint;

  /// No description provided for @charPromptSaveToLibraryTooltip.
  ///
  /// In zh, this message translates to:
  /// **'保存角色到词库'**
  String get charPromptSaveToLibraryTooltip;

  /// No description provided for @charPromptDeleteTooltip.
  ///
  /// In zh, this message translates to:
  /// **'删除该角色'**
  String get charPromptDeleteTooltip;

  /// No description provided for @charPromptExpandTooltip.
  ///
  /// In zh, this message translates to:
  /// **'展开角色'**
  String get charPromptExpandTooltip;

  /// No description provided for @charPromptCollapseTooltip.
  ///
  /// In zh, this message translates to:
  /// **'收起角色'**
  String get charPromptCollapseTooltip;

  /// No description provided for @charPromptEnable.
  ///
  /// In zh, this message translates to:
  /// **'启用'**
  String get charPromptEnable;

  /// No description provided for @charPromptDisable.
  ///
  /// In zh, this message translates to:
  /// **'停用'**
  String get charPromptDisable;

  /// No description provided for @charPromptPromptHint.
  ///
  /// In zh, this message translates to:
  /// **'角色正向提示词，如: 1girl, silver hair, twintails, smile...'**
  String get charPromptPromptHint;

  /// No description provided for @charPromptResizePromptTooltip.
  ///
  /// In zh, this message translates to:
  /// **'拖动调整正向提示词高度 (双击重置)'**
  String get charPromptResizePromptTooltip;

  /// No description provided for @charPromptNegativePromptHint.
  ///
  /// In zh, this message translates to:
  /// **'角色负面提示词 (可选)，如: bad hands, blurry...'**
  String get charPromptNegativePromptHint;

  /// No description provided for @charPromptResizeNegativeTooltip.
  ///
  /// In zh, this message translates to:
  /// **'拖动调整负面提示词高度 (双击重置)'**
  String get charPromptResizeNegativeTooltip;

  /// No description provided for @affixResizePrefixTooltip.
  ///
  /// In zh, this message translates to:
  /// **'拖动调整前置词高度 (双击重置)'**
  String get affixResizePrefixTooltip;

  /// No description provided for @affixResizeSuffixTooltip.
  ///
  /// In zh, this message translates to:
  /// **'拖动调整后置词高度 (双击重置)'**
  String get affixResizeSuffixTooltip;

  /// No description provided for @affixSaveStyleLabel.
  ///
  /// In zh, this message translates to:
  /// **'存为画风'**
  String get affixSaveStyleLabel;

  /// No description provided for @affixSaveStyleTooltip.
  ///
  /// In zh, this message translates to:
  /// **'将当前前置词、后置词和负面提示词保存为画风预设'**
  String get affixSaveStyleTooltip;

  /// No description provided for @affixStylePresetsLabel.
  ///
  /// In zh, this message translates to:
  /// **'画风库'**
  String get affixStylePresetsLabel;

  /// No description provided for @affixStylePresetsTooltip.
  ///
  /// In zh, this message translates to:
  /// **'从词库应用画风预设（前置词、后置词与负面提示词）'**
  String get affixStylePresetsTooltip;

  /// No description provided for @affixStylePresetsEmpty.
  ///
  /// In zh, this message translates to:
  /// **'词库暂无风格条目，可先点击「存为画风」创建'**
  String get affixStylePresetsEmpty;

  /// No description provided for @affixSaveStyleEmptyNotice.
  ///
  /// In zh, this message translates to:
  /// **'当前前置词、后置词和负面提示词均为空'**
  String get affixSaveStyleEmptyNotice;

  /// No description provided for @affixAppliedStyleNotice.
  ///
  /// In zh, this message translates to:
  /// **'已填入画风预设: {title}'**
  String affixAppliedStyleNotice(String title);

  /// No description provided for @bannedWordsTitle.
  ///
  /// In zh, this message translates to:
  /// **'排除违禁词'**
  String get bannedWordsTitle;

  /// No description provided for @bannedWordsSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'仅对助手隐藏，不影响生图'**
  String get bannedWordsSubtitle;

  /// No description provided for @bannedWordsHint.
  ///
  /// In zh, this message translates to:
  /// **'输入要对助手隐藏的词条，用逗号分隔...'**
  String get bannedWordsHint;

  /// No description provided for @annotHistoryEmpty.
  ///
  /// In zh, this message translates to:
  /// **'无图片'**
  String get annotHistoryEmpty;

  /// No description provided for @annotHistoryImportTooltip.
  ///
  /// In zh, this message translates to:
  /// **'导入本地图片为参考图'**
  String get annotHistoryImportTooltip;

  /// No description provided for @inpaintPageTitle.
  ///
  /// In zh, this message translates to:
  /// **'修复设置'**
  String get inpaintPageTitle;

  /// No description provided for @inpaintSectionMode.
  ///
  /// In zh, this message translates to:
  /// **'修复模式'**
  String get inpaintSectionMode;

  /// No description provided for @inpaintModeFocus.
  ///
  /// In zh, this message translates to:
  /// **'焦点'**
  String get inpaintModeFocus;

  /// No description provided for @inpaintModeStandard.
  ///
  /// In zh, this message translates to:
  /// **'标准'**
  String get inpaintModeStandard;

  /// No description provided for @inpaintModeAiEdit.
  ///
  /// In zh, this message translates to:
  /// **'AI 编辑'**
  String get inpaintModeAiEdit;

  /// No description provided for @inpaintAiEditAspectRatio.
  ///
  /// In zh, this message translates to:
  /// **'生图比例'**
  String get inpaintAiEditAspectRatio;

  /// No description provided for @inpaintAiEditFollowSource.
  ///
  /// In zh, this message translates to:
  /// **'跟随原图'**
  String get inpaintAiEditFollowSource;

  /// No description provided for @inpaintAiEditResolution.
  ///
  /// In zh, this message translates to:
  /// **'生图分辨率'**
  String get inpaintAiEditResolution;

  /// No description provided for @inpaintAiEditTask.
  ///
  /// In zh, this message translates to:
  /// **'任务模式'**
  String get inpaintAiEditTask;

  /// No description provided for @inpaintAiEditTaskEdit.
  ///
  /// In zh, this message translates to:
  /// **'图像编辑'**
  String get inpaintAiEditTaskEdit;

  /// No description provided for @inpaintAiEditTaskUpscale.
  ///
  /// In zh, this message translates to:
  /// **'超分放大'**
  String get inpaintAiEditTaskUpscale;

  /// No description provided for @inpaintAiEditTaskDecompose.
  ///
  /// In zh, this message translates to:
  /// **'图层拆分'**
  String get inpaintAiEditTaskDecompose;

  /// No description provided for @inpaintAiEditTaskSvgLayering.
  ///
  /// In zh, this message translates to:
  /// **'分层 SVG'**
  String get inpaintAiEditTaskSvgLayering;

  /// No description provided for @inpaintAiEditThinkingLevel.
  ///
  /// In zh, this message translates to:
  /// **'思考强度'**
  String get inpaintAiEditThinkingLevel;

  /// No description provided for @inpaintAiEditThinkingMinimal.
  ///
  /// In zh, this message translates to:
  /// **'极低'**
  String get inpaintAiEditThinkingMinimal;

  /// No description provided for @inpaintAiEditThinkingMedium.
  ///
  /// In zh, this message translates to:
  /// **'中'**
  String get inpaintAiEditThinkingMedium;

  /// No description provided for @inpaintAiEditThinkingHigh.
  ///
  /// In zh, this message translates to:
  /// **'高'**
  String get inpaintAiEditThinkingHigh;

  /// No description provided for @inpaintAiEditTransparentBackground.
  ///
  /// In zh, this message translates to:
  /// **'透明背景 (RGBA PNG)'**
  String get inpaintAiEditTransparentBackground;

  /// No description provided for @inpaintAiEditMultiTurn.
  ///
  /// In zh, this message translates to:
  /// **'多轮连续编辑'**
  String get inpaintAiEditMultiTurn;

  /// No description provided for @inpaintAiEditSessionActive.
  ///
  /// In zh, this message translates to:
  /// **'已衔接上一轮'**
  String get inpaintAiEditSessionActive;

  /// No description provided for @inpaintAiEditResetSession.
  ///
  /// In zh, this message translates to:
  /// **'重置会话'**
  String get inpaintAiEditResetSession;

  /// No description provided for @inpaintDecomposeInstructionHint.
  ///
  /// In zh, this message translates to:
  /// **'可选：描述需要拆分的图层，留空按默认拆出背景与透明前景...'**
  String get inpaintDecomposeInstructionHint;

  /// No description provided for @inpaintSvgInstructionHint.
  ///
  /// In zh, this message translates to:
  /// **'可选：描述矢量排版或可编辑文字要求，留空按原图生成分层 SVG...'**
  String get inpaintSvgInstructionHint;

  /// No description provided for @inpaintContextPadding.
  ///
  /// In zh, this message translates to:
  /// **'选区外扩 (px)'**
  String get inpaintContextPadding;

  /// No description provided for @inpaintStrength.
  ///
  /// In zh, this message translates to:
  /// **'重绘强度'**
  String get inpaintStrength;

  /// No description provided for @inpaintNoise.
  ///
  /// In zh, this message translates to:
  /// **'噪声'**
  String get inpaintNoise;

  /// No description provided for @inpaintSectionInstruction.
  ///
  /// In zh, this message translates to:
  /// **'修改指令'**
  String get inpaintSectionInstruction;

  /// No description provided for @inpaintSectionPrompt.
  ///
  /// In zh, this message translates to:
  /// **'提示词'**
  String get inpaintSectionPrompt;

  /// No description provided for @inpaintReuseMainPromptAsInstruction.
  ///
  /// In zh, this message translates to:
  /// **'复用工作台提示词作为指令'**
  String get inpaintReuseMainPromptAsInstruction;

  /// No description provided for @inpaintReuseMainPrompt.
  ///
  /// In zh, this message translates to:
  /// **'复用工作台提示词'**
  String get inpaintReuseMainPrompt;

  /// No description provided for @inpaintCustomInstruction.
  ///
  /// In zh, this message translates to:
  /// **'自定义修改指令'**
  String get inpaintCustomInstruction;

  /// No description provided for @inpaintCustomPrompt.
  ///
  /// In zh, this message translates to:
  /// **'自定义提示词'**
  String get inpaintCustomPrompt;

  /// No description provided for @inpaintInstructionHint.
  ///
  /// In zh, this message translates to:
  /// **'输入自然语言修改指令，如: 把背景换成夕阳下的海滩...'**
  String get inpaintInstructionHint;

  /// No description provided for @inpaintPromptHint.
  ///
  /// In zh, this message translates to:
  /// **'输入自定义正向提示词...'**
  String get inpaintPromptHint;

  /// No description provided for @inpaintMainPrompt.
  ///
  /// In zh, this message translates to:
  /// **'工作台提示词'**
  String get inpaintMainPrompt;

  /// No description provided for @inpaintMainNegativePrompt.
  ///
  /// In zh, this message translates to:
  /// **'工作台负面提示词'**
  String get inpaintMainNegativePrompt;

  /// No description provided for @inpaintReuseMainNegative.
  ///
  /// In zh, this message translates to:
  /// **'复用工作台负面提示词'**
  String get inpaintReuseMainNegative;

  /// No description provided for @inpaintCustomNegative.
  ///
  /// In zh, this message translates to:
  /// **'自定义负面提示词'**
  String get inpaintCustomNegative;

  /// No description provided for @inpaintNegativePromptHint.
  ///
  /// In zh, this message translates to:
  /// **'输入自定义负面提示词...'**
  String get inpaintNegativePromptHint;

  /// No description provided for @inpaintConsumeQuota.
  ///
  /// In zh, this message translates to:
  /// **'消耗图像模型额度'**
  String get inpaintConsumeQuota;

  /// No description provided for @inpaintProvider.
  ///
  /// In zh, this message translates to:
  /// **'供应商'**
  String get inpaintProvider;

  /// No description provided for @inpaintLatentFocusGeometry.
  ///
  /// In zh, this message translates to:
  /// **'焦点重绘区域'**
  String get inpaintLatentFocusGeometry;

  /// No description provided for @inpaintRequiresPoints.
  ///
  /// In zh, this message translates to:
  /// **'需消耗点数'**
  String get inpaintRequiresPoints;

  /// No description provided for @inpaintTargetSelection.
  ///
  /// In zh, this message translates to:
  /// **'目标选区'**
  String get inpaintTargetSelection;

  /// No description provided for @inpaintContextCrop.
  ///
  /// In zh, this message translates to:
  /// **'外扩裁剪区'**
  String get inpaintContextCrop;

  /// No description provided for @inpaintRequestResolution.
  ///
  /// In zh, this message translates to:
  /// **'请求分辨率'**
  String get inpaintRequestResolution;

  /// No description provided for @inpaintSupersample.
  ///
  /// In zh, this message translates to:
  /// **'{scale}x 超采样'**
  String inpaintSupersample(String scale);

  /// No description provided for @inpaintReusedLabel.
  ///
  /// In zh, this message translates to:
  /// **'已复用 {label}'**
  String inpaintReusedLabel(String label);

  /// No description provided for @inpaintReusedPromptEmpty.
  ///
  /// In zh, this message translates to:
  /// **'（内容为空，可至提示词管理页配置）'**
  String get inpaintReusedPromptEmpty;

  /// No description provided for @inpaintOverlayEmptyHint.
  ///
  /// In zh, this message translates to:
  /// **'生成或选择一张图片后即可开始局部修复'**
  String get inpaintOverlayEmptyHint;

  /// No description provided for @inpaintOverlayContextCrop.
  ///
  /// In zh, this message translates to:
  /// **'外扩范围 +{padding}px'**
  String inpaintOverlayContextCrop(int padding);

  /// No description provided for @inpaintOverlayInProgress.
  ///
  /// In zh, this message translates to:
  /// **'局部修复中...'**
  String get inpaintOverlayInProgress;

  /// No description provided for @inpaintOverlayAiEditHint.
  ///
  /// In zh, this message translates to:
  /// **'AI 编辑 · 作用于整张图片，无需框选区域'**
  String get inpaintOverlayAiEditHint;

  /// No description provided for @inpaintToolRect.
  ///
  /// In zh, this message translates to:
  /// **'框选'**
  String get inpaintToolRect;

  /// No description provided for @inpaintToolBrush.
  ///
  /// In zh, this message translates to:
  /// **'画笔'**
  String get inpaintToolBrush;

  /// No description provided for @inpaintToolEraser.
  ///
  /// In zh, this message translates to:
  /// **'橡皮'**
  String get inpaintToolEraser;

  /// No description provided for @inpaintClearMask.
  ///
  /// In zh, this message translates to:
  /// **'清除蒙版'**
  String get inpaintClearMask;

  /// No description provided for @inpaintCompareOriginal.
  ///
  /// In zh, this message translates to:
  /// **'原图'**
  String get inpaintCompareOriginal;

  /// No description provided for @inpaintCompareSplit.
  ///
  /// In zh, this message translates to:
  /// **'分屏'**
  String get inpaintCompareSplit;

  /// No description provided for @inpaintCompareResult.
  ///
  /// In zh, this message translates to:
  /// **'结果'**
  String get inpaintCompareResult;

  /// No description provided for @inpaintAdoptAsSource.
  ///
  /// In zh, this message translates to:
  /// **'设为底图'**
  String get inpaintAdoptAsSource;

  /// No description provided for @inpaintAdoptedAsSource.
  ///
  /// In zh, this message translates to:
  /// **'已设为新修复底图'**
  String get inpaintAdoptedAsSource;

  /// No description provided for @inpaintViewResult.
  ///
  /// In zh, this message translates to:
  /// **'查看结果'**
  String get inpaintViewResult;

  /// No description provided for @inpaintEditMask.
  ///
  /// In zh, this message translates to:
  /// **'编辑蒙版'**
  String get inpaintEditMask;

  /// No description provided for @inpaintRetry.
  ///
  /// In zh, this message translates to:
  /// **'重新修复'**
  String get inpaintRetry;

  /// No description provided for @inpaintDiscardResults.
  ///
  /// In zh, this message translates to:
  /// **'收起结果'**
  String get inpaintDiscardResults;

  /// No description provided for @inpaintPrevResult.
  ///
  /// In zh, this message translates to:
  /// **'上一张结果'**
  String get inpaintPrevResult;

  /// No description provided for @inpaintNextResult.
  ///
  /// In zh, this message translates to:
  /// **'下一张结果'**
  String get inpaintNextResult;

  /// No description provided for @inpaintFreeShort.
  ///
  /// In zh, this message translates to:
  /// **'免费'**
  String get inpaintFreeShort;

  /// No description provided for @inpaintPointsShort.
  ///
  /// In zh, this message translates to:
  /// **'需点数'**
  String get inpaintPointsShort;

  /// No description provided for @canvasImportedReference.
  ///
  /// In zh, this message translates to:
  /// **'已导入参考图: {fileName}'**
  String canvasImportedReference(String fileName);

  /// No description provided for @canvasDropTargetTitle.
  ///
  /// In zh, this message translates to:
  /// **'松开鼠标导入图片 (自动识别生成元数据)'**
  String get canvasDropTargetTitle;

  /// No description provided for @canvasCopiedRawImage.
  ///
  /// In zh, this message translates to:
  /// **'已复制原图像到剪贴板'**
  String get canvasCopiedRawImage;

  /// No description provided for @canvasCopiedImage.
  ///
  /// In zh, this message translates to:
  /// **'已复制图像到剪贴板'**
  String get canvasCopiedImage;

  /// No description provided for @canvasCopyImageFailed.
  ///
  /// In zh, this message translates to:
  /// **'复制图像失败'**
  String get canvasCopyImageFailed;

  /// No description provided for @canvasActionAddAnnotation.
  ///
  /// In zh, this message translates to:
  /// **'添加批注'**
  String get canvasActionAddAnnotation;

  /// No description provided for @canvasActionViewAnnotation.
  ///
  /// In zh, this message translates to:
  /// **'查看批注 ({count})'**
  String canvasActionViewAnnotation(int count);

  /// No description provided for @canvasActionSendToInpaint.
  ///
  /// In zh, this message translates to:
  /// **'发送到修复'**
  String get canvasActionSendToInpaint;

  /// No description provided for @canvasActionUpscale.
  ///
  /// In zh, this message translates to:
  /// **'超分放大'**
  String get canvasActionUpscale;

  /// No description provided for @canvasActionRtxUpscale.
  ///
  /// In zh, this message translates to:
  /// **'RTX 放大'**
  String get canvasActionRtxUpscale;

  /// No description provided for @settingsRtxScaleTitle.
  ///
  /// In zh, this message translates to:
  /// **'放大倍率'**
  String get settingsRtxScaleTitle;

  /// No description provided for @canvasActionCopyImage.
  ///
  /// In zh, this message translates to:
  /// **'复制图像'**
  String get canvasActionCopyImage;

  /// No description provided for @canvasActionCopyRawImage.
  ///
  /// In zh, this message translates to:
  /// **'复制原图像'**
  String get canvasActionCopyRawImage;

  /// No description provided for @canvasActionCopyPrompt.
  ///
  /// In zh, this message translates to:
  /// **'复制提示词'**
  String get canvasActionCopyPrompt;

  /// No description provided for @canvasCopiedPrompt.
  ///
  /// In zh, this message translates to:
  /// **'已复制提示词到剪贴板'**
  String get canvasCopiedPrompt;

  /// No description provided for @canvasActionReuseParams.
  ///
  /// In zh, this message translates to:
  /// **'复用参数'**
  String get canvasActionReuseParams;

  /// No description provided for @canvasAppliedParams.
  ///
  /// In zh, this message translates to:
  /// **'已应用该图参数至左侧面板'**
  String get canvasAppliedParams;

  /// No description provided for @canvasActionViewLightbox.
  ///
  /// In zh, this message translates to:
  /// **'查看大图'**
  String get canvasActionViewLightbox;

  /// No description provided for @canvasActionViewPalette.
  ///
  /// In zh, this message translates to:
  /// **'查看调色盘'**
  String get canvasActionViewPalette;

  /// No description provided for @paletteDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'调色盘'**
  String get paletteDialogTitle;

  /// No description provided for @paletteExtractFailed.
  ///
  /// In zh, this message translates to:
  /// **'未能从这张图片提取主色'**
  String get paletteExtractFailed;

  /// No description provided for @paletteCustomColor.
  ///
  /// In zh, this message translates to:
  /// **'自定义颜色'**
  String get paletteCustomColor;

  /// No description provided for @paletteAppliedAccent.
  ///
  /// In zh, this message translates to:
  /// **'已设为主题强调色'**
  String get paletteAppliedAccent;

  /// No description provided for @paletteCopiedHex.
  ///
  /// In zh, this message translates to:
  /// **'已复制色值'**
  String get paletteCopiedHex;

  /// No description provided for @paletteM3PreviewTitle.
  ///
  /// In zh, this message translates to:
  /// **'MD3 取色方案预览'**
  String get paletteM3PreviewTitle;

  /// No description provided for @paletteM3TokenPrimary.
  ///
  /// In zh, this message translates to:
  /// **'主色'**
  String get paletteM3TokenPrimary;

  /// No description provided for @paletteM3TokenLight.
  ///
  /// In zh, this message translates to:
  /// **'浅色'**
  String get paletteM3TokenLight;

  /// No description provided for @paletteM3TokenDark.
  ///
  /// In zh, this message translates to:
  /// **'深色'**
  String get paletteM3TokenDark;

  /// No description provided for @paletteM3TokenTint.
  ///
  /// In zh, this message translates to:
  /// **'底色'**
  String get paletteM3TokenTint;

  /// No description provided for @canvasActionDeleteFromHistory.
  ///
  /// In zh, this message translates to:
  /// **'从历史记录删除'**
  String get canvasActionDeleteFromHistory;

  /// No description provided for @canvasActionClearHistory.
  ///
  /// In zh, this message translates to:
  /// **'清空历史记录'**
  String get canvasActionClearHistory;

  /// No description provided for @canvasClearHistoryAutoSaveMessage.
  ///
  /// In zh, this message translates to:
  /// **'确定要清空画板历史中的 {count} 张图片吗？仅清空界面记录，本地已保存的图片文件会保留，此操作无法撤销。'**
  String canvasClearHistoryAutoSaveMessage(int count);

  /// No description provided for @canvasClearHistoryManualSaveMessage.
  ///
  /// In zh, this message translates to:
  /// **'确定要清空历史中的 {count} 张图片吗？缓存中未保存的图片会被删除，已手动保存到存储目录的文件会保留，此操作无法撤销。'**
  String canvasClearHistoryManualSaveMessage(int count);

  /// No description provided for @canvasHistoryEmpty.
  ///
  /// In zh, this message translates to:
  /// **'暂无历史'**
  String get canvasHistoryEmpty;

  /// No description provided for @canvasCopySeedTooltip.
  ///
  /// In zh, this message translates to:
  /// **'点击复制随机种子'**
  String get canvasCopySeedTooltip;

  /// No description provided for @canvasCopiedSeed.
  ///
  /// In zh, this message translates to:
  /// **'已复制种子到剪贴板'**
  String get canvasCopiedSeed;

  /// No description provided for @canvasEnterAnnotationTooltip.
  ///
  /// In zh, this message translates to:
  /// **'进入批注模式（选区 / 图钉 / 整图）'**
  String get canvasEnterAnnotationTooltip;

  /// No description provided for @canvasAnnotate.
  ///
  /// In zh, this message translates to:
  /// **'批注'**
  String get canvasAnnotate;

  /// No description provided for @canvasAnnotateWithCount.
  ///
  /// In zh, this message translates to:
  /// **'批注 ({count})'**
  String canvasAnnotateWithCount(int count);

  /// No description provided for @canvasSaveButtonTooltip.
  ///
  /// In zh, this message translates to:
  /// **'保存当前图片到本地存储目录 (按导出设置处理元数据与水印)'**
  String get canvasSaveButtonTooltip;

  /// No description provided for @canvasSavedImage.
  ///
  /// In zh, this message translates to:
  /// **'已保存: {path}'**
  String canvasSavedImage(String path);

  /// No description provided for @canvasSaveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败，请检查存储目录设置'**
  String get canvasSaveFailed;

  /// No description provided for @canvasSaveImage.
  ///
  /// In zh, this message translates to:
  /// **'保存图片'**
  String get canvasSaveImage;

  /// No description provided for @canvasSaveToFolder.
  ///
  /// In zh, this message translates to:
  /// **'保存至指定文件夹...'**
  String get canvasSaveToFolder;

  /// No description provided for @mobileTabCanvas.
  ///
  /// In zh, this message translates to:
  /// **'画板'**
  String get mobileTabCanvas;

  /// No description provided for @mobileTabChat.
  ///
  /// In zh, this message translates to:
  /// **'助手'**
  String get mobileTabChat;

  /// No description provided for @canvasUnseenLatestBanner.
  ///
  /// In zh, this message translates to:
  /// **'已生成新图片 · 点击查看最新'**
  String get canvasUnseenLatestBanner;

  /// No description provided for @canvasOpenHistoryTooltip.
  ///
  /// In zh, this message translates to:
  /// **'展开历史记录'**
  String get canvasOpenHistoryTooltip;

  /// No description provided for @canvasEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'画板暂无图像'**
  String get canvasEmptyTitle;

  /// No description provided for @canvasEmptyDescription.
  ///
  /// In zh, this message translates to:
  /// **'可在左侧配置参数后生成图片，历史记录将以垂直图像流展示'**
  String get canvasEmptyDescription;

  /// No description provided for @metadataBlindWatermarkContent.
  ///
  /// In zh, this message translates to:
  /// **'盲水印内容'**
  String get metadataBlindWatermarkContent;

  /// No description provided for @metadataBlindWatermarkNotFound.
  ///
  /// In zh, this message translates to:
  /// **'未检测到盲水印'**
  String get metadataBlindWatermarkNotFound;

  /// No description provided for @metadataDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'图像元数据读取'**
  String get metadataDialogTitle;

  /// No description provided for @metadataPromptTitle.
  ///
  /// In zh, this message translates to:
  /// **'正向提示词'**
  String get metadataPromptTitle;

  /// No description provided for @metadataCopiedPrompt.
  ///
  /// In zh, this message translates to:
  /// **'已复制正向提示词'**
  String get metadataCopiedPrompt;

  /// No description provided for @metadataNegativePromptTitle.
  ///
  /// In zh, this message translates to:
  /// **'负面提示词'**
  String get metadataNegativePromptTitle;

  /// No description provided for @metadataCopiedNegativePrompt.
  ///
  /// In zh, this message translates to:
  /// **'已复制负面提示词'**
  String get metadataCopiedNegativePrompt;

  /// No description provided for @metadataDimensions.
  ///
  /// In zh, this message translates to:
  /// **'尺寸: {width} x {height}'**
  String metadataDimensions(String width, String height);

  /// No description provided for @metadataNegativePrefix.
  ///
  /// In zh, this message translates to:
  /// **'负面：{negative}'**
  String metadataNegativePrefix(String negative);

  /// No description provided for @metadataParametersTitle.
  ///
  /// In zh, this message translates to:
  /// **'生成参数'**
  String get metadataParametersTitle;

  /// No description provided for @metadataParamUnknown.
  ///
  /// In zh, this message translates to:
  /// **'未知'**
  String get metadataParamUnknown;

  /// No description provided for @metadataParamQualityPreset.
  ///
  /// In zh, this message translates to:
  /// **'质量标签预设'**
  String get metadataParamQualityPreset;

  /// No description provided for @metadataParamTransparentBg.
  ///
  /// In zh, this message translates to:
  /// **'透明背景'**
  String get metadataParamTransparentBg;

  /// No description provided for @metadataParamEnabled.
  ///
  /// In zh, this message translates to:
  /// **'开启'**
  String get metadataParamEnabled;

  /// No description provided for @metadataRawJsonTitle.
  ///
  /// In zh, this message translates to:
  /// **'原始元数据'**
  String get metadataRawJsonTitle;

  /// No description provided for @metadataCopyRawTooltip.
  ///
  /// In zh, this message translates to:
  /// **'复制原始文本'**
  String get metadataCopyRawTooltip;

  /// No description provided for @metadataCopiedRaw.
  ///
  /// In zh, this message translates to:
  /// **'已复制原始元数据'**
  String get metadataCopiedRaw;

  /// No description provided for @metadataExtractBlindWatermark.
  ///
  /// In zh, this message translates to:
  /// **'提取盲水印'**
  String get metadataExtractBlindWatermark;

  /// No description provided for @metadataImportAsReference.
  ///
  /// In zh, this message translates to:
  /// **'作为参考图导入'**
  String get metadataImportAsReference;

  /// No description provided for @metadataImportedReference.
  ///
  /// In zh, this message translates to:
  /// **'已导入参考图'**
  String get metadataImportedReference;

  /// No description provided for @metadataApplyToWorkbench.
  ///
  /// In zh, this message translates to:
  /// **'填入选中参数'**
  String get metadataApplyToWorkbench;

  /// No description provided for @metadataImportSelection.
  ///
  /// In zh, this message translates to:
  /// **'选择要填入的内容'**
  String get metadataImportSelection;

  /// No description provided for @metadataImportSelectAll.
  ///
  /// In zh, this message translates to:
  /// **'全选'**
  String get metadataImportSelectAll;

  /// No description provided for @metadataImportSelectNone.
  ///
  /// In zh, this message translates to:
  /// **'全不选'**
  String get metadataImportSelectNone;

  /// No description provided for @metadataImportQuality.
  ///
  /// In zh, this message translates to:
  /// **'质量标签与预设'**
  String get metadataImportQuality;

  /// No description provided for @dockAbortWithSteps.
  ///
  /// In zh, this message translates to:
  /// **'终止生成 ({current}/{total})'**
  String dockAbortWithSteps(int current, int total);

  /// No description provided for @dockGenerateWithCost.
  ///
  /// In zh, this message translates to:
  /// **'生成图片 ({cost} Anlas)'**
  String dockGenerateWithCost(int cost);

  /// No description provided for @dockFree.
  ///
  /// In zh, this message translates to:
  /// **'Free'**
  String get dockFree;

  /// No description provided for @dockAnlasAmount.
  ///
  /// In zh, this message translates to:
  /// **'{amount} Anlas'**
  String dockAnlasAmount(int amount);

  /// No description provided for @dockGenerateNeedPoints.
  ///
  /// In zh, this message translates to:
  /// **'生成图片 (需点数)'**
  String get dockGenerateNeedPoints;

  /// No description provided for @dockNoAccountInfo.
  ///
  /// In zh, this message translates to:
  /// **'未获取账号信息 (请检查 API Key)'**
  String get dockNoAccountInfo;

  /// No description provided for @dockAiEditing.
  ///
  /// In zh, this message translates to:
  /// **'AI 编辑中...'**
  String get dockAiEditing;

  /// No description provided for @dockInpainting.
  ///
  /// In zh, this message translates to:
  /// **'修复中...'**
  String get dockInpainting;

  /// No description provided for @dockRefreshTooltip.
  ///
  /// In zh, this message translates to:
  /// **'刷新体力与点数'**
  String get dockRefreshTooltip;

  /// No description provided for @dockSwitchApiKeyTooltip.
  ///
  /// In zh, this message translates to:
  /// **'切换 NovelAI Key'**
  String get dockSwitchApiKeyTooltip;

  /// No description provided for @dockSwitchApiKeyTitle.
  ///
  /// In zh, this message translates to:
  /// **'切换账号'**
  String get dockSwitchApiKeyTitle;

  /// No description provided for @dockRefreshAllAccountsTooltip.
  ///
  /// In zh, this message translates to:
  /// **'刷新全部账号点数与体力'**
  String get dockRefreshAllAccountsTooltip;

  /// No description provided for @dockManageApiKeys.
  ///
  /// In zh, this message translates to:
  /// **'管理 API Key'**
  String get dockManageApiKeys;

  /// No description provided for @dockApiKeyEmptyHint.
  ///
  /// In zh, this message translates to:
  /// **'未配置 Key'**
  String get dockApiKeyEmptyHint;

  /// No description provided for @sidebarTabParameters.
  ///
  /// In zh, this message translates to:
  /// **'参数'**
  String get sidebarTabParameters;

  /// No description provided for @sidebarTabInpaint.
  ///
  /// In zh, this message translates to:
  /// **'修复'**
  String get sidebarTabInpaint;

  /// No description provided for @sidebarSettingsTooltip.
  ///
  /// In zh, this message translates to:
  /// **'全局配置 (API Key / 存储 / LLM)'**
  String get sidebarSettingsTooltip;

  /// No description provided for @sidebarCollapse.
  ///
  /// In zh, this message translates to:
  /// **'收起'**
  String get sidebarCollapse;

  /// No description provided for @sidebarCollapseTooltip.
  ///
  /// In zh, this message translates to:
  /// **'收起左侧栏'**
  String get sidebarCollapseTooltip;

  /// No description provided for @sidebarExpandTooltip.
  ///
  /// In zh, this message translates to:
  /// **'展开左侧栏'**
  String get sidebarExpandTooltip;

  /// No description provided for @promptResizeTooltip.
  ///
  /// In zh, this message translates to:
  /// **'拖动调整高度 (双击重置)'**
  String get promptResizeTooltip;

  /// No description provided for @studioClipboardImageDefaultName.
  ///
  /// In zh, this message translates to:
  /// **'剪贴板图片.png'**
  String get studioClipboardImageDefaultName;

  /// No description provided for @boardPastedImage.
  ///
  /// In zh, this message translates to:
  /// **'已粘贴图片至批注画板'**
  String get boardPastedImage;

  /// No description provided for @boardImportedReferenceNamed.
  ///
  /// In zh, this message translates to:
  /// **'已导入参考图: {name}'**
  String boardImportedReferenceNamed(String name);

  /// No description provided for @boardAddedHistoryImage.
  ///
  /// In zh, this message translates to:
  /// **'已将历史图片添加为参考图'**
  String get boardAddedHistoryImage;

  /// No description provided for @boardDropInternalHint.
  ///
  /// In zh, this message translates to:
  /// **'松开鼠标放置参考图'**
  String get boardDropInternalHint;

  /// No description provided for @boardDropExternalHint.
  ///
  /// In zh, this message translates to:
  /// **'松开鼠标导入外部参考图'**
  String get boardDropExternalHint;

  /// No description provided for @boardExitAnnotation.
  ///
  /// In zh, this message translates to:
  /// **'退出批注'**
  String get boardExitAnnotation;

  /// No description provided for @boardSendAllToAi.
  ///
  /// In zh, this message translates to:
  /// **'发送批注'**
  String get boardSendAllToAi;

  /// No description provided for @boardWireMissedTarget.
  ///
  /// In zh, this message translates to:
  /// **'未命中选区/图钉，已取消连线'**
  String get boardWireMissedTarget;

  /// No description provided for @boardToolPan.
  ///
  /// In zh, this message translates to:
  /// **'漫游'**
  String get boardToolPan;

  /// No description provided for @boardToolRect.
  ///
  /// In zh, this message translates to:
  /// **'选区'**
  String get boardToolRect;

  /// No description provided for @boardToolPoint.
  ///
  /// In zh, this message translates to:
  /// **'图钉'**
  String get boardToolPoint;

  /// No description provided for @boardToolAddNote.
  ///
  /// In zh, this message translates to:
  /// **'+ 便签'**
  String get boardToolAddNote;

  /// No description provided for @boardToolAddImage.
  ///
  /// In zh, this message translates to:
  /// **'+ 参考图'**
  String get boardToolAddImage;

  /// No description provided for @boardToolPasteImage.
  ///
  /// In zh, this message translates to:
  /// **'粘贴图片 ({shortcut})'**
  String boardToolPasteImage(String shortcut);

  /// No description provided for @boardToolResetView.
  ///
  /// In zh, this message translates to:
  /// **'适应视口'**
  String get boardToolResetView;

  /// No description provided for @boardImageCardMainTitle.
  ///
  /// In zh, this message translates to:
  /// **'主图'**
  String get boardImageCardMainTitle;

  /// No description provided for @boardImageCardRefTitle.
  ///
  /// In zh, this message translates to:
  /// **'参考图 ({width}x{height})'**
  String boardImageCardRefTitle(int width, int height);

  /// No description provided for @boardImageCardRemoveTooltip.
  ///
  /// In zh, this message translates to:
  /// **'移除参考图卡片'**
  String get boardImageCardRemoveTooltip;

  /// No description provided for @boardImageResizeTooltip.
  ///
  /// In zh, this message translates to:
  /// **'拖拽调节图片卡片大小 (按住 Shift 锁定宽高比)'**
  String get boardImageResizeTooltip;

  /// No description provided for @boardAnnotationDeleteRect.
  ///
  /// In zh, this message translates to:
  /// **'删除选区'**
  String get boardAnnotationDeleteRect;

  /// No description provided for @boardAnnotationDeletePoint.
  ///
  /// In zh, this message translates to:
  /// **'删除图钉'**
  String get boardAnnotationDeletePoint;

  /// No description provided for @boardAnnotationResizeRect.
  ///
  /// In zh, this message translates to:
  /// **'拖拽调节选区大小'**
  String get boardAnnotationResizeRect;

  /// No description provided for @boardAnnotationSelectTooltip.
  ///
  /// In zh, this message translates to:
  /// **'点击选中该批注'**
  String get boardAnnotationSelectTooltip;

  /// No description provided for @boardWireDragSourceTooltip.
  ///
  /// In zh, this message translates to:
  /// **'按住拖出连线到选区/图钉'**
  String get boardWireDragSourceTooltip;

  /// No description provided for @boardNoteDisconnectTooltip.
  ///
  /// In zh, this message translates to:
  /// **'断开连线'**
  String get boardNoteDisconnectTooltip;

  /// No description provided for @boardNoteDeleteTooltip.
  ///
  /// In zh, this message translates to:
  /// **'删除便签'**
  String get boardNoteDeleteTooltip;

  /// No description provided for @boardNoteHint.
  ///
  /// In zh, this message translates to:
  /// **'输入修改意见...'**
  String get boardNoteHint;

  /// No description provided for @boardNoteResizeTooltip.
  ///
  /// In zh, this message translates to:
  /// **'拖拽调节便签大小'**
  String get boardNoteResizeTooltip;

  /// No description provided for @charPosCanvasTempBoard.
  ///
  /// In zh, this message translates to:
  /// **'临时画板 · {width} × {height}'**
  String charPosCanvasTempBoard(int width, int height);

  /// No description provided for @posControlsDoneEditing.
  ///
  /// In zh, this message translates to:
  /// **'完成编辑'**
  String get posControlsDoneEditing;

  /// No description provided for @lightboxCloseTooltip.
  ///
  /// In zh, this message translates to:
  /// **'关闭大图展示'**
  String get lightboxCloseTooltip;

  /// No description provided for @librarySearchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索词组合名称、提示词、标签...'**
  String get librarySearchHint;

  /// No description provided for @libraryDataManagement.
  ///
  /// In zh, this message translates to:
  /// **'数据管理'**
  String get libraryDataManagement;

  /// No description provided for @libraryExportJson.
  ///
  /// In zh, this message translates to:
  /// **'导出词库 (JSON)'**
  String get libraryExportJson;

  /// No description provided for @libraryImportJson.
  ///
  /// In zh, this message translates to:
  /// **'导入词库 (JSON)'**
  String get libraryImportJson;

  /// No description provided for @libraryManageButton.
  ///
  /// In zh, this message translates to:
  /// **'管理'**
  String get libraryManageButton;

  /// No description provided for @libraryNewCombo.
  ///
  /// In zh, this message translates to:
  /// **'新建词组合'**
  String get libraryNewCombo;

  /// No description provided for @libraryExportCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制词库 JSON 到剪贴板（不含本机预览图与参考图路径，完整图片备份请使用云同步）'**
  String get libraryExportCopied;

  /// No description provided for @libraryExportFailed.
  ///
  /// In zh, this message translates to:
  /// **'导出失败: {error}'**
  String libraryExportFailed(String error);

  /// No description provided for @libraryImportDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'导入词库 JSON'**
  String get libraryImportDialogTitle;

  /// No description provided for @libraryImportSuccess.
  ///
  /// In zh, this message translates to:
  /// **'成功导入 {count} 个新词组合条目'**
  String libraryImportSuccess(int count);

  /// No description provided for @libraryImportFailed.
  ///
  /// In zh, this message translates to:
  /// **'导入失败，请检查 JSON 格式: {error}'**
  String libraryImportFailed(String error);

  /// No description provided for @libraryApplyAsCharacter.
  ///
  /// In zh, this message translates to:
  /// **'已添加角色卡片: {title}'**
  String libraryApplyAsCharacter(String title);

  /// No description provided for @libraryApplyReplace.
  ///
  /// In zh, this message translates to:
  /// **'已替换工作台提示词: {title}'**
  String libraryApplyReplace(String title);

  /// No description provided for @libraryApplyAppendBoth.
  ///
  /// In zh, this message translates to:
  /// **'已追加正负提示词: {title}'**
  String libraryApplyAppendBoth(String title);

  /// No description provided for @libraryApplyAppendPrompt.
  ///
  /// In zh, this message translates to:
  /// **'已追加主提示词: {title}'**
  String libraryApplyAppendPrompt(String title);

  /// No description provided for @libraryReturnToWorkbench.
  ///
  /// In zh, this message translates to:
  /// **'返回工作台'**
  String get libraryReturnToWorkbench;

  /// No description provided for @libraryDeletedCombo.
  ///
  /// In zh, this message translates to:
  /// **'已删除词组合: {title}'**
  String libraryDeletedCombo(String title);

  /// No description provided for @libraryEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'词库暂无条目'**
  String get libraryEmptyTitle;

  /// No description provided for @libraryNoMatchingTitle.
  ///
  /// In zh, this message translates to:
  /// **'没有匹配的词组合'**
  String get libraryNoMatchingTitle;

  /// No description provided for @libraryEmptyDescription.
  ///
  /// In zh, this message translates to:
  /// **'点击右上角「新建词组合」创建词库条目'**
  String get libraryEmptyDescription;

  /// No description provided for @libraryNoMatchingDescription.
  ///
  /// In zh, this message translates to:
  /// **'请尝试更换搜索词或分类筛选条件'**
  String get libraryNoMatchingDescription;

  /// No description provided for @libraryResetFilter.
  ///
  /// In zh, this message translates to:
  /// **'重置筛选条件'**
  String get libraryResetFilter;

  /// No description provided for @libraryCardCopiedPrompt.
  ///
  /// In zh, this message translates to:
  /// **'已复制「{title}」提示词到剪贴板'**
  String libraryCardCopiedPrompt(String title);

  /// No description provided for @libraryMenuAppendToPrompt.
  ///
  /// In zh, this message translates to:
  /// **'追加到工作台提示词'**
  String get libraryMenuAppendToPrompt;

  /// No description provided for @libraryMenuReplacePrompt.
  ///
  /// In zh, this message translates to:
  /// **'替换工作台提示词'**
  String get libraryMenuReplacePrompt;

  /// No description provided for @libraryMenuAddAsCharacter.
  ///
  /// In zh, this message translates to:
  /// **'添加为多角色卡片'**
  String get libraryMenuAddAsCharacter;

  /// No description provided for @libraryMenuSendToAgent.
  ///
  /// In zh, this message translates to:
  /// **'发送到助手输入框'**
  String get libraryMenuSendToAgent;

  /// No description provided for @libraryMenuApplyStyleReplace.
  ///
  /// In zh, this message translates to:
  /// **'应用画风（覆盖词缀与负面提示词）'**
  String get libraryMenuApplyStyleReplace;

  /// No description provided for @libraryMenuApplyStyleAppend.
  ///
  /// In zh, this message translates to:
  /// **'追加到词缀与负面提示词'**
  String get libraryMenuApplyStyleAppend;

  /// No description provided for @libraryMenuEdit.
  ///
  /// In zh, this message translates to:
  /// **'编辑'**
  String get libraryMenuEdit;

  /// No description provided for @libraryCardApply.
  ///
  /// In zh, this message translates to:
  /// **'应用到工作台'**
  String get libraryCardApply;

  /// No description provided for @libraryCardApplyStyle.
  ///
  /// In zh, this message translates to:
  /// **'应用画风'**
  String get libraryCardApplyStyle;

  /// No description provided for @libraryCardAddAsCharacterTooltip.
  ///
  /// In zh, this message translates to:
  /// **'添加为工作台多角色卡片'**
  String get libraryCardAddAsCharacterTooltip;

  /// No description provided for @libraryCardAddCharacter.
  ///
  /// In zh, this message translates to:
  /// **'+ 角色'**
  String get libraryCardAddCharacter;

  /// No description provided for @libraryEditCustomCategoryOption.
  ///
  /// In zh, this message translates to:
  /// **'自定义...'**
  String get libraryEditCustomCategoryOption;

  /// No description provided for @libraryEditAdoptedCanvasImage.
  ///
  /// In zh, this message translates to:
  /// **'已采用当前画板图像作为预览图'**
  String get libraryEditAdoptedCanvasImage;

  /// No description provided for @libraryEditCanvasNoImage.
  ///
  /// In zh, this message translates to:
  /// **'画板当前暂无生成的图像'**
  String get libraryEditCanvasNoImage;

  /// No description provided for @libraryEditWorkspacePromptEmpty.
  ///
  /// In zh, this message translates to:
  /// **'工作台主提示词为空'**
  String get libraryEditWorkspacePromptEmpty;

  /// No description provided for @libraryEditWorkspaceNegativeEmpty.
  ///
  /// In zh, this message translates to:
  /// **'工作台负面提示词为空'**
  String get libraryEditWorkspaceNegativeEmpty;

  /// No description provided for @libraryEditTitleEmpty.
  ///
  /// In zh, this message translates to:
  /// **'请输入词组合名称'**
  String get libraryEditTitleEmpty;

  /// No description provided for @libraryEditPromptEmpty.
  ///
  /// In zh, this message translates to:
  /// **'请输入主提示词内容'**
  String get libraryEditPromptEmpty;

  /// No description provided for @libraryEditUpdatedSuccess.
  ///
  /// In zh, this message translates to:
  /// **'已更新词组合: {title}'**
  String libraryEditUpdatedSuccess(String title);

  /// No description provided for @libraryEditCreatedSuccess.
  ///
  /// In zh, this message translates to:
  /// **'已添加词组合: {title}'**
  String libraryEditCreatedSuccess(String title);

  /// No description provided for @libraryEditSaveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败: {error}'**
  String libraryEditSaveFailed(String error);

  /// No description provided for @libraryEditDialogTitleEdit.
  ///
  /// In zh, this message translates to:
  /// **'编辑词组合'**
  String get libraryEditDialogTitleEdit;

  /// No description provided for @libraryEditFieldTitle.
  ///
  /// In zh, this message translates to:
  /// **'组合名称'**
  String get libraryEditFieldTitle;

  /// No description provided for @libraryEditFieldTitleHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：赛博朋克猫耳少女 / 日系水彩插画'**
  String get libraryEditFieldTitleHint;

  /// No description provided for @libraryEditFieldCategory.
  ///
  /// In zh, this message translates to:
  /// **'分类'**
  String get libraryEditFieldCategory;

  /// No description provided for @libraryEditFieldCustomCategoryHint.
  ///
  /// In zh, this message translates to:
  /// **'输入自定义分类名称 (如：光影、视角)'**
  String get libraryEditFieldCustomCategoryHint;

  /// No description provided for @libraryEditFieldPrompt.
  ///
  /// In zh, this message translates to:
  /// **'主提示词'**
  String get libraryEditFieldPrompt;

  /// No description provided for @libraryEditFillFromPrompt.
  ///
  /// In zh, this message translates to:
  /// **'填入工作台主词'**
  String get libraryEditFillFromPrompt;

  /// No description provided for @libraryEditFieldPromptHint.
  ///
  /// In zh, this message translates to:
  /// **'输入正向提示词 (如: 1girl, hatsune miku, cybernetic...)'**
  String get libraryEditFieldPromptHint;

  /// No description provided for @libraryEditFieldPrefix.
  ///
  /// In zh, this message translates to:
  /// **'前置词'**
  String get libraryEditFieldPrefix;

  /// No description provided for @libraryEditFieldPrefixHint.
  ///
  /// In zh, this message translates to:
  /// **'放置于主提示词最前的画风/画师前缀 (如: artist:..., watercolor style...)'**
  String get libraryEditFieldPrefixHint;

  /// No description provided for @libraryEditFieldSuffix.
  ///
  /// In zh, this message translates to:
  /// **'后置词'**
  String get libraryEditFieldSuffix;

  /// No description provided for @libraryEditFieldSuffixHint.
  ///
  /// In zh, this message translates to:
  /// **'放置于主提示词最后的画风后缀 (如: very aesthetic, soft lighting...)'**
  String get libraryEditFieldSuffixHint;

  /// No description provided for @libraryEditFillAllStyleFromWorkbench.
  ///
  /// In zh, this message translates to:
  /// **'从工作台填入画风'**
  String get libraryEditFillAllStyleFromWorkbench;

  /// No description provided for @libraryEditStyleContentEmpty.
  ///
  /// In zh, this message translates to:
  /// **'请至少填写前置词、后置词、负面提示词或模型参数与预设中的一项'**
  String get libraryEditStyleContentEmpty;

  /// No description provided for @libraryEditCharacterOnlyBadge.
  ///
  /// In zh, this message translates to:
  /// **'角色 / 风格可用'**
  String get libraryEditCharacterOnlyBadge;

  /// No description provided for @libraryEditFillFromNegative.
  ///
  /// In zh, this message translates to:
  /// **'填入工作台负面提示词'**
  String get libraryEditFillFromNegative;

  /// No description provided for @libraryEditFieldNegativeHint.
  ///
  /// In zh, this message translates to:
  /// **'角色/画风专有负面词 (如: worst quality, bad hands, mutated...)'**
  String get libraryEditFieldNegativeHint;

  /// No description provided for @libraryEditFieldTags.
  ///
  /// In zh, this message translates to:
  /// **'检索标签'**
  String get libraryEditFieldTags;

  /// No description provided for @libraryEditFieldTagsHint.
  ///
  /// In zh, this message translates to:
  /// **'用于快速筛选，用逗号分隔 (例如：miku, 水彩, 二次元, 赛博)'**
  String get libraryEditFieldTagsHint;

  /// No description provided for @libraryEditSaveButton.
  ///
  /// In zh, this message translates to:
  /// **'保存修改'**
  String get libraryEditSaveButton;

  /// No description provided for @libraryEditCreateButton.
  ///
  /// In zh, this message translates to:
  /// **'创建词组合'**
  String get libraryEditCreateButton;

  /// No description provided for @libraryEditPosterTitle.
  ///
  /// In zh, this message translates to:
  /// **'设置预览图'**
  String get libraryEditPosterTitle;

  /// No description provided for @libraryEditPickLocalImage.
  ///
  /// In zh, this message translates to:
  /// **'选择本地图片'**
  String get libraryEditPickLocalImage;

  /// No description provided for @libraryEditUseCanvasImage.
  ///
  /// In zh, this message translates to:
  /// **'使用画板当前图'**
  String get libraryEditUseCanvasImage;

  /// No description provided for @libraryEditRemovePreviewImage.
  ///
  /// In zh, this message translates to:
  /// **'移除预览图'**
  String get libraryEditRemovePreviewImage;

  /// No description provided for @tagAcAlias.
  ///
  /// In zh, this message translates to:
  /// **'别名: {alias}'**
  String tagAcAlias(String alias);

  /// No description provided for @tagBrowserTitle.
  ///
  /// In zh, this message translates to:
  /// **'Danbooru 标签库'**
  String get tagBrowserTitle;

  /// No description provided for @tagBrowserSearchHint.
  ///
  /// In zh, this message translates to:
  /// **'输入英文或中文搜索 14万+ Danbooru 标签...'**
  String get tagBrowserSearchHint;

  /// No description provided for @tagBrowserAddedTag.
  ///
  /// In zh, this message translates to:
  /// **'已添加标签: {tag}'**
  String tagBrowserAddedTag(String tag);

  /// No description provided for @tagBrowserAddedTagWithZh.
  ///
  /// In zh, this message translates to:
  /// **'已添加标签: {tag} ({zh})'**
  String tagBrowserAddedTagWithZh(String tag, String zh);

  /// No description provided for @tagBrowserNoMatchingTitle.
  ///
  /// In zh, this message translates to:
  /// **'未找到匹配标签'**
  String get tagBrowserNoMatchingTitle;

  /// No description provided for @chatModelNoVisionNotice.
  ///
  /// In zh, this message translates to:
  /// **'当前模型不支持图片输入，请先切换到多模态模型'**
  String get chatModelNoVisionNotice;

  /// No description provided for @chatMaxAttachmentsNotice.
  ///
  /// In zh, this message translates to:
  /// **'一次最多附带 {count} 张图片'**
  String chatMaxAttachmentsNotice(int count);

  /// No description provided for @chatImageParseFailedNotice.
  ///
  /// In zh, this message translates to:
  /// **'图片解析失败，请换一张图片重试'**
  String get chatImageParseFailedNotice;

  /// No description provided for @chatMaxFileAttachmentsNotice.
  ///
  /// In zh, this message translates to:
  /// **'一次最多附带 {count} 个文件'**
  String chatMaxFileAttachmentsNotice(int count);

  /// No description provided for @chatAttachmentParseFailedNotice.
  ///
  /// In zh, this message translates to:
  /// **'附件解析失败，请换一个文件重试'**
  String get chatAttachmentParseFailedNotice;

  /// No description provided for @chatAttachmentUnsupportedNotice.
  ///
  /// In zh, this message translates to:
  /// **'暂不支持该文件格式或文件超过 2 MB 上限'**
  String get chatAttachmentUnsupportedNotice;

  /// No description provided for @chatModelNoVisionBeforeSendNotice.
  ///
  /// In zh, this message translates to:
  /// **'当前模型不支持图片输入，发送前请切换到多模态模型'**
  String get chatModelNoVisionBeforeSendNotice;

  /// No description provided for @chatInputHint.
  ///
  /// In zh, this message translates to:
  /// **'输入消息...'**
  String get chatInputHint;

  /// No description provided for @chatSendTooltip.
  ///
  /// In zh, this message translates to:
  /// **'发送（Enter）'**
  String get chatSendTooltip;

  /// No description provided for @chatSendingTooltip.
  ///
  /// In zh, this message translates to:
  /// **'正在回复'**
  String get chatSendingTooltip;

  /// No description provided for @chatThinkingEffortNone.
  ///
  /// In zh, this message translates to:
  /// **'无'**
  String get chatThinkingEffortNone;

  /// No description provided for @chatThinkingEffortLow.
  ///
  /// In zh, this message translates to:
  /// **'低'**
  String get chatThinkingEffortLow;

  /// No description provided for @chatThinkingEffortMedium.
  ///
  /// In zh, this message translates to:
  /// **'中'**
  String get chatThinkingEffortMedium;

  /// No description provided for @chatThinkingEffortHigh.
  ///
  /// In zh, this message translates to:
  /// **'高'**
  String get chatThinkingEffortHigh;

  /// No description provided for @chatThinkingEffortXHigh.
  ///
  /// In zh, this message translates to:
  /// **'超高'**
  String get chatThinkingEffortXHigh;

  /// No description provided for @chatThinkingEffortMax.
  ///
  /// In zh, this message translates to:
  /// **'最高'**
  String get chatThinkingEffortMax;

  /// No description provided for @chatSessionUsageEmpty.
  ///
  /// In zh, this message translates to:
  /// **'当前会话暂无 Token 用量记录'**
  String get chatSessionUsageEmpty;

  /// No description provided for @chatSessionUsageTitle.
  ///
  /// In zh, this message translates to:
  /// **'当前会话 Token 用量'**
  String get chatSessionUsageTitle;

  /// No description provided for @chatSessionUsageDetail.
  ///
  /// In zh, this message translates to:
  /// **'输入 {input} · 输出 {output} · 总计 {total}'**
  String chatSessionUsageDetail(String input, String output, String total);

  /// No description provided for @chatSessionUsageCacheRead.
  ///
  /// In zh, this message translates to:
  /// **' · 缓存读 {cacheRead}'**
  String chatSessionUsageCacheRead(String cacheRead);

  /// No description provided for @chatSessionUsageCacheReadWithRate.
  ///
  /// In zh, this message translates to:
  /// **' · 缓存读 {cacheRead} ({rate}%)'**
  String chatSessionUsageCacheReadWithRate(String cacheRead, String rate);

  /// No description provided for @chatToolNoOutput.
  ///
  /// In zh, this message translates to:
  /// **'(无输出)'**
  String get chatToolNoOutput;

  /// No description provided for @chatToolResultSummary.
  ///
  /// In zh, this message translates to:
  /// **'{count} 行 · {firstLine}'**
  String chatToolResultSummary(int count, String firstLine);

  /// No description provided for @chatThinkingProgress.
  ///
  /// In zh, this message translates to:
  /// **'正在思考...'**
  String get chatThinkingProgress;

  /// No description provided for @chatConceiving.
  ///
  /// In zh, this message translates to:
  /// **'处理中...'**
  String get chatConceiving;

  /// No description provided for @chatRemoveAttachmentTooltip.
  ///
  /// In zh, this message translates to:
  /// **'移除附件'**
  String get chatRemoveAttachmentTooltip;

  /// No description provided for @chatAddAttachmentTooltip.
  ///
  /// In zh, this message translates to:
  /// **'添加附件'**
  String get chatAddAttachmentTooltip;

  /// No description provided for @rewindBackTooltip.
  ///
  /// In zh, this message translates to:
  /// **'返回对话 (ESC)'**
  String get rewindBackTooltip;

  /// No description provided for @rewindTitle.
  ///
  /// In zh, this message translates to:
  /// **'回溯对话'**
  String get rewindTitle;

  /// No description provided for @rewindEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'当前会话暂无历史对话轮次可回溯'**
  String get rewindEmptyTitle;

  /// No description provided for @rewindBackAction.
  ///
  /// In zh, this message translates to:
  /// **'返回对话'**
  String get rewindBackAction;

  /// No description provided for @rewindCurrentBadge.
  ///
  /// In zh, this message translates to:
  /// **'当前'**
  String get rewindCurrentBadge;

  /// No description provided for @rewindContinueHereAction.
  ///
  /// In zh, this message translates to:
  /// **'从此继续'**
  String get rewindContinueHereAction;

  /// No description provided for @rewindSwitchHereAction.
  ///
  /// In zh, this message translates to:
  /// **'切到此处'**
  String get rewindSwitchHereAction;

  /// No description provided for @rewindEditPromptAction.
  ///
  /// In zh, this message translates to:
  /// **'改写提问'**
  String get rewindEditPromptAction;

  /// No description provided for @rewindReplyBranchLabel.
  ///
  /// In zh, this message translates to:
  /// **'回复分支'**
  String get rewindReplyBranchLabel;

  /// No description provided for @rewindSelectNodeHint.
  ///
  /// In zh, this message translates to:
  /// **'选择节点切换或改写'**
  String get rewindSelectNodeHint;

  /// No description provided for @rewindRestoreParamsHint.
  ///
  /// In zh, this message translates to:
  /// **'同步恢复 {time} 参数'**
  String rewindRestoreParamsHint(String time);

  /// No description provided for @rewindImageAttachments.
  ///
  /// In zh, this message translates to:
  /// **'{count} 张图片'**
  String rewindImageAttachments(int count);

  /// No description provided for @sessionRenameTitle.
  ///
  /// In zh, this message translates to:
  /// **'重命名会话'**
  String get sessionRenameTitle;

  /// No description provided for @sessionRenameHint.
  ///
  /// In zh, this message translates to:
  /// **'请输入会话新名称...'**
  String get sessionRenameHint;

  /// No description provided for @sessionDeleteTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除会话'**
  String get sessionDeleteTitle;

  /// No description provided for @sessionDateFormat.
  ///
  /// In zh, this message translates to:
  /// **'{month}月{day}日 {time}'**
  String sessionDateFormat(int month, int day, String time);

  /// No description provided for @sessionTitle.
  ///
  /// In zh, this message translates to:
  /// **'会话管理'**
  String get sessionTitle;

  /// No description provided for @sessionNew.
  ///
  /// In zh, this message translates to:
  /// **'新建会话'**
  String get sessionNew;

  /// No description provided for @sessionSearchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索历史会话...'**
  String get sessionSearchHint;

  /// No description provided for @sessionNoMatchingTitle.
  ///
  /// In zh, this message translates to:
  /// **'未找到匹配的会话'**
  String get sessionNoMatchingTitle;

  /// No description provided for @sessionEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'暂无历史会话记录'**
  String get sessionEmptyTitle;

  /// No description provided for @sessionCurrentBadge.
  ///
  /// In zh, this message translates to:
  /// **'当前'**
  String get sessionCurrentBadge;

  /// No description provided for @sessionRenameAction.
  ///
  /// In zh, this message translates to:
  /// **'重命名'**
  String get sessionRenameAction;

  /// No description provided for @sessionFilterTooltip.
  ///
  /// In zh, this message translates to:
  /// **'筛选'**
  String get sessionFilterTooltip;

  /// No description provided for @sessionGroupYesterday.
  ///
  /// In zh, this message translates to:
  /// **'昨天'**
  String get sessionGroupYesterday;

  /// No description provided for @sessionGroupEarlier.
  ///
  /// In zh, this message translates to:
  /// **'更早'**
  String get sessionGroupEarlier;

  /// No description provided for @sessionFilterEmpty.
  ///
  /// In zh, this message translates to:
  /// **'空会话'**
  String get sessionFilterEmpty;

  /// No description provided for @sessionInvertSelection.
  ///
  /// In zh, this message translates to:
  /// **'反选'**
  String get sessionInvertSelection;

  /// No description provided for @askCardDefaultHeader.
  ///
  /// In zh, this message translates to:
  /// **'向用户提问'**
  String get askCardDefaultHeader;

  /// No description provided for @askCardSubmit.
  ///
  /// In zh, this message translates to:
  /// **'提交回答'**
  String get askCardSubmit;

  /// No description provided for @askCardCustomInputHint.
  ///
  /// In zh, this message translates to:
  /// **'输入自定义回答...'**
  String get askCardCustomInputHint;

  /// No description provided for @askCardNextQuestion.
  ///
  /// In zh, this message translates to:
  /// **'下一题'**
  String get askCardNextQuestion;

  /// No description provided for @askCardPrevQuestionTooltip.
  ///
  /// In zh, this message translates to:
  /// **'上一题'**
  String get askCardPrevQuestionTooltip;

  /// No description provided for @askCardNextQuestionTooltip.
  ///
  /// In zh, this message translates to:
  /// **'下一题'**
  String get askCardNextQuestionTooltip;

  /// No description provided for @askCardNoticeAction.
  ///
  /// In zh, this message translates to:
  /// **'前往处理'**
  String get askCardNoticeAction;

  /// No description provided for @askCardNoticeQuestionTitle.
  ///
  /// In zh, this message translates to:
  /// **'AI 正在等待回答'**
  String get askCardNoticeQuestionTitle;

  /// No description provided for @askCardNoticePaymentTitle.
  ///
  /// In zh, this message translates to:
  /// **'AI 请求点数确认'**
  String get askCardNoticePaymentTitle;

  /// No description provided for @chatThinkingProcess.
  ///
  /// In zh, this message translates to:
  /// **'思考过程'**
  String get chatThinkingProcess;

  /// No description provided for @canvasBadgeUnsaved.
  ///
  /// In zh, this message translates to:
  /// **'未保存'**
  String get canvasBadgeUnsaved;

  /// No description provided for @canvasBadgeUpscale.
  ///
  /// In zh, this message translates to:
  /// **'放大'**
  String get canvasBadgeUpscale;

  /// No description provided for @canvasBadgeInpaint.
  ///
  /// In zh, this message translates to:
  /// **'修复'**
  String get canvasBadgeInpaint;

  /// No description provided for @canvasBadgeAiEdit.
  ///
  /// In zh, this message translates to:
  /// **'AI 编辑'**
  String get canvasBadgeAiEdit;

  /// No description provided for @canvasBadgeImported.
  ///
  /// In zh, this message translates to:
  /// **'导入'**
  String get canvasBadgeImported;

  /// No description provided for @tagCatGeneral.
  ///
  /// In zh, this message translates to:
  /// **'通用'**
  String get tagCatGeneral;

  /// No description provided for @tagCatArtist.
  ///
  /// In zh, this message translates to:
  /// **'画师'**
  String get tagCatArtist;

  /// No description provided for @tagCatCopyright.
  ///
  /// In zh, this message translates to:
  /// **'作品'**
  String get tagCatCopyright;

  /// No description provided for @tagCatCharacter.
  ///
  /// In zh, this message translates to:
  /// **'角色'**
  String get tagCatCharacter;

  /// No description provided for @tagCatMeta.
  ///
  /// In zh, this message translates to:
  /// **'元数据'**
  String get tagCatMeta;

  /// No description provided for @llmProtocolOpenAiChat.
  ///
  /// In zh, this message translates to:
  /// **'OpenAI 兼容 (/chat/completions)'**
  String get llmProtocolOpenAiChat;

  /// No description provided for @llmProtocolOpenAiResponses.
  ///
  /// In zh, this message translates to:
  /// **'OpenAI Responses (/responses)'**
  String get llmProtocolOpenAiResponses;

  /// No description provided for @llmProtocolAnthropicMessages.
  ///
  /// In zh, this message translates to:
  /// **'Anthropic Messages (/messages)'**
  String get llmProtocolAnthropicMessages;

  /// No description provided for @llmProtocolGoogleInteractions.
  ///
  /// In zh, this message translates to:
  /// **'Google Interactions (/interactions)'**
  String get llmProtocolGoogleInteractions;

  /// No description provided for @llmProtocolOpenAiImages.
  ///
  /// In zh, this message translates to:
  /// **'图像生成 (/images/generations)'**
  String get llmProtocolOpenAiImages;

  /// No description provided for @thinkingFormatAuto.
  ///
  /// In zh, this message translates to:
  /// **'自动 (按端点识别)'**
  String get thinkingFormatAuto;

  /// No description provided for @thinkingFormatOpenai.
  ///
  /// In zh, this message translates to:
  /// **'OpenAI (reasoning_effort)'**
  String get thinkingFormatOpenai;

  /// No description provided for @thinkingFormatDeepseek.
  ///
  /// In zh, this message translates to:
  /// **'DeepSeek (thinking)'**
  String get thinkingFormatDeepseek;

  /// No description provided for @thinkingFormatQwen.
  ///
  /// In zh, this message translates to:
  /// **'Qwen (enable_thinking)'**
  String get thinkingFormatQwen;

  /// No description provided for @thinkingFormatQwenChatTemplate.
  ///
  /// In zh, this message translates to:
  /// **'Qwen Chat Template'**
  String get thinkingFormatQwenChatTemplate;

  /// No description provided for @thinkingFormatZai.
  ///
  /// In zh, this message translates to:
  /// **'Z.ai (thinking + clear_thinking)'**
  String get thinkingFormatZai;

  /// No description provided for @thinkingFormatOpenrouter.
  ///
  /// In zh, this message translates to:
  /// **'OpenRouter (reasoning.effort)'**
  String get thinkingFormatOpenrouter;

  /// No description provided for @thinkingFormatTogether.
  ///
  /// In zh, this message translates to:
  /// **'Together (reasoning.enabled)'**
  String get thinkingFormatTogether;

  /// No description provided for @libraryCatCharacter.
  ///
  /// In zh, this message translates to:
  /// **'角色'**
  String get libraryCatCharacter;

  /// No description provided for @libraryCatStyle.
  ///
  /// In zh, this message translates to:
  /// **'风格'**
  String get libraryCatStyle;

  /// No description provided for @libraryCatAttire.
  ///
  /// In zh, this message translates to:
  /// **'服装'**
  String get libraryCatAttire;

  /// No description provided for @libraryCatComposition.
  ///
  /// In zh, this message translates to:
  /// **'构图'**
  String get libraryCatComposition;

  /// No description provided for @libraryCatEnvironment.
  ///
  /// In zh, this message translates to:
  /// **'环境'**
  String get libraryCatEnvironment;

  /// No description provided for @libraryCatEffect.
  ///
  /// In zh, this message translates to:
  /// **'特效'**
  String get libraryCatEffect;

  /// No description provided for @libraryCatOther.
  ///
  /// In zh, this message translates to:
  /// **'其他'**
  String get libraryCatOther;

  /// No description provided for @vmGenDoneUnsaved.
  ///
  /// In zh, this message translates to:
  /// **'生图完成 (未保存，可点击画板右下角保存)'**
  String get vmGenDoneUnsaved;

  /// No description provided for @vmGenDoneSavedTo.
  ///
  /// In zh, this message translates to:
  /// **'生图完成，已保存在 {path}'**
  String vmGenDoneSavedTo(String path);

  /// No description provided for @vmGenLocalPath.
  ///
  /// In zh, this message translates to:
  /// **'本地'**
  String get vmGenLocalPath;

  /// No description provided for @vmGenNoSaveDir.
  ///
  /// In zh, this message translates to:
  /// **'未设置本地存储目录，请先在设置中配置保存路径。'**
  String get vmGenNoSaveDir;

  /// No description provided for @vmGenSaveFailedNoTarget.
  ///
  /// In zh, this message translates to:
  /// **'保存图片失败：未找到图片或存储目录不可写。'**
  String get vmGenSaveFailedNoTarget;

  /// No description provided for @vmGenSavedTo.
  ///
  /// In zh, this message translates to:
  /// **'已保存到 {path}'**
  String vmGenSavedTo(String path);

  /// No description provided for @vmGenSaveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存图片失败: {error}'**
  String vmGenSaveFailed(String error);

  /// No description provided for @vmGenAborted.
  ///
  /// In zh, this message translates to:
  /// **'已终止生成'**
  String get vmGenAborted;

  /// No description provided for @vmGenEmptyPrompt.
  ///
  /// In zh, this message translates to:
  /// **'提示词不能为空，请先在左侧或对话框中输入描述。'**
  String get vmGenEmptyPrompt;

  /// No description provided for @vmGenNoApiKey.
  ///
  /// In zh, this message translates to:
  /// **'未配置 NovelAI API Key，请点击右上角设置。'**
  String get vmGenNoApiKey;

  /// No description provided for @vmGenRequesting.
  ///
  /// In zh, this message translates to:
  /// **'正在请求 NovelAI 生图 ({width}x{height}, {steps}步)...'**
  String vmGenRequesting(int width, int height, int steps);

  /// No description provided for @vmGenFailed.
  ///
  /// In zh, this message translates to:
  /// **'生图失败: {error}'**
  String vmGenFailed(String error);

  /// No description provided for @vmUpscaleNoImage.
  ///
  /// In zh, this message translates to:
  /// **'当前画板中无图片可供放大。'**
  String get vmUpscaleNoImage;

  /// No description provided for @vmUpscaleNoApiKey.
  ///
  /// In zh, this message translates to:
  /// **'未配置 NovelAI API Key。'**
  String get vmUpscaleNoApiKey;

  /// No description provided for @vmUpscaleRunning.
  ///
  /// In zh, this message translates to:
  /// **'正在执行图像超分放大...'**
  String get vmUpscaleRunning;

  /// No description provided for @vmUpscaleDoneUnsaved.
  ///
  /// In zh, this message translates to:
  /// **'放大完成 ({width}x{height}，未保存)'**
  String vmUpscaleDoneUnsaved(int width, int height);

  /// No description provided for @vmUpscaleDone.
  ///
  /// In zh, this message translates to:
  /// **'放大完成 ({width}x{height})'**
  String vmUpscaleDone(int width, int height);

  /// No description provided for @vmUpscaleFailed.
  ///
  /// In zh, this message translates to:
  /// **'放大失败: {error}'**
  String vmUpscaleFailed(String error);

  /// No description provided for @vmChatSlashNoImage.
  ///
  /// In zh, this message translates to:
  /// **'当前指令不支持附带附件，请直接发送对话消息或使用 /skill 等带消息指令'**
  String get vmChatSlashNoImage;

  /// No description provided for @vmChatSlashBusy.
  ///
  /// In zh, this message translates to:
  /// **'回复生成中暂不支持执行此指令'**
  String get vmChatSlashBusy;

  /// No description provided for @vmChatSlashFailed.
  ///
  /// In zh, this message translates to:
  /// **'指令执行失败: {error}'**
  String vmChatSlashFailed(String error);

  /// No description provided for @vmChatRetryNotice.
  ///
  /// In zh, this message translates to:
  /// **'请求失败自动重试 ({attempt}/{max}): {reason} · {retry}'**
  String vmChatRetryNotice(int attempt, int max, String reason, String retry);

  /// No description provided for @vmChatRetryDelayed.
  ///
  /// In zh, this message translates to:
  /// **'{seconds} 秒后重试'**
  String vmChatRetryDelayed(int seconds);

  /// No description provided for @vmChatRetrySoon.
  ///
  /// In zh, this message translates to:
  /// **'即将重试'**
  String get vmChatRetrySoon;

  /// No description provided for @vmChatRetryUnlimitedNotice.
  ///
  /// In zh, this message translates to:
  /// **'持续重试中 (第 {attempt} 次): {reason} · {retry}'**
  String vmChatRetryUnlimitedNotice(int attempt, String reason, String retry);

  /// No description provided for @chatRetryNowButton.
  ///
  /// In zh, this message translates to:
  /// **'立即重试'**
  String get chatRetryNowButton;

  /// No description provided for @vmChatCompacted.
  ///
  /// In zh, this message translates to:
  /// **'上下文已自动压缩 ({before} → {after} tokens)，更早消息已摘要替换'**
  String vmChatCompacted(int before, int after);

  /// No description provided for @vmChatError.
  ///
  /// In zh, this message translates to:
  /// **'对话异常: {error}'**
  String vmChatError(String error);

  /// No description provided for @vmChatProviderNotConfigured.
  ///
  /// In zh, this message translates to:
  /// **'未配置 LLM 供应商，请在设置中添加供应商和 API Key。'**
  String get vmChatProviderNotConfigured;

  /// No description provided for @vmChatApiKeyMissing.
  ///
  /// In zh, this message translates to:
  /// **'当前 LLM 供应商未填写 API Key，请在设置中添加。'**
  String get vmChatApiKeyMissing;

  /// No description provided for @vmChatContextWindowInsufficient.
  ///
  /// In zh, this message translates to:
  /// **'压缩后上下文仍超过模型的安全窗口。请释放旧回复、手动压缩，或切换到更大上下文窗口的模型。'**
  String get vmChatContextWindowInsufficient;

  /// No description provided for @vmChatModelRequestFailed.
  ///
  /// In zh, this message translates to:
  /// **'模型请求失败。请检查供应商和模型设置后重试。'**
  String get vmChatModelRequestFailed;

  /// No description provided for @vmChatForceAborted.
  ///
  /// In zh, this message translates to:
  /// **'已强制终止当前生成'**
  String get vmChatForceAborted;

  /// No description provided for @vmCostNoOpusQuota.
  ///
  /// In zh, this message translates to:
  /// **'当前账号无 Opus 免费额度'**
  String get vmCostNoOpusQuota;

  /// No description provided for @vmCostEstimate.
  ///
  /// In zh, this message translates to:
  /// **'预计消耗 {cost} Anlas 点数'**
  String vmCostEstimate(int cost);

  /// No description provided for @vmCostWillCost.
  ///
  /// In zh, this message translates to:
  /// **'将消耗 Anlas 点数'**
  String get vmCostWillCost;

  /// No description provided for @vmCostTitle.
  ///
  /// In zh, this message translates to:
  /// **'点数消耗申请'**
  String get vmCostTitle;

  /// No description provided for @vmCostGenQuestion.
  ///
  /// In zh, this message translates to:
  /// **'本次生图参数（{reasons}）{cost}。是否确认生成？'**
  String vmCostGenQuestion(String reasons, String cost);

  /// No description provided for @vmCostGenConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确认生成'**
  String get vmCostGenConfirm;

  /// No description provided for @vmCostGenConfirmDesc.
  ///
  /// In zh, this message translates to:
  /// **'使用当前参数直接生图并扣除点数'**
  String get vmCostGenConfirmDesc;

  /// No description provided for @vmCostGenCancel.
  ///
  /// In zh, this message translates to:
  /// **'取消生图'**
  String get vmCostGenCancel;

  /// No description provided for @vmCostGenCancelDesc.
  ///
  /// In zh, this message translates to:
  /// **'取消本次生成，调整参数至免费区间'**
  String get vmCostGenCancelDesc;

  /// No description provided for @vmCostUpscaleQuestion.
  ///
  /// In zh, this message translates to:
  /// **'将输入尺寸 {width}x{height} 的图片执行官方超分放大，预计消耗 {cost} Anlas 点数。是否确认放大？'**
  String vmCostUpscaleQuestion(int width, int height, int cost);

  /// No description provided for @vmCostUpscaleConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确认放大'**
  String get vmCostUpscaleConfirm;

  /// No description provided for @vmCostUpscaleConfirmDesc.
  ///
  /// In zh, this message translates to:
  /// **'执行官方超分并扣除点数'**
  String get vmCostUpscaleConfirmDesc;

  /// No description provided for @vmCostUpscaleCancel.
  ///
  /// In zh, this message translates to:
  /// **'取消放大'**
  String get vmCostUpscaleCancel;

  /// No description provided for @vmCostUpscaleCancelDesc.
  ///
  /// In zh, this message translates to:
  /// **'取消本次超分操作'**
  String get vmCostUpscaleCancelDesc;

  /// No description provided for @vmInpaintConverted.
  ///
  /// In zh, this message translates to:
  /// **'已将批注转换为修复选区'**
  String get vmInpaintConverted;

  /// No description provided for @vmInpaintSentToBoard.
  ///
  /// In zh, this message translates to:
  /// **'已发送到修复画板: {path}'**
  String vmInpaintSentToBoard(String path);

  /// No description provided for @vmInpaintNoImage.
  ///
  /// In zh, this message translates to:
  /// **'未找到可供修复的底图，请先选择或生成图片。'**
  String get vmInpaintNoImage;

  /// No description provided for @vmInpaintNoMask.
  ///
  /// In zh, this message translates to:
  /// **'请先在修复画板框选或用画笔绘制待修复区域。'**
  String get vmInpaintNoMask;

  /// No description provided for @vmInpaintNoApiKey.
  ///
  /// In zh, this message translates to:
  /// **'未配置 NovelAI API Key，请在设置中输入 Token。'**
  String get vmInpaintNoApiKey;

  /// No description provided for @vmInpaintRunning.
  ///
  /// In zh, this message translates to:
  /// **'正在执行局部修复...'**
  String get vmInpaintRunning;

  /// No description provided for @vmInpaintDone.
  ///
  /// In zh, this message translates to:
  /// **'局部修复完成'**
  String get vmInpaintDone;

  /// No description provided for @vmInpaintFailed.
  ///
  /// In zh, this message translates to:
  /// **'修复失败: {error}'**
  String vmInpaintFailed(String error);

  /// No description provided for @vmAiEditNoImage.
  ///
  /// In zh, this message translates to:
  /// **'未找到可供编辑的底图，请先选择或生成图片。'**
  String get vmAiEditNoImage;

  /// No description provided for @vmAiEditNoModel.
  ///
  /// In zh, this message translates to:
  /// **'未配置 AI 编辑模型，请在设置 → 模型页选择供应商与图像模型。'**
  String get vmAiEditNoModel;

  /// No description provided for @vmAiEditNoKey.
  ///
  /// In zh, this message translates to:
  /// **'图像模型供应商「{provider}」未配置 API Key，请先在设置中填写。'**
  String vmAiEditNoKey(String provider);

  /// No description provided for @vmAiEditEmptyPrompt.
  ///
  /// In zh, this message translates to:
  /// **'请先输入 AI 编辑的修改指令（在修复页关闭「复用工作台提示词作为指令」后填写）。'**
  String get vmAiEditEmptyPrompt;

  /// No description provided for @vmAiEditRunning.
  ///
  /// In zh, this message translates to:
  /// **'正在执行 AI 编辑...'**
  String get vmAiEditRunning;

  /// No description provided for @vmAiEditDone.
  ///
  /// In zh, this message translates to:
  /// **'AI 编辑完成'**
  String get vmAiEditDone;

  /// No description provided for @vmAiEditDoneLayers.
  ///
  /// In zh, this message translates to:
  /// **'AI 编辑完成，已生成 {count} 个图层'**
  String vmAiEditDoneLayers(int count);

  /// No description provided for @vmAiEditDoneSvg.
  ///
  /// In zh, this message translates to:
  /// **'AI 编辑完成，已导出 {count} 个 SVG 文件'**
  String vmAiEditDoneSvg(int count);

  /// No description provided for @vmAiEditDoneLayersAndSvg.
  ///
  /// In zh, this message translates to:
  /// **'AI 编辑完成，已生成 {layers} 个图层并导出 {svgs} 个 SVG 文件'**
  String vmAiEditDoneLayersAndSvg(int layers, int svgs);

  /// No description provided for @vmAiEditFailed.
  ///
  /// In zh, this message translates to:
  /// **'AI 编辑失败: {error}'**
  String vmAiEditFailed(String error);

  /// No description provided for @vmSessionSwitched.
  ///
  /// In zh, this message translates to:
  /// **'已切换会话: {title}'**
  String vmSessionSwitched(String title);

  /// No description provided for @vmSessionCreated.
  ///
  /// In zh, this message translates to:
  /// **'已创建新会话'**
  String get vmSessionCreated;

  /// No description provided for @vmSessionDeleted.
  ///
  /// In zh, this message translates to:
  /// **'会话已删除'**
  String get vmSessionDeleted;

  /// No description provided for @vmRewindChatAndParams.
  ///
  /// In zh, this message translates to:
  /// **'已回到该轮对话，原后续记录已保留为分支，参数已回退'**
  String get vmRewindChatAndParams;

  /// No description provided for @vmRewindChatOnly.
  ///
  /// In zh, this message translates to:
  /// **'已回到该轮对话，原后续记录已保留为分支'**
  String get vmRewindChatOnly;

  /// No description provided for @vmRewindToInput.
  ///
  /// In zh, this message translates to:
  /// **'消息已放回输入框，不会自动发送。原后续记录已保留为分支'**
  String get vmRewindToInput;

  /// No description provided for @vmRewindToInputWithParams.
  ///
  /// In zh, this message translates to:
  /// **'消息已放回输入框，不会自动发送。原后续记录已保留为分支，参数已回退'**
  String get vmRewindToInputWithParams;

  /// No description provided for @vmRewindUndone.
  ///
  /// In zh, this message translates to:
  /// **'已撤回回溯，恢复原对话'**
  String get vmRewindUndone;

  /// No description provided for @vmHistoryDeleted.
  ///
  /// In zh, this message translates to:
  /// **'已从历史记录删除图片'**
  String get vmHistoryDeleted;

  /// No description provided for @vmHistoryCleared.
  ///
  /// In zh, this message translates to:
  /// **'已清空历史记录'**
  String get vmHistoryCleared;

  /// No description provided for @vmMetadataApplied.
  ///
  /// In zh, this message translates to:
  /// **'已应用图片元数据至工作台'**
  String get vmMetadataApplied;

  /// No description provided for @vmNewCharacterName.
  ///
  /// In zh, this message translates to:
  /// **'新角色'**
  String get vmNewCharacterName;

  /// No description provided for @slashHelpHeader.
  ///
  /// In zh, this message translates to:
  /// **'快捷指令参考：'**
  String get slashHelpHeader;

  /// No description provided for @slashCatAgent.
  ///
  /// In zh, this message translates to:
  /// **'智能体'**
  String get slashCatAgent;

  /// No description provided for @slashCatSession.
  ///
  /// In zh, this message translates to:
  /// **'对话'**
  String get slashCatSession;

  /// No description provided for @slashCatStudio.
  ///
  /// In zh, this message translates to:
  /// **'绘图'**
  String get slashCatStudio;

  /// No description provided for @slashDescHelp.
  ///
  /// In zh, this message translates to:
  /// **'指令帮助'**
  String get slashDescHelp;

  /// No description provided for @slashDescParams.
  ///
  /// In zh, this message translates to:
  /// **'当前参数'**
  String get slashDescParams;

  /// No description provided for @slashDescPreset.
  ///
  /// In zh, this message translates to:
  /// **'切换预设'**
  String get slashDescPreset;

  /// No description provided for @slashDescSkill.
  ///
  /// In zh, this message translates to:
  /// **'加载技能'**
  String get slashDescSkill;

  /// No description provided for @slashDescModel.
  ///
  /// In zh, this message translates to:
  /// **'切换模型'**
  String get slashDescModel;

  /// No description provided for @slashDescThink.
  ///
  /// In zh, this message translates to:
  /// **'思考强度'**
  String get slashDescThink;

  /// No description provided for @slashDescSys.
  ///
  /// In zh, this message translates to:
  /// **'系统指令'**
  String get slashDescSys;

  /// No description provided for @slashDescNote.
  ///
  /// In zh, this message translates to:
  /// **'会话笔记'**
  String get slashDescNote;

  /// No description provided for @slashDescNai.
  ///
  /// In zh, this message translates to:
  /// **'快速生图'**
  String get slashDescNai;

  /// No description provided for @slashDescSize.
  ///
  /// In zh, this message translates to:
  /// **'画布尺寸'**
  String get slashDescSize;

  /// No description provided for @slashDescUpscale.
  ///
  /// In zh, this message translates to:
  /// **'超分放大'**
  String get slashDescUpscale;

  /// No description provided for @slashDescAccount.
  ///
  /// In zh, this message translates to:
  /// **'账号额度'**
  String get slashDescAccount;

  /// No description provided for @slashDescCompact.
  ///
  /// In zh, this message translates to:
  /// **'压缩上下文'**
  String get slashDescCompact;

  /// No description provided for @slashDescNew.
  ///
  /// In zh, this message translates to:
  /// **'新建会话'**
  String get slashDescNew;

  /// No description provided for @slashDescUndo.
  ///
  /// In zh, this message translates to:
  /// **'撤回上一条'**
  String get slashDescUndo;

  /// No description provided for @slashDescRetry.
  ///
  /// In zh, this message translates to:
  /// **'重试上一轮'**
  String get slashDescRetry;

  /// No description provided for @slashDescRewind.
  ///
  /// In zh, this message translates to:
  /// **'历史回溯'**
  String get slashDescRewind;

  /// No description provided for @slashDescRename.
  ///
  /// In zh, this message translates to:
  /// **'重命名'**
  String get slashDescRename;

  /// No description provided for @slashDescSession.
  ///
  /// In zh, this message translates to:
  /// **'引用会话'**
  String get slashDescSession;

  /// No description provided for @slashDescSessions.
  ///
  /// In zh, this message translates to:
  /// **'会话列表'**
  String get slashDescSessions;

  /// No description provided for @slashDescExport.
  ///
  /// In zh, this message translates to:
  /// **'导出记录'**
  String get slashDescExport;

  /// No description provided for @slashArgsSkill.
  ///
  /// In zh, this message translates to:
  /// **'<技能>'**
  String get slashArgsSkill;

  /// No description provided for @slashArgsModel.
  ///
  /// In zh, this message translates to:
  /// **'<模型>'**
  String get slashArgsModel;

  /// No description provided for @slashArgsThink.
  ///
  /// In zh, this message translates to:
  /// **'<档位>'**
  String get slashArgsThink;

  /// No description provided for @slashArgsPreset.
  ///
  /// In zh, this message translates to:
  /// **'<预设>'**
  String get slashArgsPreset;

  /// No description provided for @slashArgsSession.
  ///
  /// In zh, this message translates to:
  /// **'<会话>'**
  String get slashArgsSession;

  /// No description provided for @slashArgsPrompt.
  ///
  /// In zh, this message translates to:
  /// **'[提示词]'**
  String get slashArgsPrompt;

  /// No description provided for @slashArgsTitle.
  ///
  /// In zh, this message translates to:
  /// **'[标题]'**
  String get slashArgsTitle;

  /// No description provided for @slashArgsNewTitle.
  ///
  /// In zh, this message translates to:
  /// **'<标题>'**
  String get slashArgsNewTitle;

  /// No description provided for @slashArgsInstruction.
  ///
  /// In zh, this message translates to:
  /// **'<指令>'**
  String get slashArgsInstruction;

  /// No description provided for @slashArgsNote.
  ///
  /// In zh, this message translates to:
  /// **'[内容]'**
  String get slashArgsNote;

  /// No description provided for @slashArgsSize.
  ///
  /// In zh, this message translates to:
  /// **'<尺寸>'**
  String get slashArgsSize;

  /// No description provided for @slashArgsUpscale.
  ///
  /// In zh, this message translates to:
  /// **'[nai|rtx]'**
  String get slashArgsUpscale;

  /// No description provided for @slashSysUsage.
  ///
  /// In zh, this message translates to:
  /// **'用法: /sys <系统指令>（下一轮生效，不影响已有提示词缓存）'**
  String get slashSysUsage;

  /// No description provided for @slashSysActiveIntro.
  ///
  /// In zh, this message translates to:
  /// **'当前生效的系统指令：'**
  String get slashSysActiveIntro;

  /// No description provided for @chatSystemInstructionLabel.
  ///
  /// In zh, this message translates to:
  /// **'系统指令'**
  String get chatSystemInstructionLabel;

  /// No description provided for @slashPresetListIntro.
  ///
  /// In zh, this message translates to:
  /// **'可用预设列表：'**
  String get slashPresetListIntro;

  /// No description provided for @slashPresetUsage.
  ///
  /// In zh, this message translates to:
  /// **'用法: /preset <预设名称或ID> [消息]'**
  String get slashPresetUsage;

  /// No description provided for @slashPresetSwitched.
  ///
  /// In zh, this message translates to:
  /// **'已切换预设：{name}'**
  String slashPresetSwitched(String name);

  /// No description provided for @slashPresetNotFound.
  ///
  /// In zh, this message translates to:
  /// **'未找到预设 \"{query}\"，输入 /preset 查看可用预设。'**
  String slashPresetNotFound(String query);

  /// No description provided for @slashModelListIntro.
  ///
  /// In zh, this message translates to:
  /// **'可用模型列表：'**
  String get slashModelListIntro;

  /// No description provided for @slashModelUsage.
  ///
  /// In zh, this message translates to:
  /// **'用法: /model <模型名称或ID> [消息]'**
  String get slashModelUsage;

  /// No description provided for @slashModelSwitched.
  ///
  /// In zh, this message translates to:
  /// **'已切换模型：{name}'**
  String slashModelSwitched(String name);

  /// No description provided for @slashModelNotFound.
  ///
  /// In zh, this message translates to:
  /// **'未找到模型 \"{query}\"，输入 /model 查看可用模型。'**
  String slashModelNotFound(String query);

  /// No description provided for @slashThinkUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'当前模型不支持调整思考强度。'**
  String get slashThinkUnsupported;

  /// No description provided for @slashThinkListIntro.
  ///
  /// In zh, this message translates to:
  /// **'当前模型支持思考强度：{levels}（当前：{current}）'**
  String slashThinkListIntro(String levels, String current);

  /// No description provided for @slashThinkSwitched.
  ///
  /// In zh, this message translates to:
  /// **'思考强度已设为：{level}'**
  String slashThinkSwitched(String level);

  /// No description provided for @slashThinkInvalid.
  ///
  /// In zh, this message translates to:
  /// **'无效思考档位 \"{query}\"，支持：{levels}'**
  String slashThinkInvalid(String query, String levels);

  /// No description provided for @slashSkillListIntro.
  ///
  /// In zh, this message translates to:
  /// **'可用技能列表：'**
  String get slashSkillListIntro;

  /// No description provided for @slashSkillUsage.
  ///
  /// In zh, this message translates to:
  /// **'用法: /skill <技能名称或ID> [消息]'**
  String get slashSkillUsage;

  /// No description provided for @slashSkillApplied.
  ///
  /// In zh, this message translates to:
  /// **'已载入技能：{name}'**
  String slashSkillApplied(String name);

  /// No description provided for @slashSkillMountedChipLabel.
  ///
  /// In zh, this message translates to:
  /// **'技能'**
  String get slashSkillMountedChipLabel;

  /// No description provided for @slashSkillChipRemoveTooltip.
  ///
  /// In zh, this message translates to:
  /// **'移除技能'**
  String get slashSkillChipRemoveTooltip;

  /// No description provided for @slashSkillSendDefaultPrompt.
  ///
  /// In zh, this message translates to:
  /// **'请应用技能「{names}」处理当前任务。'**
  String slashSkillSendDefaultPrompt(String names);

  /// No description provided for @slashSkillNotFound.
  ///
  /// In zh, this message translates to:
  /// **'未找到技能 \"{query}\"，输入 /skill 查看可用技能。'**
  String slashSkillNotFound(String query);

  /// No description provided for @slashNoteEmpty.
  ///
  /// In zh, this message translates to:
  /// **'当前会话暂无笔记。输入 /note <内容> 添加，压缩后仍会保留。'**
  String get slashNoteEmpty;

  /// No description provided for @slashNoteListIntro.
  ///
  /// In zh, this message translates to:
  /// **'当前会话笔记（共 {count} 条）：'**
  String slashNoteListIntro(int count);

  /// No description provided for @slashNoteUsage.
  ///
  /// In zh, this message translates to:
  /// **'用法: /note <内容> | /note del <编号> | /note clear'**
  String get slashNoteUsage;

  /// No description provided for @slashNoteAdded.
  ///
  /// In zh, this message translates to:
  /// **'已添加会话笔记 #{id}'**
  String slashNoteAdded(int id);

  /// No description provided for @slashNoteDeleted.
  ///
  /// In zh, this message translates to:
  /// **'已删除会话笔记 #{id}'**
  String slashNoteDeleted(int id);

  /// No description provided for @slashNoteNotFound.
  ///
  /// In zh, this message translates to:
  /// **'未找到编号为 #{id} 的笔记。'**
  String slashNoteNotFound(int id);

  /// No description provided for @slashNoteCleared.
  ///
  /// In zh, this message translates to:
  /// **'已清空全部会话笔记。'**
  String get slashNoteCleared;

  /// No description provided for @slashRetryNothing.
  ///
  /// In zh, this message translates to:
  /// **'当前没有可重试的未完成请求。'**
  String get slashRetryNothing;

  /// No description provided for @slashCompactNoProvider.
  ///
  /// In zh, this message translates to:
  /// **'未配置 LLM 供应商，无法压缩上下文。'**
  String get slashCompactNoProvider;

  /// No description provided for @slashCompactEmpty.
  ///
  /// In zh, this message translates to:
  /// **'当前对话为空，无需压缩上下文。'**
  String get slashCompactEmpty;

  /// No description provided for @slashCompactRunning.
  ///
  /// In zh, this message translates to:
  /// **'正在压缩对话上下文...'**
  String get slashCompactRunning;

  /// No description provided for @slashCompactNothing.
  ///
  /// In zh, this message translates to:
  /// **'上下文没有可压缩的内容 (需要至少两轮对话)，或摘要生成失败。'**
  String get slashCompactNothing;

  /// No description provided for @slashCompactDone.
  ///
  /// In zh, this message translates to:
  /// **'上下文压缩完成 ({before} → {after} tokens)。更早的消息已替换为以下摘要，原始消息仍保留在对话流与会话记录中：\n\n{summary}'**
  String slashCompactDone(int before, int after, String summary);

  /// No description provided for @slashNewNoTitle.
  ///
  /// In zh, this message translates to:
  /// **'已创建新会话。'**
  String get slashNewNoTitle;

  /// No description provided for @slashNewWithTitle.
  ///
  /// In zh, this message translates to:
  /// **'已创建新会话: {title}'**
  String slashNewWithTitle(String title);

  /// No description provided for @slashUndoNothing.
  ///
  /// In zh, this message translates to:
  /// **'没有可撤回的用户消息。'**
  String get slashUndoNothing;

  /// No description provided for @slashRenameUsage.
  ///
  /// In zh, this message translates to:
  /// **'用法: /rename <新标题>'**
  String get slashRenameUsage;

  /// No description provided for @slashRenameNoSession.
  ///
  /// In zh, this message translates to:
  /// **'当前没有活跃会话，无法重命名。'**
  String get slashRenameNoSession;

  /// No description provided for @slashRenamed.
  ///
  /// In zh, this message translates to:
  /// **'会话已重命名为 \"{title}\"'**
  String slashRenamed(String title);

  /// No description provided for @slashSessionListIntro.
  ///
  /// In zh, this message translates to:
  /// **'可引用的历史会话：'**
  String get slashSessionListIntro;

  /// No description provided for @slashSessionUsage.
  ///
  /// In zh, this message translates to:
  /// **'用法: /session <会话标题或ID> [消息]'**
  String get slashSessionUsage;

  /// No description provided for @slashSessionEmpty.
  ///
  /// In zh, this message translates to:
  /// **'暂无其他历史会话可引用。'**
  String get slashSessionEmpty;

  /// No description provided for @slashSessionNotFound.
  ///
  /// In zh, this message translates to:
  /// **'未找到历史会话 \"{query}\"。'**
  String slashSessionNotFound(String query);

  /// No description provided for @slashSessionAttached.
  ///
  /// In zh, this message translates to:
  /// **'已授权访问会话：{title}'**
  String slashSessionAttached(String title);

  /// No description provided for @slashSessionChipLabel.
  ///
  /// In zh, this message translates to:
  /// **'会话'**
  String get slashSessionChipLabel;

  /// No description provided for @slashSessionChipRemoveTooltip.
  ///
  /// In zh, this message translates to:
  /// **'取消引用会话'**
  String get slashSessionChipRemoveTooltip;

  /// No description provided for @slashSessionSendDefaultPrompt.
  ///
  /// In zh, this message translates to:
  /// **'请查阅我引用的历史会话「{titles}」并总结关键信息。'**
  String slashSessionSendDefaultPrompt(String titles);

  /// No description provided for @slashSessionMsgCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 条'**
  String slashSessionMsgCount(int count);

  /// No description provided for @slashSizeSwitched.
  ///
  /// In zh, this message translates to:
  /// **'画布尺寸已设为 {width}×{height}'**
  String slashSizeSwitched(int width, int height);

  /// No description provided for @slashSizeInvalid.
  ///
  /// In zh, this message translates to:
  /// **'无效尺寸 \"{query}\"，支持 portrait/landscape/square/wallpaper 或 宽x高（如 832x1216）。'**
  String slashSizeInvalid(String query);

  /// No description provided for @slashSizePortrait.
  ///
  /// In zh, this message translates to:
  /// **'竖图'**
  String get slashSizePortrait;

  /// No description provided for @slashSizeLandscape.
  ///
  /// In zh, this message translates to:
  /// **'横图'**
  String get slashSizeLandscape;

  /// No description provided for @slashSizeSquare.
  ///
  /// In zh, this message translates to:
  /// **'方图'**
  String get slashSizeSquare;

  /// No description provided for @slashSizeLargePortrait.
  ///
  /// In zh, this message translates to:
  /// **'大竖图'**
  String get slashSizeLargePortrait;

  /// No description provided for @slashSizeLargeLandscape.
  ///
  /// In zh, this message translates to:
  /// **'大横图'**
  String get slashSizeLargeLandscape;

  /// No description provided for @slashSizeWallpaper.
  ///
  /// In zh, this message translates to:
  /// **'壁纸'**
  String get slashSizeWallpaper;

  /// No description provided for @slashSizeFreeBadge.
  ///
  /// In zh, this message translates to:
  /// **'Opus 免费'**
  String get slashSizeFreeBadge;

  /// No description provided for @slashAccountTitle.
  ///
  /// In zh, this message translates to:
  /// **'NovelAI 账号状态：'**
  String get slashAccountTitle;

  /// No description provided for @slashAccountTier.
  ///
  /// In zh, this message translates to:
  /// **'• 订阅等级: {tier}'**
  String slashAccountTier(String tier);

  /// No description provided for @slashAccountStamina.
  ///
  /// In zh, this message translates to:
  /// **'• V5 专属体力池: {percent}%'**
  String slashAccountStamina(String percent);

  /// No description provided for @slashAccountAnlas.
  ///
  /// In zh, this message translates to:
  /// **'• 可用 Anlas: {total} (赠送: {fixed}, 购买: {purchased})'**
  String slashAccountAnlas(int total, int fixed, int purchased);

  /// No description provided for @slashAccountQuotaExhausted.
  ///
  /// In zh, this message translates to:
  /// **'• V5 体力已用完，生图将按标准价消耗 Anlas'**
  String get slashAccountQuotaExhausted;

  /// No description provided for @slashAccountFailed.
  ///
  /// In zh, this message translates to:
  /// **'查询账号信息失败，请检查 API Key 设置。'**
  String get slashAccountFailed;

  /// No description provided for @slashUpscaleDone.
  ///
  /// In zh, this message translates to:
  /// **'超分放大完成'**
  String get slashUpscaleDone;

  /// No description provided for @slashUpscaleNaiLabel.
  ///
  /// In zh, this message translates to:
  /// **'官方超分'**
  String get slashUpscaleNaiLabel;

  /// No description provided for @slashUpscaleRtxLabel.
  ///
  /// In zh, this message translates to:
  /// **'RTX 本地放大'**
  String get slashUpscaleRtxLabel;

  /// No description provided for @slashUpscaleRtxUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'当前设备不可用本地 RTX 放大。'**
  String get slashUpscaleRtxUnavailable;

  /// No description provided for @slashUpscaleNoImage.
  ///
  /// In zh, this message translates to:
  /// **'当前未选中图片，无法超分放大。'**
  String get slashUpscaleNoImage;

  /// No description provided for @slashNaiUsage.
  ///
  /// In zh, this message translates to:
  /// **'用法: /nai [方向参数] <提示词>（工作台已有提示词时可直接输入 /nai）'**
  String get slashNaiUsage;

  /// No description provided for @slashNaiDone.
  ///
  /// In zh, this message translates to:
  /// **'图片已生成: {path}\n尺寸: {width}x{height}, 种子: {seed}'**
  String slashNaiDone(String path, int width, int height, int seed);

  /// No description provided for @slashNaiDoneFallback.
  ///
  /// In zh, this message translates to:
  /// **'完成'**
  String get slashNaiDoneFallback;

  /// No description provided for @slashPanelEmpty.
  ///
  /// In zh, this message translates to:
  /// **'无匹配指令'**
  String get slashPanelEmpty;

  /// No description provided for @vmSlashParamsTitle.
  ///
  /// In zh, this message translates to:
  /// **'工作台当前生图参数：'**
  String get vmSlashParamsTitle;

  /// No description provided for @promptTokenEstimated.
  ///
  /// In zh, this message translates to:
  /// **'约'**
  String get promptTokenEstimated;

  /// No description provided for @promptTokenEstimatedTooltip.
  ///
  /// In zh, this message translates to:
  /// **'V3 按近似规则估算，仅供参考'**
  String get promptTokenEstimatedTooltip;

  /// No description provided for @promptTokenBreakdownPrompt.
  ///
  /// In zh, this message translates to:
  /// **'提示词'**
  String get promptTokenBreakdownPrompt;

  /// No description provided for @promptTokenBreakdownFixedAffixes.
  ///
  /// In zh, this message translates to:
  /// **'固定词缀'**
  String get promptTokenBreakdownFixedAffixes;

  /// No description provided for @promptTokenBreakdownCharacters.
  ///
  /// In zh, this message translates to:
  /// **'角色'**
  String get promptTokenBreakdownCharacters;

  /// No description provided for @promptTokenBreakdownNegativePrompt.
  ///
  /// In zh, this message translates to:
  /// **'负面提示词'**
  String get promptTokenBreakdownNegativePrompt;

  /// No description provided for @promptTokenBreakdownCharacterNegatives.
  ///
  /// In zh, this message translates to:
  /// **'角色负面'**
  String get promptTokenBreakdownCharacterNegatives;

  /// No description provided for @promptTokenFeatureLimited.
  ///
  /// In zh, this message translates to:
  /// **'超过文字渲染支持上限，文字渲染功能受限'**
  String get promptTokenFeatureLimited;

  /// No description provided for @promptTokenOverLimit.
  ///
  /// In zh, this message translates to:
  /// **'超过模型 Token 上限，超出部分将被截断'**
  String get promptTokenOverLimit;

  /// No description provided for @vmComfyPushing.
  ///
  /// In zh, this message translates to:
  /// **'正在向 ComfyUI 推送参数…'**
  String get vmComfyPushing;

  /// No description provided for @vmComfyBridgeUnreachable.
  ///
  /// In zh, this message translates to:
  /// **'无法连接 ComfyUI Bridge：{error}'**
  String vmComfyBridgeUnreachable(String error);

  /// No description provided for @vmComfyNoPromptPanel.
  ///
  /// In zh, this message translates to:
  /// **'ComfyUI 工作流中未发现 Prompt Panel 节点，请先在画布添加'**
  String get vmComfyNoPromptPanel;

  /// No description provided for @vmComfyQueued.
  ///
  /// In zh, this message translates to:
  /// **'已排队，等待 ComfyUI 出图…'**
  String get vmComfyQueued;

  /// No description provided for @vmComfyWaitTimeout.
  ///
  /// In zh, this message translates to:
  /// **'等待出图超时：请确认 ComfyUI 浏览器画布已打开 (排队需前端在线) 且工作流含 AI Image Output 节点'**
  String get vmComfyWaitTimeout;

  /// No description provided for @vmComfyFailed.
  ///
  /// In zh, this message translates to:
  /// **'ComfyUI 生图失败：{error}'**
  String vmComfyFailed(String error);

  /// No description provided for @comfyStatusConnected.
  ///
  /// In zh, this message translates to:
  /// **'ComfyUI 已连接'**
  String get comfyStatusConnected;

  /// No description provided for @comfyStatusConnecting.
  ///
  /// In zh, this message translates to:
  /// **'正在连接 ComfyUI…'**
  String get comfyStatusConnecting;

  /// No description provided for @comfyStatusDisconnected.
  ///
  /// In zh, this message translates to:
  /// **'ComfyUI 未连接'**
  String get comfyStatusDisconnected;

  /// No description provided for @comfyBridgeNodeSummary.
  ///
  /// In zh, this message translates to:
  /// **'提示词面板 {prompts} · 分辨率 {resolutions} · 参数面板 {params}'**
  String comfyBridgeNodeSummary(int prompts, int resolutions, int params);

  /// No description provided for @comfyBackendNovelAI.
  ///
  /// In zh, this message translates to:
  /// **'NovelAI'**
  String get comfyBackendNovelAI;

  /// No description provided for @comfyBackendComfyUI.
  ///
  /// In zh, this message translates to:
  /// **'ComfyUI'**
  String get comfyBackendComfyUI;

  /// No description provided for @comfyBridgeNoPanelHint.
  ///
  /// In zh, this message translates to:
  /// **'工作流缺少 Prompt Panel 节点；需安装 PromptToolkit 插件并在 ComfyUI 画布中添加节点后保持浏览器画布打开'**
  String get comfyBridgeNoPanelHint;

  /// No description provided for @comfySchedulerLabel.
  ///
  /// In zh, this message translates to:
  /// **'调度器'**
  String get comfySchedulerLabel;

  /// No description provided for @comfyFollowWorkflow.
  ///
  /// In zh, this message translates to:
  /// **'跟随工作流'**
  String get comfyFollowWorkflow;

  /// No description provided for @comfyOptionsPendingHint.
  ///
  /// In zh, this message translates to:
  /// **'连接 ComfyUI 后自动获取可用采样器与调度器'**
  String get comfyOptionsPendingHint;

  /// No description provided for @settingsComfyEnabledTitle.
  ///
  /// In zh, this message translates to:
  /// **'启用 ComfyUI 模式'**
  String get settingsComfyEnabledTitle;

  /// No description provided for @settingsComfyBaseUrlTitle.
  ///
  /// In zh, this message translates to:
  /// **'服务地址'**
  String get settingsComfyBaseUrlTitle;

  /// No description provided for @settingsComfyBaseUrlHint.
  ///
  /// In zh, this message translates to:
  /// **'http://192.168.1.20:8188'**
  String get settingsComfyBaseUrlHint;

  /// No description provided for @settingsComfyNodeIdsTitle.
  ///
  /// In zh, this message translates to:
  /// **'目标节点 ID (可选)'**
  String get settingsComfyNodeIdsTitle;

  /// No description provided for @settingsComfyPromptNodeHint.
  ///
  /// In zh, this message translates to:
  /// **'Prompt Panel 节点 ID'**
  String get settingsComfyPromptNodeHint;

  /// No description provided for @settingsComfyResolutionNodeHint.
  ///
  /// In zh, this message translates to:
  /// **'Resolution Master 节点 ID'**
  String get settingsComfyResolutionNodeHint;

  /// No description provided for @settingsComfyParamsNodeHint.
  ///
  /// In zh, this message translates to:
  /// **'Params Panel 节点 ID'**
  String get settingsComfyParamsNodeHint;

  /// No description provided for @settingsCacheModeAuto.
  ///
  /// In zh, this message translates to:
  /// **'自动'**
  String get settingsCacheModeAuto;

  /// No description provided for @settingsCacheModeOff.
  ///
  /// In zh, this message translates to:
  /// **'不发送缓存标记'**
  String get settingsCacheModeOff;

  /// No description provided for @settingsCacheAffinity.
  ///
  /// In zh, this message translates to:
  /// **'会话亲和请求头'**
  String get settingsCacheAffinity;

  /// No description provided for @settingsCachePolicy.
  ///
  /// In zh, this message translates to:
  /// **'提示词缓存'**
  String get settingsCachePolicy;

  /// No description provided for @settingsCacheTierStandard.
  ///
  /// In zh, this message translates to:
  /// **'标准（默认）'**
  String get settingsCacheTierStandard;

  /// No description provided for @settingsCacheTierLong.
  ///
  /// In zh, this message translates to:
  /// **'长效（1h / 24h）'**
  String get settingsCacheTierLong;

  /// No description provided for @settingsCacheAdvanced.
  ///
  /// In zh, this message translates to:
  /// **'高级缓存兼容'**
  String get settingsCacheAdvanced;

  /// No description provided for @settingsCacheFormatOverride.
  ///
  /// In zh, this message translates to:
  /// **'指定缓存格式'**
  String get settingsCacheFormatOverride;

  /// No description provided for @chatQueueFollowUpTooltip.
  ///
  /// In zh, this message translates to:
  /// **'当前回复完成后发送 (Enter)'**
  String get chatQueueFollowUpTooltip;

  /// No description provided for @chatQueuePromoteTooltip.
  ///
  /// In zh, this message translates to:
  /// **'在下一次工具调用结束后立即发送'**
  String get chatQueuePromoteTooltip;

  /// No description provided for @chatQueueSteerPendingBadge.
  ///
  /// In zh, this message translates to:
  /// **'下轮工具后'**
  String get chatQueueSteerPendingBadge;

  /// No description provided for @chatQueueRemoveTooltip.
  ///
  /// In zh, this message translates to:
  /// **'取消排队'**
  String get chatQueueRemoveTooltip;

  /// No description provided for @chatQueueImageSummary.
  ///
  /// In zh, this message translates to:
  /// **'图片 ×{count}'**
  String chatQueueImageSummary(int count);

  /// No description provided for @chatQueueFileSummary.
  ///
  /// In zh, this message translates to:
  /// **'文件 ×{count}'**
  String chatQueueFileSummary(int count);

  /// No description provided for @cacheUsageUnreported.
  ///
  /// In zh, this message translates to:
  /// **'未报告'**
  String get cacheUsageUnreported;

  /// No description provided for @cacheUsagePartial.
  ///
  /// In zh, this message translates to:
  /// **'部分报告'**
  String get cacheUsagePartial;

  /// No description provided for @cacheUsageInputUncached.
  ///
  /// In zh, this message translates to:
  /// **'输入（未缓存）'**
  String get cacheUsageInputUncached;

  /// No description provided for @windowMinimize.
  ///
  /// In zh, this message translates to:
  /// **'最小化'**
  String get windowMinimize;

  /// No description provided for @windowRestore.
  ///
  /// In zh, this message translates to:
  /// **'向下还原'**
  String get windowRestore;

  /// No description provided for @windowMaximize.
  ///
  /// In zh, this message translates to:
  /// **'最大化'**
  String get windowMaximize;

  /// No description provided for @settingsTabModels.
  ///
  /// In zh, this message translates to:
  /// **'模型'**
  String get settingsTabModels;

  /// No description provided for @settingsTabBill.
  ///
  /// In zh, this message translates to:
  /// **'账单'**
  String get settingsTabBill;

  /// No description provided for @bootLoadFailedTitle.
  ///
  /// In zh, this message translates to:
  /// **'启动配置加载失败'**
  String get bootLoadFailedTitle;

  /// No description provided for @bootLoadFailedHint.
  ///
  /// In zh, this message translates to:
  /// **'图片存储目录不可用，请检查存储权限与剩余空间后重试。'**
  String get bootLoadFailedHint;

  /// No description provided for @bootRetry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get bootRetry;

  /// No description provided for @bootGrantPermission.
  ///
  /// In zh, this message translates to:
  /// **'授予存储权限'**
  String get bootGrantPermission;

  /// No description provided for @bootOpenSettings.
  ///
  /// In zh, this message translates to:
  /// **'打开应用设置'**
  String get bootOpenSettings;

  /// No description provided for @bootContinueAnyway.
  ///
  /// In zh, this message translates to:
  /// **'继续进入（仅内存缓存）'**
  String get bootContinueAnyway;

  /// No description provided for @bootStorageFallbackBanner.
  ///
  /// In zh, this message translates to:
  /// **'图片存储目录不可用，当前以临时内存模式运行；请检查权限或剩余空间。'**
  String get bootStorageFallbackBanner;

  /// No description provided for @settingsAutoCompaction.
  ///
  /// In zh, this message translates to:
  /// **'自动压缩'**
  String get settingsAutoCompaction;

  /// No description provided for @settingsBackgroundCompaction.
  ///
  /// In zh, this message translates to:
  /// **'后台异步压缩'**
  String get settingsBackgroundCompaction;

  /// No description provided for @settingsCompactionProvider.
  ///
  /// In zh, this message translates to:
  /// **'压缩供应商'**
  String get settingsCompactionProvider;

  /// No description provided for @settingsCompactionModel.
  ///
  /// In zh, this message translates to:
  /// **'压缩模型'**
  String get settingsCompactionModel;

  /// No description provided for @settingsFollowMainModel.
  ///
  /// In zh, this message translates to:
  /// **'跟随主模型'**
  String get settingsFollowMainModel;

  /// No description provided for @commonSearchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索…'**
  String get commonSearchHint;

  /// No description provided for @commonClearInput.
  ///
  /// In zh, this message translates to:
  /// **'清空输入'**
  String get commonClearInput;

  /// No description provided for @commonCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制'**
  String get commonCopied;

  /// No description provided for @commonClickToCopy.
  ///
  /// In zh, this message translates to:
  /// **'点击复制'**
  String get commonClickToCopy;

  /// No description provided for @commonRequiredInput.
  ///
  /// In zh, this message translates to:
  /// **'内容不能为空'**
  String get commonRequiredInput;

  /// No description provided for @commonInputHint.
  ///
  /// In zh, this message translates to:
  /// **'请输入内容…'**
  String get commonInputHint;

  /// No description provided for @commonDropImage.
  ///
  /// In zh, this message translates to:
  /// **'松开鼠标导入图片'**
  String get commonDropImage;

  /// No description provided for @commonUnrecognizedOption.
  ///
  /// In zh, this message translates to:
  /// **'未识别'**
  String get commonUnrecognizedOption;

  /// No description provided for @commonNoMatchingOptions.
  ///
  /// In zh, this message translates to:
  /// **'无匹配选项'**
  String get commonNoMatchingOptions;

  /// No description provided for @commonResizeWidth.
  ///
  /// In zh, this message translates to:
  /// **'左右拖动调整宽度（双击重置）'**
  String get commonResizeWidth;

  /// No description provided for @commonAll.
  ///
  /// In zh, this message translates to:
  /// **'全部'**
  String get commonAll;

  /// No description provided for @commonDefault.
  ///
  /// In zh, this message translates to:
  /// **'默认'**
  String get commonDefault;

  /// No description provided for @commonCustom.
  ///
  /// In zh, this message translates to:
  /// **'自定义'**
  String get commonCustom;

  /// No description provided for @commonAuto.
  ///
  /// In zh, this message translates to:
  /// **'自动'**
  String get commonAuto;

  /// No description provided for @commonOff.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get commonOff;

  /// No description provided for @commonReset.
  ///
  /// In zh, this message translates to:
  /// **'恢复默认'**
  String get commonReset;

  /// No description provided for @commonNew.
  ///
  /// In zh, this message translates to:
  /// **'新建'**
  String get commonNew;

  /// No description provided for @commonBack.
  ///
  /// In zh, this message translates to:
  /// **'返回'**
  String get commonBack;

  /// No description provided for @commonDownload.
  ///
  /// In zh, this message translates to:
  /// **'下载'**
  String get commonDownload;

  /// No description provided for @commonConnected.
  ///
  /// In zh, this message translates to:
  /// **'已连接'**
  String get commonConnected;

  /// No description provided for @commonNotConfigured.
  ///
  /// In zh, this message translates to:
  /// **'未配置'**
  String get commonNotConfigured;

  /// No description provided for @promptsTransparentBackground.
  ///
  /// In zh, this message translates to:
  /// **'透明背景'**
  String get promptsTransparentBackground;

  /// No description provided for @promptsQualityTags.
  ///
  /// In zh, this message translates to:
  /// **'质量标签'**
  String get promptsQualityTags;

  /// No description provided for @skillFileUnreadable.
  ///
  /// In zh, this message translates to:
  /// **'无法读取所选文件。'**
  String get skillFileUnreadable;

  /// No description provided for @promptsPositiveTitle.
  ///
  /// In zh, this message translates to:
  /// **'正向提示词'**
  String get promptsPositiveTitle;

  /// No description provided for @promptsNegativeTitle.
  ///
  /// In zh, this message translates to:
  /// **'负面提示词'**
  String get promptsNegativeTitle;

  /// No description provided for @promptsPrefixBadge.
  ///
  /// In zh, this message translates to:
  /// **'前缀'**
  String get promptsPrefixBadge;

  /// No description provided for @promptsSuffixBadge.
  ///
  /// In zh, this message translates to:
  /// **'后缀'**
  String get promptsSuffixBadge;

  /// No description provided for @presetLevelStandard.
  ///
  /// In zh, this message translates to:
  /// **'标准'**
  String get presetLevelStandard;

  /// No description provided for @presetLevelLight.
  ///
  /// In zh, this message translates to:
  /// **'轻量'**
  String get presetLevelLight;

  /// No description provided for @presetLevelHeavy.
  ///
  /// In zh, this message translates to:
  /// **'强力'**
  String get presetLevelHeavy;

  /// No description provided for @presetLevelHuman.
  ///
  /// In zh, this message translates to:
  /// **'人物'**
  String get presetLevelHuman;

  /// No description provided for @presetLevelNone.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get presetLevelNone;

  /// No description provided for @tagGroupQuality.
  ///
  /// In zh, this message translates to:
  /// **'画质'**
  String get tagGroupQuality;

  /// No description provided for @tagGroupAesthetic.
  ///
  /// In zh, this message translates to:
  /// **'美学'**
  String get tagGroupAesthetic;

  /// No description provided for @tagGroupComplexity.
  ///
  /// In zh, this message translates to:
  /// **'复杂度'**
  String get tagGroupComplexity;

  /// No description provided for @tagGroupYear.
  ///
  /// In zh, this message translates to:
  /// **'年代'**
  String get tagGroupYear;

  /// No description provided for @tagGroupDataset.
  ///
  /// In zh, this message translates to:
  /// **'数据集'**
  String get tagGroupDataset;

  /// No description provided for @tagGroupAlpha.
  ///
  /// In zh, this message translates to:
  /// **'透明通道'**
  String get tagGroupAlpha;

  /// No description provided for @tagGroupRenamed.
  ///
  /// In zh, this message translates to:
  /// **'改名标签'**
  String get tagGroupRenamed;

  /// No description provided for @tagGroupOther.
  ///
  /// In zh, this message translates to:
  /// **'其他'**
  String get tagGroupOther;

  /// No description provided for @tagGroupQualityAesthetics.
  ///
  /// In zh, this message translates to:
  /// **'画质与美学'**
  String get tagGroupQualityAesthetics;

  /// No description provided for @tagGroupCameraComposition.
  ///
  /// In zh, this message translates to:
  /// **'镜头与构图'**
  String get tagGroupCameraComposition;

  /// No description provided for @tagGroupLighting.
  ///
  /// In zh, this message translates to:
  /// **'光影与氛围'**
  String get tagGroupLighting;

  /// No description provided for @tagGroupExpression.
  ///
  /// In zh, this message translates to:
  /// **'表情与神情'**
  String get tagGroupExpression;

  /// No description provided for @tagGroupHair.
  ///
  /// In zh, this message translates to:
  /// **'发型与发色'**
  String get tagGroupHair;

  /// No description provided for @tagGroupClothing.
  ///
  /// In zh, this message translates to:
  /// **'服饰与装扮'**
  String get tagGroupClothing;

  /// No description provided for @tagGroupPose.
  ///
  /// In zh, this message translates to:
  /// **'动作与姿势'**
  String get tagGroupPose;

  /// No description provided for @tagGroupBackground.
  ///
  /// In zh, this message translates to:
  /// **'背景与场景'**
  String get tagGroupBackground;

  /// No description provided for @presetImportButton.
  ///
  /// In zh, this message translates to:
  /// **'导入预设'**
  String get presetImportButton;

  /// No description provided for @presetExportButton.
  ///
  /// In zh, this message translates to:
  /// **'导出预设'**
  String get presetExportButton;

  /// No description provided for @presetImportInvalidJson.
  ///
  /// In zh, this message translates to:
  /// **'请选择包含一个预设对象或预设数组的有效 JSON 文件。'**
  String get presetImportInvalidJson;

  /// No description provided for @presetImportInvalidField.
  ///
  /// In zh, this message translates to:
  /// **'预设字段 {field} 缺失或格式错误。权限列表必须显式填写，允许为空数组。'**
  String presetImportInvalidField(String field);

  /// No description provided for @presetImportUnknownTool.
  ///
  /// In zh, this message translates to:
  /// **'未识别工具 {field}，请先导入对应工具或检查文件。'**
  String presetImportUnknownTool(String field);

  /// No description provided for @presetImportUnknownParameter.
  ///
  /// In zh, this message translates to:
  /// **'未识别参数权限 {field}，请检查文件。'**
  String presetImportUnknownParameter(String field);

  /// No description provided for @presetTransferFailed.
  ///
  /// In zh, this message translates to:
  /// **'预设导入或导出失败：{error}'**
  String presetTransferFailed(String error);

  /// No description provided for @presetImportedDraft.
  ///
  /// In zh, this message translates to:
  /// **'已追加 {count} 个预设。点击“保存”保留，点击“取消”放弃；当前使用的预设未切换。'**
  String presetImportedDraft(int count);

  /// No description provided for @skillErrorPackageTooLarge.
  ///
  /// In zh, this message translates to:
  /// **'技能包不能超过 32 MiB。'**
  String get skillErrorPackageTooLarge;

  /// No description provided for @skillErrorInstructionsTooLarge.
  ///
  /// In zh, this message translates to:
  /// **'SKILL.md 不能超过 256 KiB。'**
  String get skillErrorInstructionsTooLarge;

  /// No description provided for @skillErrorFileType.
  ///
  /// In zh, this message translates to:
  /// **'请选择 .zip、.skill 或 .md 文件。'**
  String get skillErrorFileType;

  /// No description provided for @skillErrorTooManyEntries.
  ///
  /// In zh, this message translates to:
  /// **'技能包条目过多。'**
  String get skillErrorTooManyEntries;

  /// No description provided for @skillErrorSpecialFile.
  ///
  /// In zh, this message translates to:
  /// **'技能包不允许链接或特殊文件。'**
  String get skillErrorSpecialFile;

  /// No description provided for @skillErrorDuplicatePath.
  ///
  /// In zh, this message translates to:
  /// **'技能包存在重复路径：{detail}'**
  String skillErrorDuplicatePath(String detail);

  /// No description provided for @skillErrorSizeLimit.
  ///
  /// In zh, this message translates to:
  /// **'技能包超出限制：单文件 8 MiB、总量 32 MiB、512 个文件。'**
  String get skillErrorSizeLimit;

  /// No description provided for @skillErrorEncrypted.
  ///
  /// In zh, this message translates to:
  /// **'不支持加密或损坏的技能包。'**
  String get skillErrorEncrypted;

  /// No description provided for @skillErrorMissingData.
  ///
  /// In zh, this message translates to:
  /// **'技能包文件数据缺失。'**
  String get skillErrorMissingData;

  /// No description provided for @skillErrorCompression.
  ///
  /// In zh, this message translates to:
  /// **'技能包仅支持 ZIP Store / Deflate 压缩。'**
  String get skillErrorCompression;

  /// No description provided for @skillErrorChecksum.
  ///
  /// In zh, this message translates to:
  /// **'技能包长度或 CRC 校验失败。'**
  String get skillErrorChecksum;

  /// No description provided for @skillErrorInvalidZip.
  ///
  /// In zh, this message translates to:
  /// **'无法读取 ZIP 技能包，请检查文件是否完整。'**
  String get skillErrorInvalidZip;

  /// No description provided for @skillErrorDirectory.
  ///
  /// In zh, this message translates to:
  /// **'请选择普通技能文件夹，不能选择链接。'**
  String get skillErrorDirectory;

  /// No description provided for @skillErrorLinkFile.
  ///
  /// In zh, this message translates to:
  /// **'技能包不允许链接文件。'**
  String get skillErrorLinkFile;

  /// No description provided for @skillErrorPathEscape.
  ///
  /// In zh, this message translates to:
  /// **'技能包路径越界。'**
  String get skillErrorPathEscape;

  /// No description provided for @skillErrorPackageLimit.
  ///
  /// In zh, this message translates to:
  /// **'技能包不能超过 32 MiB 或 512 个文件。'**
  String get skillErrorPackageLimit;

  /// No description provided for @skillErrorSpecialEntry.
  ///
  /// In zh, this message translates to:
  /// **'技能包不允许特殊文件。'**
  String get skillErrorSpecialEntry;

  /// No description provided for @skillErrorOneEntry.
  ///
  /// In zh, this message translates to:
  /// **'请选择包含一个 SKILL.md 的技能目录或压缩包；多个技能请分别导入。'**
  String get skillErrorOneEntry;

  /// No description provided for @skillErrorInvalidId.
  ///
  /// In zh, this message translates to:
  /// **'技能标识应为 1–64 位小写字母、数字与连字符，不能以连字符开头或结尾。'**
  String get skillErrorInvalidId;

  /// No description provided for @skillErrorDescription.
  ///
  /// In zh, this message translates to:
  /// **'标准技能 description 必须为 1–1024 个字符。'**
  String get skillErrorDescription;

  /// No description provided for @skillErrorDuplicateFile.
  ///
  /// In zh, this message translates to:
  /// **'重复的技能文件：{detail}'**
  String skillErrorDuplicateFile(String detail);

  /// No description provided for @skillErrorFileLimit.
  ///
  /// In zh, this message translates to:
  /// **'技能包超出文件大小或数量限制。'**
  String get skillErrorFileLimit;

  /// No description provided for @skillErrorTreeConflict.
  ///
  /// In zh, this message translates to:
  /// **'技能包文件和目录路径冲突。'**
  String get skillErrorTreeConflict;

  /// No description provided for @skillErrorRelativePath.
  ///
  /// In zh, this message translates to:
  /// **'无效的技能包相对路径。'**
  String get skillErrorRelativePath;

  /// No description provided for @skillErrorPathDepth.
  ///
  /// In zh, this message translates to:
  /// **'技能包目录层级过深。'**
  String get skillErrorPathDepth;

  /// No description provided for @skillErrorUnsafePath.
  ///
  /// In zh, this message translates to:
  /// **'不安全的技能包路径：{detail}'**
  String skillErrorUnsafePath(String detail);

  /// No description provided for @skillErrorStorageId.
  ///
  /// In zh, this message translates to:
  /// **'无效的技能存储标识。'**
  String get skillErrorStorageId;

  /// No description provided for @skillErrorMissingPackage.
  ///
  /// In zh, this message translates to:
  /// **'技能包文件缺失，请重新导入。'**
  String get skillErrorMissingPackage;

  /// No description provided for @skillErrorMissingResource.
  ///
  /// In zh, this message translates to:
  /// **'未找到该技能包内的资源。'**
  String get skillErrorMissingResource;

  /// No description provided for @skillErrorReadLink.
  ///
  /// In zh, this message translates to:
  /// **'不能读取技能包内的链接。'**
  String get skillErrorReadLink;

  /// No description provided for @skillErrorResourceEscape.
  ///
  /// In zh, this message translates to:
  /// **'技能资源路径越界。'**
  String get skillErrorResourceEscape;

  /// No description provided for @skillErrorReadSize.
  ///
  /// In zh, this message translates to:
  /// **'文件超过技能包大小限制。'**
  String get skillErrorReadSize;

  /// No description provided for @skillErrorUnpackedSize.
  ///
  /// In zh, this message translates to:
  /// **'解压文件超过大小限制。'**
  String get skillErrorUnpackedSize;

  /// No description provided for @skillErrorYamlDelimiter.
  ///
  /// In zh, this message translates to:
  /// **'SKILL.md 的 YAML 头缺少结束分隔符。'**
  String get skillErrorYamlDelimiter;

  /// No description provided for @skillErrorYamlInvalid.
  ///
  /// In zh, this message translates to:
  /// **'SKILL.md YAML 格式错误：{detail}'**
  String skillErrorYamlInvalid(String detail);

  /// No description provided for @skillErrorYamlMapping.
  ///
  /// In zh, this message translates to:
  /// **'SKILL.md 头部 YAML 必须是键值对格式。'**
  String get skillErrorYamlMapping;

  /// No description provided for @skillErrorYamlDepth.
  ///
  /// In zh, this message translates to:
  /// **'SKILL.md YAML 嵌套过深或字段过多。'**
  String get skillErrorYamlDepth;

  /// No description provided for @skillErrorYamlKeys.
  ///
  /// In zh, this message translates to:
  /// **'YAML 字段名必须是字符串。'**
  String get skillErrorYamlKeys;

  /// No description provided for @skillErrorYamlValue.
  ///
  /// In zh, this message translates to:
  /// **'不支持的 YAML 值。'**
  String get skillErrorYamlValue;

  /// No description provided for @skillErrorYamlString.
  ///
  /// In zh, this message translates to:
  /// **'SKILL.md 的 {detail} 必须是字符串。'**
  String skillErrorYamlString(String detail);

  /// No description provided for @skillErrorYamlBoolean.
  ///
  /// In zh, this message translates to:
  /// **'disable-model-invocation 必须是布尔值。'**
  String get skillErrorYamlBoolean;

  /// No description provided for @promptsUcPreset.
  ///
  /// In zh, this message translates to:
  /// **'UC 预设'**
  String get promptsUcPreset;

  /// No description provided for @referenceImageBadge.
  ///
  /// In zh, this message translates to:
  /// **'参考图'**
  String get referenceImageBadge;

  /// No description provided for @toolFallbackName.
  ///
  /// In zh, this message translates to:
  /// **'工具'**
  String get toolFallbackName;

  /// No description provided for @chatCopyMessageTooltip.
  ///
  /// In zh, this message translates to:
  /// **'复制内容'**
  String get chatCopyMessageTooltip;

  /// No description provided for @chatEditAndRewindTooltip.
  ///
  /// In zh, this message translates to:
  /// **'编辑并撤回后续对话'**
  String get chatEditAndRewindTooltip;

  /// No description provided for @chatRewindToHereTooltip.
  ///
  /// In zh, this message translates to:
  /// **'回退到此回复'**
  String get chatRewindToHereTooltip;

  /// No description provided for @vmBranchSwitched.
  ///
  /// In zh, this message translates to:
  /// **'已切换到该版本'**
  String get vmBranchSwitched;

  /// No description provided for @vmSessionForked.
  ///
  /// In zh, this message translates to:
  /// **'已分叉为新会话'**
  String get vmSessionForked;

  /// No description provided for @chatBranchVersionLabel.
  ///
  /// In zh, this message translates to:
  /// **'{index}/{count}'**
  String chatBranchVersionLabel(int index, int count);

  /// No description provided for @chatBranchVersionsTooltip.
  ///
  /// In zh, this message translates to:
  /// **'其他版本'**
  String get chatBranchVersionsTooltip;

  /// No description provided for @chatBranchPrevTooltip.
  ///
  /// In zh, this message translates to:
  /// **'上一个版本'**
  String get chatBranchPrevTooltip;

  /// No description provided for @chatBranchNextTooltip.
  ///
  /// In zh, this message translates to:
  /// **'下一个版本'**
  String get chatBranchNextTooltip;

  /// No description provided for @chatForkSessionTooltip.
  ///
  /// In zh, this message translates to:
  /// **'从此分叉为新会话'**
  String get chatForkSessionTooltip;

  /// No description provided for @chatRewindUndoToastTurns.
  ///
  /// In zh, this message translates to:
  /// **'已回溯，原后续 {count} 轮已保留为分支'**
  String chatRewindUndoToastTurns(int count);

  /// No description provided for @chatRewindUndoToastInput.
  ///
  /// In zh, this message translates to:
  /// **'已放回输入框，原记录已保留为分支'**
  String get chatRewindUndoToastInput;

  /// No description provided for @chatRewindUndoToastGeneric.
  ///
  /// In zh, this message translates to:
  /// **'已回溯，原记录已保留为分支'**
  String get chatRewindUndoToastGeneric;

  /// No description provided for @chatContinuationBranchTitle.
  ///
  /// In zh, this message translates to:
  /// **'{count} 条后续分支'**
  String chatContinuationBranchTitle(int count);

  /// No description provided for @chatContinuationBranchRestore.
  ///
  /// In zh, this message translates to:
  /// **'恢复'**
  String get chatContinuationBranchRestore;

  /// No description provided for @chatContinuationTurnsCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 轮'**
  String chatContinuationTurnsCount(int count);

  /// No description provided for @chatContinuationMessagesCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 条'**
  String chatContinuationMessagesCount(int count);

  /// No description provided for @chatScrollToBottomTooltip.
  ///
  /// In zh, this message translates to:
  /// **'回到底部'**
  String get chatScrollToBottomTooltip;

  /// No description provided for @settingsFrameRateLimit.
  ///
  /// In zh, this message translates to:
  /// **'帧率上限'**
  String get settingsFrameRateLimit;

  /// No description provided for @frameRateUnlimited.
  ///
  /// In zh, this message translates to:
  /// **'不限制（随显示器）'**
  String get frameRateUnlimited;

  /// No description provided for @frameRateFpsOption.
  ///
  /// In zh, this message translates to:
  /// **'{fps} FPS'**
  String frameRateFpsOption(int fps);

  /// No description provided for @inpaintExit.
  ///
  /// In zh, this message translates to:
  /// **'退出修复'**
  String get inpaintExit;

  /// No description provided for @canvasQuickGenerate.
  ///
  /// In zh, this message translates to:
  /// **'生成'**
  String get canvasQuickGenerate;

  /// No description provided for @canvasQuickAbort.
  ///
  /// In zh, this message translates to:
  /// **'终止'**
  String get canvasQuickAbort;

  /// No description provided for @canvasActionReadMetadata.
  ///
  /// In zh, this message translates to:
  /// **'读取图片参数'**
  String get canvasActionReadMetadata;

  /// No description provided for @metadataNoParamsNotice.
  ///
  /// In zh, this message translates to:
  /// **'未检测到生成参数，可尝试提取盲水印或作为参考图导入'**
  String get metadataNoParamsNotice;

  /// No description provided for @metadataPickImageFailed.
  ///
  /// In zh, this message translates to:
  /// **'读取图片失败: {error}'**
  String metadataPickImageFailed(String error);

  /// No description provided for @settingsSectionProviderBehavior.
  ///
  /// In zh, this message translates to:
  /// **'请求行为'**
  String get settingsSectionProviderBehavior;

  /// No description provided for @settingsModelSectionCapabilities.
  ///
  /// In zh, this message translates to:
  /// **'模型能力'**
  String get settingsModelSectionCapabilities;

  /// No description provided for @settingsModelSectionParameters.
  ///
  /// In zh, this message translates to:
  /// **'采样与限制'**
  String get settingsModelSectionParameters;

  /// No description provided for @settingsModelSectionCache.
  ///
  /// In zh, this message translates to:
  /// **'提示词缓存'**
  String get settingsModelSectionCache;

  /// No description provided for @settingsModelSectionPricing.
  ///
  /// In zh, this message translates to:
  /// **'单价 (\$ / 1M tokens)'**
  String get settingsModelSectionPricing;

  /// No description provided for @settingsModelPriceInput.
  ///
  /// In zh, this message translates to:
  /// **'输入'**
  String get settingsModelPriceInput;

  /// No description provided for @settingsModelPriceCacheWrite.
  ///
  /// In zh, this message translates to:
  /// **'缓存写'**
  String get settingsModelPriceCacheWrite;

  /// No description provided for @settingsConfirmDeleteProviderTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除供应商'**
  String get settingsConfirmDeleteProviderTitle;

  /// No description provided for @settingsConfirmDeleteProviderMessage.
  ///
  /// In zh, this message translates to:
  /// **'确定删除供应商「{name}」及其下的模型配置吗？'**
  String settingsConfirmDeleteProviderMessage(String name);

  /// No description provided for @settingsEndpointCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制完整接口地址'**
  String get settingsEndpointCopied;

  /// No description provided for @presetDuplicateToEdit.
  ///
  /// In zh, this message translates to:
  /// **'复制并自定义'**
  String get presetDuplicateToEdit;

  /// No description provided for @presetCopiedPrompt.
  ///
  /// In zh, this message translates to:
  /// **'已复制系统提示词'**
  String get presetCopiedPrompt;

  /// No description provided for @presetConfirmDeleteTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除预设'**
  String get presetConfirmDeleteTitle;

  /// No description provided for @presetConfirmDeleteMessage.
  ///
  /// In zh, this message translates to:
  /// **'确定删除预设「{name}」吗？'**
  String presetConfirmDeleteMessage(String name);

  /// No description provided for @presetEnableAll.
  ///
  /// In zh, this message translates to:
  /// **'全部启用'**
  String get presetEnableAll;

  /// No description provided for @presetDisableAll.
  ///
  /// In zh, this message translates to:
  /// **'全部停用'**
  String get presetDisableAll;

  /// No description provided for @skillSearchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索技能名称、标识或描述'**
  String get skillSearchHint;

  /// No description provided for @skillNoMatching.
  ///
  /// In zh, this message translates to:
  /// **'没有匹配的技能'**
  String get skillNoMatching;

  /// No description provided for @skillConfirmDeleteTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除技能'**
  String get skillConfirmDeleteTitle;

  /// No description provided for @skillConfirmDeleteMessage.
  ///
  /// In zh, this message translates to:
  /// **'确定删除自定义技能「{name}」吗？此操作会立即生效。'**
  String skillConfirmDeleteMessage(String name);

  /// No description provided for @toolSearchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索工具名称、标识或描述'**
  String get toolSearchHint;

  /// No description provided for @toolNoMatching.
  ///
  /// In zh, this message translates to:
  /// **'没有匹配的工具'**
  String get toolNoMatching;

  /// No description provided for @toolConfirmDeleteTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除自定义工具'**
  String get toolConfirmDeleteTitle;

  /// No description provided for @toolConfirmDeleteMessage.
  ///
  /// In zh, this message translates to:
  /// **'确定删除自定义工具「{name}」吗？此操作会立即生效。'**
  String toolConfirmDeleteMessage(String name);

  /// No description provided for @toolFormatSchema.
  ///
  /// In zh, this message translates to:
  /// **'格式化 JSON'**
  String get toolFormatSchema;

  /// No description provided for @toolFormatSchemaInvalid.
  ///
  /// In zh, this message translates to:
  /// **'JSON 格式无效，无法格式化'**
  String get toolFormatSchemaInvalid;

  /// No description provided for @settingsLibrarySyncEndpointTitle.
  ///
  /// In zh, this message translates to:
  /// **'同步服务地址'**
  String get settingsLibrarySyncEndpointTitle;

  /// No description provided for @settingsLibrarySyncEndpointHint.
  ///
  /// In zh, this message translates to:
  /// **'https://your-worker.workers.dev'**
  String get settingsLibrarySyncEndpointHint;

  /// No description provided for @settingsLibrarySyncTokenTitle.
  ///
  /// In zh, this message translates to:
  /// **'访问令牌'**
  String get settingsLibrarySyncTokenTitle;

  /// No description provided for @settingsLibrarySyncTokenHint.
  ///
  /// In zh, this message translates to:
  /// **'在 Worker 中配置的 SYNC_TOKEN'**
  String get settingsLibrarySyncTokenHint;

  /// No description provided for @settingsLibrarySyncNamespaceTitle.
  ///
  /// In zh, this message translates to:
  /// **'命名空间'**
  String get settingsLibrarySyncNamespaceTitle;

  /// No description provided for @settingsLibrarySyncNamespaceHint.
  ///
  /// In zh, this message translates to:
  /// **'default'**
  String get settingsLibrarySyncNamespaceHint;

  /// No description provided for @librarySyncButton.
  ///
  /// In zh, this message translates to:
  /// **'云同步'**
  String get librarySyncButton;

  /// No description provided for @librarySyncingLabel.
  ///
  /// In zh, this message translates to:
  /// **'同步中...'**
  String get librarySyncingLabel;

  /// No description provided for @librarySyncSettingsMenu.
  ///
  /// In zh, this message translates to:
  /// **'云同步设置...'**
  String get librarySyncSettingsMenu;

  /// No description provided for @librarySyncMergeMenu.
  ///
  /// In zh, this message translates to:
  /// **'立即云同步 (双向合并)'**
  String get librarySyncMergeMenu;

  /// No description provided for @librarySyncForcePushMenu.
  ///
  /// In zh, this message translates to:
  /// **'强制上传覆盖云端'**
  String get librarySyncForcePushMenu;

  /// No description provided for @librarySyncForcePullMenu.
  ///
  /// In zh, this message translates to:
  /// **'强制拉取覆盖本地'**
  String get librarySyncForcePullMenu;

  /// No description provided for @librarySyncDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'词库云同步'**
  String get librarySyncDialogTitle;

  /// No description provided for @librarySyncTestConnection.
  ///
  /// In zh, this message translates to:
  /// **'测试连接'**
  String get librarySyncTestConnection;

  /// No description provided for @librarySyncTesting.
  ///
  /// In zh, this message translates to:
  /// **'测试中...'**
  String get librarySyncTesting;

  /// No description provided for @librarySyncTestSuccess.
  ///
  /// In zh, this message translates to:
  /// **'连接成功：云端 {entries} 条词条 · {images} 张预览图 (版本 r{revision})'**
  String librarySyncTestSuccess(int entries, int images, int revision);

  /// No description provided for @librarySyncTestFailed.
  ///
  /// In zh, this message translates to:
  /// **'连接失败：{error}'**
  String librarySyncTestFailed(String error);

  /// No description provided for @librarySyncSaveConfig.
  ///
  /// In zh, this message translates to:
  /// **'保存配置'**
  String get librarySyncSaveConfig;

  /// No description provided for @librarySyncConfigSaved.
  ///
  /// In zh, this message translates to:
  /// **'已保存云同步配置'**
  String get librarySyncConfigSaved;

  /// No description provided for @librarySyncLastSynced.
  ///
  /// In zh, this message translates to:
  /// **'上次同步：{time}'**
  String librarySyncLastSynced(String time);

  /// No description provided for @librarySyncNeverSynced.
  ///
  /// In zh, this message translates to:
  /// **'尚未同步过'**
  String get librarySyncNeverSynced;

  /// No description provided for @librarySyncDoneUpToDate.
  ///
  /// In zh, this message translates to:
  /// **'云同步完成，本地与云端已一致 (r{revision})'**
  String librarySyncDoneUpToDate(int revision);

  /// No description provided for @librarySyncDoneSummary.
  ///
  /// In zh, this message translates to:
  /// **'同步完成：上传 {pushed} · 拉取 {pulled} · 删本地 {deletedLocal} · 删云端 {deletedRemote} · 图 ↑{uploadedImages}/↓{downloadedImages}'**
  String librarySyncDoneSummary(
    int pushed,
    int pulled,
    int deletedLocal,
    int deletedRemote,
    int uploadedImages,
    int downloadedImages,
  );

  /// No description provided for @librarySyncForcePushDone.
  ///
  /// In zh, this message translates to:
  /// **'已强制上传覆盖云端 ({count} 条，上传图片 {images} 张)'**
  String librarySyncForcePushDone(int count, int images);

  /// No description provided for @librarySyncForcePullDone.
  ///
  /// In zh, this message translates to:
  /// **'已强制拉取覆盖本地 ({count} 条，下载图片 {images} 张)'**
  String librarySyncForcePullDone(int count, int images);

  /// No description provided for @librarySyncFailed.
  ///
  /// In zh, this message translates to:
  /// **'云同步失败：{error}'**
  String librarySyncFailed(String error);

  /// No description provided for @librarySyncForcePushConfirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'强制上传覆盖云端'**
  String get librarySyncForcePushConfirmTitle;

  /// No description provided for @librarySyncForcePushConfirmMessage.
  ///
  /// In zh, this message translates to:
  /// **'将用本地当前全部词条覆盖云端命名空间中的记录（云端多余条目会被标记删除）。确定继续吗？'**
  String get librarySyncForcePushConfirmMessage;

  /// No description provided for @librarySyncForcePullConfirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'强制拉取覆盖本地'**
  String get librarySyncForcePullConfirmTitle;

  /// No description provided for @librarySyncForcePullConfirmMessage.
  ///
  /// In zh, this message translates to:
  /// **'将用云端词库完全替换本地当前词库，本地未同步的新增或修改将被覆盖且无法撤销。确定继续吗？'**
  String get librarySyncForcePullConfirmMessage;

  /// No description provided for @librarySyncStatusConfigured.
  ///
  /// In zh, this message translates to:
  /// **'已配置'**
  String get librarySyncStatusConfigured;

  /// No description provided for @librarySyncStatusError.
  ///
  /// In zh, this message translates to:
  /// **'连接异常'**
  String get librarySyncStatusError;

  /// No description provided for @librarySyncConfigSection.
  ///
  /// In zh, this message translates to:
  /// **'连接配置'**
  String get librarySyncConfigSection;

  /// No description provided for @librarySyncConfigCollapsedHint.
  ///
  /// In zh, this message translates to:
  /// **'展开可修改 Worker 地址、密钥或命名空间'**
  String get librarySyncConfigCollapsedHint;

  /// No description provided for @librarySyncOverwriteSection.
  ///
  /// In zh, this message translates to:
  /// **'强制覆盖与恢复'**
  String get librarySyncOverwriteSection;

  /// No description provided for @librarySyncForcePushHint.
  ///
  /// In zh, this message translates to:
  /// **'以本地为准覆盖云端（云端多余条目将标记为已删除）'**
  String get librarySyncForcePushHint;

  /// No description provided for @librarySyncForcePullHint.
  ///
  /// In zh, this message translates to:
  /// **'以云端为准替换本地（本地未同步的修改会丢失）'**
  String get librarySyncForcePullHint;

  /// No description provided for @librarySyncOverwriteConfirmButton.
  ///
  /// In zh, this message translates to:
  /// **'确认覆盖'**
  String get librarySyncOverwriteConfirmButton;

  /// No description provided for @canvasQuickPromptTooltip.
  ///
  /// In zh, this message translates to:
  /// **'打开精简提示词面板'**
  String get canvasQuickPromptTooltip;

  /// No description provided for @quickPromptOpenFullTooltip.
  ///
  /// In zh, this message translates to:
  /// **'展开完整提示词面板'**
  String get quickPromptOpenFullTooltip;

  /// No description provided for @quickPromptCharactersCount.
  ///
  /// In zh, this message translates to:
  /// **'{enabled}/{total} 已启用'**
  String quickPromptCharactersCount(int enabled, int total);

  /// No description provided for @notifications.
  ///
  /// In zh, this message translates to:
  /// **'通知'**
  String get notifications;

  /// No description provided for @notificationsTooltip.
  ///
  /// In zh, this message translates to:
  /// **'通知与错误记录'**
  String get notificationsTooltip;

  /// No description provided for @notificationCenterTitle.
  ///
  /// In zh, this message translates to:
  /// **'通知记录'**
  String get notificationCenterTitle;

  /// No description provided for @notificationCenterEmpty.
  ///
  /// In zh, this message translates to:
  /// **'暂无通知记录'**
  String get notificationCenterEmpty;

  /// No description provided for @notificationCenterCopyAll.
  ///
  /// In zh, this message translates to:
  /// **'复制全部'**
  String get notificationCenterCopyAll;

  /// No description provided for @notificationCenterClearAll.
  ///
  /// In zh, this message translates to:
  /// **'清空记录'**
  String get notificationCenterClearAll;

  /// No description provided for @notificationCenterCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制到剪贴板'**
  String get notificationCenterCopied;

  /// No description provided for @notificationSourceGeneration.
  ///
  /// In zh, this message translates to:
  /// **'生图'**
  String get notificationSourceGeneration;

  /// No description provided for @notificationSourceAgent.
  ///
  /// In zh, this message translates to:
  /// **'助手'**
  String get notificationSourceAgent;

  /// No description provided for @notificationSourceAccount.
  ///
  /// In zh, this message translates to:
  /// **'账号'**
  String get notificationSourceAccount;

  /// No description provided for @notificationSourceStorage.
  ///
  /// In zh, this message translates to:
  /// **'存储'**
  String get notificationSourceStorage;

  /// No description provided for @notificationSourceSystem.
  ///
  /// In zh, this message translates to:
  /// **'系统'**
  String get notificationSourceSystem;

  /// No description provided for @vmAccountRefreshFailed.
  ///
  /// In zh, this message translates to:
  /// **'刷新 NovelAI 账号信息失败：{error}'**
  String vmAccountRefreshFailed(String error);

  /// No description provided for @settingsTabExtensions.
  ///
  /// In zh, this message translates to:
  /// **'技能与 MCP'**
  String get settingsTabExtensions;

  /// No description provided for @extensionsSegmentSkills.
  ///
  /// In zh, this message translates to:
  /// **'技能库'**
  String get extensionsSegmentSkills;

  /// No description provided for @extensionsSegmentMcp.
  ///
  /// In zh, this message translates to:
  /// **'MCP 服务'**
  String get extensionsSegmentMcp;

  /// No description provided for @extensionsSegmentLocalMcp.
  ///
  /// In zh, this message translates to:
  /// **'本机 MCP'**
  String get extensionsSegmentLocalMcp;

  /// No description provided for @skillFilterPackaged.
  ///
  /// In zh, this message translates to:
  /// **'含资源包'**
  String get skillFilterPackaged;

  /// No description provided for @skillBadgeModified.
  ///
  /// In zh, this message translates to:
  /// **'已修改'**
  String get skillBadgeModified;

  /// No description provided for @skillResetDefault.
  ///
  /// In zh, this message translates to:
  /// **'恢复默认'**
  String get skillResetDefault;

  /// No description provided for @skillResetDefaultSuccess.
  ///
  /// In zh, this message translates to:
  /// **'已恢复内置技能「{name}」为出厂默认'**
  String skillResetDefaultSuccess(String name);

  /// No description provided for @skillDropHintTitle.
  ///
  /// In zh, this message translates to:
  /// **'拖拽 .zip / .skill / .md 或技能文件夹到此处导入'**
  String get skillDropHintTitle;

  /// No description provided for @skillDropActiveTitle.
  ///
  /// In zh, this message translates to:
  /// **'松开鼠标即可解析并预览技能包'**
  String get skillDropActiveTitle;

  /// No description provided for @skillImportArchive.
  ///
  /// In zh, this message translates to:
  /// **'导入压缩包 / 文件'**
  String get skillImportArchive;

  /// No description provided for @skillBatchImportTitle.
  ///
  /// In zh, this message translates to:
  /// **'批量导入技能包'**
  String get skillBatchImportTitle;

  /// No description provided for @skillBatchImportSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'在压缩包中检测到 {count} 个技能，勾选需要导入的条目：'**
  String skillBatchImportSubtitle(int count);

  /// No description provided for @skillBatchImportButton.
  ///
  /// In zh, this message translates to:
  /// **'导入选中 ({count})'**
  String skillBatchImportButton(int count);

  /// No description provided for @skillBatchImportConflict.
  ///
  /// In zh, this message translates to:
  /// **'ID 冲突（已存在）'**
  String get skillBatchImportConflict;

  /// No description provided for @skillBatchImportSuccess.
  ///
  /// In zh, this message translates to:
  /// **'已导入 {count} 个技能'**
  String skillBatchImportSuccess(int count);

  /// No description provided for @skillFieldCategory.
  ///
  /// In zh, this message translates to:
  /// **'分类'**
  String get skillFieldCategory;

  /// No description provided for @skillFieldCategoryHint.
  ///
  /// In zh, this message translates to:
  /// **'输入或选择分类（选填）'**
  String get skillFieldCategoryHint;

  /// No description provided for @skillCategoryUncategorized.
  ///
  /// In zh, this message translates to:
  /// **'未分类'**
  String get skillCategoryUncategorized;

  /// No description provided for @skillBatchManage.
  ///
  /// In zh, this message translates to:
  /// **'多选'**
  String get skillBatchManage;

  /// No description provided for @skillBatchSelectedCount.
  ///
  /// In zh, this message translates to:
  /// **'已选 {count} 项'**
  String skillBatchSelectedCount(int count);

  /// No description provided for @skillBatchSelectAll.
  ///
  /// In zh, this message translates to:
  /// **'全选'**
  String get skillBatchSelectAll;

  /// No description provided for @skillBatchDeselectAll.
  ///
  /// In zh, this message translates to:
  /// **'取消全选'**
  String get skillBatchDeselectAll;

  /// No description provided for @skillBatchSetCategory.
  ///
  /// In zh, this message translates to:
  /// **'设置分类'**
  String get skillBatchSetCategory;

  /// No description provided for @skillBatchSetCategoryTitle.
  ///
  /// In zh, this message translates to:
  /// **'批量设置分类'**
  String get skillBatchSetCategoryTitle;

  /// No description provided for @skillBatchSetCategorySuccess.
  ///
  /// In zh, this message translates to:
  /// **'已更新 {count} 个技能的分类'**
  String skillBatchSetCategorySuccess(int count);

  /// No description provided for @skillBatchDeleteConfirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'批量删除技能'**
  String get skillBatchDeleteConfirmTitle;

  /// No description provided for @skillBatchDeleteConfirmMessage.
  ///
  /// In zh, this message translates to:
  /// **'确定删除已选中的 {count} 个自定义技能？此操作会立即生效。'**
  String skillBatchDeleteConfirmMessage(int count);

  /// No description provided for @skillBatchDeleteSuccess.
  ///
  /// In zh, this message translates to:
  /// **'已删除 {count} 个技能'**
  String skillBatchDeleteSuccess(int count);

  /// No description provided for @skillBatchDeleteNoDeletable.
  ///
  /// In zh, this message translates to:
  /// **'所选技能均为内置技能，无法删除'**
  String get skillBatchDeleteNoDeletable;

  /// No description provided for @skillResourceBinaryHint.
  ///
  /// In zh, this message translates to:
  /// **'该资源为二进制文件（{bytes} 字节），已随技能包保存。'**
  String skillResourceBinaryHint(int bytes);

  /// No description provided for @skillManageLibraryButton.
  ///
  /// In zh, this message translates to:
  /// **'管理技能库'**
  String get skillManageLibraryButton;

  /// No description provided for @skillDuplicateAndEnable.
  ///
  /// In zh, this message translates to:
  /// **'复制预设并启用'**
  String get skillDuplicateAndEnable;

  /// No description provided for @presetAllowMcpTools.
  ///
  /// In zh, this message translates to:
  /// **'允许 MCP 工具（CodeMode）'**
  String get presetAllowMcpTools;

  /// No description provided for @mcpAddServer.
  ///
  /// In zh, this message translates to:
  /// **'添加 MCP 服务'**
  String get mcpAddServer;

  /// No description provided for @mcpImportJson.
  ///
  /// In zh, this message translates to:
  /// **'粘贴 JSON 导入'**
  String get mcpImportJson;

  /// No description provided for @mcpExportJson.
  ///
  /// In zh, this message translates to:
  /// **'复制 JSON'**
  String get mcpExportJson;

  /// No description provided for @mcpReconnectAll.
  ///
  /// In zh, this message translates to:
  /// **'全部重连'**
  String get mcpReconnectAll;

  /// No description provided for @mcpEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'尚未配置 MCP 服务'**
  String get mcpEmptyTitle;

  /// No description provided for @mcpStatusConnecting.
  ///
  /// In zh, this message translates to:
  /// **'连接中'**
  String get mcpStatusConnecting;

  /// No description provided for @mcpStatusDisconnected.
  ///
  /// In zh, this message translates to:
  /// **'未连接'**
  String get mcpStatusDisconnected;

  /// No description provided for @mcpStatusError.
  ///
  /// In zh, this message translates to:
  /// **'连接失败'**
  String get mcpStatusError;

  /// No description provided for @mcpToolsCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个工具'**
  String mcpToolsCount(int count);

  /// No description provided for @mcpReconnect.
  ///
  /// In zh, this message translates to:
  /// **'重连'**
  String get mcpReconnect;

  /// No description provided for @mcpDialogEditTitle.
  ///
  /// In zh, this message translates to:
  /// **'编辑 MCP 服务 · {name}'**
  String mcpDialogEditTitle(String name);

  /// No description provided for @mcpFieldName.
  ///
  /// In zh, this message translates to:
  /// **'服务名称'**
  String get mcpFieldName;

  /// No description provided for @mcpFieldNameHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：Filesystem / Context7 / 本地工具'**
  String get mcpFieldNameHint;

  /// No description provided for @mcpFieldId.
  ///
  /// In zh, this message translates to:
  /// **'服务标识'**
  String get mcpFieldId;

  /// No description provided for @mcpFieldIdHint.
  ///
  /// In zh, this message translates to:
  /// **'用于工具前缀 mcp_<id>_<tool>，留空自动生成'**
  String get mcpFieldIdHint;

  /// No description provided for @mcpFieldTransport.
  ///
  /// In zh, this message translates to:
  /// **'传输协议'**
  String get mcpFieldTransport;

  /// No description provided for @mcpTransportHttp.
  ///
  /// In zh, this message translates to:
  /// **'HTTP / SSE'**
  String get mcpTransportHttp;

  /// No description provided for @mcpTransportStdio.
  ///
  /// In zh, this message translates to:
  /// **'Stdio 本地命令'**
  String get mcpTransportStdio;

  /// No description provided for @mcpFieldUrl.
  ///
  /// In zh, this message translates to:
  /// **'端点 URL'**
  String get mcpFieldUrl;

  /// No description provided for @mcpFieldUrlHint.
  ///
  /// In zh, this message translates to:
  /// **'https://example.com/mcp 或 http://127.0.0.1:3000/mcp'**
  String get mcpFieldUrlHint;

  /// No description provided for @mcpFieldHeaders.
  ///
  /// In zh, this message translates to:
  /// **'HTTP 请求头（每行 Key: Value，可选）'**
  String get mcpFieldHeaders;

  /// No description provided for @mcpFieldHeadersHint.
  ///
  /// In zh, this message translates to:
  /// **'Authorization: Bearer your-token'**
  String get mcpFieldHeadersHint;

  /// No description provided for @mcpFieldCommand.
  ///
  /// In zh, this message translates to:
  /// **'启动命令'**
  String get mcpFieldCommand;

  /// No description provided for @mcpFieldCommandHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：npx / uvx / python / node'**
  String get mcpFieldCommandHint;

  /// No description provided for @mcpFieldArgs.
  ///
  /// In zh, this message translates to:
  /// **'命令参数（每行一个参数，可选）'**
  String get mcpFieldArgs;

  /// No description provided for @mcpFieldArgsHint.
  ///
  /// In zh, this message translates to:
  /// **'-y\n@modelcontextprotocol/server-filesystem\nD:/Workspace'**
  String get mcpFieldArgsHint;

  /// No description provided for @mcpFieldEnv.
  ///
  /// In zh, this message translates to:
  /// **'环境变量（每行 KEY=VALUE，可选）'**
  String get mcpFieldEnv;

  /// No description provided for @mcpFieldEnvHint.
  ///
  /// In zh, this message translates to:
  /// **'API_KEY=your-key'**
  String get mcpFieldEnvHint;

  /// No description provided for @mcpFieldTimeout.
  ///
  /// In zh, this message translates to:
  /// **'请求超时（秒）'**
  String get mcpFieldTimeout;

  /// No description provided for @mcpStdioDesktopOnly.
  ///
  /// In zh, this message translates to:
  /// **'Stdio 本地命令仅支持桌面端（Windows / macOS / Linux）。'**
  String get mcpStdioDesktopOnly;

  /// No description provided for @mcpImportJsonTitle.
  ///
  /// In zh, this message translates to:
  /// **'导入 mcpServers JSON'**
  String get mcpImportJsonTitle;

  /// No description provided for @mcpImportJsonSuccess.
  ///
  /// In zh, this message translates to:
  /// **'已导入 {count} 个 MCP 服务'**
  String mcpImportJsonSuccess(int count);

  /// No description provided for @mcpExportJsonCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制 mcpServers JSON 到剪贴板'**
  String get mcpExportJsonCopied;

  /// No description provided for @mcpConfirmDeleteTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除 MCP 服务'**
  String get mcpConfirmDeleteTitle;

  /// No description provided for @mcpConfirmDeleteMessage.
  ///
  /// In zh, this message translates to:
  /// **'确定要删除 MCP 服务「{name}」并断开其连接吗？'**
  String mcpConfirmDeleteMessage(String name);

  /// No description provided for @mcpValidationError.
  ///
  /// In zh, this message translates to:
  /// **'请填写完整的服务名称与端点地址（或命令）。'**
  String get mcpValidationError;

  /// No description provided for @localMcpEnableTitle.
  ///
  /// In zh, this message translates to:
  /// **'本机 MCP 服务'**
  String get localMcpEnableTitle;

  /// No description provided for @localMcpStatusRunning.
  ///
  /// In zh, this message translates to:
  /// **'运行中'**
  String get localMcpStatusRunning;

  /// No description provided for @localMcpStatusStarting.
  ///
  /// In zh, this message translates to:
  /// **'启动中'**
  String get localMcpStatusStarting;

  /// No description provided for @localMcpStatusStopped.
  ///
  /// In zh, this message translates to:
  /// **'已停止'**
  String get localMcpStatusStopped;

  /// No description provided for @localMcpStatusError.
  ///
  /// In zh, this message translates to:
  /// **'启动失败'**
  String get localMcpStatusError;

  /// No description provided for @localMcpPortLabel.
  ///
  /// In zh, this message translates to:
  /// **'监听端口'**
  String get localMcpPortLabel;

  /// No description provided for @localMcpPortInvalid.
  ///
  /// In zh, this message translates to:
  /// **'端口需在 1024–65535 之间'**
  String get localMcpPortInvalid;

  /// No description provided for @localMcpApplyPort.
  ///
  /// In zh, this message translates to:
  /// **'应用端口'**
  String get localMcpApplyPort;

  /// No description provided for @localMcpRestart.
  ///
  /// In zh, this message translates to:
  /// **'重启服务'**
  String get localMcpRestart;

  /// No description provided for @localMcpEndpointLabel.
  ///
  /// In zh, this message translates to:
  /// **'服务端点'**
  String get localMcpEndpointLabel;

  /// No description provided for @localMcpCopyEndpoint.
  ///
  /// In zh, this message translates to:
  /// **'复制端点地址'**
  String get localMcpCopyEndpoint;

  /// No description provided for @localMcpEndpointCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制端点地址'**
  String get localMcpEndpointCopied;

  /// No description provided for @localMcpTokenLabel.
  ///
  /// In zh, this message translates to:
  /// **'Bearer Token'**
  String get localMcpTokenLabel;

  /// No description provided for @localMcpTokenShow.
  ///
  /// In zh, this message translates to:
  /// **'显示 Token'**
  String get localMcpTokenShow;

  /// No description provided for @localMcpTokenHide.
  ///
  /// In zh, this message translates to:
  /// **'隐藏 Token'**
  String get localMcpTokenHide;

  /// No description provided for @localMcpTokenCopy.
  ///
  /// In zh, this message translates to:
  /// **'复制 Token'**
  String get localMcpTokenCopy;

  /// No description provided for @localMcpTokenCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制 Bearer Token'**
  String get localMcpTokenCopied;

  /// No description provided for @localMcpTokenRegenerate.
  ///
  /// In zh, this message translates to:
  /// **'重新生成'**
  String get localMcpTokenRegenerate;

  /// No description provided for @localMcpTokenRegenerateTitle.
  ///
  /// In zh, this message translates to:
  /// **'重新生成 Bearer Token'**
  String get localMcpTokenRegenerateTitle;

  /// No description provided for @localMcpTokenRegenerateConfirm.
  ///
  /// In zh, this message translates to:
  /// **'重新生成后旧 Token 会立即失效，已连接的外部 Agent 需要更新配置。'**
  String get localMcpTokenRegenerateConfirm;

  /// No description provided for @localMcpTokenRegenerated.
  ///
  /// In zh, this message translates to:
  /// **'已生成新的 Bearer Token'**
  String get localMcpTokenRegenerated;

  /// No description provided for @localMcpCopyClientJson.
  ///
  /// In zh, this message translates to:
  /// **'复制客户端 JSON'**
  String get localMcpCopyClientJson;

  /// No description provided for @localMcpClientJsonCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制外部 Agent MCP 配置 JSON'**
  String get localMcpClientJsonCopied;

  /// No description provided for @localMcpPaidPolicyLabel.
  ///
  /// In zh, this message translates to:
  /// **'需点数操作策略'**
  String get localMcpPaidPolicyLabel;

  /// No description provided for @localMcpPaidPolicyAsk.
  ///
  /// In zh, this message translates to:
  /// **'弹窗确认'**
  String get localMcpPaidPolicyAsk;

  /// No description provided for @localMcpPaidPolicyFreeOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅限免费'**
  String get localMcpPaidPolicyFreeOnly;

  /// No description provided for @localMcpPaidPolicyAllowPaid.
  ///
  /// In zh, this message translates to:
  /// **'自动放行'**
  String get localMcpPaidPolicyAllowPaid;

  /// No description provided for @localMcpExposedToolsTitle.
  ///
  /// In zh, this message translates to:
  /// **'对外开放工具'**
  String get localMcpExposedToolsTitle;

  /// No description provided for @localMcpRuntimeStats.
  ///
  /// In zh, this message translates to:
  /// **'已处理 {requests} 次请求'**
  String localMcpRuntimeStats(int requests);

  /// No description provided for @localMcpLastToolCall.
  ///
  /// In zh, this message translates to:
  /// **'最近调用：{name}'**
  String localMcpLastToolCall(String name);

  /// No description provided for @inpaintToolPan.
  ///
  /// In zh, this message translates to:
  /// **'抓手漫游 (H / 按住空格 / 中键或右键拖拽)'**
  String get inpaintToolPan;

  /// No description provided for @inpaintToolPanLabel.
  ///
  /// In zh, this message translates to:
  /// **'抓手漫游'**
  String get inpaintToolPanLabel;

  /// No description provided for @inpaintToolRectTooltip.
  ///
  /// In zh, this message translates to:
  /// **'框选 (R)'**
  String get inpaintToolRectTooltip;

  /// No description provided for @inpaintToolBrushTooltip.
  ///
  /// In zh, this message translates to:
  /// **'画笔 (B)'**
  String get inpaintToolBrushTooltip;

  /// No description provided for @inpaintToolEraserTooltip.
  ///
  /// In zh, this message translates to:
  /// **'橡皮 (E)'**
  String get inpaintToolEraserTooltip;

  /// No description provided for @inpaintUndoMask.
  ///
  /// In zh, this message translates to:
  /// **'撤销蒙版 (Ctrl+Z)'**
  String get inpaintUndoMask;

  /// No description provided for @inpaintRedoMask.
  ///
  /// In zh, this message translates to:
  /// **'重做蒙版 (Ctrl+Shift+Z)'**
  String get inpaintRedoMask;

  /// No description provided for @inpaintToggleMaskVisibility.
  ///
  /// In zh, this message translates to:
  /// **'隐藏蒙版对比原图 (V)'**
  String get inpaintToggleMaskVisibility;

  /// No description provided for @inpaintShowMask.
  ///
  /// In zh, this message translates to:
  /// **'显示蒙版 (V)'**
  String get inpaintShowMask;

  /// No description provided for @inpaintZoomOut.
  ///
  /// In zh, this message translates to:
  /// **'缩小视图'**
  String get inpaintZoomOut;

  /// No description provided for @inpaintZoomIn.
  ///
  /// In zh, this message translates to:
  /// **'放大视图'**
  String get inpaintZoomIn;

  /// No description provided for @inpaintZoomReset.
  ///
  /// In zh, this message translates to:
  /// **'适应画布 (0)'**
  String get inpaintZoomReset;

  /// No description provided for @settingsUiZoomShortcutTooltip.
  ///
  /// In zh, this message translates to:
  /// **'界面缩放 ({zoomIn} / {zoomOut} / {reset})'**
  String settingsUiZoomShortcutTooltip(
    String zoomIn,
    String zoomOut,
    String reset,
  );

  /// No description provided for @rewindTitleWithShortcut.
  ///
  /// In zh, this message translates to:
  /// **'回溯对话 (Esc ×2)'**
  String get rewindTitleWithShortcut;

  /// No description provided for @chatThinkingToggleTooltip.
  ///
  /// In zh, this message translates to:
  /// **'展开/折叠思考过程 ({shortcut})'**
  String chatThinkingToggleTooltip(String shortcut);

  /// No description provided for @sidebarTabReference.
  ///
  /// In zh, this message translates to:
  /// **'参考'**
  String get sidebarTabReference;

  /// No description provided for @tabReference.
  ///
  /// In zh, this message translates to:
  /// **'精准参考'**
  String get tabReference;

  /// No description provided for @referencePickImage.
  ///
  /// In zh, this message translates to:
  /// **'选择图片'**
  String get referencePickImage;

  /// No description provided for @referencePasteImage.
  ///
  /// In zh, this message translates to:
  /// **'粘贴图片'**
  String get referencePasteImage;

  /// No description provided for @referenceUseCanvasImage.
  ///
  /// In zh, this message translates to:
  /// **'当前画板图'**
  String get referenceUseCanvasImage;

  /// No description provided for @referenceDropTitle.
  ///
  /// In zh, this message translates to:
  /// **'松开鼠标添加精准参考图'**
  String get referenceDropTitle;

  /// No description provided for @referenceDropSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'支持 PNG / JPG / WebP，可一次拖入多张'**
  String get referenceDropSubtitle;

  /// No description provided for @referenceEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'暂无精准参考图'**
  String get referenceEmptyTitle;

  /// No description provided for @referenceTypeCharacter.
  ///
  /// In zh, this message translates to:
  /// **'角色'**
  String get referenceTypeCharacter;

  /// No description provided for @referenceTypeCharacterAndStyle.
  ///
  /// In zh, this message translates to:
  /// **'角色与风格'**
  String get referenceTypeCharacterAndStyle;

  /// No description provided for @referenceTypeStyle.
  ///
  /// In zh, this message translates to:
  /// **'风格'**
  String get referenceTypeStyle;

  /// No description provided for @referenceTypeOutfit.
  ///
  /// In zh, this message translates to:
  /// **'服装'**
  String get referenceTypeOutfit;

  /// No description provided for @referencePreferSameOutfit.
  ///
  /// In zh, this message translates to:
  /// **'保持相同服装'**
  String get referencePreferSameOutfit;

  /// No description provided for @referenceStrength.
  ///
  /// In zh, this message translates to:
  /// **'参考强度'**
  String get referenceStrength;

  /// No description provided for @referenceFidelity.
  ///
  /// In zh, this message translates to:
  /// **'保真度'**
  String get referenceFidelity;

  /// No description provided for @referenceCostPerGen.
  ///
  /// In zh, this message translates to:
  /// **'+{cost} Anlas / 次'**
  String referenceCostPerGen(int cost);

  /// No description provided for @referenceUnsupportedModelHint.
  ///
  /// In zh, this message translates to:
  /// **'当前模型不支持精准参考，请切换至 V5 或 V4.5 模型。'**
  String get referenceUnsupportedModelHint;

  /// No description provided for @referenceComfyModeHint.
  ///
  /// In zh, this message translates to:
  /// **'当前处于 ComfyUI 模式，精准参考仅在 NovelAI 模式下生效。'**
  String get referenceComfyModeHint;

  /// No description provided for @referenceOutfitUnsupportedBadge.
  ///
  /// In zh, this message translates to:
  /// **'当前模型不支持服装参考，发送时将忽略'**
  String get referenceOutfitUnsupportedBadge;

  /// No description provided for @referenceClipboardEmpty.
  ///
  /// In zh, this message translates to:
  /// **'剪贴板中没有可用图片'**
  String get referenceClipboardEmpty;

  /// No description provided for @referenceImageItemTitle.
  ///
  /// In zh, this message translates to:
  /// **'参考图 #{index}'**
  String referenceImageItemTitle(int index);

  /// No description provided for @paramsEffortForcedByReferenceHint.
  ///
  /// In zh, this message translates to:
  /// **'精准参考仅支持高算力档，移除或停用全部精准参考图后可切回中算力档。'**
  String get paramsEffortForcedByReferenceHint;

  /// No description provided for @canvasActionSendToReference.
  ///
  /// In zh, this message translates to:
  /// **'设为精准参考'**
  String get canvasActionSendToReference;

  /// No description provided for @canvasAddedToReference.
  ///
  /// In zh, this message translates to:
  /// **'已添加到精准参考'**
  String get canvasAddedToReference;

  /// No description provided for @vibeTabTitle.
  ///
  /// In zh, this message translates to:
  /// **'Vibe Transfer'**
  String get vibeTabTitle;

  /// No description provided for @vibePickFile.
  ///
  /// In zh, this message translates to:
  /// **'选择图片 / Vibe'**
  String get vibePickFile;

  /// No description provided for @vibeDropTitle.
  ///
  /// In zh, this message translates to:
  /// **'松开鼠标导入 Vibe Transfer'**
  String get vibeDropTitle;

  /// No description provided for @vibeDropSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'支持 PNG / JPG / WebP / .naiv4vibe / .naiv4vibebundle'**
  String get vibeDropSubtitle;

  /// No description provided for @vibeEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'暂无 Vibe Transfer 参考'**
  String get vibeEmptyTitle;

  /// No description provided for @vibeNormalizeStrengths.
  ///
  /// In zh, this message translates to:
  /// **'归一化多图强度'**
  String get vibeNormalizeStrengths;

  /// No description provided for @vibeInfoExtracted.
  ///
  /// In zh, this message translates to:
  /// **'信息提取度'**
  String get vibeInfoExtracted;

  /// No description provided for @vibeUnsupportedModelHint.
  ///
  /// In zh, this message translates to:
  /// **'V5 模型暂未开放 Vibe Transfer，请使用「精准参考」或切换至 V4.5 / V4 / V3 模型。'**
  String get vibeUnsupportedModelHint;

  /// No description provided for @vibeBlockedByPreciseHint.
  ///
  /// In zh, this message translates to:
  /// **'已启用精准参考图，当前生成将优先使用精准参考并忽略 Vibe Transfer。'**
  String get vibeBlockedByPreciseHint;

  /// No description provided for @vibeOverFourCostHint.
  ///
  /// In zh, this message translates to:
  /// **'启用超过 4 张 Vibe 时，超出的槽位按每张每图 +2 Anlas 计费 (当前 +{cost} Anlas)。'**
  String vibeOverFourCostHint(int cost);

  /// No description provided for @vibeStatusUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'当前模型不支持'**
  String get vibeStatusUnsupported;

  /// No description provided for @vibeStatusRawV3.
  ///
  /// In zh, this message translates to:
  /// **'V3 原图'**
  String get vibeStatusRawV3;

  /// No description provided for @vibeStatusMissingSource.
  ///
  /// In zh, this message translates to:
  /// **'缺少原图'**
  String get vibeStatusMissingSource;

  /// No description provided for @vibeStatusEncoded.
  ///
  /// In zh, this message translates to:
  /// **'已编码 (0 Anlas)'**
  String get vibeStatusEncoded;

  /// No description provided for @vibeStatusNeedsEncode.
  ///
  /// In zh, this message translates to:
  /// **'待编码 (+2 Anlas)'**
  String get vibeStatusNeedsEncode;

  /// No description provided for @vibeStatusMissingModelEncoding.
  ///
  /// In zh, this message translates to:
  /// **'缺少当前模型编码'**
  String get vibeStatusMissingModelEncoding;

  /// No description provided for @vibeEncodeNow.
  ///
  /// In zh, this message translates to:
  /// **'立即编码 (2 Anlas)'**
  String get vibeEncodeNow;

  /// No description provided for @vibeEncodingNow.
  ///
  /// In zh, this message translates to:
  /// **'编码中...'**
  String get vibeEncodingNow;

  /// No description provided for @vibeMissingEncodingHint.
  ///
  /// In zh, this message translates to:
  /// **'该预编码文件不包含当前模型的编码且无原始图，无法在当前模型下使用。'**
  String get vibeMissingEncodingHint;

  /// No description provided for @vibeV3MissingImageHint.
  ///
  /// In zh, this message translates to:
  /// **'V3 Vibe Transfer 需要原始图片字节，纯编码文件无法用于 V3。'**
  String get vibeV3MissingImageHint;

  /// No description provided for @canvasActionSendToVibe.
  ///
  /// In zh, this message translates to:
  /// **'设为 Vibe Transfer'**
  String get canvasActionSendToVibe;

  /// No description provided for @canvasAddedToVibe.
  ///
  /// In zh, this message translates to:
  /// **'已添加到 Vibe Transfer'**
  String get canvasAddedToVibe;

  /// No description provided for @pasteDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'粘贴图片'**
  String get pasteDialogTitle;

  /// No description provided for @pasteMetadataDetected.
  ///
  /// In zh, this message translates to:
  /// **'检测到生成元数据'**
  String get pasteMetadataDetected;

  /// No description provided for @pasteMetadataNone.
  ///
  /// In zh, this message translates to:
  /// **'普通图片'**
  String get pasteMetadataNone;

  /// No description provided for @pasteActionReadMetadata.
  ///
  /// In zh, this message translates to:
  /// **'读取图片元数据'**
  String get pasteActionReadMetadata;

  /// No description provided for @pasteActionPreciseUnsupportedSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'当前模型不支持，切换至 V5 / V4.5 后生效'**
  String get pasteActionPreciseUnsupportedSubtitle;

  /// No description provided for @pasteActionVibeUnsupportedSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'V5 暂不支持，切换至 V4.5 / V4 / V3 后生效'**
  String get pasteActionVibeUnsupportedSubtitle;

  /// No description provided for @pasteActionBoard.
  ///
  /// In zh, this message translates to:
  /// **'导入批注画板参考图'**
  String get pasteActionBoard;

  /// No description provided for @referenceSaveToLibrary.
  ///
  /// In zh, this message translates to:
  /// **'保存到词库'**
  String get referenceSaveToLibrary;

  /// No description provided for @referencePreferSameOutfitShort.
  ///
  /// In zh, this message translates to:
  /// **'同服装'**
  String get referencePreferSameOutfitShort;

  /// No description provided for @libraryCardPreciseRefBadge.
  ///
  /// In zh, this message translates to:
  /// **'精准参考 ×{count}'**
  String libraryCardPreciseRefBadge(int count);

  /// No description provided for @libraryCardVibeBadge.
  ///
  /// In zh, this message translates to:
  /// **'Vibe ×{count}'**
  String libraryCardVibeBadge(int count);

  /// No description provided for @libraryCardApplyReference.
  ///
  /// In zh, this message translates to:
  /// **'应用参考'**
  String get libraryCardApplyReference;

  /// No description provided for @libraryMenuSelectiveApply.
  ///
  /// In zh, this message translates to:
  /// **'选择性应用...'**
  String get libraryMenuSelectiveApply;

  /// No description provided for @libraryMenuApplyPreciseRefsOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅应用精准参考'**
  String get libraryMenuApplyPreciseRefsOnly;

  /// No description provided for @libraryMenuApplyVibesOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅应用 Vibe Transfer'**
  String get libraryMenuApplyVibesOnly;

  /// No description provided for @librarySelectiveApplyTitle.
  ///
  /// In zh, this message translates to:
  /// **'选择性应用 · {title}'**
  String librarySelectiveApplyTitle(String title);

  /// No description provided for @librarySelectiveApplyPromptSection.
  ///
  /// In zh, this message translates to:
  /// **'提示词'**
  String get librarySelectiveApplyPromptSection;

  /// No description provided for @librarySelectiveApplyPreciseSection.
  ///
  /// In zh, this message translates to:
  /// **'精准参考 ({count})'**
  String librarySelectiveApplyPreciseSection(int count);

  /// No description provided for @librarySelectiveApplyVibeSection.
  ///
  /// In zh, this message translates to:
  /// **'Vibe Transfer ({count})'**
  String librarySelectiveApplyVibeSection(int count);

  /// No description provided for @librarySelectiveApplySelectAll.
  ///
  /// In zh, this message translates to:
  /// **'全选'**
  String get librarySelectiveApplySelectAll;

  /// No description provided for @librarySelectiveApplyUnselectAll.
  ///
  /// In zh, this message translates to:
  /// **'取消全选'**
  String get librarySelectiveApplyUnselectAll;

  /// No description provided for @librarySelectiveApplyRefModeLabel.
  ///
  /// In zh, this message translates to:
  /// **'参考图写入方式'**
  String get librarySelectiveApplyRefModeLabel;

  /// No description provided for @librarySelectiveApplyModeAppend.
  ///
  /// In zh, this message translates to:
  /// **'追加'**
  String get librarySelectiveApplyModeAppend;

  /// No description provided for @librarySelectiveApplyModeReplace.
  ///
  /// In zh, this message translates to:
  /// **'替换'**
  String get librarySelectiveApplyModeReplace;

  /// No description provided for @librarySelectiveApplyConfirm.
  ///
  /// In zh, this message translates to:
  /// **'应用选中项'**
  String get librarySelectiveApplyConfirm;

  /// No description provided for @librarySelectiveApplySuccess.
  ///
  /// In zh, this message translates to:
  /// **'已应用「{title}」({parts})'**
  String librarySelectiveApplySuccess(String title, String parts);

  /// No description provided for @libraryApplyRefMissingFiles.
  ///
  /// In zh, this message translates to:
  /// **'未能加载参考图（本地图片文件缺失）'**
  String get libraryApplyRefMissingFiles;

  /// No description provided for @libraryEditFieldReferenceGuides.
  ///
  /// In zh, this message translates to:
  /// **'关联精准参考与 Vibe'**
  String get libraryEditFieldReferenceGuides;

  /// No description provided for @libraryEditImportWorkspaceRefs.
  ///
  /// In zh, this message translates to:
  /// **'导入当前工作台'**
  String get libraryEditImportWorkspaceRefs;

  /// No description provided for @libraryEditAddPreciseRef.
  ///
  /// In zh, this message translates to:
  /// **'添加精准参考'**
  String get libraryEditAddPreciseRef;

  /// No description provided for @libraryEditAddVibeRef.
  ///
  /// In zh, this message translates to:
  /// **'添加 Vibe'**
  String get libraryEditAddVibeRef;

  /// No description provided for @libraryEditWorkspaceRefsEmpty.
  ///
  /// In zh, this message translates to:
  /// **'当前工作台没有可导入的精准参考或 Vibe'**
  String get libraryEditWorkspaceRefsEmpty;

  /// No description provided for @libraryEditImportedWorkspaceRefs.
  ///
  /// In zh, this message translates to:
  /// **'已导入 {precise} 张精准参考、{vibe} 条 Vibe'**
  String libraryEditImportedWorkspaceRefs(int precise, int vibe);

  /// No description provided for @referenceClearConfirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'清空精准参考'**
  String get referenceClearConfirmTitle;

  /// No description provided for @referenceClearConfirmMessage.
  ///
  /// In zh, this message translates to:
  /// **'将移除当前全部 {count} 张精准参考图。'**
  String referenceClearConfirmMessage(int count);

  /// No description provided for @vibeClearConfirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'清空 Vibe Transfer'**
  String get vibeClearConfirmTitle;

  /// No description provided for @vibeClearConfirmMessage.
  ///
  /// In zh, this message translates to:
  /// **'将移除当前全部 {count} 条 Vibe Transfer，未保存的编码将丢失。'**
  String vibeClearConfirmMessage(int count);

  /// No description provided for @canvasActionSaveToLibraryInbox.
  ///
  /// In zh, this message translates to:
  /// **'保存到词库待整理区'**
  String get canvasActionSaveToLibraryInbox;

  /// No description provided for @canvasSavedToLibraryInbox.
  ///
  /// In zh, this message translates to:
  /// **'已保存到词库待整理区'**
  String get canvasSavedToLibraryInbox;

  /// No description provided for @canvasSaveToLibraryInboxFailed.
  ///
  /// In zh, this message translates to:
  /// **'图片与提示词均为空，未保存到待整理区'**
  String get canvasSaveToLibraryInboxFailed;

  /// No description provided for @libraryCategoryInbox.
  ///
  /// In zh, this message translates to:
  /// **'待整理'**
  String get libraryCategoryInbox;

  /// No description provided for @libraryInboxEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'待整理区为空'**
  String get libraryInboxEmptyTitle;

  /// No description provided for @libraryInboxEmptyDescription.
  ///
  /// In zh, this message translates to:
  /// **'在画板或历史图片上右键「保存到词库待整理区」，可暂存主提示词、角色提示词与图片，后续交给助手统一整理。'**
  String get libraryInboxEmptyDescription;

  /// No description provided for @libraryInboxAskAgentAll.
  ///
  /// In zh, this message translates to:
  /// **'整理全部'**
  String get libraryInboxAskAgentAll;

  /// No description provided for @libraryInboxAskAgentOne.
  ///
  /// In zh, this message translates to:
  /// **'后台整理'**
  String get libraryInboxAskAgentOne;

  /// No description provided for @libraryInboxManualConvert.
  ///
  /// In zh, this message translates to:
  /// **'转为词条'**
  String get libraryInboxManualConvert;

  /// No description provided for @libraryInboxClearConfirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'清空待整理区'**
  String get libraryInboxClearConfirmTitle;

  /// No description provided for @libraryInboxClearConfirmMessage.
  ///
  /// In zh, this message translates to:
  /// **'将删除待整理区内的全部 {count} 项，尚未转存为正式词条的暂存图也会被清理。'**
  String libraryInboxClearConfirmMessage(int count);

  /// No description provided for @libraryInboxCleared.
  ///
  /// In zh, this message translates to:
  /// **'已清空待整理区'**
  String get libraryInboxCleared;

  /// No description provided for @libraryInboxDeleted.
  ///
  /// In zh, this message translates to:
  /// **'已删除待整理项'**
  String get libraryInboxDeleted;

  /// No description provided for @libraryInboxCopiedPrompt.
  ///
  /// In zh, this message translates to:
  /// **'已复制待整理提示词'**
  String get libraryInboxCopiedPrompt;

  /// No description provided for @libraryInboxCharacterCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个角色'**
  String libraryInboxCharacterCount(int count);

  /// No description provided for @settingsLibrarySyncAutoTitle.
  ///
  /// In zh, this message translates to:
  /// **'自动云同步'**
  String get settingsLibrarySyncAutoTitle;

  /// No description provided for @settingsLibrarySyncAutoSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'启动时及词库变更后自动双向合并'**
  String get settingsLibrarySyncAutoSubtitle;

  /// No description provided for @settingsLibrarySyncAutoIntervalTitle.
  ///
  /// In zh, this message translates to:
  /// **'定时同步间隔'**
  String get settingsLibrarySyncAutoIntervalTitle;

  /// No description provided for @librarySyncIntervalChangeOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅启动与变更时'**
  String get librarySyncIntervalChangeOnly;

  /// No description provided for @librarySyncIntervalMinutes.
  ///
  /// In zh, this message translates to:
  /// **'每 {minutes} 分钟'**
  String librarySyncIntervalMinutes(int minutes);

  /// No description provided for @librarySyncAutoBadge.
  ///
  /// In zh, this message translates to:
  /// **'自动同步'**
  String get librarySyncAutoBadge;

  /// No description provided for @libraryInboxOrganizerSettings.
  ///
  /// In zh, this message translates to:
  /// **'整理设置'**
  String get libraryInboxOrganizerSettings;

  /// No description provided for @libraryInboxOrganizerModelTitle.
  ///
  /// In zh, this message translates to:
  /// **'后台整理模型'**
  String get libraryInboxOrganizerModelTitle;

  /// No description provided for @libraryInboxOrganizerProviderTitle.
  ///
  /// In zh, this message translates to:
  /// **'整理供应商'**
  String get libraryInboxOrganizerProviderTitle;

  /// No description provided for @libraryInboxOrganizerAutoRerunTitle.
  ///
  /// In zh, this message translates to:
  /// **'拆分后自动重新生成预览图'**
  String get libraryInboxOrganizerAutoRerunTitle;

  /// No description provided for @libraryInboxOrganizerAutoRerunSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'拆出角色、服装、构图等条目后，后台分别生成预览图（遵循免点保护，不影响工作台）'**
  String get libraryInboxOrganizerAutoRerunSubtitle;

  /// No description provided for @libraryInboxLogsTitle.
  ///
  /// In zh, this message translates to:
  /// **'后台整理日志'**
  String get libraryInboxLogsTitle;

  /// No description provided for @libraryInboxLogsEmpty.
  ///
  /// In zh, this message translates to:
  /// **'暂无整理日志'**
  String get libraryInboxLogsEmpty;

  /// No description provided for @libraryInboxStopOrganizing.
  ///
  /// In zh, this message translates to:
  /// **'停止整理'**
  String get libraryInboxStopOrganizing;

  /// No description provided for @libraryInboxClearLogs.
  ///
  /// In zh, this message translates to:
  /// **'清空日志'**
  String get libraryInboxClearLogs;

  /// No description provided for @libraryInboxRunningBanner.
  ///
  /// In zh, this message translates to:
  /// **'后台整理运行中'**
  String get libraryInboxRunningBanner;

  /// No description provided for @libraryInboxViewLogs.
  ///
  /// In zh, this message translates to:
  /// **'查看日志'**
  String get libraryInboxViewLogs;

  /// No description provided for @libraryInboxHideLogs.
  ///
  /// In zh, this message translates to:
  /// **'收起日志'**
  String get libraryInboxHideLogs;

  /// No description provided for @libraryInboxDetailTitle.
  ///
  /// In zh, this message translates to:
  /// **'待整理项详情'**
  String get libraryInboxDetailTitle;

  /// No description provided for @libraryInboxMainPromptLabel.
  ///
  /// In zh, this message translates to:
  /// **'主提示词（不含固定词缀）'**
  String get libraryInboxMainPromptLabel;

  /// No description provided for @libraryInboxMainNegativeLabel.
  ///
  /// In zh, this message translates to:
  /// **'主负面提示词'**
  String get libraryInboxMainNegativeLabel;

  /// No description provided for @libraryInboxCharactersLabel.
  ///
  /// In zh, this message translates to:
  /// **'角色提示词'**
  String get libraryInboxCharactersLabel;

  /// No description provided for @libraryInboxCharacterNameHint.
  ///
  /// In zh, this message translates to:
  /// **'角色名称（可选）'**
  String get libraryInboxCharacterNameHint;

  /// No description provided for @libraryInboxCharacterPromptHint.
  ///
  /// In zh, this message translates to:
  /// **'角色正向提示词'**
  String get libraryInboxCharacterPromptHint;

  /// No description provided for @libraryInboxCharacterNegativeHint.
  ///
  /// In zh, this message translates to:
  /// **'角色负面提示词（可选）'**
  String get libraryInboxCharacterNegativeHint;

  /// No description provided for @libraryInboxSavedChanges.
  ///
  /// In zh, this message translates to:
  /// **'已保存待整理项修改'**
  String get libraryInboxSavedChanges;

  /// No description provided for @libraryEditImportWorkspaceChars.
  ///
  /// In zh, this message translates to:
  /// **'导入当前工作台角色'**
  String get libraryEditImportWorkspaceChars;

  /// No description provided for @libraryEditWorkspaceCharsEmpty.
  ///
  /// In zh, this message translates to:
  /// **'当前工作台没有启用的角色提示词'**
  String get libraryEditWorkspaceCharsEmpty;

  /// No description provided for @libraryEditAddLinkedEntry.
  ///
  /// In zh, this message translates to:
  /// **'关联词条'**
  String get libraryEditAddLinkedEntry;

  /// No description provided for @libraryEditLinkedEntryEmpty.
  ///
  /// In zh, this message translates to:
  /// **'暂无其他可关联的词库条目'**
  String get libraryEditLinkedEntryEmpty;

  /// No description provided for @libraryCardCharacterPromptBadge.
  ///
  /// In zh, this message translates to:
  /// **'角色词 ×{count}'**
  String libraryCardCharacterPromptBadge(int count);

  /// No description provided for @librarySentComboToAgent.
  ///
  /// In zh, this message translates to:
  /// **'已将「{title}」发送到助手输入框'**
  String librarySentComboToAgent(String title);

  /// No description provided for @libraryInboxOrganizerCategoriesTitle.
  ///
  /// In zh, this message translates to:
  /// **'允许拆分的分类'**
  String get libraryInboxOrganizerCategoriesTitle;

  /// No description provided for @libraryInboxOrganizerCategoriesHint.
  ///
  /// In zh, this message translates to:
  /// **'取消勾选的分类将被禁止由后台助手拆出'**
  String get libraryInboxOrganizerCategoriesHint;

  /// No description provided for @libraryInboxOrganizerAtLeastOneCategory.
  ///
  /// In zh, this message translates to:
  /// **'至少保留一个允许拆分的分类'**
  String get libraryInboxOrganizerAtLeastOneCategory;

  /// No description provided for @libraryInboxOrganizerPresetTitle.
  ///
  /// In zh, this message translates to:
  /// **'附加系统预设'**
  String get libraryInboxOrganizerPresetTitle;

  /// No description provided for @libraryInboxOrganizerPresetDefault.
  ///
  /// In zh, this message translates to:
  /// **'不附加（仅内置规则）'**
  String get libraryInboxOrganizerPresetDefault;

  /// No description provided for @libraryInboxOrganizerCustomInstructionsTitle.
  ///
  /// In zh, this message translates to:
  /// **'自定义整理指令'**
  String get libraryInboxOrganizerCustomInstructionsTitle;

  /// No description provided for @libraryInboxOrganizerCustomInstructionsHint.
  ///
  /// In zh, this message translates to:
  /// **'可选：补充拆解偏好，如保留画师词、命名风格、特殊合并规则等…'**
  String get libraryInboxOrganizerCustomInstructionsHint;

  /// No description provided for @settingsProviderDefaultCache.
  ///
  /// In zh, this message translates to:
  /// **'默认缓存策略'**
  String get settingsProviderDefaultCache;

  /// No description provided for @settingsProviderApplyCacheDone.
  ///
  /// In zh, this message translates to:
  /// **'已将缓存策略应用到 {count} 个模型'**
  String settingsProviderApplyCacheDone(int count);

  /// No description provided for @settingsAgentImageRetentionTitle.
  ///
  /// In zh, this message translates to:
  /// **'历史图片发送策略'**
  String get settingsAgentImageRetentionTitle;

  /// No description provided for @settingsAgentImageRetentionPerTurn.
  ///
  /// In zh, this message translates to:
  /// **'仅当前轮'**
  String get settingsAgentImageRetentionPerTurn;

  /// No description provided for @settingsAgentImageRetentionRecentCache.
  ///
  /// In zh, this message translates to:
  /// **'保留近期（缓存优先）'**
  String get settingsAgentImageRetentionRecentCache;

  /// No description provided for @settingsAgentImageRetentionAlways.
  ///
  /// In zh, this message translates to:
  /// **'始终保留'**
  String get settingsAgentImageRetentionAlways;

  /// No description provided for @settingsAgentRetainedImageCountTitle.
  ///
  /// In zh, this message translates to:
  /// **'近期保留图片上限'**
  String get settingsAgentRetainedImageCountTitle;

  /// No description provided for @skillTooltipPinPrefix.
  ///
  /// In zh, this message translates to:
  /// **'常驻系统前缀（跨会话共享缓存）'**
  String get skillTooltipPinPrefix;

  /// No description provided for @skillTooltipUnpinPrefix.
  ///
  /// In zh, this message translates to:
  /// **'取消常驻前缀'**
  String get skillTooltipUnpinPrefix;

  /// No description provided for @chatSessionCacheActiveHitRate.
  ///
  /// In zh, this message translates to:
  /// **'连续命中 {rate}%'**
  String chatSessionCacheActiveHitRate(String rate);

  /// No description provided for @chatSessionCacheDriftCount.
  ///
  /// In zh, this message translates to:
  /// **'缓存中断 {count} 次'**
  String chatSessionCacheDriftCount(int count);

  /// No description provided for @chatSessionCacheAffinityHint.
  ///
  /// In zh, this message translates to:
  /// **'检测到缓存频繁失效，建议为当前模型或供应商开启会话亲和请求头'**
  String get chatSessionCacheAffinityHint;

  /// No description provided for @settingsDiscardChanges.
  ///
  /// In zh, this message translates to:
  /// **'放弃更改'**
  String get settingsDiscardChanges;

  /// No description provided for @settingsUnsavedChangesTitle.
  ///
  /// In zh, this message translates to:
  /// **'未保存的更改'**
  String get settingsUnsavedChangesTitle;

  /// No description provided for @settingsUnsavedChangesMessage.
  ///
  /// In zh, this message translates to:
  /// **'当前有未保存的设置更改，确定放弃并关闭吗？'**
  String get settingsUnsavedChangesMessage;

  /// No description provided for @settingsKeepEditing.
  ///
  /// In zh, this message translates to:
  /// **'继续编辑'**
  String get settingsKeepEditing;

  /// No description provided for @libraryInboxOrganizerThinkingEffortTitle.
  ///
  /// In zh, this message translates to:
  /// **'思考强度'**
  String get libraryInboxOrganizerThinkingEffortTitle;

  /// No description provided for @settingsProviderCacheDivergedHint.
  ///
  /// In zh, this message translates to:
  /// **'有 {count} 个模型使用独立缓存配置'**
  String settingsProviderCacheDivergedHint(int count);

  /// No description provided for @settingsProviderCacheSyncAll.
  ///
  /// In zh, this message translates to:
  /// **'统一覆盖'**
  String get settingsProviderCacheSyncAll;

  /// No description provided for @settingsProviderCacheAllSynced.
  ///
  /// In zh, this message translates to:
  /// **'已同步至全部 {count} 个模型'**
  String settingsProviderCacheAllSynced(int count);

  /// No description provided for @librarySeriesLabel.
  ///
  /// In zh, this message translates to:
  /// **'系列'**
  String get librarySeriesLabel;

  /// No description provided for @libraryEditFieldSeries.
  ///
  /// In zh, this message translates to:
  /// **'所属系列'**
  String get libraryEditFieldSeries;

  /// No description provided for @libraryEditSeriesHint.
  ///
  /// In zh, this message translates to:
  /// **'输入或选择系列名（如角色不同形态）'**
  String get libraryEditSeriesHint;

  /// No description provided for @libraryEditSeriesSiblings.
  ///
  /// In zh, this message translates to:
  /// **'同系列条目'**
  String get libraryEditSeriesSiblings;

  /// No description provided for @libraryGroupBySeriesTooltip.
  ///
  /// In zh, this message translates to:
  /// **'按系列收纳'**
  String get libraryGroupBySeriesTooltip;

  /// No description provided for @libraryMenuAssignSeries.
  ///
  /// In zh, this message translates to:
  /// **'收录到系列…'**
  String get libraryMenuAssignSeries;

  /// No description provided for @libraryMenuCreateSeries.
  ///
  /// In zh, this message translates to:
  /// **'新建 / 收录系列…'**
  String get libraryMenuCreateSeries;

  /// No description provided for @libraryMenuOpenSeries.
  ///
  /// In zh, this message translates to:
  /// **'查看系列'**
  String get libraryMenuOpenSeries;

  /// No description provided for @libraryMenuRenameSeries.
  ///
  /// In zh, this message translates to:
  /// **'重命名系列'**
  String get libraryMenuRenameSeries;

  /// No description provided for @libraryMenuDissolveSeries.
  ///
  /// In zh, this message translates to:
  /// **'解散系列'**
  String get libraryMenuDissolveSeries;

  /// No description provided for @librarySeriesCountBadge.
  ///
  /// In zh, this message translates to:
  /// **'{count} 项'**
  String librarySeriesCountBadge(int count);

  /// No description provided for @librarySeriesManageTitle.
  ///
  /// In zh, this message translates to:
  /// **'收录到系列'**
  String get librarySeriesManageTitle;

  /// No description provided for @librarySeriesNameLabel.
  ///
  /// In zh, this message translates to:
  /// **'系列名称'**
  String get librarySeriesNameLabel;

  /// No description provided for @librarySeriesNameHint.
  ///
  /// In zh, this message translates to:
  /// **'如：初音未来 / 赛博套装'**
  String get librarySeriesNameHint;

  /// No description provided for @librarySeriesSelectEntries.
  ///
  /// In zh, this message translates to:
  /// **'选择词条'**
  String get librarySeriesSelectEntries;

  /// No description provided for @librarySeriesRemoveFromSeries.
  ///
  /// In zh, this message translates to:
  /// **'移出系列'**
  String get librarySeriesRemoveFromSeries;

  /// No description provided for @librarySeriesUpdatedToast.
  ///
  /// In zh, this message translates to:
  /// **'已更新系列「{name}」'**
  String librarySeriesUpdatedToast(String name);

  /// No description provided for @librarySeriesRemovedToast.
  ///
  /// In zh, this message translates to:
  /// **'已移出系列'**
  String get librarySeriesRemovedToast;

  /// No description provided for @librarySeriesDissolvedToast.
  ///
  /// In zh, this message translates to:
  /// **'已解散系列「{name}」'**
  String librarySeriesDissolvedToast(String name);

  /// No description provided for @librarySeriesDissolveConfirmMessage.
  ///
  /// In zh, this message translates to:
  /// **'确定解散系列「{name}」？词条本身不会被删除。'**
  String librarySeriesDissolveConfirmMessage(String name);

  /// No description provided for @librarySeriesAddMembers.
  ///
  /// In zh, this message translates to:
  /// **'收录词条'**
  String get librarySeriesAddMembers;

  /// No description provided for @librarySentSeriesToAgent.
  ///
  /// In zh, this message translates to:
  /// **'已将系列「{name}」发送到助手输入框'**
  String librarySentSeriesToAgent(String name);

  /// No description provided for @chatLibraryPickerTooltip.
  ///
  /// In zh, this message translates to:
  /// **'关联词库 (@)'**
  String get chatLibraryPickerTooltip;

  /// No description provided for @chatLibraryPickerSearchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索词条或系列…'**
  String get chatLibraryPickerSearchHint;

  /// No description provided for @chatLibraryPickerEmpty.
  ///
  /// In zh, this message translates to:
  /// **'暂无词库条目'**
  String get chatLibraryPickerEmpty;

  /// No description provided for @chatLibraryMentionSwitchForm.
  ///
  /// In zh, this message translates to:
  /// **'切换同系列形态'**
  String get chatLibraryMentionSwitchForm;

  /// No description provided for @chatLibraryMentionWholeSeries.
  ///
  /// In zh, this message translates to:
  /// **'引用整个系列（{count} 项）'**
  String chatLibraryMentionWholeSeries(int count);

  /// No description provided for @chatLibraryMentionLinkedEntries.
  ///
  /// In zh, this message translates to:
  /// **'关联词条'**
  String get chatLibraryMentionLinkedEntries;

  /// No description provided for @chatLibraryAutoLinkedLabel.
  ///
  /// In zh, this message translates to:
  /// **'自动关联'**
  String get chatLibraryAutoLinkedLabel;

  /// No description provided for @chatLibraryAutoLinkDismissTooltip.
  ///
  /// In zh, this message translates to:
  /// **'本次不关联'**
  String get chatLibraryAutoLinkDismissTooltip;

  /// No description provided for @chatLibraryMentionRemoveTooltip.
  ///
  /// In zh, this message translates to:
  /// **'移除关联'**
  String get chatLibraryMentionRemoveTooltip;

  /// No description provided for @librarySortTooltip.
  ///
  /// In zh, this message translates to:
  /// **'排序方式'**
  String get librarySortTooltip;

  /// No description provided for @librarySortNewest.
  ///
  /// In zh, this message translates to:
  /// **'最新创建'**
  String get librarySortNewest;

  /// No description provided for @librarySortOldest.
  ///
  /// In zh, this message translates to:
  /// **'最早创建'**
  String get librarySortOldest;

  /// No description provided for @librarySortRecentlyUpdated.
  ///
  /// In zh, this message translates to:
  /// **'最近更新'**
  String get librarySortRecentlyUpdated;

  /// No description provided for @librarySortFavoriteFirst.
  ///
  /// In zh, this message translates to:
  /// **'收藏优先'**
  String get librarySortFavoriteFirst;

  /// No description provided for @librarySortTitleAsc.
  ///
  /// In zh, this message translates to:
  /// **'名称 A→Z'**
  String get librarySortTitleAsc;

  /// No description provided for @librarySortTitleDesc.
  ///
  /// In zh, this message translates to:
  /// **'名称 Z→A'**
  String get librarySortTitleDesc;

  /// No description provided for @librarySortCategory.
  ///
  /// In zh, this message translates to:
  /// **'按分类'**
  String get librarySortCategory;

  /// No description provided for @referenceSubTabPrecise.
  ///
  /// In zh, this message translates to:
  /// **'精准参考'**
  String get referenceSubTabPrecise;

  /// No description provided for @referenceSubTabVibe.
  ///
  /// In zh, this message translates to:
  /// **'Vibe'**
  String get referenceSubTabVibe;

  /// No description provided for @img2imgTabTitle.
  ///
  /// In zh, this message translates to:
  /// **'图生图'**
  String get img2imgTabTitle;

  /// No description provided for @img2imgEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'暂无图生图底图'**
  String get img2imgEmptyTitle;

  /// No description provided for @img2imgDropTitle.
  ///
  /// In zh, this message translates to:
  /// **'松开鼠标设为图生图底图'**
  String get img2imgDropTitle;

  /// No description provided for @img2imgDropSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'支持 PNG / JPG / WebP'**
  String get img2imgDropSubtitle;

  /// No description provided for @img2imgStrength.
  ///
  /// In zh, this message translates to:
  /// **'变化强度'**
  String get img2imgStrength;

  /// No description provided for @img2imgNoise.
  ///
  /// In zh, this message translates to:
  /// **'噪声量'**
  String get img2imgNoise;

  /// No description provided for @img2imgSyncResolution.
  ///
  /// In zh, this message translates to:
  /// **'同步尺寸 ({width}×{height})'**
  String img2imgSyncResolution(int width, int height);

  /// No description provided for @img2imgResolutionSynced.
  ///
  /// In zh, this message translates to:
  /// **'已同步生成尺寸为 {width}×{height}'**
  String img2imgResolutionSynced(int width, int height);

  /// No description provided for @img2imgComfyModeHint.
  ///
  /// In zh, this message translates to:
  /// **'当前处于 ComfyUI 模式，图生图仅在 NovelAI 模式下生效。'**
  String get img2imgComfyModeHint;

  /// No description provided for @img2imgDefaultName.
  ///
  /// In zh, this message translates to:
  /// **'图生图底图'**
  String get img2imgDefaultName;

  /// No description provided for @canvasActionSendToImg2Img.
  ///
  /// In zh, this message translates to:
  /// **'设为图生图'**
  String get canvasActionSendToImg2Img;

  /// No description provided for @canvasAddedToImg2Img.
  ///
  /// In zh, this message translates to:
  /// **'已设为图生图底图'**
  String get canvasAddedToImg2Img;

  /// No description provided for @canvasSentToInpaint.
  ///
  /// In zh, this message translates to:
  /// **'已导入到局部修复'**
  String get canvasSentToInpaint;

  /// No description provided for @importImageDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'导入图片'**
  String get importImageDialogTitle;

  /// No description provided for @pasteActionInpaint.
  ///
  /// In zh, this message translates to:
  /// **'用于局部修复'**
  String get pasteActionInpaint;

  /// No description provided for @pasteActionImportToCanvas.
  ///
  /// In zh, this message translates to:
  /// **'放入画板'**
  String get pasteActionImportToCanvas;

  /// No description provided for @canvasImportedToCanvas.
  ///
  /// In zh, this message translates to:
  /// **'已放入画板'**
  String get canvasImportedToCanvas;

  /// No description provided for @settingsSectionSemanticSearch.
  ///
  /// In zh, this message translates to:
  /// **'语义检索与重排'**
  String get settingsSectionSemanticSearch;

  /// No description provided for @settingsSemanticPresetTitle.
  ///
  /// In zh, this message translates to:
  /// **'快捷预设'**
  String get settingsSemanticPresetTitle;

  /// No description provided for @settingsSemanticEmbeddingEnable.
  ///
  /// In zh, this message translates to:
  /// **'启用 Embedding 向量检索'**
  String get settingsSemanticEmbeddingEnable;

  /// No description provided for @settingsSemanticProviderTitle.
  ///
  /// In zh, this message translates to:
  /// **'Embedding 协议'**
  String get settingsSemanticProviderTitle;

  /// No description provided for @settingsSemanticProviderOpenAi.
  ///
  /// In zh, this message translates to:
  /// **'OpenAI 兼容'**
  String get settingsSemanticProviderOpenAi;

  /// No description provided for @settingsSemanticProviderGemini.
  ///
  /// In zh, this message translates to:
  /// **'Google Gemini'**
  String get settingsSemanticProviderGemini;

  /// No description provided for @settingsSemanticProviderCohere.
  ///
  /// In zh, this message translates to:
  /// **'Cohere'**
  String get settingsSemanticProviderCohere;

  /// No description provided for @settingsSemanticBaseUrlTitle.
  ///
  /// In zh, this message translates to:
  /// **'Embedding 地址'**
  String get settingsSemanticBaseUrlTitle;

  /// No description provided for @settingsSemanticApiKeyTitle.
  ///
  /// In zh, this message translates to:
  /// **'Embedding 密钥'**
  String get settingsSemanticApiKeyTitle;

  /// No description provided for @settingsSemanticModelTitle.
  ///
  /// In zh, this message translates to:
  /// **'Embedding 模型'**
  String get settingsSemanticModelTitle;

  /// No description provided for @settingsSemanticDimTitle.
  ///
  /// In zh, this message translates to:
  /// **'输出维度'**
  String get settingsSemanticDimTitle;

  /// No description provided for @settingsSemanticDimHint.
  ///
  /// In zh, this message translates to:
  /// **'0 = 默认'**
  String get settingsSemanticDimHint;

  /// No description provided for @settingsSemanticTestButton.
  ///
  /// In zh, this message translates to:
  /// **'测试连接'**
  String get settingsSemanticTestButton;

  /// No description provided for @settingsSemanticTesting.
  ///
  /// In zh, this message translates to:
  /// **'测试中…'**
  String get settingsSemanticTesting;

  /// No description provided for @settingsSemanticTestOk.
  ///
  /// In zh, this message translates to:
  /// **'连接成功 ({dim} 维)'**
  String settingsSemanticTestOk(int dim);

  /// No description provided for @settingsSemanticRerankEnable.
  ///
  /// In zh, this message translates to:
  /// **'启用 Rerank 重排'**
  String get settingsSemanticRerankEnable;

  /// No description provided for @settingsSemanticRerankBaseUrlTitle.
  ///
  /// In zh, this message translates to:
  /// **'Rerank 地址'**
  String get settingsSemanticRerankBaseUrlTitle;

  /// No description provided for @settingsSemanticRerankApiKeyTitle.
  ///
  /// In zh, this message translates to:
  /// **'Rerank 密钥'**
  String get settingsSemanticRerankApiKeyTitle;

  /// No description provided for @settingsSemanticRerankApiKeyHint.
  ///
  /// In zh, this message translates to:
  /// **'留空则复用 Embedding 密钥'**
  String get settingsSemanticRerankApiKeyHint;

  /// No description provided for @settingsSemanticRerankModelTitle.
  ///
  /// In zh, this message translates to:
  /// **'Rerank 模型'**
  String get settingsSemanticRerankModelTitle;

  /// No description provided for @settingsSemanticRerankTestOk.
  ///
  /// In zh, this message translates to:
  /// **'连接成功 (得分 {score})'**
  String settingsSemanticRerankTestOk(String score);

  /// No description provided for @settingsSemanticLibraryIndexTitle.
  ///
  /// In zh, this message translates to:
  /// **'个人词库向量索引'**
  String get settingsSemanticLibraryIndexTitle;

  /// No description provided for @settingsSemanticLibraryIndexStats.
  ///
  /// In zh, this message translates to:
  /// **'已索引 {indexed} / {total} 条'**
  String settingsSemanticLibraryIndexStats(int indexed, int total);

  /// No description provided for @settingsSemanticSyncing.
  ///
  /// In zh, this message translates to:
  /// **'同步中…'**
  String get settingsSemanticSyncing;

  /// No description provided for @settingsSemanticSyncDone.
  ///
  /// In zh, this message translates to:
  /// **'同步完成：更新 {updated} 条，清理 {removed} 条'**
  String settingsSemanticSyncDone(int updated, int removed);

  /// No description provided for @settingsDanbooruRemoteUrlTitle.
  ///
  /// In zh, this message translates to:
  /// **'Danbooru 搜索地址'**
  String get settingsDanbooruRemoteUrlTitle;

  /// No description provided for @settingsTagAutocompleteOnlineTitle.
  ///
  /// In zh, this message translates to:
  /// **'补全时启用语义增强'**
  String get settingsTagAutocompleteOnlineTitle;

  /// No description provided for @settingsTagAutocompleteSemanticRouteLocal.
  ///
  /// In zh, this message translates to:
  /// **'当前优先使用本地向量包 (Embedding)'**
  String get settingsTagAutocompleteSemanticRouteLocal;

  /// No description provided for @settingsTagAutocompleteSemanticRouteRemote.
  ///
  /// In zh, this message translates to:
  /// **'当前使用远程 Danbooru 搜索'**
  String get settingsTagAutocompleteSemanticRouteRemote;

  /// No description provided for @settingsDanbooruRemoteUrlSubtitleLocalFirst.
  ///
  /// In zh, this message translates to:
  /// **'标签搜索优先使用本地向量包；此地址用于关联标签与画师推荐'**
  String get settingsDanbooruRemoteUrlSubtitleLocalFirst;

  /// No description provided for @settingsDanbooruRemoteUrlSubtitleRemote.
  ///
  /// In zh, this message translates to:
  /// **'用于 Danbooru 语义搜词、关联标签与画师推荐'**
  String get settingsDanbooruRemoteUrlSubtitleRemote;

  /// No description provided for @settingsDanbooruVectorIndexTitle.
  ///
  /// In zh, this message translates to:
  /// **'Danbooru 本地向量包'**
  String get settingsDanbooruVectorIndexTitle;

  /// No description provided for @settingsDanbooruVectorIndexNone.
  ///
  /// In zh, this message translates to:
  /// **'未安装（使用远程搜索）'**
  String get settingsDanbooruVectorIndexNone;

  /// No description provided for @settingsDanbooruVectorIndexInfo.
  ///
  /// In zh, this message translates to:
  /// **'{count} 词 · {dim} 维 · {quant} · {sizeMb} MB'**
  String settingsDanbooruVectorIndexInfo(
    int count,
    int dim,
    String quant,
    String sizeMb,
  );

  /// No description provided for @settingsDanbooruVectorIndexImport.
  ///
  /// In zh, this message translates to:
  /// **'导入文件'**
  String get settingsDanbooruVectorIndexImport;

  /// No description provided for @settingsDanbooruVectorIndexDownloading.
  ///
  /// In zh, this message translates to:
  /// **'下载中…'**
  String get settingsDanbooruVectorIndexDownloading;

  /// No description provided for @settingsDanbooruVectorIndexRemove.
  ///
  /// In zh, this message translates to:
  /// **'移除'**
  String get settingsDanbooruVectorIndexRemove;

  /// No description provided for @settingsDanbooruVectorPackDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'选择 Danbooru 向量包'**
  String get settingsDanbooruVectorPackDialogTitle;

  /// No description provided for @settingsDanbooruVectorPackSelectButton.
  ///
  /// In zh, this message translates to:
  /// **'选择下载'**
  String get settingsDanbooruVectorPackSelectButton;

  /// No description provided for @settingsDanbooruVectorPackTier50k.
  ///
  /// In zh, this message translates to:
  /// **'轻量 50k'**
  String get settingsDanbooruVectorPackTier50k;

  /// No description provided for @settingsDanbooruVectorPackTier80k.
  ///
  /// In zh, this message translates to:
  /// **'标准 80k'**
  String get settingsDanbooruVectorPackTier80k;

  /// No description provided for @settingsDanbooruVectorPackTierFull.
  ///
  /// In zh, this message translates to:
  /// **'全量 182k'**
  String get settingsDanbooruVectorPackTierFull;

  /// No description provided for @settingsDanbooruVectorPackCustomUrlHint.
  ///
  /// In zh, this message translates to:
  /// **'自定义直链 (.nhvec / .nhvec.gz)'**
  String get settingsDanbooruVectorPackCustomUrlHint;

  /// No description provided for @settingsDanbooruVectorPackInstalledBadge.
  ///
  /// In zh, this message translates to:
  /// **'当前已安装'**
  String get settingsDanbooruVectorPackInstalledBadge;

  /// No description provided for @settingsSectionImageStorage.
  ///
  /// In zh, this message translates to:
  /// **'图片存储与导出'**
  String get settingsSectionImageStorage;

  /// No description provided for @cloudSyncSidebarLabel.
  ///
  /// In zh, this message translates to:
  /// **'云同步'**
  String get cloudSyncSidebarLabel;

  /// No description provided for @cloudSyncSidebarTooltip.
  ///
  /// In zh, this message translates to:
  /// **'全域云同步'**
  String get cloudSyncSidebarTooltip;

  /// No description provided for @cloudSyncQuickSyncNow.
  ///
  /// In zh, this message translates to:
  /// **'立即同步'**
  String get cloudSyncQuickSyncNow;

  /// No description provided for @cloudSyncOpenSettings.
  ///
  /// In zh, this message translates to:
  /// **'云同步设置'**
  String get cloudSyncOpenSettings;

  /// No description provided for @cloudSyncConnectionSection.
  ///
  /// In zh, this message translates to:
  /// **'Cloudflare Worker 连接'**
  String get cloudSyncConnectionSection;

  /// No description provided for @cloudSyncScopesSection.
  ///
  /// In zh, this message translates to:
  /// **'同步内容'**
  String get cloudSyncScopesSection;

  /// No description provided for @cloudSyncAutoAndQuotaSection.
  ///
  /// In zh, this message translates to:
  /// **'自动同步与免费额度保护'**
  String get cloudSyncAutoAndQuotaSection;

  /// No description provided for @cloudSyncMaintenanceSection.
  ///
  /// In zh, this message translates to:
  /// **'覆盖与存储维护'**
  String get cloudSyncMaintenanceSection;

  /// No description provided for @cloudSyncScopePromptLibrary.
  ///
  /// In zh, this message translates to:
  /// **'词组合预设库'**
  String get cloudSyncScopePromptLibrary;

  /// No description provided for @cloudSyncScopePromptInbox.
  ///
  /// In zh, this message translates to:
  /// **'词库待整理区'**
  String get cloudSyncScopePromptInbox;

  /// No description provided for @cloudSyncScopeAgentBundle.
  ///
  /// In zh, this message translates to:
  /// **'Agent 预设、自定义工具与技能包'**
  String get cloudSyncScopeAgentBundle;

  /// No description provided for @cloudSyncScopePreferences.
  ///
  /// In zh, this message translates to:
  /// **'通用偏好、默认参数与主题水印'**
  String get cloudSyncScopePreferences;

  /// No description provided for @cloudSyncScopeUsageLedger.
  ///
  /// In zh, this message translates to:
  /// **'用量账单'**
  String get cloudSyncScopeUsageLedger;

  /// No description provided for @cloudSyncScopeProviderProfiles.
  ///
  /// In zh, this message translates to:
  /// **'LLM 供应商、HTTP MCP 与语义搜索档案'**
  String get cloudSyncScopeProviderProfiles;

  /// No description provided for @cloudSyncScopeSessions.
  ///
  /// In zh, this message translates to:
  /// **'Agent 对话会话历史'**
  String get cloudSyncScopeSessions;

  /// No description provided for @cloudSyncScopeLibraryVectors.
  ///
  /// In zh, this message translates to:
  /// **'词库语义向量缓存'**
  String get cloudSyncScopeLibraryVectors;

  /// No description provided for @cloudSyncSecretsE2eeTitle.
  ///
  /// In zh, this message translates to:
  /// **'端到端加密同步 API 密钥'**
  String get cloudSyncSecretsE2eeTitle;

  /// No description provided for @cloudSyncSecretsE2eeSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'开启后使用本地口令加密同步密钥，口令不上传服务器'**
  String get cloudSyncSecretsE2eeSubtitle;

  /// No description provided for @cloudSyncE2eePassphraseTitle.
  ///
  /// In zh, this message translates to:
  /// **'端到端加密口令'**
  String get cloudSyncE2eePassphraseTitle;

  /// No description provided for @cloudSyncE2eePassphraseHint.
  ///
  /// In zh, this message translates to:
  /// **'输入用于本地加解密的口令'**
  String get cloudSyncE2eePassphraseHint;

  /// No description provided for @cloudSyncIncludeSessionImagesTitle.
  ///
  /// In zh, this message translates to:
  /// **'会话同步包含附带图片'**
  String get cloudSyncIncludeSessionImagesTitle;

  /// No description provided for @cloudSyncDailyBudgetTitle.
  ///
  /// In zh, this message translates to:
  /// **'每日自动同步请求上限'**
  String get cloudSyncDailyBudgetTitle;

  /// No description provided for @cloudSyncDailyBudgetUsage.
  ///
  /// In zh, this message translates to:
  /// **'今日请求 {used} / {budget}'**
  String cloudSyncDailyBudgetUsage(int used, int budget);

  /// No description provided for @cloudSyncRunGc.
  ///
  /// In zh, this message translates to:
  /// **'清理未引用文件'**
  String get cloudSyncRunGc;

  /// No description provided for @cloudSyncGcDone.
  ///
  /// In zh, this message translates to:
  /// **'已清理 {count} 个未引用云端文件'**
  String cloudSyncGcDone(int count);

  /// No description provided for @cloudSyncWorkerV2Ready.
  ///
  /// In zh, this message translates to:
  /// **'Worker v{version} · {entries} 词条 · {blobs} 文件 ({sizeMb} MB)'**
  String cloudSyncWorkerV2Ready(
    String version,
    int entries,
    int blobs,
    String sizeMb,
  );

  /// No description provided for @cloudSyncWorkerLegacyWarning.
  ///
  /// In zh, this message translates to:
  /// **'当前线上 Worker 仍为旧版 v1，请重新执行 npm run deploy 升级到 v2'**
  String get cloudSyncWorkerLegacyWarning;

  /// No description provided for @cloudSyncSummaryDone.
  ///
  /// In zh, this message translates to:
  /// **'同步完成：上传 {pushed} · 拉取 {pulled} · 本次 {requests} 次请求'**
  String cloudSyncSummaryDone(int pushed, int pulled, int requests);

  /// No description provided for @cloudSyncSummaryUpToDate.
  ///
  /// In zh, this message translates to:
  /// **'已是最新（本次 {requests} 次请求）'**
  String cloudSyncSummaryUpToDate(int requests);

  /// No description provided for @cloudSyncBudgetSkipped.
  ///
  /// In zh, this message translates to:
  /// **'今日自动同步请求已达上限 ({used}/{budget})'**
  String cloudSyncBudgetSkipped(int used, int budget);

  /// No description provided for @cloudSyncSelectAllScopes.
  ///
  /// In zh, this message translates to:
  /// **'全选'**
  String get cloudSyncSelectAllScopes;

  /// No description provided for @cloudSyncSelectDefaultScopes.
  ///
  /// In zh, this message translates to:
  /// **'推荐'**
  String get cloudSyncSelectDefaultScopes;

  /// No description provided for @cloudSyncDiffTitle.
  ///
  /// In zh, this message translates to:
  /// **'同步变更预览'**
  String get cloudSyncDiffTitle;

  /// No description provided for @cloudSyncDiffConfirmButton.
  ///
  /// In zh, this message translates to:
  /// **'确认同步'**
  String get cloudSyncDiffConfirmButton;

  /// No description provided for @cloudSyncDiffFilterAll.
  ///
  /// In zh, this message translates to:
  /// **'全部 ({count})'**
  String cloudSyncDiffFilterAll(int count);

  /// No description provided for @cloudSyncDiffFilterConflict.
  ///
  /// In zh, this message translates to:
  /// **'冲突 ({count})'**
  String cloudSyncDiffFilterConflict(int count);

  /// No description provided for @cloudSyncDiffFilterUpload.
  ///
  /// In zh, this message translates to:
  /// **'上传 ({count})'**
  String cloudSyncDiffFilterUpload(int count);

  /// No description provided for @cloudSyncDiffFilterDownload.
  ///
  /// In zh, this message translates to:
  /// **'下载 ({count})'**
  String cloudSyncDiffFilterDownload(int count);

  /// No description provided for @cloudSyncDiffFilterDelete.
  ///
  /// In zh, this message translates to:
  /// **'删除 ({count})'**
  String cloudSyncDiffFilterDelete(int count);

  /// No description provided for @cloudSyncDiffFilterSkipped.
  ///
  /// In zh, this message translates to:
  /// **'跳过 ({count})'**
  String cloudSyncDiffFilterSkipped(int count);

  /// No description provided for @cloudSyncDiffActionUpload.
  ///
  /// In zh, this message translates to:
  /// **'上传'**
  String get cloudSyncDiffActionUpload;

  /// No description provided for @cloudSyncDiffActionDeleteLocal.
  ///
  /// In zh, this message translates to:
  /// **'删本地'**
  String get cloudSyncDiffActionDeleteLocal;

  /// No description provided for @cloudSyncDiffActionDeleteRemote.
  ///
  /// In zh, this message translates to:
  /// **'删云端'**
  String get cloudSyncDiffActionDeleteRemote;

  /// No description provided for @cloudSyncDiffActionConflict.
  ///
  /// In zh, this message translates to:
  /// **'冲突'**
  String get cloudSyncDiffActionConflict;

  /// No description provided for @cloudSyncDiffKeepLocal.
  ///
  /// In zh, this message translates to:
  /// **'保留本地'**
  String get cloudSyncDiffKeepLocal;

  /// No description provided for @cloudSyncDiffKeepRemote.
  ///
  /// In zh, this message translates to:
  /// **'保留云端'**
  String get cloudSyncDiffKeepRemote;

  /// No description provided for @cloudSyncDiffApply.
  ///
  /// In zh, this message translates to:
  /// **'执行'**
  String get cloudSyncDiffApply;

  /// No description provided for @cloudSyncDiffSkip.
  ///
  /// In zh, this message translates to:
  /// **'跳过'**
  String get cloudSyncDiffSkip;

  /// No description provided for @cloudSyncDiffBulkKeepLocal.
  ///
  /// In zh, this message translates to:
  /// **'冲突全部保留本地'**
  String get cloudSyncDiffBulkKeepLocal;

  /// No description provided for @cloudSyncDiffBulkKeepRemote.
  ///
  /// In zh, this message translates to:
  /// **'冲突全部保留云端'**
  String get cloudSyncDiffBulkKeepRemote;

  /// No description provided for @cloudSyncDiffLocalSide.
  ///
  /// In zh, this message translates to:
  /// **'本地'**
  String get cloudSyncDiffLocalSide;

  /// No description provided for @cloudSyncDiffRemoteSide.
  ///
  /// In zh, this message translates to:
  /// **'云端'**
  String get cloudSyncDiffRemoteSide;

  /// No description provided for @cloudSyncDiffNoMatchingItems.
  ///
  /// In zh, this message translates to:
  /// **'当前筛选下无变更项'**
  String get cloudSyncDiffNoMatchingItems;

  /// No description provided for @cloudSyncHistoryButton.
  ///
  /// In zh, this message translates to:
  /// **'同步记录'**
  String get cloudSyncHistoryButton;

  /// No description provided for @cloudSyncHistoryEmpty.
  ///
  /// In zh, this message translates to:
  /// **'暂无同步记录'**
  String get cloudSyncHistoryEmpty;

  /// No description provided for @cloudSyncHistoryModeManual.
  ///
  /// In zh, this message translates to:
  /// **'手动'**
  String get cloudSyncHistoryModeManual;

  /// No description provided for @cloudSyncHistoryModeForcePush.
  ///
  /// In zh, this message translates to:
  /// **'覆盖云端'**
  String get cloudSyncHistoryModeForcePush;

  /// No description provided for @cloudSyncHistoryModeForcePull.
  ///
  /// In zh, this message translates to:
  /// **'覆盖本地'**
  String get cloudSyncHistoryModeForcePull;

  /// No description provided for @cloudSyncPendingConflictsBanner.
  ///
  /// In zh, this message translates to:
  /// **'自动同步检测到 {count} 处冲突，已暂停覆盖，请点击核对并选择保留版本'**
  String cloudSyncPendingConflictsBanner(int count);

  /// No description provided for @cloudSyncResolveConflictsButton.
  ///
  /// In zh, this message translates to:
  /// **'处理冲突'**
  String get cloudSyncResolveConflictsButton;

  /// No description provided for @cloudSyncQuickConfigureNow.
  ///
  /// In zh, this message translates to:
  /// **'前往配置'**
  String get cloudSyncQuickConfigureNow;

  /// No description provided for @cloudSyncScopesEnabledCount.
  ///
  /// In zh, this message translates to:
  /// **'已启用 {enabled} / {total}'**
  String cloudSyncScopesEnabledCount(int enabled, int total);

  /// No description provided for @cloudSyncAutoPausedBanner.
  ///
  /// In zh, this message translates to:
  /// **'自动同步连续失败已暂停，请手动同步或检查连接'**
  String get cloudSyncAutoPausedBanner;

  /// No description provided for @cloudSyncE2eePassphraseRequired.
  ///
  /// In zh, this message translates to:
  /// **'请填写加密口令以启用密钥同步'**
  String get cloudSyncE2eePassphraseRequired;

  /// No description provided for @cloudSyncDiffExpandAll.
  ///
  /// In zh, this message translates to:
  /// **'展开全部'**
  String get cloudSyncDiffExpandAll;

  /// No description provided for @cloudSyncDiffCollapseAll.
  ///
  /// In zh, this message translates to:
  /// **'收起全部'**
  String get cloudSyncDiffCollapseAll;

  /// No description provided for @cloudSyncDiffSearchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索变更项...'**
  String get cloudSyncDiffSearchHint;

  /// No description provided for @cloudSyncDiffWinningTag.
  ///
  /// In zh, this message translates to:
  /// **'将保留'**
  String get cloudSyncDiffWinningTag;

  /// No description provided for @cloudSyncDiffConfirmWithCount.
  ///
  /// In zh, this message translates to:
  /// **'确认同步 ({count})'**
  String cloudSyncDiffConfirmWithCount(int count);

  /// No description provided for @cloudSyncDiffSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'共 {total} 项变更'**
  String cloudSyncDiffSubtitle(int total);

  /// No description provided for @cloudSyncDiffSubtitleWithConflicts.
  ///
  /// In zh, this message translates to:
  /// **'共 {total} 项变更 · {conflicts} 处冲突'**
  String cloudSyncDiffSubtitleWithConflicts(int total, int conflicts);

  /// No description provided for @cloudSyncHistoryRequestsLabel.
  ///
  /// In zh, this message translates to:
  /// **'{count} 次请求'**
  String cloudSyncHistoryRequestsLabel(int count);

  /// No description provided for @cloudSyncErrorCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制错误信息'**
  String get cloudSyncErrorCopied;

  /// No description provided for @cloudSyncOverviewTab.
  ///
  /// In zh, this message translates to:
  /// **'概览'**
  String get cloudSyncOverviewTab;

  /// No description provided for @cloudSyncConfigTab.
  ///
  /// In zh, this message translates to:
  /// **'配置'**
  String get cloudSyncConfigTab;

  /// No description provided for @cloudSyncHistoryBackToList.
  ///
  /// In zh, this message translates to:
  /// **'返回记录'**
  String get cloudSyncHistoryBackToList;

  /// No description provided for @chatModelErrorTitle.
  ///
  /// In zh, this message translates to:
  /// **'模型调用失败'**
  String get chatModelErrorTitle;

  /// No description provided for @chatModelErrorDismissTooltip.
  ///
  /// In zh, this message translates to:
  /// **'关闭错误提示'**
  String get chatModelErrorDismissTooltip;

  /// No description provided for @chatModelErrorQuickRetry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get chatModelErrorQuickRetry;

  /// No description provided for @chatModelErrorRetryUntilSuccess.
  ///
  /// In zh, this message translates to:
  /// **'持续重试'**
  String get chatModelErrorRetryUntilSuccess;

  /// No description provided for @chatModelErrorRetryHistory.
  ///
  /// In zh, this message translates to:
  /// **'{count} 次重试'**
  String chatModelErrorRetryHistory(int count);

  /// No description provided for @chatToolToggleJsonTooltip.
  ///
  /// In zh, this message translates to:
  /// **'切换原始 JSON'**
  String get chatToolToggleJsonTooltip;

  /// No description provided for @settingsSectionMobileDock.
  ///
  /// In zh, this message translates to:
  /// **'移动端底部栏'**
  String get settingsSectionMobileDock;

  /// No description provided for @settingsMobileDockBehaviorTitle.
  ///
  /// In zh, this message translates to:
  /// **'创作入口方式'**
  String get settingsMobileDockBehaviorTitle;

  /// No description provided for @settingsMobileDockModeMerged.
  ///
  /// In zh, this message translates to:
  /// **'合并长按'**
  String get settingsMobileDockModeMerged;

  /// No description provided for @settingsMobileDockModeExpanded.
  ///
  /// In zh, this message translates to:
  /// **'平铺展开'**
  String get settingsMobileDockModeExpanded;

  /// No description provided for @settingsMobileDockVisibleTitle.
  ///
  /// In zh, this message translates to:
  /// **'已启用图标'**
  String get settingsMobileDockVisibleTitle;

  /// No description provided for @settingsMobileDockHiddenTitle.
  ///
  /// In zh, this message translates to:
  /// **'未启用图标'**
  String get settingsMobileDockHiddenTitle;

  /// No description provided for @settingsMobileDockEmptyHint.
  ///
  /// In zh, this message translates to:
  /// **'已隐藏全部快捷图标，仅保留右侧生成按钮'**
  String get settingsMobileDockEmptyHint;

  /// No description provided for @settingsMobileDockItemComposer.
  ///
  /// In zh, this message translates to:
  /// **'创作入口（提示词 / 参数 / 参考）'**
  String get settingsMobileDockItemComposer;

  /// No description provided for @settingsMobileDockItemConditionImage.
  ///
  /// In zh, this message translates to:
  /// **'有图时'**
  String get settingsMobileDockItemConditionImage;

  /// No description provided for @settingsMobileDockItemConditionUnsaved.
  ///
  /// In zh, this message translates to:
  /// **'未保存时'**
  String get settingsMobileDockItemConditionUnsaved;

  /// No description provided for @settingsMobileDockMoveUpTooltip.
  ///
  /// In zh, this message translates to:
  /// **'前移'**
  String get settingsMobileDockMoveUpTooltip;

  /// No description provided for @settingsMobileDockMoveDownTooltip.
  ///
  /// In zh, this message translates to:
  /// **'后移'**
  String get settingsMobileDockMoveDownTooltip;

  /// No description provided for @settingsMobileDockHideTooltip.
  ///
  /// In zh, this message translates to:
  /// **'隐藏图标'**
  String get settingsMobileDockHideTooltip;

  /// No description provided for @settingsMobileDockItemMore.
  ///
  /// In zh, this message translates to:
  /// **'更多'**
  String get settingsMobileDockItemMore;

  /// No description provided for @sessionMoreActions.
  ///
  /// In zh, this message translates to:
  /// **'更多操作'**
  String get sessionMoreActions;

  /// No description provided for @resizeDecreaseTooltip.
  ///
  /// In zh, this message translates to:
  /// **'减小尺寸'**
  String get resizeDecreaseTooltip;

  /// No description provided for @resizeResetTooltip.
  ///
  /// In zh, this message translates to:
  /// **'重置尺寸'**
  String get resizeResetTooltip;

  /// No description provided for @resizeIncreaseTooltip.
  ///
  /// In zh, this message translates to:
  /// **'增大尺寸'**
  String get resizeIncreaseTooltip;

  /// No description provided for @settingsKeyFieldShowTooltip.
  ///
  /// In zh, this message translates to:
  /// **'显示密钥'**
  String get settingsKeyFieldShowTooltip;

  /// No description provided for @settingsKeyFieldHideTooltip.
  ///
  /// In zh, this message translates to:
  /// **'隐藏密钥'**
  String get settingsKeyFieldHideTooltip;

  /// No description provided for @settingsGroupCreation.
  ///
  /// In zh, this message translates to:
  /// **'创作'**
  String get settingsGroupCreation;

  /// No description provided for @settingsGroupApp.
  ///
  /// In zh, this message translates to:
  /// **'应用'**
  String get settingsGroupApp;

  /// No description provided for @settingsTabDrawing.
  ///
  /// In zh, this message translates to:
  /// **'绘画'**
  String get settingsTabDrawing;

  /// No description provided for @settingsTabLibrarySearch.
  ///
  /// In zh, this message translates to:
  /// **'词库与检索'**
  String get settingsTabLibrarySearch;

  /// No description provided for @settingsTabAssistant.
  ///
  /// In zh, this message translates to:
  /// **'助手'**
  String get settingsTabAssistant;

  /// No description provided for @settingsTabAppearance.
  ///
  /// In zh, this message translates to:
  /// **'外观与界面'**
  String get settingsTabAppearance;

  /// No description provided for @drawingSegmentEngine.
  ///
  /// In zh, this message translates to:
  /// **'引擎与参数'**
  String get drawingSegmentEngine;

  /// No description provided for @drawingSegmentStorage.
  ///
  /// In zh, this message translates to:
  /// **'存储与导出'**
  String get drawingSegmentStorage;

  /// No description provided for @librarySegmentTagsAndSemantic.
  ///
  /// In zh, this message translates to:
  /// **'标签与语义'**
  String get librarySegmentTagsAndSemantic;

  /// No description provided for @librarySegmentOrganizer.
  ///
  /// In zh, this message translates to:
  /// **'词库整理'**
  String get librarySegmentOrganizer;

  /// No description provided for @assistantSegmentPresets.
  ///
  /// In zh, this message translates to:
  /// **'预设'**
  String get assistantSegmentPresets;

  /// No description provided for @assistantSegmentRuntime.
  ///
  /// In zh, this message translates to:
  /// **'运行与上下文'**
  String get assistantSegmentRuntime;

  /// No description provided for @chatToolNameGenerate.
  ///
  /// In zh, this message translates to:
  /// **'生成图片'**
  String get chatToolNameGenerate;

  /// No description provided for @chatToolNameUpscale.
  ///
  /// In zh, this message translates to:
  /// **'放大图片'**
  String get chatToolNameUpscale;

  /// No description provided for @chatToolNameInpaint.
  ///
  /// In zh, this message translates to:
  /// **'局部修复'**
  String get chatToolNameInpaint;

  /// No description provided for @chatToolNameGetInpaintGeometry.
  ///
  /// In zh, this message translates to:
  /// **'读取修复区域'**
  String get chatToolNameGetInpaintGeometry;

  /// No description provided for @chatToolNameAiEditImage.
  ///
  /// In zh, this message translates to:
  /// **'AI 编辑图片'**
  String get chatToolNameAiEditImage;

  /// No description provided for @chatToolNameSuggestTags.
  ///
  /// In zh, this message translates to:
  /// **'联想标签'**
  String get chatToolNameSuggestTags;

  /// No description provided for @chatToolNameAccountInfo.
  ///
  /// In zh, this message translates to:
  /// **'查询账号额度'**
  String get chatToolNameAccountInfo;

  /// No description provided for @chatToolNameGetStudioParameters.
  ///
  /// In zh, this message translates to:
  /// **'读取工作台参数'**
  String get chatToolNameGetStudioParameters;

  /// No description provided for @chatToolNameUpdateStudioParameters.
  ///
  /// In zh, this message translates to:
  /// **'修改工作台参数'**
  String get chatToolNameUpdateStudioParameters;

  /// No description provided for @chatToolNameRunPipeline.
  ///
  /// In zh, this message translates to:
  /// **'执行批处理流水线'**
  String get chatToolNameRunPipeline;

  /// No description provided for @chatToolNameViewCanvasImage.
  ///
  /// In zh, this message translates to:
  /// **'查看画布图片'**
  String get chatToolNameViewCanvasImage;

  /// No description provided for @chatToolNameViewAnnotations.
  ///
  /// In zh, this message translates to:
  /// **'查看画布批注'**
  String get chatToolNameViewAnnotations;

  /// No description provided for @chatToolNameAddAnnotation.
  ///
  /// In zh, this message translates to:
  /// **'添加画布批注'**
  String get chatToolNameAddAnnotation;

  /// No description provided for @chatToolNameUpdateAnnotation.
  ///
  /// In zh, this message translates to:
  /// **'更新画布批注'**
  String get chatToolNameUpdateAnnotation;

  /// No description provided for @chatToolNameRemoveAnnotation.
  ///
  /// In zh, this message translates to:
  /// **'删除画布批注'**
  String get chatToolNameRemoveAnnotation;

  /// No description provided for @chatToolNameClearAnnotations.
  ///
  /// In zh, this message translates to:
  /// **'清空画布批注'**
  String get chatToolNameClearAnnotations;

  /// No description provided for @chatToolNameManageAnnotations.
  ///
  /// In zh, this message translates to:
  /// **'管理画布批注'**
  String get chatToolNameManageAnnotations;

  /// No description provided for @chatToolNameListCharacterPrompts.
  ///
  /// In zh, this message translates to:
  /// **'读取角色提示词'**
  String get chatToolNameListCharacterPrompts;

  /// No description provided for @chatToolNameAddCharacterPrompt.
  ///
  /// In zh, this message translates to:
  /// **'添加角色提示词'**
  String get chatToolNameAddCharacterPrompt;

  /// No description provided for @chatToolNameUpdateCharacterPrompt.
  ///
  /// In zh, this message translates to:
  /// **'修改角色提示词'**
  String get chatToolNameUpdateCharacterPrompt;

  /// No description provided for @chatToolNameRemoveCharacterPrompt.
  ///
  /// In zh, this message translates to:
  /// **'删除角色提示词'**
  String get chatToolNameRemoveCharacterPrompt;

  /// No description provided for @chatToolNameManageCharacterPrompts.
  ///
  /// In zh, this message translates to:
  /// **'调整角色提示词'**
  String get chatToolNameManageCharacterPrompts;

  /// No description provided for @chatToolNameReferenceGuides.
  ///
  /// In zh, this message translates to:
  /// **'调整参考图引导'**
  String get chatToolNameReferenceGuides;

  /// No description provided for @chatToolNameDanbooruSearchTags.
  ///
  /// In zh, this message translates to:
  /// **'搜索标签词库'**
  String get chatToolNameDanbooruSearchTags;

  /// No description provided for @chatToolNameDanbooruRelatedTags.
  ///
  /// In zh, this message translates to:
  /// **'查询关联标签'**
  String get chatToolNameDanbooruRelatedTags;

  /// No description provided for @chatToolNameDanbooruRecommendArtists.
  ///
  /// In zh, this message translates to:
  /// **'推荐画师标签'**
  String get chatToolNameDanbooruRecommendArtists;

  /// No description provided for @chatToolNameDanbooruTags.
  ///
  /// In zh, this message translates to:
  /// **'检索标签词库'**
  String get chatToolNameDanbooruTags;

  /// No description provided for @chatToolNameSearchPromptLibrary.
  ///
  /// In zh, this message translates to:
  /// **'搜索本地词库'**
  String get chatToolNameSearchPromptLibrary;

  /// No description provided for @chatToolNameAddPromptLibraryEntry.
  ///
  /// In zh, this message translates to:
  /// **'新增词库条目'**
  String get chatToolNameAddPromptLibraryEntry;

  /// No description provided for @chatToolNameUpdatePromptLibraryEntry.
  ///
  /// In zh, this message translates to:
  /// **'更新词库条目'**
  String get chatToolNameUpdatePromptLibraryEntry;

  /// No description provided for @chatToolNameDeletePromptLibraryEntry.
  ///
  /// In zh, this message translates to:
  /// **'删除词库条目'**
  String get chatToolNameDeletePromptLibraryEntry;

  /// No description provided for @chatToolNameSetPromptLibraryPreview.
  ///
  /// In zh, this message translates to:
  /// **'设置词库预览图'**
  String get chatToolNameSetPromptLibraryPreview;

  /// No description provided for @chatToolNameGenerateLibraryPreview.
  ///
  /// In zh, this message translates to:
  /// **'生成词库预览图'**
  String get chatToolNameGenerateLibraryPreview;

  /// No description provided for @chatToolNamePromptLibrary.
  ///
  /// In zh, this message translates to:
  /// **'操作本地词库'**
  String get chatToolNamePromptLibrary;

  /// No description provided for @chatToolNameWebSearch.
  ///
  /// In zh, this message translates to:
  /// **'联网搜索'**
  String get chatToolNameWebSearch;

  /// No description provided for @chatToolNameWebExtract.
  ///
  /// In zh, this message translates to:
  /// **'提取网页内容'**
  String get chatToolNameWebExtract;

  /// No description provided for @chatToolNameWebResearch.
  ///
  /// In zh, this message translates to:
  /// **'联网调研'**
  String get chatToolNameWebResearch;

  /// No description provided for @chatToolNameGetSearchDomains.
  ///
  /// In zh, this message translates to:
  /// **'查看搜索来源'**
  String get chatToolNameGetSearchDomains;

  /// No description provided for @chatToolNameLoadSkill.
  ///
  /// In zh, this message translates to:
  /// **'加载技能'**
  String get chatToolNameLoadSkill;

  /// No description provided for @chatToolNameContextMemory.
  ///
  /// In zh, this message translates to:
  /// **'更新会话记忆'**
  String get chatToolNameContextMemory;

  /// No description provided for @chatToolNameDescribeTools.
  ///
  /// In zh, this message translates to:
  /// **'查看工具说明'**
  String get chatToolNameDescribeTools;

  /// No description provided for @chatToolNameAskUser.
  ///
  /// In zh, this message translates to:
  /// **'向用户确认'**
  String get chatToolNameAskUser;

  /// No description provided for @chatToolPipelineSteps.
  ///
  /// In zh, this message translates to:
  /// **'批处理操作（{count} 步）'**
  String chatToolPipelineSteps(int count);

  /// No description provided for @chatTimelineRunningStep.
  ///
  /// In zh, this message translates to:
  /// **'正在{title}...'**
  String chatTimelineRunningStep(String title);

  /// No description provided for @chatTimelineActionsWithErrors.
  ///
  /// In zh, this message translates to:
  /// **'已执行 {total} 项操作（{errorCount} 项异常）'**
  String chatTimelineActionsWithErrors(int total, int errorCount);

  /// No description provided for @chatTimelineCompletedSingle.
  ///
  /// In zh, this message translates to:
  /// **'已完成 · {title}'**
  String chatTimelineCompletedSingle(String title);

  /// No description provided for @chatTimelineCompletedMultiple.
  ///
  /// In zh, this message translates to:
  /// **'已执行 {total} 项操作 · {title}'**
  String chatTimelineCompletedMultiple(int total, String title);

  /// No description provided for @chatTimelineShowFullReasoning.
  ///
  /// In zh, this message translates to:
  /// **'展开全部思考'**
  String get chatTimelineShowFullReasoning;

  /// No description provided for @chatTimelineFooterRunning.
  ///
  /// In zh, this message translates to:
  /// **'正在执行...'**
  String get chatTimelineFooterRunning;

  /// No description provided for @chatTimelineFooterCompleted.
  ///
  /// In zh, this message translates to:
  /// **'完成'**
  String get chatTimelineFooterCompleted;

  /// No description provided for @chatTimelineFooterErrors.
  ///
  /// In zh, this message translates to:
  /// **'{count} 项异常'**
  String chatTimelineFooterErrors(int count);

  /// No description provided for @chatToolBatchVarsLabel.
  ///
  /// In zh, this message translates to:
  /// **'预设变量'**
  String get chatToolBatchVarsLabel;

  /// No description provided for @chatToolBatchStepSkipped.
  ///
  /// In zh, this message translates to:
  /// **'已跳过'**
  String get chatToolBatchStepSkipped;

  /// No description provided for @chatToolBatchStepFailed.
  ///
  /// In zh, this message translates to:
  /// **'失败'**
  String get chatToolBatchStepFailed;

  /// No description provided for @chatToolBatchStepDone.
  ///
  /// In zh, this message translates to:
  /// **'完成'**
  String get chatToolBatchStepDone;

  /// No description provided for @chatToolBatchMoreCount.
  ///
  /// In zh, this message translates to:
  /// **'{preview} 等 {count} 项'**
  String chatToolBatchMoreCount(String preview, int count);

  /// No description provided for @chatToolBatchItemCount.
  ///
  /// In zh, this message translates to:
  /// **'共 {count} 项'**
  String chatToolBatchItemCount(int count);

  /// No description provided for @chatToolExpandValue.
  ///
  /// In zh, this message translates to:
  /// **'展开'**
  String get chatToolExpandValue;

  /// No description provided for @chatToolCollapseValue.
  ///
  /// In zh, this message translates to:
  /// **'收起'**
  String get chatToolCollapseValue;

  /// No description provided for @organizerLogFallbackToolCall.
  ///
  /// In zh, this message translates to:
  /// **'调用工具'**
  String get organizerLogFallbackToolCall;

  /// No description provided for @organizerLogFallbackToolResult.
  ///
  /// In zh, this message translates to:
  /// **'工具结果'**
  String get organizerLogFallbackToolResult;

  /// No description provided for @organizerLogFallbackError.
  ///
  /// In zh, this message translates to:
  /// **'整理出错'**
  String get organizerLogFallbackError;

  /// No description provided for @organizerLogThinkingLive.
  ///
  /// In zh, this message translates to:
  /// **'正在思考'**
  String get organizerLogThinkingLive;

  /// No description provided for @organizerLogSummarizingLive.
  ///
  /// In zh, this message translates to:
  /// **'正在汇总'**
  String get organizerLogSummarizingLive;

  /// No description provided for @organizerLogReportTitle.
  ///
  /// In zh, this message translates to:
  /// **'整理汇报'**
  String get organizerLogReportTitle;

  /// No description provided for @organizerStatusStopRequested.
  ///
  /// In zh, this message translates to:
  /// **'已请求停止整理…'**
  String get organizerStatusStopRequested;

  /// No description provided for @organizerPreviewNoApiKey.
  ///
  /// In zh, this message translates to:
  /// **'未配置 NovelAI API Key，无法自动重新生成预览图。'**
  String get organizerPreviewNoApiKey;

  /// No description provided for @organizerPreviewOpusProtected.
  ///
  /// In zh, this message translates to:
  /// **'当前账号无法免点生成该预览图（预计消耗 {cost} Anlas，已开启免点保护），已跳过重新生成并保留原预览图。'**
  String organizerPreviewOpusProtected(int cost);

  /// No description provided for @organizerPreviewWorkbenchClosed.
  ///
  /// In zh, this message translates to:
  /// **'工作台已关闭，取消预览图保存。'**
  String get organizerPreviewWorkbenchClosed;

  /// No description provided for @organizerPreviewEmptyBytes.
  ///
  /// In zh, this message translates to:
  /// **'预览图生成结果为空。'**
  String get organizerPreviewEmptyBytes;

  /// No description provided for @organizerPreviewSaveFailed.
  ///
  /// In zh, this message translates to:
  /// **'预览图保存失败。'**
  String get organizerPreviewSaveFailed;

  /// No description provided for @organizerPreviewEntryNotFound.
  ///
  /// In zh, this message translates to:
  /// **'条目「{title}」已不存在。'**
  String organizerPreviewEntryNotFound(String title);

  /// No description provided for @organizerPreviewRegenerated.
  ///
  /// In zh, this message translates to:
  /// **'已为「{title}」({id}) 重新生成专属预览图 ({width}x{height})。'**
  String organizerPreviewRegenerated(
    String title,
    String id,
    int width,
    int height,
  );

  /// No description provided for @organizerPreviewFailed.
  ///
  /// In zh, this message translates to:
  /// **'重新生成预览图失败：{error}'**
  String organizerPreviewFailed(String error);

  /// No description provided for @organizerStatusMissingApiKey.
  ///
  /// In zh, this message translates to:
  /// **'整理未启动：模型未配置 API Key'**
  String get organizerStatusMissingApiKey;

  /// No description provided for @organizerLogTitleMissingConfig.
  ///
  /// In zh, this message translates to:
  /// **'配置缺失'**
  String get organizerLogTitleMissingConfig;

  /// No description provided for @organizerLogMissingApiKeyDetail.
  ///
  /// In zh, this message translates to:
  /// **'请先在设置中为「{modelLabel}」填写 API Key，或切换为已配置的模型。'**
  String organizerLogMissingApiKeyDetail(String modelLabel);

  /// No description provided for @organizerStatusOrganizingOne.
  ///
  /// In zh, this message translates to:
  /// **'正在后台整理条目 {itemId}…'**
  String organizerStatusOrganizingOne(String itemId);

  /// No description provided for @organizerStatusOrganizingAll.
  ///
  /// In zh, this message translates to:
  /// **'正在后台整理全部 {count} 项…'**
  String organizerStatusOrganizingAll(int count);

  /// No description provided for @organizerLogTitleStarted.
  ///
  /// In zh, this message translates to:
  /// **'后台整理已启动'**
  String get organizerLogTitleStarted;

  /// No description provided for @organizerLogModelSegment.
  ///
  /// In zh, this message translates to:
  /// **'模型: {modelLabel}{suffix}'**
  String organizerLogModelSegment(String modelLabel, String suffix);

  /// No description provided for @organizerLogFollowingMainSuffix.
  ///
  /// In zh, this message translates to:
  /// **' (跟随主模型)'**
  String get organizerLogFollowingMainSuffix;

  /// No description provided for @organizerLogThinkingSegment.
  ///
  /// In zh, this message translates to:
  /// **'思考: {effort}'**
  String organizerLogThinkingSegment(String effort);

  /// No description provided for @organizerLogVisionSegment.
  ///
  /// In zh, this message translates to:
  /// **'视觉: {mode}'**
  String organizerLogVisionSegment(String mode);

  /// No description provided for @organizerLogVisionSupported.
  ///
  /// In zh, this message translates to:
  /// **'支持'**
  String get organizerLogVisionSupported;

  /// No description provided for @organizerLogVisionTextOnly.
  ///
  /// In zh, this message translates to:
  /// **'纯文本'**
  String get organizerLogVisionTextOnly;

  /// No description provided for @organizerLogAutoRerunSegment.
  ///
  /// In zh, this message translates to:
  /// **'自动重新生成预览图: {state}'**
  String organizerLogAutoRerunSegment(String state);

  /// No description provided for @organizerLogEnabled.
  ///
  /// In zh, this message translates to:
  /// **'开启'**
  String get organizerLogEnabled;

  /// No description provided for @organizerLogPresetSegment.
  ///
  /// In zh, this message translates to:
  /// **'附加预设: {name} (+内置规则)'**
  String organizerLogPresetSegment(String name);

  /// No description provided for @organizerLogRulesBuiltInOnly.
  ///
  /// In zh, this message translates to:
  /// **'规则: 仅内置规则'**
  String get organizerLogRulesBuiltInOnly;

  /// No description provided for @organizerLogCustomInstructionsAttached.
  ///
  /// In zh, this message translates to:
  /// **'已附自定义指令'**
  String get organizerLogCustomInstructionsAttached;

  /// No description provided for @organizerLogAllowedCategoriesSegment.
  ///
  /// In zh, this message translates to:
  /// **'允许分类: {categories}'**
  String organizerLogAllowedCategoriesSegment(String categories);

  /// No description provided for @organizerStatusCallingTool.
  ///
  /// In zh, this message translates to:
  /// **'调用工具: {toolName}'**
  String organizerStatusCallingTool(String toolName);

  /// No description provided for @organizerLogVisualImageAttached.
  ///
  /// In zh, this message translates to:
  /// **'[已附视觉图片]'**
  String get organizerLogVisualImageAttached;

  /// No description provided for @organizerLogToolResultError.
  ///
  /// In zh, this message translates to:
  /// **'工具返回错误'**
  String get organizerLogToolResultError;

  /// No description provided for @organizerLogToolResultDone.
  ///
  /// In zh, this message translates to:
  /// **'工具执行完成'**
  String get organizerLogToolResultDone;

  /// No description provided for @organizerLogRetryTitle.
  ///
  /// In zh, this message translates to:
  /// **'自动重试 ({attempt}/{maxAttempts})'**
  String organizerLogRetryTitle(int attempt, int maxAttempts);

  /// No description provided for @organizerLogRuntimeErrorTitle.
  ///
  /// In zh, this message translates to:
  /// **'运行异常'**
  String get organizerLogRuntimeErrorTitle;

  /// No description provided for @organizerLogStartFailedTitle.
  ///
  /// In zh, this message translates to:
  /// **'启动失败'**
  String get organizerLogStartFailedTitle;

  /// No description provided for @organizerStatusStopped.
  ///
  /// In zh, this message translates to:
  /// **'已停止整理'**
  String get organizerStatusStopped;

  /// No description provided for @organizerStatusEndedWithError.
  ///
  /// In zh, this message translates to:
  /// **'整理异常结束'**
  String get organizerStatusEndedWithError;

  /// No description provided for @organizerStatusCompleted.
  ///
  /// In zh, this message translates to:
  /// **'后台整理已完成'**
  String get organizerStatusCompleted;

  /// No description provided for @organizerLogFinishSummary.
  ///
  /// In zh, this message translates to:
  /// **'剩余待整理 {remainingInbox} 项 · 词库共 {totalEntries} 条。'**
  String organizerLogFinishSummary(int remainingInbox, int totalEntries);

  /// No description provided for @chatProviderUseLastModel.
  ///
  /// In zh, this message translates to:
  /// **'启用 · {model}'**
  String chatProviderUseLastModel(String model);

  /// No description provided for @resolutionModePad.
  ///
  /// In zh, this message translates to:
  /// **'手写板'**
  String get resolutionModePad;

  /// No description provided for @resolutionModeRatioMp.
  ///
  /// In zh, this message translates to:
  /// **'比例像素'**
  String get resolutionModeRatioMp;

  /// No description provided for @resolutionFavoriteAddTooltip.
  ///
  /// In zh, this message translates to:
  /// **'收藏当前分辨率'**
  String get resolutionFavoriteAddTooltip;

  /// No description provided for @resolutionFavoriteRemoveTooltip.
  ///
  /// In zh, this message translates to:
  /// **'取消收藏'**
  String get resolutionFavoriteRemoveTooltip;

  /// No description provided for @resolutionCustomRatioHint.
  ///
  /// In zh, this message translates to:
  /// **'比例'**
  String get resolutionCustomRatioHint;

  /// No description provided for @resolutionTotalPixelsLabel.
  ///
  /// In zh, this message translates to:
  /// **'总像素'**
  String get resolutionTotalPixelsLabel;

  /// No description provided for @resolutionRenameLabel.
  ///
  /// In zh, this message translates to:
  /// **'设置备注名'**
  String get resolutionRenameLabel;

  /// No description provided for @resolutionRenameHint.
  ///
  /// In zh, this message translates to:
  /// **'如：手机壁纸、横版封面'**
  String get resolutionRenameHint;

  /// No description provided for @resolutionRemoveRecent.
  ///
  /// In zh, this message translates to:
  /// **'移除记录'**
  String get resolutionRemoveRecent;

  /// No description provided for @resolutionFavoriteToggle.
  ///
  /// In zh, this message translates to:
  /// **'收藏分辨率'**
  String get resolutionFavoriteToggle;

  /// No description provided for @resolutionFavoritesSection.
  ///
  /// In zh, this message translates to:
  /// **'收藏'**
  String get resolutionFavoritesSection;

  /// No description provided for @resolutionRecentsSection.
  ///
  /// In zh, this message translates to:
  /// **'近期'**
  String get resolutionRecentsSection;

  /// No description provided for @resolutionFavoritedToast.
  ///
  /// In zh, this message translates to:
  /// **'已收藏 {size}'**
  String resolutionFavoritedToast(String size);

  /// No description provided for @resolutionUnfavoritedToast.
  ///
  /// In zh, this message translates to:
  /// **'已取消收藏 {size}'**
  String resolutionUnfavoritedToast(String size);

  /// No description provided for @resolutionSetLabelAction.
  ///
  /// In zh, this message translates to:
  /// **'设备注'**
  String get resolutionSetLabelAction;

  /// No description provided for @commonUndo.
  ///
  /// In zh, this message translates to:
  /// **'撤回'**
  String get commonUndo;

  /// No description provided for @undoDeletedSession.
  ///
  /// In zh, this message translates to:
  /// **'已删除会话「{title}」'**
  String undoDeletedSession(String title);

  /// No description provided for @undoDeletedNote.
  ///
  /// In zh, this message translates to:
  /// **'已删除便利贴'**
  String get undoDeletedNote;

  /// No description provided for @undoDeletedAnnotation.
  ///
  /// In zh, this message translates to:
  /// **'已删除批注'**
  String get undoDeletedAnnotation;

  /// No description provided for @undoDeletedCharacter.
  ///
  /// In zh, this message translates to:
  /// **'已移除角色「{name}」'**
  String undoDeletedCharacter(String name);

  /// No description provided for @settingsModelsProviderSection.
  ///
  /// In zh, this message translates to:
  /// **'供应商与模型库'**
  String get settingsModelsProviderSection;

  /// No description provided for @settingsModelsProviderSettings.
  ///
  /// In zh, this message translates to:
  /// **'供应商设置'**
  String get settingsModelsProviderSettings;

  /// No description provided for @settingsModelsProviderCountSummary.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个供应商 · {active}'**
  String settingsModelsProviderCountSummary(int count, String active);

  /// No description provided for @settingsModelsDefaultSection.
  ///
  /// In zh, this message translates to:
  /// **'默认模型'**
  String get settingsModelsDefaultSection;

  /// No description provided for @settingsDefaultChatModelTitle.
  ///
  /// In zh, this message translates to:
  /// **'默认对话模型'**
  String get settingsDefaultChatModelTitle;

  /// No description provided for @settingsCompactionModelTitle.
  ///
  /// In zh, this message translates to:
  /// **'上下文压缩模型'**
  String get settingsCompactionModelTitle;

  /// No description provided for @settingsInboxOrganizerModelTitle.
  ///
  /// In zh, this message translates to:
  /// **'词库后台整理模型'**
  String get settingsInboxOrganizerModelTitle;

  /// No description provided for @settingsFollowActiveModel.
  ///
  /// In zh, this message translates to:
  /// **'跟随当前对话模型'**
  String get settingsFollowActiveModel;

  /// No description provided for @settingsSwitchProviderTitle.
  ///
  /// In zh, this message translates to:
  /// **'切换供应商'**
  String get settingsSwitchProviderTitle;

  /// No description provided for @settingsSearchProviderHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索供应商'**
  String get settingsSearchProviderHint;

  /// No description provided for @settingsSwitchPresetTitle.
  ///
  /// In zh, this message translates to:
  /// **'切换预设'**
  String get settingsSwitchPresetTitle;

  /// No description provided for @settingsSearchPresetHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索预设'**
  String get settingsSearchPresetHint;

  /// No description provided for @settingsProviderModelCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个模型'**
  String settingsProviderModelCount(int count);

  /// No description provided for @settingsProviderAdvancedOptions.
  ///
  /// In zh, this message translates to:
  /// **'高级选项'**
  String get settingsProviderAdvancedOptions;

  /// No description provided for @charPromptPositionedCount.
  ///
  /// In zh, this message translates to:
  /// **'已定位 {count} 位角色'**
  String charPromptPositionedCount(int count);

  /// No description provided for @resolutionFavoritedShort.
  ///
  /// In zh, this message translates to:
  /// **'已收藏'**
  String get resolutionFavoritedShort;

  /// No description provided for @resolutionFavoriteShort.
  ///
  /// In zh, this message translates to:
  /// **'收藏'**
  String get resolutionFavoriteShort;

  /// No description provided for @settingsSectionDisplay.
  ///
  /// In zh, this message translates to:
  /// **'显示与语言'**
  String get settingsSectionDisplay;

  /// No description provided for @settingsSectionColorsAndBackground.
  ///
  /// In zh, this message translates to:
  /// **'配色与背景'**
  String get settingsSectionColorsAndBackground;

  /// No description provided for @settingsSectionAppearanceOverview.
  ///
  /// In zh, this message translates to:
  /// **'外观与显示'**
  String get settingsSectionAppearanceOverview;

  /// No description provided for @settingsSectionDockPreview.
  ///
  /// In zh, this message translates to:
  /// **'行为与预览'**
  String get settingsSectionDockPreview;

  /// No description provided for @settingsSectionDockItems.
  ///
  /// In zh, this message translates to:
  /// **'图标排序'**
  String get settingsSectionDockItems;

  /// No description provided for @settingsSectionTagDictionary.
  ///
  /// In zh, this message translates to:
  /// **'标签词库'**
  String get settingsSectionTagDictionary;

  /// No description provided for @settingsSectionLocalVectorIndex.
  ///
  /// In zh, this message translates to:
  /// **'本地向量索引'**
  String get settingsSectionLocalVectorIndex;

  /// No description provided for @settingsSectionSemanticRerank.
  ///
  /// In zh, this message translates to:
  /// **'语义重排'**
  String get settingsSectionSemanticRerank;

  /// No description provided for @settingsSectionRemoteTagSource.
  ///
  /// In zh, this message translates to:
  /// **'远程标签源'**
  String get settingsSectionRemoteTagSource;

  /// No description provided for @settingsSectionInboxModel.
  ///
  /// In zh, this message translates to:
  /// **'整理模型'**
  String get settingsSectionInboxModel;

  /// No description provided for @settingsSectionInboxPresetAndTrigger.
  ///
  /// In zh, this message translates to:
  /// **'预设与触发'**
  String get settingsSectionInboxPresetAndTrigger;

  /// No description provided for @settingsSectionInboxCategories.
  ///
  /// In zh, this message translates to:
  /// **'启用分类'**
  String get settingsSectionInboxCategories;

  /// No description provided for @settingsSectionInboxInstructions.
  ///
  /// In zh, this message translates to:
  /// **'自定义指令'**
  String get settingsSectionInboxInstructions;

  /// No description provided for @settingsSectionContextCompaction.
  ///
  /// In zh, this message translates to:
  /// **'上下文压缩'**
  String get settingsSectionContextCompaction;

  /// No description provided for @settingsSectionHistoryImages.
  ///
  /// In zh, this message translates to:
  /// **'历史图片保留'**
  String get settingsSectionHistoryImages;

  /// No description provided for @cloudSyncScopeGroupContent.
  ///
  /// In zh, this message translates to:
  /// **'创作与内容'**
  String get cloudSyncScopeGroupContent;

  /// No description provided for @cloudSyncScopeGroupConfig.
  ///
  /// In zh, this message translates to:
  /// **'配置与账号'**
  String get cloudSyncScopeGroupConfig;

  /// No description provided for @settingsSectionProviderBasic.
  ///
  /// In zh, this message translates to:
  /// **'基本信息与认证'**
  String get settingsSectionProviderBasic;

  /// No description provided for @settingsSectionProviderEndpoint.
  ///
  /// In zh, this message translates to:
  /// **'接口与协议'**
  String get settingsSectionProviderEndpoint;

  /// No description provided for @settingsTabAbout.
  ///
  /// In zh, this message translates to:
  /// **'关于'**
  String get settingsTabAbout;

  /// No description provided for @aboutSectionAppInfo.
  ///
  /// In zh, this message translates to:
  /// **'应用信息'**
  String get aboutSectionAppInfo;

  /// No description provided for @aboutSectionEnvironment.
  ///
  /// In zh, this message translates to:
  /// **'运行环境'**
  String get aboutSectionEnvironment;

  /// No description provided for @aboutSectionLegal.
  ///
  /// In zh, this message translates to:
  /// **'许可与诊断'**
  String get aboutSectionLegal;

  /// No description provided for @aboutVersionLabel.
  ///
  /// In zh, this message translates to:
  /// **'版本'**
  String get aboutVersionLabel;

  /// No description provided for @aboutAuthorLabel.
  ///
  /// In zh, this message translates to:
  /// **'作者'**
  String get aboutAuthorLabel;

  /// No description provided for @aboutCopyrightLabel.
  ///
  /// In zh, this message translates to:
  /// **'版权'**
  String get aboutCopyrightLabel;

  /// No description provided for @aboutPlatformLabel.
  ///
  /// In zh, this message translates to:
  /// **'平台'**
  String get aboutPlatformLabel;

  /// No description provided for @aboutBuildModeLabel.
  ///
  /// In zh, this message translates to:
  /// **'构建模式'**
  String get aboutBuildModeLabel;

  /// No description provided for @aboutFrameworkLabel.
  ///
  /// In zh, this message translates to:
  /// **'界面框架'**
  String get aboutFrameworkLabel;

  /// No description provided for @aboutCopyDiagnostics.
  ///
  /// In zh, this message translates to:
  /// **'复制诊断信息'**
  String get aboutCopyDiagnostics;

  /// No description provided for @aboutDiagnosticsCopied.
  ///
  /// In zh, this message translates to:
  /// **'诊断信息已复制'**
  String get aboutDiagnosticsCopied;

  /// No description provided for @aboutOpenLicenses.
  ///
  /// In zh, this message translates to:
  /// **'开源许可'**
  String get aboutOpenLicenses;

  /// No description provided for @aboutDeveloperTapRemaining.
  ///
  /// In zh, this message translates to:
  /// **'再点击 {count} 次进入开发者画板'**
  String aboutDeveloperTapRemaining(int count);

  /// No description provided for @aboutDeveloperUnlocked.
  ///
  /// In zh, this message translates to:
  /// **'开发者画板已解锁'**
  String get aboutDeveloperUnlocked;

  /// No description provided for @aboutDeveloperBoardTitle.
  ///
  /// In zh, this message translates to:
  /// **'开发者画板'**
  String get aboutDeveloperBoardTitle;

  /// No description provided for @aboutDeveloperBoardOpen.
  ///
  /// In zh, this message translates to:
  /// **'打开画板'**
  String get aboutDeveloperBoardOpen;

  /// No description provided for @aboutDesignTokenInspectorTitle.
  ///
  /// In zh, this message translates to:
  /// **'设计令牌检查器'**
  String get aboutDesignTokenInspectorTitle;

  /// No description provided for @aboutDesignTokenInspectorOpen.
  ///
  /// In zh, this message translates to:
  /// **'检查'**
  String get aboutDesignTokenInspectorOpen;

  /// No description provided for @aboutRuntimeDebugSectionTitle.
  ///
  /// In zh, this message translates to:
  /// **'运行时调试'**
  String get aboutRuntimeDebugSectionTitle;

  /// No description provided for @aboutRuntimePerfOverlay.
  ///
  /// In zh, this message translates to:
  /// **'性能监控叠层'**
  String get aboutRuntimePerfOverlay;

  /// No description provided for @aboutRuntimeViewportHud.
  ///
  /// In zh, this message translates to:
  /// **'视口与渲染 HUD'**
  String get aboutRuntimeViewportHud;

  /// No description provided for @aboutRuntimeRepaintRainbow.
  ///
  /// In zh, this message translates to:
  /// **'重绘彩虹 (Debug)'**
  String get aboutRuntimeRepaintRainbow;

  /// No description provided for @aboutRuntimePaintSize.
  ///
  /// In zh, this message translates to:
  /// **'布局边界 (Debug)'**
  String get aboutRuntimePaintSize;

  /// No description provided for @aboutRuntimeReduceMotionOverride.
  ///
  /// In zh, this message translates to:
  /// **'减弱动效临时覆盖'**
  String get aboutRuntimeReduceMotionOverride;

  /// No description provided for @aboutRuntimeShadowScaleOverride.
  ///
  /// In zh, this message translates to:
  /// **'阴影强度临时覆盖'**
  String get aboutRuntimeShadowScaleOverride;

  /// No description provided for @aboutRuntimeSurfaceBordersOverride.
  ///
  /// In zh, this message translates to:
  /// **'界面描边临时覆盖'**
  String get aboutRuntimeSurfaceBordersOverride;

  /// No description provided for @aboutRuntimeGlassEffectOverride.
  ///
  /// In zh, this message translates to:
  /// **'玻璃效果临时覆盖'**
  String get aboutRuntimeGlassEffectOverride;

  /// No description provided for @aboutRuntimeUiZoomPresets.
  ///
  /// In zh, this message translates to:
  /// **'界面缩放快捷档'**
  String get aboutRuntimeUiZoomPresets;

  /// No description provided for @aboutRuntimeResetAll.
  ///
  /// In zh, this message translates to:
  /// **'重置全部调试覆盖'**
  String get aboutRuntimeResetAll;

  /// No description provided for @aboutDebugOn.
  ///
  /// In zh, this message translates to:
  /// **'开启'**
  String get aboutDebugOn;

  /// No description provided for @hudNarrow.
  ///
  /// In zh, this message translates to:
  /// **'窄屏'**
  String get hudNarrow;

  /// No description provided for @hudWide.
  ///
  /// In zh, this message translates to:
  /// **'宽屏'**
  String get hudWide;

  /// No description provided for @hudAuto.
  ///
  /// In zh, this message translates to:
  /// **'自动'**
  String get hudAuto;

  /// No description provided for @hudTitle.
  ///
  /// In zh, this message translates to:
  /// **'视口 HUD'**
  String get hudTitle;

  /// No description provided for @hudLogical.
  ///
  /// In zh, this message translates to:
  /// **'逻辑尺寸'**
  String get hudLogical;

  /// No description provided for @hudPhysical.
  ///
  /// In zh, this message translates to:
  /// **'物理尺寸'**
  String get hudPhysical;

  /// No description provided for @hudTier.
  ///
  /// In zh, this message translates to:
  /// **'布局'**
  String get hudTier;

  /// No description provided for @hudFps.
  ///
  /// In zh, this message translates to:
  /// **'帧率限制 / 屏幕'**
  String get hudFps;

  /// No description provided for @hudImages.
  ///
  /// In zh, this message translates to:
  /// **'图片缓存'**
  String get hudImages;

  /// No description provided for @hudClearImages.
  ///
  /// In zh, this message translates to:
  /// **'清空图片缓存'**
  String get hudClearImages;

  /// No description provided for @aboutRuntimeFollowApp.
  ///
  /// In zh, this message translates to:
  /// **'跟随应用'**
  String get aboutRuntimeFollowApp;

  /// No description provided for @aboutTokenCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制 {value}'**
  String aboutTokenCopied(String value);

  /// No description provided for @aboutOpenDiagnosticViewer.
  ///
  /// In zh, this message translates to:
  /// **'诊断日志与存储目录'**
  String get aboutOpenDiagnosticViewer;

  /// No description provided for @aboutDiagnosticsCopyFailed.
  ///
  /// In zh, this message translates to:
  /// **'复制诊断信息失败'**
  String get aboutDiagnosticsCopyFailed;

  /// No description provided for @diagnosticsViewerTitle.
  ///
  /// In zh, this message translates to:
  /// **'脱敏诊断日志与存储检查'**
  String get diagnosticsViewerTitle;

  /// No description provided for @diagnosticsFilterAll.
  ///
  /// In zh, this message translates to:
  /// **'全部'**
  String get diagnosticsFilterAll;

  /// No description provided for @diagnosticsFilterError.
  ///
  /// In zh, this message translates to:
  /// **'错误'**
  String get diagnosticsFilterError;

  /// No description provided for @diagnosticsFilterInfo.
  ///
  /// In zh, this message translates to:
  /// **'信息'**
  String get diagnosticsFilterInfo;

  /// No description provided for @diagnosticsSearchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索模块或日志内容…'**
  String get diagnosticsSearchHint;

  /// No description provided for @diagnosticsClearLogs.
  ///
  /// In zh, this message translates to:
  /// **'清空日志'**
  String get diagnosticsClearLogs;

  /// No description provided for @diagnosticsExportTxt.
  ///
  /// In zh, this message translates to:
  /// **'导出 .txt'**
  String get diagnosticsExportTxt;

  /// No description provided for @diagnosticsExportJson.
  ///
  /// In zh, this message translates to:
  /// **'导出 .json'**
  String get diagnosticsExportJson;

  /// No description provided for @diagnosticsExported.
  ///
  /// In zh, this message translates to:
  /// **'诊断文件已导出'**
  String get diagnosticsExported;

  /// No description provided for @diagnosticsExportFailed.
  ///
  /// In zh, this message translates to:
  /// **'导出诊断文件失败'**
  String get diagnosticsExportFailed;

  /// No description provided for @diagnosticsStorageSection.
  ///
  /// In zh, this message translates to:
  /// **'存储目录与安全存储'**
  String get diagnosticsStorageSection;

  /// No description provided for @diagnosticsSecretStoreHealth.
  ///
  /// In zh, this message translates to:
  /// **'安全存储状态'**
  String get diagnosticsSecretStoreHealth;

  /// No description provided for @diagnosticsSecretStoreHealthy.
  ///
  /// In zh, this message translates to:
  /// **'正常'**
  String get diagnosticsSecretStoreHealthy;

  /// No description provided for @diagnosticsSecretStoreWarning.
  ///
  /// In zh, this message translates to:
  /// **'告警'**
  String get diagnosticsSecretStoreWarning;

  /// No description provided for @diagnosticsLogsEmpty.
  ///
  /// In zh, this message translates to:
  /// **'暂无脱敏诊断日志'**
  String get diagnosticsLogsEmpty;

  /// No description provided for @devBoardPointerTool.
  ///
  /// In zh, this message translates to:
  /// **'交互'**
  String get devBoardPointerTool;

  /// No description provided for @devBoardPanTool.
  ///
  /// In zh, this message translates to:
  /// **'漫游'**
  String get devBoardPanTool;

  /// No description provided for @devBoardResetView.
  ///
  /// In zh, this message translates to:
  /// **'居中视角'**
  String get devBoardResetView;

  /// No description provided for @devBoardResetLayout.
  ///
  /// In zh, this message translates to:
  /// **'重置布局'**
  String get devBoardResetLayout;

  /// No description provided for @devBoardTriggerAll.
  ///
  /// In zh, this message translates to:
  /// **'触发全部动画'**
  String get devBoardTriggerAll;

  /// No description provided for @devBoardExit.
  ///
  /// In zh, this message translates to:
  /// **'退出画板'**
  String get devBoardExit;

  /// No description provided for @devBoardZoomOut.
  ///
  /// In zh, this message translates to:
  /// **'缩小'**
  String get devBoardZoomOut;

  /// No description provided for @devBoardZoomIn.
  ///
  /// In zh, this message translates to:
  /// **'放大'**
  String get devBoardZoomIn;

  /// No description provided for @devBoardReduceMotionPreview.
  ///
  /// In zh, this message translates to:
  /// **'减弱动效'**
  String get devBoardReduceMotionPreview;

  /// No description provided for @devBoardActionReplay.
  ///
  /// In zh, this message translates to:
  /// **'重播'**
  String get devBoardActionReplay;

  /// No description provided for @devBoardActionTrigger.
  ///
  /// In zh, this message translates to:
  /// **'触发'**
  String get devBoardActionTrigger;

  /// No description provided for @devBoardActionToggle.
  ///
  /// In zh, this message translates to:
  /// **'切换'**
  String get devBoardActionToggle;

  /// No description provided for @devBoardActionPushBanner.
  ///
  /// In zh, this message translates to:
  /// **'推入横幅'**
  String get devBoardActionPushBanner;

  /// No description provided for @devBoardActionClearBanners.
  ///
  /// In zh, this message translates to:
  /// **'清空'**
  String get devBoardActionClearBanners;

  /// No description provided for @licensesSearchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索依赖包…'**
  String get licensesSearchHint;

  /// No description provided for @licensesPackageCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个依赖包'**
  String licensesPackageCount(int count);

  /// No description provided for @licensesEntryCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 份许可'**
  String licensesEntryCount(int count);

  /// No description provided for @licensesEmptySearch.
  ///
  /// In zh, this message translates to:
  /// **'未找到匹配的依赖包'**
  String get licensesEmptySearch;

  /// No description provided for @licensesEmptyList.
  ///
  /// In zh, this message translates to:
  /// **'暂无开源许可记录'**
  String get licensesEmptyList;

  /// No description provided for @licensesLoadError.
  ///
  /// In zh, this message translates to:
  /// **'加载开源许可失败'**
  String get licensesLoadError;

  /// No description provided for @licensesRetry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get licensesRetry;

  /// No description provided for @licensesClearSearch.
  ///
  /// In zh, this message translates to:
  /// **'清空搜索'**
  String get licensesClearSearch;

  /// No description provided for @licensesCopyAll.
  ///
  /// In zh, this message translates to:
  /// **'复制许可'**
  String get licensesCopyAll;

  /// No description provided for @licensesCopied.
  ///
  /// In zh, this message translates to:
  /// **'许可文本已复制'**
  String get licensesCopied;

  /// No description provided for @libraryEditStyleParamsTitle.
  ///
  /// In zh, this message translates to:
  /// **'模型参数与预设'**
  String get libraryEditStyleParamsTitle;

  /// No description provided for @libraryEditFillStyleParamsFromWorkbench.
  ///
  /// In zh, this message translates to:
  /// **'从工作台读取'**
  String get libraryEditFillStyleParamsFromWorkbench;

  /// No description provided for @libraryEditStyleParamsFollowWorkbench.
  ///
  /// In zh, this message translates to:
  /// **'跟随工作台'**
  String get libraryEditStyleParamsFollowWorkbench;

  /// No description provided for @libraryCardStyleParamsBadge.
  ///
  /// In zh, this message translates to:
  /// **'参数 ×{count}'**
  String libraryCardStyleParamsBadge(int count);

  /// No description provided for @libraryMenuApplyStyleParamsOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅应用模型参数与预设'**
  String get libraryMenuApplyStyleParamsOnly;

  /// No description provided for @librarySelectiveApplyStyleParamsSection.
  ///
  /// In zh, this message translates to:
  /// **'模型参数与预设'**
  String get librarySelectiveApplyStyleParamsSection;

  /// No description provided for @chatToolNameWorkspaceFiles.
  ///
  /// In zh, this message translates to:
  /// **'工作区文件'**
  String get chatToolNameWorkspaceFiles;

  /// No description provided for @chatToolNameWorkspaceExec.
  ///
  /// In zh, this message translates to:
  /// **'工作区终端'**
  String get chatToolNameWorkspaceExec;

  /// No description provided for @chatToolNameWorkspaceMediaBridge.
  ///
  /// In zh, this message translates to:
  /// **'工作区画布桥接'**
  String get chatToolNameWorkspaceMediaBridge;

  /// No description provided for @chatToolNameSendChatImage.
  ///
  /// In zh, this message translates to:
  /// **'发送图片到聊天区'**
  String get chatToolNameSendChatImage;

  /// No description provided for @vmWorkspaceExecTitle.
  ///
  /// In zh, this message translates to:
  /// **'终端命令审批'**
  String get vmWorkspaceExecTitle;

  /// No description provided for @vmWorkspaceExecQuestion.
  ///
  /// In zh, this message translates to:
  /// **'助手请求在工作区（{workingDir}）执行以下命令：\n{command}'**
  String vmWorkspaceExecQuestion(String workingDir, String command);

  /// No description provided for @vmWorkspaceExecHighRiskHint.
  ///
  /// In zh, this message translates to:
  /// **'\n风险提示：{reason}'**
  String vmWorkspaceExecHighRiskHint(String reason);

  /// No description provided for @vmWorkspaceExecAllowOnce.
  ///
  /// In zh, this message translates to:
  /// **'允许本次'**
  String get vmWorkspaceExecAllowOnce;

  /// No description provided for @vmWorkspaceExecAllowRemember.
  ///
  /// In zh, this message translates to:
  /// **'允许并记住（{signature}）'**
  String vmWorkspaceExecAllowRemember(String signature);

  /// No description provided for @vmWorkspaceExecDeny.
  ///
  /// In zh, this message translates to:
  /// **'拒绝执行'**
  String get vmWorkspaceExecDeny;

  /// No description provided for @settingsSectionWorkspace.
  ///
  /// In zh, this message translates to:
  /// **'编程工作区'**
  String get settingsSectionWorkspace;

  /// No description provided for @settingsWorkspaceGroupDirectory.
  ///
  /// In zh, this message translates to:
  /// **'工作区目录'**
  String get settingsWorkspaceGroupDirectory;

  /// No description provided for @settingsWorkspaceDirTitle.
  ///
  /// In zh, this message translates to:
  /// **'工作区文件夹'**
  String get settingsWorkspaceDirTitle;

  /// No description provided for @settingsWorkspaceDirHint.
  ///
  /// In zh, this message translates to:
  /// **'留空使用默认工作区目录'**
  String get settingsWorkspaceDirHint;

  /// No description provided for @settingsWorkspaceDirResetDefault.
  ///
  /// In zh, this message translates to:
  /// **'恢复默认'**
  String get settingsWorkspaceDirResetDefault;

  /// No description provided for @settingsWorkspaceOpenFolder.
  ///
  /// In zh, this message translates to:
  /// **'打开文件夹'**
  String get settingsWorkspaceOpenFolder;

  /// No description provided for @settingsWorkspaceGroupProjects.
  ///
  /// In zh, this message translates to:
  /// **'项目隔离与清理'**
  String get settingsWorkspaceGroupProjects;

  /// No description provided for @settingsWorkspaceRefresh.
  ///
  /// In zh, this message translates to:
  /// **'刷新'**
  String get settingsWorkspaceRefresh;

  /// No description provided for @settingsWorkspaceNewProject.
  ///
  /// In zh, this message translates to:
  /// **'新建项目'**
  String get settingsWorkspaceNewProject;

  /// No description provided for @settingsWorkspaceNewProjectHint.
  ///
  /// In zh, this message translates to:
  /// **'如 cyberpunk-bg、gif-lab'**
  String get settingsWorkspaceNewProjectHint;

  /// No description provided for @settingsWorkspaceProjectNameInvalid.
  ///
  /// In zh, this message translates to:
  /// **'名称不合法（仅支持常规文件夹名且不超过 48 字）'**
  String get settingsWorkspaceProjectNameInvalid;

  /// No description provided for @settingsWorkspaceProjectActiveBadge.
  ///
  /// In zh, this message translates to:
  /// **'当前'**
  String get settingsWorkspaceProjectActiveBadge;

  /// No description provided for @settingsWorkspacePartialStats.
  ///
  /// In zh, this message translates to:
  /// **'部分统计'**
  String get settingsWorkspacePartialStats;

  /// No description provided for @settingsWorkspaceBrowserPartial.
  ///
  /// In zh, this message translates to:
  /// **'扫描未完成，文件列表或大小可能不完整。'**
  String get settingsWorkspaceBrowserPartial;

  /// No description provided for @settingsWorkspaceProjectStats.
  ///
  /// In zh, this message translates to:
  /// **'{files} 个文件 · {size}'**
  String settingsWorkspaceProjectStats(int files, String size);

  /// No description provided for @settingsWorkspaceProjectStatsWithTemp.
  ///
  /// In zh, this message translates to:
  /// **'{files} 个文件 · {size}（临时文件 {tempSize}）'**
  String settingsWorkspaceProjectStatsWithTemp(
    int files,
    String size,
    String tempSize,
  );

  /// No description provided for @settingsWorkspaceProjectSwitch.
  ///
  /// In zh, this message translates to:
  /// **'切换'**
  String get settingsWorkspaceProjectSwitch;

  /// No description provided for @settingsWorkspaceProjectBrowse.
  ///
  /// In zh, this message translates to:
  /// **'文件'**
  String get settingsWorkspaceProjectBrowse;

  /// No description provided for @settingsWorkspaceProjectCleanTemp.
  ///
  /// In zh, this message translates to:
  /// **'清临时'**
  String get settingsWorkspaceProjectCleanTemp;

  /// No description provided for @settingsWorkspaceProjectClear.
  ///
  /// In zh, this message translates to:
  /// **'清空'**
  String get settingsWorkspaceProjectClear;

  /// No description provided for @settingsWorkspaceProjectDelete.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get settingsWorkspaceProjectDelete;

  /// No description provided for @settingsWorkspaceClearConfirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'清空项目「{name}」？'**
  String settingsWorkspaceClearConfirmTitle(String name);

  /// No description provided for @settingsWorkspaceClearConfirmMessage.
  ///
  /// In zh, this message translates to:
  /// **'将永久删除该项目目录下的全部文件与子文件夹，操作不可撤销。'**
  String get settingsWorkspaceClearConfirmMessage;

  /// No description provided for @settingsWorkspaceDeleteConfirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除项目「{name}」？'**
  String settingsWorkspaceDeleteConfirmTitle(String name);

  /// No description provided for @settingsWorkspaceDeleteConfirmMessage.
  ///
  /// In zh, this message translates to:
  /// **'将永久删除整个项目目录及其中的全部文件，操作不可撤销。'**
  String get settingsWorkspaceDeleteConfirmMessage;

  /// No description provided for @settingsWorkspaceCleanedToast.
  ///
  /// In zh, this message translates to:
  /// **'已清理 {count} 项，释放 {size}'**
  String settingsWorkspaceCleanedToast(int count, String size);

  /// No description provided for @settingsWorkspaceCleanedNothingToast.
  ///
  /// In zh, this message translates to:
  /// **'没有发现可清理的临时文件'**
  String get settingsWorkspaceCleanedNothingToast;

  /// No description provided for @settingsWorkspaceBrowserTitle.
  ///
  /// In zh, this message translates to:
  /// **'项目文件 · {name}'**
  String settingsWorkspaceBrowserTitle(String name);

  /// No description provided for @settingsWorkspaceBrowserEmpty.
  ///
  /// In zh, this message translates to:
  /// **'当前目录为空'**
  String get settingsWorkspaceBrowserEmpty;

  /// No description provided for @settingsWorkspaceBrowserUp.
  ///
  /// In zh, this message translates to:
  /// **'返回上级'**
  String get settingsWorkspaceBrowserUp;

  /// No description provided for @settingsWorkspaceBrowserDeleteFileTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除「{name}」？'**
  String settingsWorkspaceBrowserDeleteFileTitle(String name);

  /// No description provided for @settingsWorkspaceBrowserDeleteFileMessage.
  ///
  /// In zh, this message translates to:
  /// **'删除后不可恢复。'**
  String get settingsWorkspaceBrowserDeleteFileMessage;

  /// No description provided for @settingsWorkspaceGroupSecurity.
  ///
  /// In zh, this message translates to:
  /// **'命令审批'**
  String get settingsWorkspaceGroupSecurity;

  /// No description provided for @settingsWorkspaceApprovalModeTitle.
  ///
  /// In zh, this message translates to:
  /// **'命令审批策略'**
  String get settingsWorkspaceApprovalModeTitle;

  /// No description provided for @settingsWorkspaceApprovalAskAlways.
  ///
  /// In zh, this message translates to:
  /// **'每次都询问'**
  String get settingsWorkspaceApprovalAskAlways;

  /// No description provided for @settingsWorkspaceApprovalAllowApproved.
  ///
  /// In zh, this message translates to:
  /// **'允许过的不再询问'**
  String get settingsWorkspaceApprovalAllowApproved;

  /// No description provided for @settingsWorkspaceApprovalAllowAll.
  ///
  /// In zh, this message translates to:
  /// **'始终允许'**
  String get settingsWorkspaceApprovalAllowAll;

  /// No description provided for @settingsWorkspaceApprovedCountTitle.
  ///
  /// In zh, this message translates to:
  /// **'已记住命令（{count}）'**
  String settingsWorkspaceApprovedCountTitle(int count);

  /// No description provided for @settingsWorkspaceClearApproved.
  ///
  /// In zh, this message translates to:
  /// **'清空'**
  String get settingsWorkspaceClearApproved;

  /// No description provided for @settingsWorkspaceAndroidDistroTitle.
  ///
  /// In zh, this message translates to:
  /// **'安卓 Linux 发行版'**
  String get settingsWorkspaceAndroidDistroTitle;

  /// No description provided for @settingsWorkspaceDistroUbuntu.
  ///
  /// In zh, this message translates to:
  /// **'Ubuntu Base 24.04（推荐）'**
  String get settingsWorkspaceDistroUbuntu;

  /// No description provided for @settingsWorkspaceDistroAlpine.
  ///
  /// In zh, this message translates to:
  /// **'Alpine Linux 3.21（轻量）'**
  String get settingsWorkspaceDistroAlpine;

  /// No description provided for @settingsWorkspaceAndroidStatusTitle.
  ///
  /// In zh, this message translates to:
  /// **'微型 Linux 环境'**
  String get settingsWorkspaceAndroidStatusTitle;

  /// No description provided for @settingsWorkspaceAndroidRuntimeTitle.
  ///
  /// In zh, this message translates to:
  /// **'运行状态'**
  String get settingsWorkspaceAndroidRuntimeTitle;

  /// No description provided for @settingsWorkspaceStatusReady.
  ///
  /// In zh, this message translates to:
  /// **'已就绪（{size}）'**
  String settingsWorkspaceStatusReady(String size);

  /// No description provided for @settingsWorkspaceStatusNotInstalled.
  ///
  /// In zh, this message translates to:
  /// **'未初始化'**
  String get settingsWorkspaceStatusNotInstalled;

  /// No description provided for @settingsWorkspaceStatusUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'当前设备不支持'**
  String get settingsWorkspaceStatusUnsupported;

  /// No description provided for @settingsWorkspaceInitAction.
  ///
  /// In zh, this message translates to:
  /// **'初始化'**
  String get settingsWorkspaceInitAction;

  /// No description provided for @settingsWorkspaceResetAction.
  ///
  /// In zh, this message translates to:
  /// **'重置'**
  String get settingsWorkspaceResetAction;

  /// No description provided for @settingsWorkspaceWorking.
  ///
  /// In zh, this message translates to:
  /// **'处理中...'**
  String get settingsWorkspaceWorking;

  /// No description provided for @settingsWorkspaceProjectsEmpty.
  ///
  /// In zh, this message translates to:
  /// **'暂无项目'**
  String get settingsWorkspaceProjectsEmpty;

  /// No description provided for @settingsWorkspaceRetry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get settingsWorkspaceRetry;

  /// No description provided for @settingsWorkspaceResetConfirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'重置工作区运行环境？'**
  String get settingsWorkspaceResetConfirmTitle;

  /// No description provided for @settingsWorkspaceResetConfirmMessage.
  ///
  /// In zh, this message translates to:
  /// **'将移除已安装的 Linux 运行环境并需要重新初始化，已有项目文件不会受影响。'**
  String get settingsWorkspaceResetConfirmMessage;

  /// No description provided for @settingsWorkspaceBrowserLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载目录失败'**
  String get settingsWorkspaceBrowserLoadFailed;

  /// No description provided for @chatSlashCommandTitle.
  ///
  /// In zh, this message translates to:
  /// **'快捷指令'**
  String get chatSlashCommandTitle;

  /// No description provided for @chatModelPickerNoResults.
  ///
  /// In zh, this message translates to:
  /// **'未找到匹配项'**
  String get chatModelPickerNoResults;

  /// No description provided for @tokenInspectorColorGroupSurface.
  ///
  /// In zh, this message translates to:
  /// **'表面'**
  String get tokenInspectorColorGroupSurface;

  /// No description provided for @tokenInspectorColorGroupBorder.
  ///
  /// In zh, this message translates to:
  /// **'边框'**
  String get tokenInspectorColorGroupBorder;

  /// No description provided for @tokenInspectorColorGroupText.
  ///
  /// In zh, this message translates to:
  /// **'文本'**
  String get tokenInspectorColorGroupText;

  /// No description provided for @tokenInspectorColorGroupAccent.
  ///
  /// In zh, this message translates to:
  /// **'强调色'**
  String get tokenInspectorColorGroupAccent;

  /// No description provided for @tokenInspectorColorGroupStatus.
  ///
  /// In zh, this message translates to:
  /// **'状态色'**
  String get tokenInspectorColorGroupStatus;

  /// No description provided for @tokenInspectorColorGroupDanbooruTags.
  ///
  /// In zh, this message translates to:
  /// **'Danbooru 标签'**
  String get tokenInspectorColorGroupDanbooruTags;

  /// No description provided for @tokenInspectorSectionWcag.
  ///
  /// In zh, this message translates to:
  /// **'WCAG 2.1 对比度检查'**
  String get tokenInspectorSectionWcag;

  /// No description provided for @tokenInspectorSectionShadowScale.
  ///
  /// In zh, this message translates to:
  /// **'阴影层级与界面描边'**
  String get tokenInspectorSectionShadowScale;

  /// No description provided for @tokenInspectorSectionTypography.
  ///
  /// In zh, this message translates to:
  /// **'字体与等宽排版'**
  String get tokenInspectorSectionTypography;

  /// No description provided for @tokenInspectorSectionSpacing.
  ///
  /// In zh, this message translates to:
  /// **'AppSpacing（{count} 级间距）'**
  String tokenInspectorSectionSpacing(int count);

  /// No description provided for @tokenInspectorSectionRadius.
  ///
  /// In zh, this message translates to:
  /// **'AppRadius（{count} 级圆角）'**
  String tokenInspectorSectionRadius(int count);

  /// No description provided for @tokenInspectorSectionOpacity.
  ///
  /// In zh, this message translates to:
  /// **'AppOpacity（{count} 级不透明度）'**
  String tokenInspectorSectionOpacity(int count);

  /// No description provided for @tokenInspectorShadowFlat.
  ///
  /// In zh, this message translates to:
  /// **'扁平 (0.0)'**
  String get tokenInspectorShadowFlat;

  /// No description provided for @tokenInspectorShadowDialogUnscaled.
  ///
  /// In zh, this message translates to:
  /// **'shadowDialog（固定不缩放）'**
  String get tokenInspectorShadowDialogUnscaled;

  /// No description provided for @aboutLogsStorageDirDocuments.
  ///
  /// In zh, this message translates to:
  /// **'应用数据'**
  String get aboutLogsStorageDirDocuments;

  /// No description provided for @aboutLogsStorageDirSupport.
  ///
  /// In zh, this message translates to:
  /// **'应用支持'**
  String get aboutLogsStorageDirSupport;

  /// No description provided for @aboutLogsStorageDirImageOutput.
  ///
  /// In zh, this message translates to:
  /// **'出图目录'**
  String get aboutLogsStorageDirImageOutput;

  /// No description provided for @aboutLogsStorageDirSessionLogs.
  ///
  /// In zh, this message translates to:
  /// **'会话日志'**
  String get aboutLogsStorageDirSessionLogs;

  /// No description provided for @aboutLogsRefreshStorage.
  ///
  /// In zh, this message translates to:
  /// **'刷新存储信息'**
  String get aboutLogsRefreshStorage;

  /// No description provided for @aboutLogsFilteredEmpty.
  ///
  /// In zh, this message translates to:
  /// **'没有符合当前筛选条件的日志'**
  String get aboutLogsFilteredEmpty;

  /// No description provided for @aboutLogsResetFilters.
  ///
  /// In zh, this message translates to:
  /// **'重置筛选'**
  String get aboutLogsResetFilters;

  /// No description provided for @aboutLicensesCopyFailed.
  ///
  /// In zh, this message translates to:
  /// **'复制许可证正文失败'**
  String get aboutLicensesCopyFailed;

  /// No description provided for @aboutLogsStorageDirCodingWorkspace.
  ///
  /// In zh, this message translates to:
  /// **'编程工作区'**
  String get aboutLogsStorageDirCodingWorkspace;

  /// No description provided for @aboutLogsStorageDirAndroidProotRootfs.
  ///
  /// In zh, this message translates to:
  /// **'Android PRoot 根目录'**
  String get aboutLogsStorageDirAndroidProotRootfs;

  /// No description provided for @diagnosticsStorageLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'存储快照加载失败'**
  String get diagnosticsStorageLoadFailed;

  /// No description provided for @hudCycleCorner.
  ///
  /// In zh, this message translates to:
  /// **'切换角落'**
  String get hudCycleCorner;

  /// No description provided for @hudCollapse.
  ///
  /// In zh, this message translates to:
  /// **'折叠 HUD'**
  String get hudCollapse;

  /// No description provided for @hudExpand.
  ///
  /// In zh, this message translates to:
  /// **'展开 HUD'**
  String get hudExpand;

  /// No description provided for @aboutRuntimeThemeModeOverride.
  ///
  /// In zh, this message translates to:
  /// **'主题模式覆写'**
  String get aboutRuntimeThemeModeOverride;

  /// No description provided for @aboutRuntimeLocaleOverride.
  ///
  /// In zh, this message translates to:
  /// **'语言覆写'**
  String get aboutRuntimeLocaleOverride;

  /// No description provided for @aboutRuntimeTextScaleOverride.
  ///
  /// In zh, this message translates to:
  /// **'字体缩放覆写'**
  String get aboutRuntimeTextScaleOverride;

  /// No description provided for @tokenInspectorTabAll.
  ///
  /// In zh, this message translates to:
  /// **'全部'**
  String get tokenInspectorTabAll;

  /// No description provided for @tokenInspectorTabColors.
  ///
  /// In zh, this message translates to:
  /// **'色彩'**
  String get tokenInspectorTabColors;

  /// No description provided for @tokenInspectorTabShadowsGlass.
  ///
  /// In zh, this message translates to:
  /// **'阴影与毛玻璃'**
  String get tokenInspectorTabShadowsGlass;

  /// No description provided for @tokenInspectorTabTypographyScales.
  ///
  /// In zh, this message translates to:
  /// **'排版与标尺'**
  String get tokenInspectorTabTypographyScales;

  /// No description provided for @tokenInspectorTabMotion.
  ///
  /// In zh, this message translates to:
  /// **'动效'**
  String get tokenInspectorTabMotion;

  /// No description provided for @tokenInspectorSectionGlass.
  ///
  /// In zh, this message translates to:
  /// **'AppGlass 毛玻璃、描边与阴影'**
  String get tokenInspectorSectionGlass;

  /// No description provided for @tokenInspectorSectionMotionDurations.
  ///
  /// In zh, this message translates to:
  /// **'AppMotionDurations ({count})'**
  String tokenInspectorSectionMotionDurations(int count);

  /// No description provided for @tokenInspectorSectionMotionCurves.
  ///
  /// In zh, this message translates to:
  /// **'AppMotionCurves ({count})'**
  String tokenInspectorSectionMotionCurves(int count);

  /// No description provided for @tokenInspectorSectionMotionGeometry.
  ///
  /// In zh, this message translates to:
  /// **'AppMotion 位移、缩放、倾角与模糊'**
  String get tokenInspectorSectionMotionGeometry;

  /// No description provided for @tokenInspectorCurveOvershootTag.
  ///
  /// In zh, this message translates to:
  /// **'过冲 · 仅限几何'**
  String get tokenInspectorCurveOvershootTag;

  /// No description provided for @chatMediaPlayVideo.
  ///
  /// In zh, this message translates to:
  /// **'播放视频'**
  String get chatMediaPlayVideo;

  /// No description provided for @chatMediaOpenExternal.
  ///
  /// In zh, this message translates to:
  /// **'外部应用打开'**
  String get chatMediaOpenExternal;

  /// No description provided for @chatMediaDownload.
  ///
  /// In zh, this message translates to:
  /// **'下载保存'**
  String get chatMediaDownload;

  /// No description provided for @chatMediaSavedToast.
  ///
  /// In zh, this message translates to:
  /// **'已保存至 {path}'**
  String chatMediaSavedToast(String path);

  /// No description provided for @chatMediaSaveFailedToast.
  ///
  /// In zh, this message translates to:
  /// **'保存失败'**
  String get chatMediaSaveFailedToast;

  /// No description provided for @chatMediaOpenFailedToast.
  ///
  /// In zh, this message translates to:
  /// **'无法打开该文件'**
  String get chatMediaOpenFailedToast;

  /// No description provided for @lightboxDownloadTooltip.
  ///
  /// In zh, this message translates to:
  /// **'保存图片'**
  String get lightboxDownloadTooltip;

  /// No description provided for @settingsWorkspaceBrowserExport.
  ///
  /// In zh, this message translates to:
  /// **'导出文件'**
  String get settingsWorkspaceBrowserExport;

  /// No description provided for @settingsWorkspaceBrowserOpen.
  ///
  /// In zh, this message translates to:
  /// **'打开查看'**
  String get settingsWorkspaceBrowserOpen;

  /// No description provided for @settingsWorkspaceBrowserExportedToast.
  ///
  /// In zh, this message translates to:
  /// **'已导出至 {path}'**
  String settingsWorkspaceBrowserExportedToast(String path);

  /// No description provided for @chatModelSearchAllProviders.
  ///
  /// In zh, this message translates to:
  /// **'在全部供应商中搜索 ({count})'**
  String chatModelSearchAllProviders(int count);

  /// No description provided for @cloudSyncWorkerManageButton.
  ///
  /// In zh, this message translates to:
  /// **'管理 / 部署 Worker'**
  String get cloudSyncWorkerManageButton;

  /// No description provided for @cloudSyncWorkerDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'Cloudflare Worker 管理与部署'**
  String get cloudSyncWorkerDialogTitle;

  /// No description provided for @cloudSyncWorkerModeUpgrade.
  ///
  /// In zh, this message translates to:
  /// **'升级已有 Worker'**
  String get cloudSyncWorkerModeUpgrade;

  /// No description provided for @cloudSyncWorkerModeBootstrap.
  ///
  /// In zh, this message translates to:
  /// **'首次一键部署'**
  String get cloudSyncWorkerModeBootstrap;

  /// No description provided for @cloudSyncWorkerVersionUpToDate.
  ///
  /// In zh, this message translates to:
  /// **'Worker v{version} · 最新'**
  String cloudSyncWorkerVersionUpToDate(String version);

  /// No description provided for @cloudSyncWorkerVersionUpdateAvailable.
  ///
  /// In zh, this message translates to:
  /// **'Worker 可更新'**
  String get cloudSyncWorkerVersionUpdateAvailable;

  /// No description provided for @cloudSyncWorkerVersionRemoteNewer.
  ///
  /// In zh, this message translates to:
  /// **'线上版本较新'**
  String get cloudSyncWorkerVersionRemoteNewer;

  /// No description provided for @cloudSyncWorkerVersionUnknown.
  ///
  /// In zh, this message translates to:
  /// **'未检查版本'**
  String get cloudSyncWorkerVersionUnknown;

  /// No description provided for @cloudSyncWorkerRemoteVersionLabel.
  ///
  /// In zh, this message translates to:
  /// **'线上版本'**
  String get cloudSyncWorkerRemoteVersionLabel;

  /// No description provided for @cloudSyncWorkerBundledVersionLabel.
  ///
  /// In zh, this message translates to:
  /// **'客户端配套'**
  String get cloudSyncWorkerBundledVersionLabel;

  /// No description provided for @cloudSyncWorkerCheckVersionButton.
  ///
  /// In zh, this message translates to:
  /// **'检查版本'**
  String get cloudSyncWorkerCheckVersionButton;

  /// No description provided for @cloudSyncWorkerUpdateBanner.
  ///
  /// In zh, this message translates to:
  /// **'检测到线上 Worker ({remote}) 落后于客户端配套版本 ({bundled})，可一键在线升级。'**
  String cloudSyncWorkerUpdateBanner(String remote, String bundled);

  /// No description provided for @cloudSyncWorkerRemoteNewerBanner.
  ///
  /// In zh, this message translates to:
  /// **'线上 Worker ({remote}) 高于当前客户端配套版本 ({bundled})，建议先升级客户端。'**
  String cloudSyncWorkerRemoteNewerBanner(String remote, String bundled);

  /// No description provided for @cloudSyncWorkerUpgradeAction.
  ///
  /// In zh, this message translates to:
  /// **'更新 Worker'**
  String get cloudSyncWorkerUpgradeAction;

  /// No description provided for @cloudSyncWorkerApiTokenLabel.
  ///
  /// In zh, this message translates to:
  /// **'Cloudflare API Token'**
  String get cloudSyncWorkerApiTokenLabel;

  /// No description provided for @cloudSyncWorkerApiTokenHint.
  ///
  /// In zh, this message translates to:
  /// **'粘贴 Cloudflare API Token'**
  String get cloudSyncWorkerApiTokenHint;

  /// No description provided for @cloudSyncWorkerTokenPermissionUpgrade.
  ///
  /// In zh, this message translates to:
  /// **'需要权限：Workers Scripts: Edit（自动拉取账号需 Account Settings: Read）'**
  String get cloudSyncWorkerTokenPermissionUpgrade;

  /// No description provided for @cloudSyncWorkerTokenPermissionBootstrap.
  ///
  /// In zh, this message translates to:
  /// **'需要权限：Workers Scripts: Edit + D1: Edit（自动拉取账号需 Account Settings: Read）'**
  String get cloudSyncWorkerTokenPermissionBootstrap;

  /// No description provided for @cloudSyncWorkerLoadAccountsButton.
  ///
  /// In zh, this message translates to:
  /// **'加载账号'**
  String get cloudSyncWorkerLoadAccountsButton;

  /// No description provided for @cloudSyncWorkerSaveTokenLocally.
  ///
  /// In zh, this message translates to:
  /// **'仅在本机安全保存 API Token'**
  String get cloudSyncWorkerSaveTokenLocally;

  /// No description provided for @cloudSyncWorkerClearTokenButton.
  ///
  /// In zh, this message translates to:
  /// **'清除已存 Token'**
  String get cloudSyncWorkerClearTokenButton;

  /// No description provided for @cloudSyncWorkerAccountIdLabel.
  ///
  /// In zh, this message translates to:
  /// **'Cloudflare Account ID'**
  String get cloudSyncWorkerAccountIdLabel;

  /// No description provided for @cloudSyncWorkerAccountIdHint.
  ///
  /// In zh, this message translates to:
  /// **'选择或粘贴 Account ID'**
  String get cloudSyncWorkerAccountIdHint;

  /// No description provided for @cloudSyncWorkerInspectAccountButton.
  ///
  /// In zh, this message translates to:
  /// **'加载资源'**
  String get cloudSyncWorkerInspectAccountButton;

  /// No description provided for @cloudSyncWorkerScriptNameLabel.
  ///
  /// In zh, this message translates to:
  /// **'Worker 名称'**
  String get cloudSyncWorkerScriptNameLabel;

  /// No description provided for @cloudSyncWorkerScriptNameHint.
  ///
  /// In zh, this message translates to:
  /// **'例如 novelai-prompt-library-sync'**
  String get cloudSyncWorkerScriptNameHint;

  /// No description provided for @cloudSyncWorkerSubdomainLabel.
  ///
  /// In zh, this message translates to:
  /// **'workers.dev 子域名'**
  String get cloudSyncWorkerSubdomainLabel;

  /// No description provided for @cloudSyncWorkerSubdomainHint.
  ///
  /// In zh, this message translates to:
  /// **'首次使用请填写期望子域前缀'**
  String get cloudSyncWorkerSubdomainHint;

  /// No description provided for @cloudSyncWorkerSubdomainReady.
  ///
  /// In zh, this message translates to:
  /// **'已激活：{subdomain}.workers.dev'**
  String cloudSyncWorkerSubdomainReady(String subdomain);

  /// No description provided for @cloudSyncWorkerDatabaseModeLabel.
  ///
  /// In zh, this message translates to:
  /// **'D1 数据库'**
  String get cloudSyncWorkerDatabaseModeLabel;

  /// No description provided for @cloudSyncWorkerDatabaseModeCreate.
  ///
  /// In zh, this message translates to:
  /// **'新建 D1 数据库'**
  String get cloudSyncWorkerDatabaseModeCreate;

  /// No description provided for @cloudSyncWorkerDatabaseModeReuse.
  ///
  /// In zh, this message translates to:
  /// **'复用已有 D1'**
  String get cloudSyncWorkerDatabaseModeReuse;

  /// No description provided for @cloudSyncWorkerDatabaseNameLabel.
  ///
  /// In zh, this message translates to:
  /// **'D1 数据库名称'**
  String get cloudSyncWorkerDatabaseNameLabel;

  /// No description provided for @cloudSyncWorkerDatabaseSelectLabel.
  ///
  /// In zh, this message translates to:
  /// **'选择已有 D1 数据库'**
  String get cloudSyncWorkerDatabaseSelectLabel;

  /// No description provided for @cloudSyncWorkerSyncTokenLabel.
  ///
  /// In zh, this message translates to:
  /// **'同步访问密钥 (SYNC_TOKEN)'**
  String get cloudSyncWorkerSyncTokenLabel;

  /// No description provided for @cloudSyncWorkerGenerateTokenButton.
  ///
  /// In zh, this message translates to:
  /// **'随机生成'**
  String get cloudSyncWorkerGenerateTokenButton;

  /// No description provided for @cloudSyncWorkerUpgradeStartButton.
  ///
  /// In zh, this message translates to:
  /// **'开始升级'**
  String get cloudSyncWorkerUpgradeStartButton;

  /// No description provided for @cloudSyncWorkerBootstrapStartButton.
  ///
  /// In zh, this message translates to:
  /// **'一键部署并填入配置'**
  String get cloudSyncWorkerBootstrapStartButton;

  /// No description provided for @cloudSyncWorkerUpgradeSuccess.
  ///
  /// In zh, this message translates to:
  /// **'Worker 已升级至 v{version}'**
  String cloudSyncWorkerUpgradeSuccess(String version);

  /// No description provided for @cloudSyncWorkerBootstrapSuccess.
  ///
  /// In zh, this message translates to:
  /// **'部署完成，服务地址与同步密钥已自动填入'**
  String get cloudSyncWorkerBootstrapSuccess;

  /// No description provided for @cloudSyncWorkerStageLoadingAccounts.
  ///
  /// In zh, this message translates to:
  /// **'正在读取 Cloudflare 账号…'**
  String get cloudSyncWorkerStageLoadingAccounts;

  /// No description provided for @cloudSyncWorkerStageInspectingWorker.
  ///
  /// In zh, this message translates to:
  /// **'正在校验目标 Worker 绑定…'**
  String get cloudSyncWorkerStageInspectingWorker;

  /// No description provided for @cloudSyncWorkerStageCheckingRemoteVersion.
  ///
  /// In zh, this message translates to:
  /// **'正在比对线上 Worker 版本…'**
  String get cloudSyncWorkerStageCheckingRemoteVersion;

  /// No description provided for @cloudSyncWorkerStageEnsuringSubdomain.
  ///
  /// In zh, this message translates to:
  /// **'正在检查 workers.dev 子域…'**
  String get cloudSyncWorkerStageEnsuringSubdomain;

  /// No description provided for @cloudSyncWorkerStagePreparingDatabase.
  ///
  /// In zh, this message translates to:
  /// **'正在准备 D1 数据库…'**
  String get cloudSyncWorkerStagePreparingDatabase;

  /// No description provided for @cloudSyncWorkerStageUploadingScript.
  ///
  /// In zh, this message translates to:
  /// **'正在上传 Worker 模块代码…'**
  String get cloudSyncWorkerStageUploadingScript;

  /// No description provided for @cloudSyncWorkerStageEnablingSubdomain.
  ///
  /// In zh, this message translates to:
  /// **'正在启用 workers.dev 路由…'**
  String get cloudSyncWorkerStageEnablingSubdomain;

  /// No description provided for @cloudSyncWorkerStageVerifyingHealth.
  ///
  /// In zh, this message translates to:
  /// **'正在验证线上服务并初始化表结构…'**
  String get cloudSyncWorkerStageVerifyingHealth;

  /// No description provided for @settingsSectionNetworkProxy.
  ///
  /// In zh, this message translates to:
  /// **'网络代理'**
  String get settingsSectionNetworkProxy;

  /// No description provided for @settingsProxyMode.
  ///
  /// In zh, this message translates to:
  /// **'代理模式'**
  String get settingsProxyMode;

  /// No description provided for @proxyModeDirect.
  ///
  /// In zh, this message translates to:
  /// **'直连'**
  String get proxyModeDirect;

  /// No description provided for @settingsProxySystemStatus.
  ///
  /// In zh, this message translates to:
  /// **'系统代理'**
  String get settingsProxySystemStatus;

  /// No description provided for @settingsProxySystemNotDetected.
  ///
  /// In zh, this message translates to:
  /// **'未检测到（直连）'**
  String get settingsProxySystemNotDetected;

  /// No description provided for @settingsProxySystemSocksOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅检测到 SOCKS ({address})，请开启 HTTP 代理'**
  String settingsProxySystemSocksOnly(String address);

  /// No description provided for @settingsProxyRefreshTooltip.
  ///
  /// In zh, this message translates to:
  /// **'刷新系统代理'**
  String get settingsProxyRefreshTooltip;

  /// No description provided for @settingsProxyCustomAddress.
  ///
  /// In zh, this message translates to:
  /// **'代理地址'**
  String get settingsProxyCustomAddress;

  /// No description provided for @settingsProxyErrorEmpty.
  ///
  /// In zh, this message translates to:
  /// **'请输入 HTTP 代理地址，例如 http://127.0.0.1:7897'**
  String get settingsProxyErrorEmpty;

  /// No description provided for @settingsProxyErrorUnsupportedScheme.
  ///
  /// In zh, this message translates to:
  /// **'暂不支持 SOCKS 协议，请填写 HTTP/混合端口'**
  String get settingsProxyErrorUnsupportedScheme;

  /// No description provided for @settingsProxyErrorInvalidPort.
  ///
  /// In zh, this message translates to:
  /// **'请包含有效端口号（1-65535）'**
  String get settingsProxyErrorInvalidPort;

  /// No description provided for @settingsProxyErrorInvalidFormat.
  ///
  /// In zh, this message translates to:
  /// **'代理地址格式无效，例如 http://127.0.0.1:7897'**
  String get settingsProxyErrorInvalidFormat;

  /// No description provided for @hudShadowScale.
  ///
  /// In zh, this message translates to:
  /// **'阴影强度'**
  String get hudShadowScale;

  /// No description provided for @hudSurfaceBorders.
  ///
  /// In zh, this message translates to:
  /// **'表面描边'**
  String get hudSurfaceBorders;

  /// No description provided for @hudGlassEffect.
  ///
  /// In zh, this message translates to:
  /// **'毛玻璃效果'**
  String get hudGlassEffect;

  /// No description provided for @hudTextScale.
  ///
  /// In zh, this message translates to:
  /// **'文字缩放'**
  String get hudTextScale;

  /// No description provided for @hudReduceMotion.
  ///
  /// In zh, this message translates to:
  /// **'减弱动态'**
  String get hudReduceMotion;

  /// No description provided for @tokenInspectorCurveStandardTag.
  ///
  /// In zh, this message translates to:
  /// **'标准'**
  String get tokenInspectorCurveStandardTag;

  /// No description provided for @tokenInspectorSectionMotionSprings.
  ///
  /// In zh, this message translates to:
  /// **'AppExpressiveSprings ({count})'**
  String tokenInspectorSectionMotionSprings(int count);

  /// No description provided for @tokenInspectorSectionSurfaceMatrix.
  ///
  /// In zh, this message translates to:
  /// **'毛玻璃与表面描边矩阵'**
  String get tokenInspectorSectionSurfaceMatrix;

  /// No description provided for @tokenInspectorGlassOn.
  ///
  /// In zh, this message translates to:
  /// **'毛玻璃开'**
  String get tokenInspectorGlassOn;

  /// No description provided for @tokenInspectorGlassOff.
  ///
  /// In zh, this message translates to:
  /// **'毛玻璃关'**
  String get tokenInspectorGlassOff;

  /// No description provided for @tokenInspectorBordersOn.
  ///
  /// In zh, this message translates to:
  /// **'描边开'**
  String get tokenInspectorBordersOn;

  /// No description provided for @tokenInspectorBordersOff.
  ///
  /// In zh, this message translates to:
  /// **'描边关'**
  String get tokenInspectorBordersOff;

  /// No description provided for @devBoardJumpMenu.
  ///
  /// In zh, this message translates to:
  /// **'快速跳转'**
  String get devBoardJumpMenu;

  /// No description provided for @devBoardCategoryAll.
  ///
  /// In zh, this message translates to:
  /// **'全部故事'**
  String get devBoardCategoryAll;

  /// No description provided for @devBoardCategoryCore.
  ///
  /// In zh, this message translates to:
  /// **'核心组件'**
  String get devBoardCategoryCore;

  /// No description provided for @devBoardCategoryMotion.
  ///
  /// In zh, this message translates to:
  /// **'动效实验室'**
  String get devBoardCategoryMotion;

  /// No description provided for @devBoardCategoryLayout.
  ///
  /// In zh, this message translates to:
  /// **'布局与浮层'**
  String get devBoardCategoryLayout;

  /// No description provided for @devBoardCategoryShared.
  ///
  /// In zh, this message translates to:
  /// **'共享业务组件'**
  String get devBoardCategoryShared;

  /// No description provided for @devBoardCategorySettings.
  ///
  /// In zh, this message translates to:
  /// **'设置域组件'**
  String get devBoardCategorySettings;

  /// No description provided for @devBoardCategoryStudio.
  ///
  /// In zh, this message translates to:
  /// **'工作台组件'**
  String get devBoardCategoryStudio;

  /// No description provided for @devBoardToggleGlass.
  ///
  /// In zh, this message translates to:
  /// **'毛玻璃'**
  String get devBoardToggleGlass;

  /// No description provided for @devBoardToggleBorders.
  ///
  /// In zh, this message translates to:
  /// **'描边'**
  String get devBoardToggleBorders;

  /// No description provided for @devBoardToggleShadow.
  ///
  /// In zh, this message translates to:
  /// **'阴影'**
  String get devBoardToggleShadow;

  /// No description provided for @devBoardOpticalAlignLabel.
  ///
  /// In zh, this message translates to:
  /// **'光学中轴原生对齐'**
  String get devBoardOpticalAlignLabel;

  /// No description provided for @devBoardTooltipSample.
  ///
  /// In zh, this message translates to:
  /// **'AppTooltip · 悬浮平滑弹出提示'**
  String get devBoardTooltipSample;

  /// No description provided for @devBoardBannerConnected.
  ///
  /// In zh, this message translates to:
  /// **'连接正常 · 24ms'**
  String get devBoardBannerConnected;

  /// No description provided for @devBoardBannerAuthFailed.
  ///
  /// In zh, this message translates to:
  /// **'鉴权失败 · 请检查密钥'**
  String get devBoardBannerAuthFailed;

  /// No description provided for @devBoardChipDrawParams.
  ///
  /// In zh, this message translates to:
  /// **'绘图参数'**
  String get devBoardChipDrawParams;

  /// No description provided for @devBoardChipAppearance.
  ///
  /// In zh, this message translates to:
  /// **'外观与主题'**
  String get devBoardChipAppearance;

  /// No description provided for @devBoardSearchClearHint.
  ///
  /// In zh, this message translates to:
  /// **'输入文本后点击右侧清空看溶散动效'**
  String get devBoardSearchClearHint;

  /// No description provided for @devBoardSegmentSystem.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get devBoardSegmentSystem;

  /// No description provided for @devBoardSegmentLight.
  ///
  /// In zh, this message translates to:
  /// **'浅色'**
  String get devBoardSegmentLight;

  /// No description provided for @devBoardSegmentDark.
  ///
  /// In zh, this message translates to:
  /// **'深色'**
  String get devBoardSegmentDark;

  /// No description provided for @devBoardPrevPage.
  ///
  /// In zh, this message translates to:
  /// **'上一页'**
  String get devBoardPrevPage;

  /// No description provided for @devBoardNextPage.
  ///
  /// In zh, this message translates to:
  /// **'下一页'**
  String get devBoardNextPage;

  /// No description provided for @devBoardDirectionalSlideItem.
  ///
  /// In zh, this message translates to:
  /// **'方向感知单向入场滑移 #{index}'**
  String devBoardDirectionalSlideItem(int index);

  /// No description provided for @devBoardCollapsibleTitle.
  ///
  /// In zh, this message translates to:
  /// **'高级参数折叠区'**
  String get devBoardCollapsibleTitle;

  /// No description provided for @devBoardGroupedSettingTitle.
  ///
  /// In zh, this message translates to:
  /// **'分组设置行'**
  String get devBoardGroupedSettingTitle;

  /// No description provided for @devBoardEmptyStateTitle.
  ///
  /// In zh, this message translates to:
  /// **'暂无记录'**
  String get devBoardEmptyStateTitle;

  /// No description provided for @devBoardSwapIdle.
  ///
  /// In zh, this message translates to:
  /// **'待命'**
  String get devBoardSwapIdle;

  /// No description provided for @devBoardSwapQueued.
  ///
  /// In zh, this message translates to:
  /// **'排队中…'**
  String get devBoardSwapQueued;

  /// No description provided for @devBoardSwapRendered.
  ///
  /// In zh, this message translates to:
  /// **'渲染完成'**
  String get devBoardSwapRendered;

  /// No description provided for @devBoardSwapSaved.
  ///
  /// In zh, this message translates to:
  /// **'已保存到本地'**
  String get devBoardSwapSaved;

  /// No description provided for @devBoardThinkingComposition.
  ///
  /// In zh, this message translates to:
  /// **'分析画面构图与景深…'**
  String get devBoardThinkingComposition;

  /// No description provided for @devBoardThinkingTags.
  ///
  /// In zh, this message translates to:
  /// **'检索 Danbooru 角色标签…'**
  String get devBoardThinkingTags;

  /// No description provided for @devBoardThinkingLighting.
  ///
  /// In zh, this message translates to:
  /// **'优化光影与色彩权重…'**
  String get devBoardThinkingLighting;

  /// No description provided for @devBoardThinkingEngine.
  ///
  /// In zh, this message translates to:
  /// **'调度生成引擎…'**
  String get devBoardThinkingEngine;

  /// No description provided for @devBoardErrorApiKeyInvalid.
  ///
  /// In zh, this message translates to:
  /// **'API Key 校验未通过'**
  String get devBoardErrorApiKeyInvalid;

  /// No description provided for @devBoardShimmerText.
  ///
  /// In zh, this message translates to:
  /// **'ShaderMask 持续流光扫掠…'**
  String get devBoardShimmerText;

  /// No description provided for @devBoardCardExpandedTitle.
  ///
  /// In zh, this message translates to:
  /// **'展开态容器（300ms smoothOut）'**
  String get devBoardCardExpandedTitle;

  /// No description provided for @devBoardCardCompactTitle.
  ///
  /// In zh, this message translates to:
  /// **'紧凑态容器'**
  String get devBoardCardCompactTitle;

  /// No description provided for @devBoardCardExpandedDesc.
  ///
  /// In zh, this message translates to:
  /// **'自动测量新旧高度并平滑过渡，适配动态详情卡片与状态栏展开。'**
  String get devBoardCardExpandedDesc;

  /// No description provided for @devBoardPanelRevealBody.
  ///
  /// In zh, this message translates to:
  /// **'高度裁剪 + 位移 + 可选模糊同步揭示'**
  String get devBoardPanelRevealBody;

  /// No description provided for @devBoardPanelRevealBlurToggle.
  ///
  /// In zh, this message translates to:
  /// **'模糊'**
  String get devBoardPanelRevealBlurToggle;

  /// No description provided for @devBoardPanelRevealAlignTopLeft.
  ///
  /// In zh, this message translates to:
  /// **'左上对齐'**
  String get devBoardPanelRevealAlignTopLeft;

  /// No description provided for @devBoardPanelRevealAlignTopCenter.
  ///
  /// In zh, this message translates to:
  /// **'居中对齐'**
  String get devBoardPanelRevealAlignTopCenter;

  /// No description provided for @devBoardSkeletonReadyTitle.
  ///
  /// In zh, this message translates to:
  /// **'真实数据已就绪'**
  String get devBoardSkeletonReadyTitle;

  /// No description provided for @devBoardSkeletonReadyDesc.
  ///
  /// In zh, this message translates to:
  /// **'交叉溶解 + 轻模糊过渡完成并释放骨架 Ticker'**
  String get devBoardSkeletonReadyDesc;

  /// No description provided for @devBoardProgressDecrease.
  ///
  /// In zh, this message translates to:
  /// **'减少进度'**
  String get devBoardProgressDecrease;

  /// No description provided for @devBoardProgressIncrease.
  ///
  /// In zh, this message translates to:
  /// **'增加进度'**
  String get devBoardProgressIncrease;

  /// No description provided for @devBoardBannerStackHint.
  ///
  /// In zh, this message translates to:
  /// **'32-banner-stacking · 悬停可展开队列'**
  String get devBoardBannerStackHint;

  /// No description provided for @devBoardConfirmDestructiveTitle.
  ///
  /// In zh, this message translates to:
  /// **'破坏性操作确认'**
  String get devBoardConfirmDestructiveTitle;

  /// No description provided for @devBoardConfirmStandardTitle.
  ///
  /// In zh, this message translates to:
  /// **'标准确认弹窗'**
  String get devBoardConfirmStandardTitle;

  /// No description provided for @devBoardConfirmMessage.
  ///
  /// In zh, this message translates to:
  /// **'演示 AppConfirmDialog 与 06-modal 缩放淡入动效。'**
  String get devBoardConfirmMessage;

  /// No description provided for @devBoardConfirmDelete.
  ///
  /// In zh, this message translates to:
  /// **'确认删除'**
  String get devBoardConfirmDelete;

  /// No description provided for @devBoardConfirmOk.
  ///
  /// In zh, this message translates to:
  /// **'确定'**
  String get devBoardConfirmOk;

  /// No description provided for @devBoardToastConfirmed.
  ///
  /// In zh, this message translates to:
  /// **'已点击确认'**
  String get devBoardToastConfirmed;

  /// No description provided for @devBoardToastCancelled.
  ///
  /// In zh, this message translates to:
  /// **'已取消'**
  String get devBoardToastCancelled;

  /// No description provided for @devBoardInputDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'单行输入弹窗'**
  String get devBoardInputDialogTitle;

  /// No description provided for @devBoardInputDialogHint.
  ///
  /// In zh, this message translates to:
  /// **'留空提交可触发错误晃动'**
  String get devBoardInputDialogHint;

  /// No description provided for @devBoardToastInputValue.
  ///
  /// In zh, this message translates to:
  /// **'输入值: {value}'**
  String devBoardToastInputValue(String value);

  /// No description provided for @devBoardBottomSheetDesc.
  ///
  /// In zh, this message translates to:
  /// **'自适应高度底部弹层，顶部 AppRadius.xl 圆角与平滑面板曲线。'**
  String get devBoardBottomSheetDesc;

  /// No description provided for @devBoardBottomSheetClose.
  ///
  /// In zh, this message translates to:
  /// **'关闭弹层'**
  String get devBoardBottomSheetClose;

  /// No description provided for @devBoardToastColorPicked.
  ///
  /// In zh, this message translates to:
  /// **'已选颜色 #{hex}'**
  String devBoardToastColorPicked(String hex);

  /// No description provided for @devBoardMenuCopyItem.
  ///
  /// In zh, this message translates to:
  /// **'复制项目'**
  String get devBoardMenuCopyItem;

  /// No description provided for @devBoardToastCopyTriggered.
  ///
  /// In zh, this message translates to:
  /// **'触发复制'**
  String get devBoardToastCopyTriggered;

  /// No description provided for @devBoardMenuRunAction.
  ///
  /// In zh, this message translates to:
  /// **'执行操作'**
  String get devBoardMenuRunAction;

  /// No description provided for @devBoardToastActionDone.
  ///
  /// In zh, this message translates to:
  /// **'操作已完成'**
  String get devBoardToastActionDone;

  /// No description provided for @devBoardMenuDeleteSample.
  ///
  /// In zh, this message translates to:
  /// **'删除示例'**
  String get devBoardMenuDeleteSample;

  /// No description provided for @devBoardToastDangerTriggered.
  ///
  /// In zh, this message translates to:
  /// **'触发危险动作'**
  String get devBoardToastDangerTriggered;

  /// No description provided for @devBoardToastInfoSample.
  ///
  /// In zh, this message translates to:
  /// **'Info Toast · 信息提示'**
  String get devBoardToastInfoSample;

  /// No description provided for @devBoardToastSuccessSample.
  ///
  /// In zh, this message translates to:
  /// **'Success Toast · 操作成功'**
  String get devBoardToastSuccessSample;

  /// No description provided for @devBoardToastWarningSample.
  ///
  /// In zh, this message translates to:
  /// **'Warning Toast · 注意检查'**
  String get devBoardToastWarningSample;

  /// No description provided for @devBoardToastErrorSample.
  ///
  /// In zh, this message translates to:
  /// **'Error Toast · 请求失败'**
  String get devBoardToastErrorSample;

  /// No description provided for @devBoardToastRemovedSample.
  ///
  /// In zh, this message translates to:
  /// **'已移除示例项目'**
  String get devBoardToastRemovedSample;

  /// No description provided for @devBoardToastUndoDelete.
  ///
  /// In zh, this message translates to:
  /// **'已撤回删除'**
  String get devBoardToastUndoDelete;

  /// No description provided for @devBoardDockGlassStrength.
  ///
  /// In zh, this message translates to:
  /// **'glassStrength'**
  String get devBoardDockGlassStrength;

  /// No description provided for @devBoardDockRevealOpacity.
  ///
  /// In zh, this message translates to:
  /// **'revealOpacity'**
  String get devBoardDockRevealOpacity;

  /// No description provided for @devBoardAnchoredPopoverDemo.
  ///
  /// In zh, this message translates to:
  /// **'showAnchoredPopover'**
  String get devBoardAnchoredPopoverDemo;

  /// No description provided for @devBoardAnchoredPopoverTrigger.
  ///
  /// In zh, this message translates to:
  /// **'打开浮层'**
  String get devBoardAnchoredPopoverTrigger;

  /// No description provided for @devBoardAnchoredPopoverHeader.
  ///
  /// In zh, this message translates to:
  /// **'锚定浮层菜单'**
  String get devBoardAnchoredPopoverHeader;

  /// No description provided for @devBoardAnchoredPopoverOptionInspect.
  ///
  /// In zh, this message translates to:
  /// **'检查布局指标'**
  String get devBoardAnchoredPopoverOptionInspect;

  /// No description provided for @devBoardAnchoredPopoverOptionDuplicate.
  ///
  /// In zh, this message translates to:
  /// **'复制示例节点'**
  String get devBoardAnchoredPopoverOptionDuplicate;

  /// No description provided for @devBoardAnchoredPopoverOptionReset.
  ///
  /// In zh, this message translates to:
  /// **'重置预览状态'**
  String get devBoardAnchoredPopoverOptionReset;

  /// No description provided for @devBoardZoomSelectionDemo.
  ///
  /// In zh, this message translates to:
  /// **'ZoomSafeScrollableSelection'**
  String get devBoardZoomSelectionDemo;

  /// No description provided for @devBoardZoomSelectionSample1.
  ///
  /// In zh, this message translates to:
  /// **'第 1 行 · 跨行拖拽验证缩放安全的文本选择。'**
  String get devBoardZoomSelectionSample1;

  /// No description provided for @devBoardZoomSelectionSample2.
  ///
  /// In zh, this message translates to:
  /// **'第 2 行 · 视口缩放下仍保持准确选区手柄与复制。'**
  String get devBoardZoomSelectionSample2;

  /// No description provided for @devBoardWorkerStatusUnknown.
  ///
  /// In zh, this message translates to:
  /// **'未知'**
  String get devBoardWorkerStatusUnknown;

  /// No description provided for @devBoardWorkerStatusUpToDate.
  ///
  /// In zh, this message translates to:
  /// **'最新'**
  String get devBoardWorkerStatusUpToDate;

  /// No description provided for @devBoardWorkerStatusUpdateAvailable.
  ///
  /// In zh, this message translates to:
  /// **'有更新'**
  String get devBoardWorkerStatusUpdateAvailable;

  /// No description provided for @devBoardWorkerStatusRemoteNewer.
  ///
  /// In zh, this message translates to:
  /// **'远端更新'**
  String get devBoardWorkerStatusRemoteNewer;

  /// No description provided for @onboardingSkipAll.
  ///
  /// In zh, this message translates to:
  /// **'跳过全部'**
  String get onboardingSkipAll;

  /// No description provided for @onboardingStepWelcome.
  ///
  /// In zh, this message translates to:
  /// **'外观与语言'**
  String get onboardingStepWelcome;

  /// No description provided for @onboardingStepCloudSync.
  ///
  /// In zh, this message translates to:
  /// **'云同步'**
  String get onboardingStepCloudSync;

  /// No description provided for @onboardingStepDrawing.
  ///
  /// In zh, this message translates to:
  /// **'绘图引擎'**
  String get onboardingStepDrawing;

  /// No description provided for @onboardingStepLlm.
  ///
  /// In zh, this message translates to:
  /// **'AI 助手'**
  String get onboardingStepLlm;

  /// No description provided for @onboardingStepProgress.
  ///
  /// In zh, this message translates to:
  /// **'第 {current} / {total} 步'**
  String onboardingStepProgress(int current, int total);

  /// No description provided for @onboardingBack.
  ///
  /// In zh, this message translates to:
  /// **'上一步'**
  String get onboardingBack;

  /// No description provided for @onboardingSkipStep.
  ///
  /// In zh, this message translates to:
  /// **'跳过此步'**
  String get onboardingSkipStep;

  /// No description provided for @onboardingNext.
  ///
  /// In zh, this message translates to:
  /// **'下一步'**
  String get onboardingNext;

  /// No description provided for @onboardingFinish.
  ///
  /// In zh, this message translates to:
  /// **'进入工作台'**
  String get onboardingFinish;

  /// No description provided for @onboardingWelcomeTitle.
  ///
  /// In zh, this message translates to:
  /// **'欢迎使用 SaltToast'**
  String get onboardingWelcomeTitle;

  /// No description provided for @onboardingWelcomeSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'先选好语言与外观，之后随时可在设置中调整'**
  String get onboardingWelcomeSubtitle;

  /// No description provided for @onboardingPreviewTitle.
  ///
  /// In zh, this message translates to:
  /// **'主题预览'**
  String get onboardingPreviewTitle;

  /// No description provided for @onboardingPreviewAction.
  ///
  /// In zh, this message translates to:
  /// **'主要按钮'**
  String get onboardingPreviewAction;

  /// No description provided for @onboardingPreviewBadge.
  ///
  /// In zh, this message translates to:
  /// **'强调色'**
  String get onboardingPreviewBadge;

  /// No description provided for @onboardingCloudSyncTitle.
  ///
  /// In zh, this message translates to:
  /// **'云同步'**
  String get onboardingCloudSyncTitle;

  /// No description provided for @onboardingCloudSyncSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'通过 Cloudflare Workers + D1 在多设备间同步配置、词库与会话，请先选择你的情况'**
  String get onboardingCloudSyncSubtitle;

  /// No description provided for @onboardingCloudSyncChoiceExistingTitle.
  ///
  /// In zh, this message translates to:
  /// **'已有云同步'**
  String get onboardingCloudSyncChoiceExistingTitle;

  /// No description provided for @onboardingCloudSyncChoiceExistingDesc.
  ///
  /// In zh, this message translates to:
  /// **'填入已有 Worker 地址与同步令牌，一键拉回配置与词库'**
  String get onboardingCloudSyncChoiceExistingDesc;

  /// No description provided for @onboardingCloudSyncChoiceNewTitle.
  ///
  /// In zh, this message translates to:
  /// **'新建并自动部署'**
  String get onboardingCloudSyncChoiceNewTitle;

  /// No description provided for @onboardingCloudSyncChoiceNewDesc.
  ///
  /// In zh, this message translates to:
  /// **'按指引获取 Cloudflare API Token，一键创建数据库并部署'**
  String get onboardingCloudSyncChoiceNewDesc;

  /// No description provided for @onboardingCloudSyncChoiceSkipTitle.
  ///
  /// In zh, this message translates to:
  /// **'暂不使用'**
  String get onboardingCloudSyncChoiceSkipTitle;

  /// No description provided for @onboardingCloudSyncChoiceSkipDesc.
  ///
  /// In zh, this message translates to:
  /// **'仅本机使用，之后随时可在设置 → 云同步开启'**
  String get onboardingCloudSyncChoiceSkipDesc;

  /// No description provided for @onboardingCloudSyncGuideTitle.
  ///
  /// In zh, this message translates to:
  /// **'获取 Cloudflare API Token 指引'**
  String get onboardingCloudSyncGuideTitle;

  /// No description provided for @onboardingCloudSyncGuideStep1.
  ///
  /// In zh, this message translates to:
  /// **'1. 登录 Cloudflare 控制台并打开 API Tokens 页面：'**
  String get onboardingCloudSyncGuideStep1;

  /// No description provided for @onboardingCloudSyncGuideStep2.
  ///
  /// In zh, this message translates to:
  /// **'2. 点击「Create Token」→「Create Custom Token」，添加以下 3 项账户权限：'**
  String get onboardingCloudSyncGuideStep2;

  /// No description provided for @onboardingCloudSyncGuideStep3.
  ///
  /// In zh, this message translates to:
  /// **'3. 复制生成的 API Token，点击下方按钮自动创建 D1 数据库、部署 Worker 并回填地址与密钥。'**
  String get onboardingCloudSyncGuideStep3;

  /// No description provided for @onboardingCloudSyncDeployButton.
  ///
  /// In zh, this message translates to:
  /// **'一键自动部署 Cloudflare Worker'**
  String get onboardingCloudSyncDeployButton;

  /// No description provided for @onboardingCloudSyncDeployedReady.
  ///
  /// In zh, this message translates to:
  /// **'部署完成并已保存：{endpoint}'**
  String onboardingCloudSyncDeployedReady(String endpoint);

  /// No description provided for @onboardingCloudSyncSkipNotice.
  ///
  /// In zh, this message translates to:
  /// **'已选择暂不使用云同步，直接点击下一步即可。'**
  String get onboardingCloudSyncSkipNotice;

  /// No description provided for @onboardingCloudSyncEndpointLabel.
  ///
  /// In zh, this message translates to:
  /// **'Worker 地址'**
  String get onboardingCloudSyncEndpointLabel;

  /// No description provided for @onboardingCloudSyncTokenLabel.
  ///
  /// In zh, this message translates to:
  /// **'同步令牌'**
  String get onboardingCloudSyncTokenLabel;

  /// No description provided for @onboardingCloudSyncTokenHint.
  ///
  /// In zh, this message translates to:
  /// **'输入同步 API Token'**
  String get onboardingCloudSyncTokenHint;

  /// No description provided for @onboardingCloudSyncNamespaceLabel.
  ///
  /// In zh, this message translates to:
  /// **'命名空间'**
  String get onboardingCloudSyncNamespaceLabel;

  /// No description provided for @onboardingCloudSyncRestoreButton.
  ///
  /// In zh, this message translates to:
  /// **'从云端恢复'**
  String get onboardingCloudSyncRestoreButton;

  /// No description provided for @onboardingCloudSyncRestoring.
  ///
  /// In zh, this message translates to:
  /// **'正在恢复...'**
  String get onboardingCloudSyncRestoring;

  /// No description provided for @onboardingCloudSyncRestored.
  ///
  /// In zh, this message translates to:
  /// **'已恢复 {count} 项云端数据'**
  String onboardingCloudSyncRestored(int count);

  /// No description provided for @onboardingCloudSyncConnected.
  ///
  /// In zh, this message translates to:
  /// **'连接正常 · 协议 v{version} · {entries} 条记录'**
  String onboardingCloudSyncConnected(int version, int entries);

  /// No description provided for @onboardingCloudSyncEnterNow.
  ///
  /// In zh, this message translates to:
  /// **'直接进入工作台'**
  String get onboardingCloudSyncEnterNow;

  /// No description provided for @onboardingCloudSyncMissingFields.
  ///
  /// In zh, this message translates to:
  /// **'请先填写 Worker 地址与同步令牌'**
  String get onboardingCloudSyncMissingFields;

  /// No description provided for @onboardingDrawingTitle.
  ///
  /// In zh, this message translates to:
  /// **'配置绘图引擎'**
  String get onboardingDrawingTitle;

  /// No description provided for @onboardingDrawingSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'选择 NovelAI 官方接口或本地 ComfyUI Bridge'**
  String get onboardingDrawingSubtitle;

  /// No description provided for @onboardingDrawingEngineLabel.
  ///
  /// In zh, this message translates to:
  /// **'绘图引擎'**
  String get onboardingDrawingEngineLabel;

  /// No description provided for @onboardingDrawingNovelaiKeyLabel.
  ///
  /// In zh, this message translates to:
  /// **'NovelAI API Key'**
  String get onboardingDrawingNovelaiKeyLabel;

  /// No description provided for @onboardingDrawingNovelaiKeyHint.
  ///
  /// In zh, this message translates to:
  /// **'粘贴 Persistent API Token（pst-...）'**
  String get onboardingDrawingNovelaiKeyHint;

  /// No description provided for @onboardingDrawingConfiguredBadge.
  ///
  /// In zh, this message translates to:
  /// **'已配置'**
  String get onboardingDrawingConfiguredBadge;

  /// No description provided for @onboardingDrawingVerifyKey.
  ///
  /// In zh, this message translates to:
  /// **'验证并查询点数'**
  String get onboardingDrawingVerifyKey;

  /// No description provided for @onboardingDrawingVerifying.
  ///
  /// In zh, this message translates to:
  /// **'验证中...'**
  String get onboardingDrawingVerifying;

  /// No description provided for @onboardingDrawingNaiVerified.
  ///
  /// In zh, this message translates to:
  /// **'{tier} · {anlas} Anlas'**
  String onboardingDrawingNaiVerified(String tier, int anlas);

  /// No description provided for @onboardingDrawingComfyVerified.
  ///
  /// In zh, this message translates to:
  /// **'连接正常 · 提示词 {prompts} / 分辨率 {resolutions} / 参数 {params}'**
  String onboardingDrawingComfyVerified(
    int prompts,
    int resolutions,
    int params,
  );

  /// No description provided for @onboardingDrawingKeyEmpty.
  ///
  /// In zh, this message translates to:
  /// **'请先输入 NovelAI API Key'**
  String get onboardingDrawingKeyEmpty;

  /// No description provided for @onboardingLlmTitle.
  ///
  /// In zh, this message translates to:
  /// **'配置 AI 助手'**
  String get onboardingLlmTitle;

  /// No description provided for @onboardingLlmSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'连接对话模型，用于提示词编写、词库检索与画布协作'**
  String get onboardingLlmSubtitle;

  /// No description provided for @onboardingLlmQuickPresets.
  ///
  /// In zh, this message translates to:
  /// **'选择供应商'**
  String get onboardingLlmQuickPresets;

  /// No description provided for @onboardingLlmAddCustomProvider.
  ///
  /// In zh, this message translates to:
  /// **'新增自定义'**
  String get onboardingLlmAddCustomProvider;

  /// No description provided for @onboardingLlmAddModel.
  ///
  /// In zh, this message translates to:
  /// **'新增模型'**
  String get onboardingLlmAddModel;

  /// No description provided for @onboardingLlmAddModelConfirm.
  ///
  /// In zh, this message translates to:
  /// **'添加'**
  String get onboardingLlmAddModelConfirm;

  /// No description provided for @onboardingLlmEmptyModelsHint.
  ///
  /// In zh, this message translates to:
  /// **'填好接口地址与 API Key 后可点击「拉取模型」，或手动输入模型 ID 添加'**
  String get onboardingLlmEmptyModelsHint;

  /// No description provided for @onboardingLlmBaseUrlLabel.
  ///
  /// In zh, this message translates to:
  /// **'接口地址'**
  String get onboardingLlmBaseUrlLabel;

  /// No description provided for @onboardingLlmBaseUrlHint.
  ///
  /// In zh, this message translates to:
  /// **'https://api.openai.com/v1'**
  String get onboardingLlmBaseUrlHint;

  /// No description provided for @onboardingLlmApiKeyHint.
  ///
  /// In zh, this message translates to:
  /// **'输入供应商 API Key'**
  String get onboardingLlmApiKeyHint;

  /// No description provided for @onboardingLlmFetchModels.
  ///
  /// In zh, this message translates to:
  /// **'拉取模型'**
  String get onboardingLlmFetchModels;

  /// No description provided for @onboardingLlmFetchedCount.
  ///
  /// In zh, this message translates to:
  /// **'已获取 {count} 个模型'**
  String onboardingLlmFetchedCount(int count);

  /// No description provided for @onboardingLlmDefaultModel.
  ///
  /// In zh, this message translates to:
  /// **'默认对话模型'**
  String get onboardingLlmDefaultModel;

  /// No description provided for @onboardingLlmModelIdHint.
  ///
  /// In zh, this message translates to:
  /// **'输入或选择模型 ID'**
  String get onboardingLlmModelIdHint;

  /// No description provided for @onboardingLlmMissingFields.
  ///
  /// In zh, this message translates to:
  /// **'请先填写接口地址与 API Key'**
  String get onboardingLlmMissingFields;

  /// No description provided for @onboardingReopenTitle.
  ///
  /// In zh, this message translates to:
  /// **'重新运行首次使用引导'**
  String get onboardingReopenTitle;

  /// No description provided for @studioTourReopenTitle.
  ///
  /// In zh, this message translates to:
  /// **'重新观看工作台导览'**
  String get studioTourReopenTitle;

  /// No description provided for @aboutSectionGuides.
  ///
  /// In zh, this message translates to:
  /// **'使用引导'**
  String get aboutSectionGuides;

  /// No description provided for @studioTourPhaseWorkspace.
  ///
  /// In zh, this message translates to:
  /// **'工作台导览'**
  String get studioTourPhaseWorkspace;

  /// No description provided for @studioTourPhaseAssistant.
  ///
  /// In zh, this message translates to:
  /// **'AI 助手导览'**
  String get studioTourPhaseAssistant;

  /// No description provided for @studioTourSkip.
  ///
  /// In zh, this message translates to:
  /// **'跳过导览'**
  String get studioTourSkip;

  /// No description provided for @studioTourBack.
  ///
  /// In zh, this message translates to:
  /// **'上一步'**
  String get studioTourBack;

  /// No description provided for @studioTourNext.
  ///
  /// In zh, this message translates to:
  /// **'下一步'**
  String get studioTourNext;

  /// No description provided for @studioTourFinish.
  ///
  /// In zh, this message translates to:
  /// **'完成导览'**
  String get studioTourFinish;

  /// No description provided for @studioTourStepCounter.
  ///
  /// In zh, this message translates to:
  /// **'{current} / {total}'**
  String studioTourStepCounter(int current, int total);

  /// No description provided for @studioTourPreviewBadge.
  ///
  /// In zh, this message translates to:
  /// **'仅演示，不会改动你的设置'**
  String get studioTourPreviewBadge;

  /// No description provided for @studioTourAccountTitle.
  ///
  /// In zh, this message translates to:
  /// **'账号切换、添加与刷新'**
  String get studioTourAccountTitle;

  /// No description provided for @studioTourAccountDesc.
  ///
  /// In zh, this message translates to:
  /// **'点击顶部状态区可实时刷新点数与 V5 体力；点开账号切换面板可在多个 NovelAI 账号间切换、并发刷新余额或添加新 Key。'**
  String get studioTourAccountDesc;

  /// No description provided for @studioTourEngineTitle.
  ///
  /// In zh, this message translates to:
  /// **'NovelAI 与 ComfyUI 切换'**
  String get studioTourEngineTitle;

  /// No description provided for @studioTourEngineDesc.
  ///
  /// In zh, this message translates to:
  /// **'在参数页顶部可随时切换 NovelAI 官方接口或本地 ComfyUI Bridge，下方参数区会自动切换为对应引擎的设置项。'**
  String get studioTourEngineDesc;

  /// No description provided for @studioTourEnginePreviewNovelAi.
  ///
  /// In zh, this message translates to:
  /// **'预览 NovelAI'**
  String get studioTourEnginePreviewNovelAi;

  /// No description provided for @studioTourEnginePreviewComfyUi.
  ///
  /// In zh, this message translates to:
  /// **'预览 ComfyUI'**
  String get studioTourEnginePreviewComfyUi;

  /// No description provided for @studioTourModelTitle.
  ///
  /// In zh, this message translates to:
  /// **'切换绘图模型与算力档'**
  String get studioTourModelTitle;

  /// No description provided for @studioTourModelDesc.
  ///
  /// In zh, this message translates to:
  /// **'点击模型下拉框可选择 NAI Diffusion V5、V4.5 等模型；V5 模型还支持在「高」与「中」算力档间切换，按需平衡出图质量与速度。'**
  String get studioTourModelDesc;

  /// No description provided for @studioTourResolutionPadTitle.
  ///
  /// In zh, this message translates to:
  /// **'分辨率 · 2D 手写板模式'**
  String get studioTourResolutionPadTitle;

  /// No description provided for @studioTourResolutionPadDesc.
  ///
  /// In zh, this message translates to:
  /// **'在 2D 画板中拖动边框或四角即可直观调整宽高，自动对齐 64 像素步进，并实时标记是否处于 Opus 免费范围。'**
  String get studioTourResolutionPadDesc;

  /// No description provided for @studioTourResolutionRatioTitle.
  ///
  /// In zh, this message translates to:
  /// **'分辨率 · 比例与像素模式'**
  String get studioTourResolutionRatioTitle;

  /// No description provided for @studioTourResolutionRatioDesc.
  ///
  /// In zh, this message translates to:
  /// **'切到「比例与像素」模式后，可直接点选常用画幅比例、输入自定义宽高比、拖动总像素滑块，或一键锁定 Opus 免费上限。'**
  String get studioTourResolutionRatioDesc;

  /// No description provided for @studioTourSeedTitle.
  ///
  /// In zh, this message translates to:
  /// **'种子模式与更新时机'**
  String get studioTourSeedTitle;

  /// No description provided for @studioTourSeedDesc.
  ///
  /// In zh, this message translates to:
  /// **'点击种子框右侧图标可展开种子菜单：支持「随机 / 递增 / 固定」三种模式与「生成前 / 生成后」两种更新时机，方便固定构图微调或批量抽卡。'**
  String get studioTourSeedDesc;

  /// No description provided for @studioTourPresetsTitle.
  ///
  /// In zh, this message translates to:
  /// **'认识 AI 助手预设'**
  String get studioTourPresetsTitle;

  /// No description provided for @studioTourPresetsDesc.
  ///
  /// In zh, this message translates to:
  /// **'点击设置入口进入「设置 → AI 助手 → 预设」，即可管理不同角色的助手预设，自由配置系统提示词、启用技能包、工具权限与可修改的参数范围。'**
  String get studioTourPresetsDesc;

  /// No description provided for @studioTourPresetsPath.
  ///
  /// In zh, this message translates to:
  /// **'设置 → AI 助手 → 预设'**
  String get studioTourPresetsPath;

  /// No description provided for @studioTourLibraryTitle.
  ///
  /// In zh, this message translates to:
  /// **'认识本地词库'**
  String get studioTourLibraryTitle;

  /// No description provided for @studioTourLibraryDesc.
  ///
  /// In zh, this message translates to:
  /// **'点击侧栏或顶部的「词库」入口即可进入提示词库，按分类和系列收藏角色、画风与场景词组合，支持一键填入工作台、待整理区自动归类与云同步。'**
  String get studioTourLibraryDesc;

  /// No description provided for @studioTourChatIntroTitle.
  ///
  /// In zh, this message translates to:
  /// **'AI 助手协作对话'**
  String get studioTourChatIntroTitle;

  /// No description provided for @studioTourChatIntroDesc.
  ///
  /// In zh, this message translates to:
  /// **'这里已为你加载一段示例对话。助手不仅能帮你写提示词，还能直接调用工具修改工作台参数、检索词库和查看画布图片（退出导览后示例会自动清除）。'**
  String get studioTourChatIntroDesc;

  /// No description provided for @studioTourChatSessionsTitle.
  ///
  /// In zh, this message translates to:
  /// **'左上角 · 会话管理'**
  String get studioTourChatSessionsTitle;

  /// No description provided for @studioTourChatSessionsDesc.
  ///
  /// In zh, this message translates to:
  /// **'点击左上角菜单按钮可打开会话列表，支持按时间分组浏览、搜索筛选、重命名、批量管理与跨会话切换。'**
  String get studioTourChatSessionsDesc;

  /// No description provided for @studioTourChatRewindTitle.
  ///
  /// In zh, this message translates to:
  /// **'右上角 · 历史回溯'**
  String get studioTourChatRewindTitle;

  /// No description provided for @studioTourChatRewindDesc.
  ///
  /// In zh, this message translates to:
  /// **'点击右上角时钟按钮（或桌面端双击 Esc）可打开多轨分支回溯图，随时回到任意一轮回答或改写之前的提问继续分叉探索。'**
  String get studioTourChatRewindDesc;

  /// No description provided for @studioTourToggleEntry.
  ///
  /// In zh, this message translates to:
  /// **'看入口位置'**
  String get studioTourToggleEntry;

  /// No description provided for @studioTourToggleOpenPanel.
  ///
  /// In zh, this message translates to:
  /// **'展开面板'**
  String get studioTourToggleOpenPanel;

  /// No description provided for @studioTourToggleOpenMenu.
  ///
  /// In zh, this message translates to:
  /// **'展开菜单'**
  String get studioTourToggleOpenMenu;

  /// No description provided for @studioTourToggleEnterPage.
  ///
  /// In zh, this message translates to:
  /// **'点进去看看'**
  String get studioTourToggleEnterPage;

  /// No description provided for @studioTourChatNewSessionTitle.
  ///
  /// In zh, this message translates to:
  /// **'右上角 · 新建对话'**
  String get studioTourChatNewSessionTitle;

  /// No description provided for @studioTourChatNewSessionDesc.
  ///
  /// In zh, this message translates to:
  /// **'点击右上角新建按钮即可开启全新空白对话，原有会话会自动保存，随时可在会话管理中找回。'**
  String get studioTourChatNewSessionDesc;

  /// No description provided for @studioTourChatPlusTitle.
  ///
  /// In zh, this message translates to:
  /// **'输入框 · 加号工具菜单'**
  String get studioTourChatPlusTitle;

  /// No description provided for @studioTourChatPlusDesc.
  ///
  /// In zh, this message translates to:
  /// **'点击输入框左侧「+」号，可一站式添加图片/视频/文本附件、从词库选择条目引用，或快速插入斜杠指令（/）。'**
  String get studioTourChatPlusDesc;

  /// No description provided for @studioTourChatMentionTitle.
  ///
  /// In zh, this message translates to:
  /// **'输入框 · 用 @ 引用词库'**
  String get studioTourChatMentionTitle;

  /// No description provided for @studioTourChatMentionDesc.
  ///
  /// In zh, this message translates to:
  /// **'在输入框中输入 @ 即可弹出词库补全列表，按分类或系列快速插入角色与画风卡片，助手会自动读取其完整设定词。'**
  String get studioTourChatMentionDesc;

  /// No description provided for @studioTourMentionDemoCharacterTitle.
  ///
  /// In zh, this message translates to:
  /// **'示例角色 · 银发少女'**
  String get studioTourMentionDemoCharacterTitle;

  /// No description provided for @studioTourMentionDemoStyleTitle.
  ///
  /// In zh, this message translates to:
  /// **'示例画风 · 雨夜霓虹'**
  String get studioTourMentionDemoStyleTitle;

  /// No description provided for @studioTourMentionDemoSceneTitle.
  ///
  /// In zh, this message translates to:
  /// **'示例场景 · 赛博雨巷'**
  String get studioTourMentionDemoSceneTitle;

  /// No description provided for @studioTourChatModelPickerTitle.
  ///
  /// In zh, this message translates to:
  /// **'模型、预设与供应商切换'**
  String get studioTourChatModelPickerTitle;

  /// No description provided for @studioTourChatModelPickerDesc.
  ///
  /// In zh, this message translates to:
  /// **'点开模型选择器可在同一面板内切换 AI 模型、思考强度、助手预设，以及在不同的 API 供应商之间自由筛选切换。'**
  String get studioTourChatModelPickerDesc;

  /// No description provided for @studioTourChatContextTitle.
  ///
  /// In zh, this message translates to:
  /// **'上下文与缓存监控'**
  String get studioTourChatContextTitle;

  /// No description provided for @studioTourChatContextDesc.
  ///
  /// In zh, this message translates to:
  /// **'环形指示器实时显示当前上下文窗口占用比例；点开可查看各模型 Token 消耗、提示词缓存命中率与自动压缩状态。'**
  String get studioTourChatContextDesc;

  /// No description provided for @studioTourDemoSessionTitle.
  ///
  /// In zh, this message translates to:
  /// **'示例：雨夜霓虹角色插画'**
  String get studioTourDemoSessionTitle;

  /// No description provided for @studioTourDemoUser1.
  ///
  /// In zh, this message translates to:
  /// **'帮我用 @[示例角色] 画一张雨夜霓虹街头的半身插画，冷暖光影对比强一点。'**
  String get studioTourDemoUser1;

  /// No description provided for @studioTourDemoThought1.
  ///
  /// In zh, this message translates to:
  /// **'已读取词库角色特征，准备组合雨夜霓虹场景光影与半身构图，并同步设置 3:4 竖图分辨率与 V5 模型参数。'**
  String get studioTourDemoThought1;

  /// No description provided for @studioTourDemoAssistant1.
  ///
  /// In zh, this message translates to:
  /// **'已为你整理好正向提示词并更新工作台参数：\n\n- **画面氛围**：雨夜霓虹街道、潮湿地面倒影、青蓝与品红冷暖逆光\n- **构图参数**：竖图 3:4（Opus 免费范围内）、步数 28\n\n你可以直接点击生成，或继续告诉我需要微调的细节。'**
  String get studioTourDemoAssistant1;

  /// No description provided for @studioTourDemoUser2.
  ///
  /// In zh, this message translates to:
  /// **'把镜头改成略微仰视，再增加一点雨滴反光细节。'**
  String get studioTourDemoUser2;

  /// No description provided for @studioTourDemoAssistant2.
  ///
  /// In zh, this message translates to:
  /// **'已补充 `from below` 仰视镜头与雨滴高光细节，提示词和参数都已同步到左侧工作台。'**
  String get studioTourDemoAssistant2;

  /// No description provided for @chatExportBundleTooltip.
  ///
  /// In zh, this message translates to:
  /// **'导出上下文与资产包'**
  String get chatExportBundleTooltip;

  /// No description provided for @chatExportDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'导出与打包'**
  String get chatExportDialogTitle;

  /// No description provided for @chatExportTabContext.
  ///
  /// In zh, this message translates to:
  /// **'保存上下文'**
  String get chatExportTabContext;

  /// No description provided for @chatExportTabBundle.
  ///
  /// In zh, this message translates to:
  /// **'打包资产'**
  String get chatExportTabBundle;

  /// No description provided for @chatExportSelectTurnsLabel.
  ///
  /// In zh, this message translates to:
  /// **'对话轮次'**
  String get chatExportSelectTurnsLabel;

  /// No description provided for @chatExportSelectedCount.
  ///
  /// In zh, this message translates to:
  /// **'已选 {selected} / {total}'**
  String chatExportSelectedCount(int selected, int total);

  /// No description provided for @chatExportSelectAll.
  ///
  /// In zh, this message translates to:
  /// **'全选'**
  String get chatExportSelectAll;

  /// No description provided for @chatExportClearSelection.
  ///
  /// In zh, this message translates to:
  /// **'清空'**
  String get chatExportClearSelection;

  /// No description provided for @chatExportTurnLabel.
  ///
  /// In zh, this message translates to:
  /// **'第 {index} 轮'**
  String chatExportTurnLabel(int index);

  /// No description provided for @chatExportChatImageBadge.
  ///
  /// In zh, this message translates to:
  /// **'{count} 图'**
  String chatExportChatImageBadge(int count);

  /// No description provided for @chatExportNoTurns.
  ///
  /// In zh, this message translates to:
  /// **'当前对话暂无可导出内容'**
  String get chatExportNoTurns;

  /// No description provided for @chatExportFormatLabel.
  ///
  /// In zh, this message translates to:
  /// **'导出格式'**
  String get chatExportFormatLabel;

  /// No description provided for @chatExportIncludeThoughts.
  ///
  /// In zh, this message translates to:
  /// **'包含思考过程'**
  String get chatExportIncludeThoughts;

  /// No description provided for @chatExportIncludeToolCalls.
  ///
  /// In zh, this message translates to:
  /// **'包含工具调用与结果'**
  String get chatExportIncludeToolCalls;

  /// No description provided for @chatExportPathLabel.
  ///
  /// In zh, this message translates to:
  /// **'文件名或工作区相对路径（可选）'**
  String get chatExportPathLabel;

  /// No description provided for @chatExportPathHintContext.
  ///
  /// In zh, this message translates to:
  /// **'留空自动写入 context_exports/'**
  String get chatExportPathHintContext;

  /// No description provided for @chatExportPathHintBundle.
  ///
  /// In zh, this message translates to:
  /// **'留空自动写入 exports/'**
  String get chatExportPathHintBundle;

  /// No description provided for @chatExportSaveToWorkspace.
  ///
  /// In zh, this message translates to:
  /// **'保存到工作区'**
  String get chatExportSaveToWorkspace;

  /// No description provided for @chatExportSaveAsFile.
  ///
  /// In zh, this message translates to:
  /// **'另存为文件'**
  String get chatExportSaveAsFile;

  /// No description provided for @chatExportBundleContextOption.
  ///
  /// In zh, this message translates to:
  /// **'包含对话上下文 (conversation.md)'**
  String get chatExportBundleContextOption;

  /// No description provided for @chatExportBundleChatImagesOption.
  ///
  /// In zh, this message translates to:
  /// **'包含聊天区图片 ({count} 张)'**
  String chatExportBundleChatImagesOption(int count);

  /// No description provided for @chatExportBundleCanvasSection.
  ///
  /// In zh, this message translates to:
  /// **'画板图片'**
  String get chatExportBundleCanvasSection;

  /// No description provided for @chatExportCanvasModeNone.
  ///
  /// In zh, this message translates to:
  /// **'不包含'**
  String get chatExportCanvasModeNone;

  /// No description provided for @chatExportCanvasModeAll.
  ///
  /// In zh, this message translates to:
  /// **'全部 ({count})'**
  String chatExportCanvasModeAll(int count);

  /// No description provided for @chatExportCanvasModeCustom.
  ///
  /// In zh, this message translates to:
  /// **'自选 ({selected})'**
  String chatExportCanvasModeCustom(int selected);

  /// No description provided for @chatExportNoCanvasImages.
  ///
  /// In zh, this message translates to:
  /// **'画板暂无历史图片'**
  String get chatExportNoCanvasImages;

  /// No description provided for @chatExportPackToWorkspace.
  ///
  /// In zh, this message translates to:
  /// **'打包到工作区'**
  String get chatExportPackToWorkspace;

  /// No description provided for @chatExportSaveZip.
  ///
  /// In zh, this message translates to:
  /// **'导出 ZIP'**
  String get chatExportSaveZip;

  /// No description provided for @chatExportNothingSelected.
  ///
  /// In zh, this message translates to:
  /// **'请至少选择一项要导出的内容'**
  String get chatExportNothingSelected;

  /// No description provided for @chatExportContextSavedToast.
  ///
  /// In zh, this message translates to:
  /// **'已保存上下文（{count} 条消息）到 {path}'**
  String chatExportContextSavedToast(int count, String path);

  /// No description provided for @chatExportBundleSavedToast.
  ///
  /// In zh, this message translates to:
  /// **'已打包 {chatCount} 张聊天图、{canvasCount} 张画板图到 {path}'**
  String chatExportBundleSavedToast(
    int chatCount,
    int canvasCount,
    String path,
  );

  /// No description provided for @chatExportFailedToast.
  ///
  /// In zh, this message translates to:
  /// **'导出失败：{error}'**
  String chatExportFailedToast(String error);

  /// No description provided for @diagnosticsCopyEntry.
  ///
  /// In zh, this message translates to:
  /// **'复制日志'**
  String get diagnosticsCopyEntry;

  /// No description provided for @devBoardSearchStoriesHint.
  ///
  /// In zh, this message translates to:
  /// **'按标题、ID 或分类搜索故事'**
  String get devBoardSearchStoriesHint;

  /// No description provided for @devBoardSearchNoMatches.
  ///
  /// In zh, this message translates to:
  /// **'没有匹配的故事'**
  String get devBoardSearchNoMatches;

  /// No description provided for @devBoardToggleTheme.
  ///
  /// In zh, this message translates to:
  /// **'主题'**
  String get devBoardToggleTheme;

  /// No description provided for @devBoardToggleLocale.
  ///
  /// In zh, this message translates to:
  /// **'语言'**
  String get devBoardToggleLocale;

  /// No description provided for @devStoryTitleCoreButtons.
  ///
  /// In zh, this message translates to:
  /// **'核心 · 按钮与操作'**
  String get devStoryTitleCoreButtons;

  /// No description provided for @devStoryTitleCoreBadges.
  ///
  /// In zh, this message translates to:
  /// **'核心 · 徽章与头像'**
  String get devStoryTitleCoreBadges;

  /// No description provided for @devStoryTitleCoreForms.
  ///
  /// In zh, this message translates to:
  /// **'核心 · 表单与输入'**
  String get devStoryTitleCoreForms;

  /// No description provided for @devStoryTitleCoreNavigation.
  ///
  /// In zh, this message translates to:
  /// **'核心 · 导航与控件'**
  String get devStoryTitleCoreNavigation;

  /// No description provided for @devStoryTitleCoreContainers.
  ///
  /// In zh, this message translates to:
  /// **'核心 · 容器与空状态'**
  String get devStoryTitleCoreContainers;

  /// No description provided for @devStoryTitleMotionStates.
  ///
  /// In zh, this message translates to:
  /// **'动效 · 状态过渡'**
  String get devStoryTitleMotionStates;

  /// No description provided for @devStoryTitleMotionReveal.
  ///
  /// In zh, this message translates to:
  /// **'动效 · 显隐与错落'**
  String get devStoryTitleMotionReveal;

  /// No description provided for @devStoryTitleMotionCurves.
  ///
  /// In zh, this message translates to:
  /// **'动效 · 曲线与弹簧'**
  String get devStoryTitleMotionCurves;

  /// No description provided for @devStoryTitleLayoutOverlaysTokens.
  ///
  /// In zh, this message translates to:
  /// **'布局 · 浮层与令牌'**
  String get devStoryTitleLayoutOverlaysTokens;

  /// No description provided for @devStoryTitleLayoutChrome.
  ///
  /// In zh, this message translates to:
  /// **'布局 · 标题栏与悬浮坞'**
  String get devStoryTitleLayoutChrome;

  /// No description provided for @devStoryTitleLayoutMediaDialogs.
  ///
  /// In zh, this message translates to:
  /// **'布局 · 媒体与弹窗'**
  String get devStoryTitleLayoutMediaDialogs;

  /// No description provided for @devStoryTitleLayoutSurfaceDropdowns.
  ///
  /// In zh, this message translates to:
  /// **'布局 · 材质与下拉框'**
  String get devStoryTitleLayoutSurfaceDropdowns;

  /// No description provided for @devStoryTitleLayoutPanGestures.
  ///
  /// In zh, this message translates to:
  /// **'布局 · 平移与缩放手势'**
  String get devStoryTitleLayoutPanGestures;

  /// No description provided for @devStoryTitleLayoutViewportHud.
  ///
  /// In zh, this message translates to:
  /// **'布局 · 视口调试浮层'**
  String get devStoryTitleLayoutViewportHud;

  /// No description provided for @devStoryTitleSharedCloudSync.
  ///
  /// In zh, this message translates to:
  /// **'共享 · 云同步与横幅'**
  String get devStoryTitleSharedCloudSync;

  /// No description provided for @devStoryTitleSharedOnboardingSteps.
  ///
  /// In zh, this message translates to:
  /// **'共享 · 引导步骤轨道'**
  String get devStoryTitleSharedOnboardingSteps;

  /// No description provided for @devStoryTitleSharedOnboardingCloudSync.
  ///
  /// In zh, this message translates to:
  /// **'引导 · 云同步步骤'**
  String get devStoryTitleSharedOnboardingCloudSync;

  /// No description provided for @devStoryTitleSharedOnboardingDrawing.
  ///
  /// In zh, this message translates to:
  /// **'引导 · 绘图引擎步骤'**
  String get devStoryTitleSharedOnboardingDrawing;

  /// No description provided for @devStoryTitleSharedOnboardingLlm.
  ///
  /// In zh, this message translates to:
  /// **'引导 · AI 模型步骤'**
  String get devStoryTitleSharedOnboardingLlm;

  /// No description provided for @devStoryTitleSettingsBillUsage.
  ///
  /// In zh, this message translates to:
  /// **'设置 · 账单与用量'**
  String get devStoryTitleSettingsBillUsage;

  /// No description provided for @devStoryTitleSettingsModelsRailDock.
  ///
  /// In zh, this message translates to:
  /// **'设置 · 模型、侧栏与底坞'**
  String get devStoryTitleSettingsModelsRailDock;

  /// No description provided for @devStoryTitleSettingsSkillCard.
  ///
  /// In zh, this message translates to:
  /// **'设置 · 技能卡片'**
  String get devStoryTitleSettingsSkillCard;

  /// No description provided for @devStoryTitleSettingsToolCard.
  ///
  /// In zh, this message translates to:
  /// **'设置 · 工具卡片'**
  String get devStoryTitleSettingsToolCard;

  /// No description provided for @devStoryTitleSettingsImageSaveTemplate.
  ///
  /// In zh, this message translates to:
  /// **'设置 · 图片保存路径模板'**
  String get devStoryTitleSettingsImageSaveTemplate;

  /// No description provided for @devStoryTitleStudioChatSurfaces.
  ///
  /// In zh, this message translates to:
  /// **'工作台 · 对话分支、报错与操作栏'**
  String get devStoryTitleStudioChatSurfaces;

  /// No description provided for @devStoryTitleStudioAgentProcessTimeline.
  ///
  /// In zh, this message translates to:
  /// **'工作台 · Agent 过程时间线'**
  String get devStoryTitleStudioAgentProcessTimeline;

  /// No description provided for @devStoryTitleStudioInpaint.
  ///
  /// In zh, this message translates to:
  /// **'工作台 · 局部重绘控件'**
  String get devStoryTitleStudioInpaint;

  /// No description provided for @devStoryTitleStudioRewindGraph.
  ///
  /// In zh, this message translates to:
  /// **'工作台 · 对话回溯图谱'**
  String get devStoryTitleStudioRewindGraph;

  /// No description provided for @devStoryTitleStudioControlsLibrary.
  ///
  /// In zh, this message translates to:
  /// **'工作台 · 控件与词库'**
  String get devStoryTitleStudioControlsLibrary;

  /// No description provided for @devStoryTitleStudioPromptInboxCard.
  ///
  /// In zh, this message translates to:
  /// **'工作台 · 词库待整理卡片'**
  String get devStoryTitleStudioPromptInboxCard;

  /// No description provided for @devStoryTitleStudioTagAutocompleteCard.
  ///
  /// In zh, this message translates to:
  /// **'工作台 · 标签补全浮卡'**
  String get devStoryTitleStudioTagAutocompleteCard;

  /// No description provided for @devStoryTitleStudioSessionBoard.
  ///
  /// In zh, this message translates to:
  /// **'工作台 · 会话与画板'**
  String get devStoryTitleStudioSessionBoard;

  /// No description provided for @devStoryTitleStudioTourCoachCard.
  ///
  /// In zh, this message translates to:
  /// **'工作台 · 新手导览卡片'**
  String get devStoryTitleStudioTourCoachCard;

  /// No description provided for @tokenInspectorShadowScaleBadge.
  ///
  /// In zh, this message translates to:
  /// **'阴影 {scale}×'**
  String tokenInspectorShadowScaleBadge(String scale);

  /// No description provided for @tokenInspectorTapToToggle.
  ///
  /// In zh, this message translates to:
  /// **'点击切换实时调试覆写'**
  String get tokenInspectorTapToToggle;

  /// No description provided for @tokenInspectorWcagFail.
  ///
  /// In zh, this message translates to:
  /// **'未通过'**
  String get tokenInspectorWcagFail;

  /// No description provided for @tokenInspectorSectionChromeColors.
  ///
  /// In zh, this message translates to:
  /// **'AppChromeColors 固定铬件色 ({count})'**
  String tokenInspectorSectionChromeColors(int count);

  /// No description provided for @tokenInspectorSectionBreakpoints.
  ///
  /// In zh, this message translates to:
  /// **'响应式布局断点 ({count})'**
  String tokenInspectorSectionBreakpoints(int count);

  /// No description provided for @tokenInspectorCurrentViewport.
  ///
  /// In zh, this message translates to:
  /// **'当前视口宽度：{width}dp'**
  String tokenInspectorCurrentViewport(String width);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
