import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_cloud_sync_step.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_step_rail.dart';

@DevStory(
  id: 'shared.onboarding_cloud_sync',
  category: DevStoryCategory.shared,
  title: 'Onboarding · Cloud Sync Step',
  subtitle: 'onboarding/widgets/onboarding_cloud_sync_step.dart',
  icon: Icons.cloud_sync_outlined,
  width: 560,
  estimatedHeight: 680,
  order: 25,
)
Widget buildOnboardingCloudSyncStepStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _OnboardingCloudSyncStepStory(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

class _OnboardingCloudSyncStepStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _OnboardingCloudSyncStepStory({required this.triggerAllEpoch});

  @override
  State<_OnboardingCloudSyncStepStory> createState() =>
      _OnboardingCloudSyncStepStoryState();
}

class _OnboardingCloudSyncStepStoryState
    extends State<_OnboardingCloudSyncStepStory> {
  final TextEditingController _endpointController = TextEditingController(
    text: 'https://sync.example.workers.dev',
  );
  final TextEditingController _tokenController = TextEditingController(
    text: 'demo-sync-token',
  );
  final TextEditingController _namespaceController = TextEditingController(
    text: 'default',
  );
  final TextEditingController _e2eeController = TextEditingController();

  OnboardingCloudSyncIntent _intent = OnboardingCloudSyncIntent.existing;
  bool _secretsE2ee = true;
  bool _restored = false;
  String? _statusMessage;
  OnboardingNoticeTone _statusTone = OnboardingNoticeTone.info;

  @override
  void didUpdateWidget(covariant _OnboardingCloudSyncStepStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      const values = OnboardingCloudSyncIntent.values;
      setState(() {
        _intent = values[(_intent.index + 1) % values.length];
      });
    }
  }

  @override
  void dispose() {
    _endpointController.dispose();
    _tokenController.dispose();
    _namespaceController.dispose();
    _e2eeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return OnboardingCloudSyncStep(
      intent: _intent,
      endpointController: _endpointController,
      tokenController: _tokenController,
      namespaceController: _namespaceController,
      e2eePassphraseController: _e2eeController,
      secretsE2ee: _secretsE2ee,
      isTesting: false,
      isRestoring: false,
      restoredSuccessfully: _restored,
      deployedSuccessfully: false,
      statusMessage: _statusMessage,
      statusTone: _statusTone,
      onIntentChanged: (value) => setState(() => _intent = value),
      onSecretsE2eeChanged: (value) => setState(() => _secretsE2ee = value),
      onTestConnection: () => setState(() {
        _statusTone = OnboardingNoticeTone.success;
        _statusMessage = 'Connection verified (demo)';
      }),
      onRestoreFromCloud: () => setState(() {
        _restored = true;
        _statusTone = OnboardingNoticeTone.success;
        _statusMessage = 'Restored workspace snapshot (demo)';
      }),
      onOpenAutoDeploy: () => showAppToast(
        context,
        message: 'Open Cloudflare Worker auto-deploy wizard',
        tone: AppToastTone.info,
      ),
      onEnterStudioNow: () => showAppToast(
        context,
        message: 'Enter Studio immediately',
        tone: AppToastTone.success,
      ),
    );
  }
}
