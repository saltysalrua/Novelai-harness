part of 'cloudflare_worker_manager_dialog.dart';

extension _CloudflareWorkerManagerActions
    on _CloudflareWorkerManagerDialogState {
  Future<void> _loadInitialProfile() async {
    try {
      final profile = await widget.onLoadProfile();
      if (!mounted) return;
      _applyState(() {
        if (profile.apiToken.isNotEmpty) {
          _apiTokenController.text = profile.apiToken;
        }
        if (profile.accountId.isNotEmpty) {
          _accountIdController.text = profile.accountId;
        }
        final inferred = widget.inferredScriptName?.trim() ?? '';
        if (inferred.isNotEmpty) {
          _scriptNameController.text = inferred;
        } else if (profile.scriptName.isNotEmpty) {
          _scriptNameController.text = profile.scriptName;
        }
        if (profile.databaseName.isNotEmpty) {
          _databaseNameController.text = profile.databaseName;
        }
        _saveTokenLocally = profile.saveTokenLocally;
        _hasSavedTokenOnDisk = profile.saveTokenLocally;
      });
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudflareWorkerManagerDialog',
        operation: 'loadInitialProfile',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  CloudflareDeployProfile _currentProfile() => CloudflareDeployProfile(
    apiToken: _apiTokenController.text.trim(),
    accountId: _accountIdController.text.trim(),
    scriptName: _scriptNameController.text.trim(),
    databaseName: _databaseNameController.text.trim(),
    saveTokenLocally: _saveTokenLocally,
  );

  Future<void> _persistProfileSilently() async {
    try {
      final profile = _currentProfile();
      await widget.onSaveProfile(profile);
      if (mounted) {
        _applyState(() {
          _hasSavedTokenOnDisk =
              profile.saveTokenLocally && profile.apiToken.isNotEmpty;
        });
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudflareWorkerManagerDialog',
        operation: 'persistProfileSilently',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _handleCheckVersion() async {
    final checker = widget.onCheckVersion;
    if (checker == null || _isBusy) return;
    _applyState(() {
      _checkingVersion = true;
      _feedbackMessage = null;
      _feedbackIsError = false;
    });
    try {
      final health = await checker();
      if (!mounted) return;
      _applyState(() {
        _versionCheck = health.versionCheck;
      });
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudflareWorkerManagerDialog',
        operation: 'checkVersion',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      _applyState(() {
        _feedbackMessage = DiagnosticLogger.sanitizeError(error);
        _feedbackIsError = true;
      });
    } finally {
      if (mounted) {
        _applyState(() => _checkingVersion = false);
      }
    }
  }

  Future<void> _handleLoadAccounts() async {
    final token = _apiTokenController.text.trim();
    if (token.isEmpty || _isBusy) return;
    _applyState(() {
      _loadingAccounts = true;
      _activeStage = CloudflareWorkerDeployStage.loadingAccounts;
      _feedbackMessage = null;
      _feedbackIsError = false;
    });
    try {
      final accounts = await widget.onLoadAccounts(token);
      if (!mounted) return;
      _applyState(() {
        _accounts = accounts;
        if (accounts.isNotEmpty) {
          final currentId = _accountIdController.text.trim();
          final exists = accounts.any((a) => a.id == currentId);
          if (!exists) {
            _accountIdController.text = accounts.first.id;
          }
        }
      });
      await _persistProfileSilently();
      if (mounted && _accountIdController.text.trim().isNotEmpty) {
        await _inspectCurrentAccount(silentOnStart: true);
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudflareWorkerManagerDialog',
        operation: 'loadAccounts',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      _applyState(() {
        _feedbackMessage = DiagnosticLogger.sanitizeError(error);
        _feedbackIsError = true;
      });
    } finally {
      if (mounted) {
        _applyState(() {
          _loadingAccounts = false;
          _activeStage = null;
        });
      }
    }
  }

  Future<void> _inspectCurrentAccount({bool silentOnStart = false}) async {
    final token = _apiTokenController.text.trim();
    final accountId = _accountIdController.text.trim();
    if (token.isEmpty || accountId.isEmpty) return;
    if (!silentOnStart && _isBusy) return;
    _applyState(() {
      _inspectingAccount = true;
      if (!silentOnStart) {
        _feedbackMessage = null;
        _feedbackIsError = false;
      }
    });
    try {
      final overview = await widget.onInspectAccount(
        apiToken: token,
        accountId: accountId,
      );
      if (!mounted) return;
      _applyState(() {
        _accountOverview = overview;
        if (overview.scripts.isNotEmpty) {
          final curScript = _scriptNameController.text.trim();
          if (curScript.isEmpty ||
              (_mode == CloudflareWorkerManagerMode.upgrade &&
                  !overview.scripts.any((s) => s.id == curScript))) {
            final matchingDefault = overview.scripts.where(
              (s) =>
                  s.id ==
                  _CloudflareWorkerManagerDialogState._defaultScriptName,
            );
            _scriptNameController.text = matchingDefault.isNotEmpty
                ? matchingDefault.first.id
                : overview.scripts.first.id;
          }
        }
        if (overview.databases.isNotEmpty) {
          final curDb = _selectedDatabaseId;
          if (curDb == null ||
              !overview.databases.any((d) => d.uuid == curDb)) {
            final matchingDefault = overview.databases.where(
              (d) =>
                  d.name ==
                  _CloudflareWorkerManagerDialogState._defaultDatabaseName,
            );
            _selectedDatabaseId = matchingDefault.isNotEmpty
                ? matchingDefault.first.uuid
                : overview.databases.first.uuid;
          }
        } else {
          _selectedDatabaseId = null;
          _databaseMode = _BootstrapDatabaseMode.createNew;
        }
      });
      await _persistProfileSilently();
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudflareWorkerManagerDialog',
        operation: 'inspectAccount',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      _applyState(() {
        _feedbackMessage = DiagnosticLogger.sanitizeError(error);
        _feedbackIsError = true;
      });
    } finally {
      if (mounted) {
        _applyState(() => _inspectingAccount = false);
      }
    }
  }

  Future<void> _handleClearSavedToken() async {
    if (_isBusy) return;
    try {
      await widget.onClearSavedToken();
      if (!mounted) return;
      _applyState(() {
        _saveTokenLocally = false;
        _hasSavedTokenOnDisk = false;
        _apiTokenController.clear();
      });
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudflareWorkerManagerDialog',
        operation: 'clearSavedToken',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      _applyState(() {
        _feedbackMessage = DiagnosticLogger.sanitizeError(error);
        _feedbackIsError = true;
      });
    }
  }

  Future<void> _handleExecuteAction() async {
    if (!_canExecuteAction) return;
    final l10n = context.l10n;
    final token = _apiTokenController.text.trim();
    final accountId = _accountIdController.text.trim();
    final scriptName = _scriptNameController.text.trim();

    _applyState(() {
      _deploying = true;
      _feedbackMessage = null;
      _feedbackIsError = false;
      _lastDeployResult = null;
    });

    try {
      await _persistProfileSilently();
      final CloudflareWorkerDeployResult result;
      if (_mode == CloudflareWorkerManagerMode.upgrade) {
        result = await widget.onUpgradeWorker(
          apiToken: token,
          accountId: accountId,
          scriptName: scriptName,
          onStage: (stage) {
            if (mounted) _applyState(() => _activeStage = stage);
          },
        );
      } else {
        final reuseId = _databaseMode == _BootstrapDatabaseMode.reuseExisting
            ? _selectedDatabaseId
            : null;
        final registerSub =
            (_accountOverview?.workersSubdomain == null ||
                _accountOverview!.workersSubdomain!.isEmpty)
            ? _subdomainController.text.trim()
            : null;
        result = await widget.onBootstrapWorker(
          apiToken: token,
          accountId: accountId,
          scriptName: scriptName,
          syncToken: _syncTokenController.text.trim(),
          databaseName: _databaseNameController.text.trim(),
          existingDatabaseId: reuseId,
          registerSubdomain: registerSub,
          onStage: (stage) {
            if (mounted) _applyState(() => _activeStage = stage);
          },
        );
      }

      if (widget.onDeploySucceeded != null) {
        await widget.onDeploySucceeded!(result);
      }
      if (!mounted) return;

      final successMsg = _mode == CloudflareWorkerManagerMode.upgrade
          ? l10n.cloudSyncWorkerUpgradeSuccess(
              result.health?.workerVersion ??
                  CloudflareWorkerBundle.workerVersion,
            )
          : l10n.cloudSyncWorkerBootstrapSuccess;
      final fullMsg = result.warnings.isEmpty
          ? successMsg
          : '$successMsg\n${result.warnings.join('\n')}';

      _applyState(() {
        _lastDeployResult = result;
        if (result.health != null) {
          _versionCheck = result.health!.versionCheck;
        }
        _feedbackMessage = fullMsg;
        _feedbackIsError = false;
      });
      showAppToast(
        context,
        message: successMsg,
        tone: result.warnings.isEmpty
            ? AppToastTone.success
            : AppToastTone.warning,
        duration: AppToastDurations.standard,
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudflareWorkerManagerDialog',
        operation: _mode == CloudflareWorkerManagerMode.upgrade
            ? 'upgradeWorker'
            : 'bootstrapWorker',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      _applyState(() {
        _feedbackMessage = DiagnosticLogger.sanitizeError(error);
        _feedbackIsError = true;
      });
    } finally {
      if (mounted) {
        _applyState(() {
          _deploying = false;
          _activeStage = null;
        });
      }
    }
  }
}
