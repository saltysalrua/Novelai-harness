import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/shared/widgets/cloud_sync/cloud_sync_diff_dialog.dart';
import 'package:novelai_harness/ui/shared/widgets/cloud_sync/cloud_sync_shared.dart';
import 'package:novelai_harness/ui/shared/widgets/cloud_sync/cloudflare_worker_manager_dialog.dart';
import 'package:novelai_harness/ui/shared/widgets/prompt_organizer_category_selector.dart';

@DevStory(
  id: 'shared.cloud_sync',
  category: DevStoryCategory.shared,
  title: 'CloudSync & Category Organizer',
  subtitle: 'ui/shared/widgets/cloud_sync/*',
  icon: Icons.cloud_sync_outlined,
  estimatedHeight: 920,
  order: 10,
)
Widget buildSharedCloudSyncStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _SharedCloudSyncStory(triggerAllEpoch: storyContext.triggerAllEpoch);
}

class _SharedCloudSyncStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _SharedCloudSyncStory({required this.triggerAllEpoch});

  @override
  State<_SharedCloudSyncStory> createState() => _SharedCloudSyncStoryState();
}

class _SharedCloudSyncStoryState extends State<_SharedCloudSyncStory>
    with DevStoryTriggerMixin<_SharedCloudSyncStory> {
  bool _isSyncing = false;
  int _conflictCount = 1;
  CloudSyncWorkerVersionStatus _workerVersionStatus =
      CloudSyncWorkerVersionStatus.updateAvailable;
  Set<String> _excludedCategories = <String>{'other'};
  Timer? _syncDemoTimer;

  static final List<CloudSyncDiffItem> _demoDiffItems = <CloudSyncDiffItem>[
    CloudSyncDiffItem(
      id: 'diff_conflict_1',
      scope: CloudSyncScope.promptLibrary,
      itemKey: 'sunset-rooftop',
      title: 'Sunset Rooftop Preset',
      subtitle: 'Modified on both local & remote',
      action: CloudSyncDiffAction.conflict,
      localSummary: 'steps: 28, cfg: 5.5',
      remoteSummary: 'steps: 32, cfg: 6.0',
      fieldDiffs: const [
        CloudSyncFieldDiff(field: 'steps', localValue: '28', remoteValue: '32'),
        CloudSyncFieldDiff(field: 'cfg', localValue: '5.5', remoteValue: '6.0'),
      ],
      localUpdatedAt: DateTime(2026, 4, 15, 14, 28),
      remoteUpdatedAt: DateTime(2026, 4, 15, 14, 29),
      defaultResolution: CloudSyncResolution.keepLocal,
    ),
    CloudSyncDiffItem(
      id: 'diff_upload_1',
      scope: CloudSyncScope.preferences,
      itemKey: 'theme.shadowScale',
      title: 'Appearance Preferences',
      subtitle: 'Local newer than cloud',
      action: CloudSyncDiffAction.upload,
      localSummary: 'shadowScale: 1.0',
      defaultResolution: CloudSyncResolution.keepLocal,
    ),
  ];

  static final CloudSyncPlan _demoPlan = CloudSyncPlan(
    mode: PromptLibrarySyncMode.merge,
    items: _demoDiffItems,
    warnings: const ['1 conflict requires review before merge.'],
    workerProtocolVersion: 2,
    httpRequests: 2,
    dailyRequestsUsed: 128,
    dailyRequestBudget: 1000,
    generatedAt: DateTime(2026, 4, 15, 14, 30),
  );

  static final List<CloudSyncHistoryRecord> _demoHistory =
      <CloudSyncHistoryRecord>[
        CloudSyncHistoryRecord(
          id: 'hist_1',
          syncedAt: DateTime(2026, 4, 15, 14, 30),
          mode: PromptLibrarySyncMode.merge,
          isAuto: false,
          httpRequests: 3,
          uploadedBlobs: 1,
          downloadedBlobs: 2,
          pushedCount: 4,
          pulledCount: 9,
          deletedLocalCount: 0,
          deletedRemoteCount: 1,
          conflictResolvedCount: 1,
          skippedCount: 0,
          items: _demoDiffItems,
        ),
        CloudSyncHistoryRecord(
          id: 'hist_2',
          syncedAt: DateTime(2026, 4, 15, 10, 15),
          mode: PromptLibrarySyncMode.merge,
          isAuto: true,
          httpRequests: 1,
          uploadedBlobs: 0,
          downloadedBlobs: 1,
          pushedCount: 1,
          pulledCount: 2,
          deletedLocalCount: 0,
          deletedRemoteCount: 0,
          conflictResolvedCount: 0,
          skippedCount: 0,
        ),
      ];

  CloudSyncWorkerVersionCheck get _demoWorkerVersionCheck =>
      switch (_workerVersionStatus) {
        CloudSyncWorkerVersionStatus.unknown =>
          const CloudSyncWorkerVersionCheck(
            status: CloudSyncWorkerVersionStatus.unknown,
            remoteProtocolVersion: 0,
            remoteVersion: '',
            remoteBuildHash: '',
          ),
        CloudSyncWorkerVersionStatus.upToDate =>
          CloudSyncWorkerVersionCheck.evaluate(
            remoteProtocolVersion: CloudflareWorkerBundle.protocolVersion,
            remoteVersion: CloudflareWorkerBundle.workerVersion,
            remoteBuildHash: CloudflareWorkerBundle.workerBuildHash,
          ),
        CloudSyncWorkerVersionStatus.updateAvailable =>
          CloudSyncWorkerVersionCheck.evaluate(
            remoteProtocolVersion: 2,
            remoteVersion: '2.0.0',
            remoteBuildHash: '',
          ),
        CloudSyncWorkerVersionStatus.remoteNewer =>
          const CloudSyncWorkerVersionCheck(
            status: CloudSyncWorkerVersionStatus.remoteNewer,
            remoteProtocolVersion: CloudflareWorkerBundle.protocolVersion + 1,
            remoteVersion: '9.9.0',
            remoteBuildHash: 'remote-newer-hash',
          ),
      };

  Future<void> _openWorkerManagerDemoModal() {
    final check = _demoWorkerVersionCheck;
    return CloudflareWorkerManagerDialog.show(
      context,
      initialVersionCheck: check,
      initialMode:
          _workerVersionStatus == CloudSyncWorkerVersionStatus.updateAvailable
          ? CloudflareWorkerManagerMode.upgrade
          : CloudflareWorkerManagerMode.bootstrap,
      canCheckRemoteVersion: true,
      initialEndpoint: 'https://novelai-prompt-library-sync.demo.workers.dev',
      initialNamespace: 'default',
      inferredScriptName: 'novelai-prompt-library-sync',
      onLoadProfile: () async => const CloudflareDeployProfile(
        accountId: 'demo-account-001',
        scriptName: 'novelai-prompt-library-sync',
        databaseName: 'prompt_library_sync',
      ),
      onSaveProfile: (_) async {},
      onClearSavedToken: () async {},
      onCheckVersion: () async => CloudSyncHealth(
        protocolVersion: check.remoteProtocolVersion == 0
            ? CloudflareWorkerBundle.protocolVersion
            : check.remoteProtocolVersion,
        workerVersion: check.remoteVersion,
        workerBuildHash: check.remoteBuildHash,
        capabilities: const <String>['batch_v2', 'schema_auto_bootstrap'],
        namespace: 'default',
        revision: 12,
        activeEntries: 42,
        tombstoneEntries: 1,
        blobCount: 8,
        blobBytes: 1024 * 512,
        scopes: const <CloudSyncScope, CloudSyncScopeHealth>{},
        serverTime: DateTime.now().toUtc(),
      ),
      onLoadAccounts: (_) async => const <CloudflareAccountInfo>[
        CloudflareAccountInfo(id: 'demo-account-001', name: 'Demo Account'),
      ],
      onInspectAccount: ({required apiToken, required accountId}) async =>
          const CloudflareAccountOverview(
            accountId: 'demo-account-001',
            workersSubdomain: 'demo-sub',
            scripts: <CloudflareWorkerScriptInfo>[
              CloudflareWorkerScriptInfo(id: 'novelai-prompt-library-sync'),
            ],
            databases: <CloudflareD1DatabaseInfo>[
              CloudflareD1DatabaseInfo(
                uuid: 'demo-d1-uuid',
                name: 'prompt_library_sync',
              ),
            ],
          ),
      onUpgradeWorker:
          ({
            required apiToken,
            required accountId,
            required scriptName,
            onStage,
          }) async {
            onStage?.call(CloudflareWorkerDeployStage.uploadingScript);
            await Future<void>.delayed(AppMotionDurations.fast);
            onStage?.call(CloudflareWorkerDeployStage.verifyingHealth);
            await Future<void>.delayed(AppMotionDurations.staggerExit);
            if (mounted) {
              setState(
                () => _workerVersionStatus =
                    CloudSyncWorkerVersionStatus.upToDate,
              );
            }
            return CloudflareWorkerDeployResult(
              accountId: accountId,
              scriptName: scriptName,
              endpoint: 'https://$scriptName.demo-sub.workers.dev',
              health: CloudSyncHealth(
                protocolVersion: CloudflareWorkerBundle.protocolVersion,
                workerVersion: CloudflareWorkerBundle.workerVersion,
                workerBuildHash: CloudflareWorkerBundle.workerBuildHash,
                capabilities: const <String>['batch_v2'],
                namespace: 'default',
                revision: 12,
                activeEntries: 42,
                tombstoneEntries: 0,
                blobCount: 8,
                blobBytes: 1024 * 512,
                scopes: const <CloudSyncScope, CloudSyncScopeHealth>{},
                serverTime: DateTime.now().toUtc(),
              ),
            );
          },
      onBootstrapWorker:
          ({
            required apiToken,
            required accountId,
            required scriptName,
            required syncToken,
            required databaseName,
            existingDatabaseId,
            registerSubdomain,
            onStage,
          }) async {
            onStage?.call(CloudflareWorkerDeployStage.preparingDatabase);
            await Future<void>.delayed(AppMotionDurations.staggerExit);
            onStage?.call(CloudflareWorkerDeployStage.uploadingScript);
            await Future<void>.delayed(AppMotionDurations.staggerExit);
            if (mounted) {
              setState(
                () => _workerVersionStatus =
                    CloudSyncWorkerVersionStatus.upToDate,
              );
            }
            return CloudflareWorkerDeployResult(
              accountId: accountId,
              scriptName: scriptName,
              endpoint: 'https://$scriptName.demo-sub.workers.dev',
              syncToken: syncToken,
              databaseId: existingDatabaseId ?? 'demo-new-d1-uuid',
              databaseName: databaseName,
              createdNewDatabase: existingDatabaseId == null,
            );
          },
      onGenerateSyncToken: () => 'demo-generated-sync-token-0123456789abcdef',
    );
  }

  Future<void> _openFullHistoryModal() {
    return AppDialogScaffold.show<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AppDialogScaffold(
        title: 'CloudSyncHistoryView (Full)',
        width: 760,
        maxHeight: 540,
        minimalChrome: true,
        onClose: () => Navigator.of(ctx).pop(),
        body: SizedBox(
          height: 440,
          child: CloudSyncHistoryView(history: _demoHistory),
        ),
      ),
    );
  }

  @override
  int get storyTriggerAllEpoch => widget.triggerAllEpoch;

  @override
  void onStoryTriggerAll() {
    const statuses = CloudSyncWorkerVersionStatus.values;
    setState(() {
      _workerVersionStatus =
          statuses[(_workerVersionStatus.index + 1) % statuses.length];
    });
    _runSyncDemo();
  }

  @override
  void dispose() {
    _syncDemoTimer?.cancel();
    super.dispose();
  }

  void _runSyncDemo() {
    _syncDemoTimer?.cancel();
    setState(() => _isSyncing = true);
    _syncDemoTimer = Timer(AppMotionDurations.scrollbarFadeDelay, () {
      if (!mounted) return;
      setState(() {
        _isSyncing = false;
        _conflictCount = _conflictCount == 0 ? 1 : 0;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeveloperSectionLabel(
          title: 'CloudSyncStatusCard',
          trailing: AppActionButton(
            label: _isSyncing ? 'Syncing' : 'Simulate',
            stableLabels: const <String>['Simulate', 'Syncing'],
            variant: AppActionButtonVariant.ghost,
            onPressed: _runSyncDemo,
          ),
        ),
        AppSegmentedPillBar<CloudSyncWorkerVersionStatus>(
          selectedValue: _workerVersionStatus,
          variant: AppPillVariant.soft,
          scrollable: true,
          items: [
            AppSegmentedItem(
              value: CloudSyncWorkerVersionStatus.unknown,
              label: l10n.devBoardWorkerStatusUnknown,
            ),
            AppSegmentedItem(
              value: CloudSyncWorkerVersionStatus.upToDate,
              label: l10n.devBoardWorkerStatusUpToDate,
            ),
            AppSegmentedItem(
              value: CloudSyncWorkerVersionStatus.updateAvailable,
              label: l10n.devBoardWorkerStatusUpdateAvailable,
            ),
            AppSegmentedItem(
              value: CloudSyncWorkerVersionStatus.remoteNewer,
              label: l10n.devBoardWorkerStatusRemoteNewer,
            ),
          ],
          onValueChanged: (next) => setState(() => _workerVersionStatus = next),
        ),
        const SizedBox(height: AppSpacing.xsSm),
        CloudSyncStatusCard(
          isReady: true,
          isSyncing: _isSyncing,
          syncStage: _isSyncing ? 'Pulling remote snapshots…' : null,
          hostLabel: 'sync.example.workers.dev',
          lastSyncAt: DateTime(2026, 4, 15, 14, 30),
          dailyRequestsUsed: 128,
          dailyRequestBudget: 1000,
          pendingConflictCount: _conflictCount,
          e2eeActive: true,
          statusMessage: 'Delta sync healthy',
          workerVersionCheck: _demoWorkerVersionCheck,
          onManageWorker: () => unawaited(_openWorkerManagerDemoModal()),
          onResolveConflicts: () => setState(() => _conflictCount = 0),
          embedded: true,
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'CloudSyncDeltaSummary & CloudSyncWarningBanner',
        ),
        const CloudSyncDeltaSummary(
          pushed: 4,
          pulled: 9,
          deleted: 1,
          runSpacing: AppSpacing.xs,
        ),
        const SizedBox(height: AppSpacing.sm),
        const CloudSyncWarningBanner(
          warnings: <String>[
            '1 local draft conflict waiting for manual merge.',
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        DeveloperSectionLabel(
          title: 'CloudSyncDiffDialog & CloudSyncHistoryView',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppActionButton(
                label: 'Diff',
                variant: AppActionButtonVariant.outlined,
                onPressed: () => unawaited(
                  CloudSyncDiffDialog.show(context, plan: _demoPlan),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              AppActionButton(
                label: 'History',
                variant: AppActionButtonVariant.tonal,
                onPressed: () => unawaited(_openFullHistoryModal()),
              ),
              const SizedBox(width: AppSpacing.xs),
              AppActionButton(
                label: 'Worker',
                variant: AppActionButtonVariant.outlined,
                onPressed: () => unawaited(_openWorkerManagerDemoModal()),
              ),
            ],
          ),
        ),
        Container(
          height: 180,
          decoration: BoxDecoration(
            color: context.colors.elevatedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
          ),
          clipBehavior: Clip.antiAlias,
          child: CloudSyncHistoryView(history: _demoHistory, compact: true),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'PromptOrganizerCategorySelector'),
        PromptOrganizerCategorySelector(
          excludedCategories: _excludedCategories,
          onToggleCategory: (category) {
            setState(() {
              final next = Set<String>.of(_excludedCategories);
              if (!next.add(category)) {
                next.remove(category);
              }
              _excludedCategories = next;
            });
          },
        ),
      ],
    );
  }
}
