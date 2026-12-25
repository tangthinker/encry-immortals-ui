import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/app_paths.dart';
import '../core/app_preferences.dart';
import '../core/backup_schedule.dart';
import '../core/command_queue.dart';
import '../core/core_exit_code.dart';
import '../core/core_models.dart';
import '../core/core_result.dart';
import '../core/core_runtime.dart';
import '../core/core_locator.dart';
import '../core/instance_lock.dart';
import '../core/lock_inspector.dart';
import '../core/onboarding_service.dart';
import '../core/platform_service.dart';
import '../core/profile.dart';
import '../core/profile_store.dart';
import '../core/schedule_run_log.dart';
import '../core/vault_session.dart';
import '../core/vault_settings.dart';
import '../core/workspace_store.dart';
import 'app_updates.dart';

enum AppPhase { starting, alreadyRunning, failed, onboarding, locked, unlocked }

enum WorkspaceSetupMode { create, import }

class UnlockOutcome {
  const UnlockOutcome({required this.success, this.result, this.message});

  final bool success;
  final CoreResult? result;
  final String? message;
}

class WorkspaceScheduleState {
  const WorkspaceScheduleState({
    required this.workspace,
    required this.profile,
    required this.isActive,
    required this.isUnlocked,
    required this.isRunning,
    required this.runs,
    this.loadError,
    this.storageError,
  });

  final WorkspaceInfo workspace;
  final Profile? profile;
  final bool isActive;
  final bool isUnlocked;
  final bool isRunning;
  final List<ScheduledBackupRun> runs;
  final String? loadError;
  final String? storageError;

  String get workspaceId => workspace.id;
  String get name => profile?.name ?? workspace.name;
  BackupSchedule get schedule => profile?.schedule ?? const BackupSchedule();
  bool get isEnabled => schedule.isEnabled;
  DateTime? get nextRunAt => schedule.nextRunAt;
  DateTime? get lastRunAt => schedule.lastRunAt;
  String? get lastError => schedule.lastError;
  bool get isCorrupt => profile == null && loadError != null;

  bool isOverdueLocked([DateTime? now]) {
    final next = nextRunAt;
    if (!isEnabled || isUnlocked || next == null) return false;
    return !next.toLocal().isAfter(now ?? DateTime.now());
  }

  bool isDueNow([DateTime? now]) {
    final next = nextRunAt;
    if (!isEnabled || !isUnlocked || next == null) return false;
    return !next.toLocal().isAfter(now ?? DateTime.now());
  }
}

class AppController extends ChangeNotifier {
  AppController({
    required this.paths,
    WorkspaceStore? workspaceStore,
    AppPreferencesStore? preferencesStore,
    AppUpdates? updates,
    this.exitProcess = exit,
    CommandQueue? queue,
    CoreRuntimeLoader? runtimeLoader,
    DateTime Function()? clock,
    this.platform = const PlatformService(),
    bool acquireInstanceLock = true,
    bool allowEnvironmentOverride = kDebugMode,
  }) : workspaceStore = workspaceStore ?? WorkspaceStore(paths),
       preferencesStore = preferencesStore ?? AppPreferencesStore(paths),
       updates = updates ?? AppUpdates.desktop(),
       queue = queue ?? CommandQueue(),
       // ignore: prefer_initializing_formals
       _runtimeLoader = runtimeLoader,
       _clock = clock ?? DateTime.now,
       // ignore: prefer_initializing_formals
       _acquireInstanceLock = acquireInstanceLock,
       // ignore: prefer_initializing_formals
       _allowEnvironmentOverride = allowEnvironmentOverride;

  final AppPaths paths;
  final WorkspaceStore workspaceStore;
  final AppPreferencesStore preferencesStore;
  final AppUpdates updates;
  final void Function(int) exitProcess;
  final CommandQueue queue;
  final PlatformService platform;

  final CoreRuntimeLoader? _runtimeLoader;
  final DateTime Function() _clock;
  final bool _acquireInstanceLock;
  final bool _allowEnvironmentOverride;

  DateTime _now() => _clock();

  AppPhase _phase = AppPhase.starting;
  CoreRuntime? _runtime;
  final Map<String, Profile> _profiles = <String, Profile>{};
  final Map<String, String> _profileLoadErrors = <String, String>{};
  final Map<String, VaultSession> _sessions = <String, VaultSession>{};
  final Map<String, ScheduleRunLog> _scheduleRunsByWorkspace =
      <String, ScheduleRunLog>{};
  final Map<String, String> _scheduleStorageErrors = <String, String>{};
  VaultStatus? _previewStatus;
  TargetLockInfo? _targetLock;
  String? _startupError;
  String? _unlockError;
  CoreExitCode? _unlockExit;
  bool _unlocking = false;
  bool _disposed = false;
  int _dataRevision = 0;
  int _refreshRevision = 0;
  int _workspaceRevision = 0;
  InstanceLock? _instanceLock;
  AppThemeMode _themeMode = AppThemeMode.light;
  bool _minimizeToTrayOnClose = true;
  bool _showDockIcon = true;
  Future<void> Function()? onBeforeQuit;
  Future<void> Function(String message)? onAutomaticUpdateError;
  bool _quitting = false;
  Timer? _scheduleTimer;
  String? _runningScheduledWorkspaceId;
  String? _lastScheduledBackupWorkspaceId;
  bool _checkingSchedule = false;
  int _scheduledBackupRevision = 0;
  String? _lastScheduledBackupMessage;
  WorkspaceSetupMode? _workspaceSetupMode;

  String? get _activeWorkspaceId => workspaceStore.activeWorkspace?.id;

  AppPhase get phase => _phase;
  ProfileStore get profileStore => workspaceStore.requireActiveStore();
  List<WorkspaceInfo> get workspaces => workspaceStore.workspaces;
  WorkspaceInfo? get activeWorkspace => workspaceStore.activeWorkspace;
  WorkspaceSetupMode? get workspaceSetupMode => _workspaceSetupMode;
  bool get hasWorkspaces => workspaceStore.hasWorkspaces;
  bool get hasDraftWorkspace => workspaceStore.hasDraft;
  AppPaths? get activeWorkspacePaths => workspaceStore.activePaths;
  CoreRuntime? get runtime => _runtime;
  Profile? get profile =>
      _activeWorkspaceId == null ? null : _profiles[_activeWorkspaceId!];
  VaultSession? get session =>
      _activeWorkspaceId == null ? null : _sessions[_activeWorkspaceId!];
  VaultStatus? get previewStatus => _previewStatus;
  TargetLockInfo? get targetLock => _targetLock;
  String? get startupError => _startupError;
  String? get unlockError => _unlockError;
  CoreExitCode? get unlockExit => _unlockExit;
  bool get unlocking => _unlocking;
  int get dataRevision => _dataRevision;
  int get refreshRevision => _refreshRevision;
  int get workspaceRevision => _workspaceRevision;
  AppThemeMode get themeMode => _themeMode;
  bool get minimizeToTrayOnClose => _minimizeToTrayOnClose;
  bool get showDockIcon => _showDockIcon;
  BackupSchedule get backupSchedule =>
      profile?.schedule ?? const BackupSchedule();
  DateTime? get nextScheduledBackup => backupSchedule.nextRunAt;
  bool get scheduledBackupRunning => _runningScheduledWorkspaceId != null;
  String? get runningScheduledWorkspaceId => _runningScheduledWorkspaceId;
  String? get lastScheduledBackupWorkspaceId => _lastScheduledBackupWorkspaceId;
  int get scheduledBackupRevision => _scheduledBackupRevision;
  String? get lastScheduledBackupMessage => _lastScheduledBackupMessage;
  List<ScheduledBackupRun> get scheduledBackupRuns => _activeWorkspaceId == null
      ? const []
      : (_scheduleRunsByWorkspace[_activeWorkspaceId!]?.runs ?? const []);
  String? get scheduleStorageError => _activeWorkspaceId == null
      ? null
      : _scheduleStorageErrors[_activeWorkspaceId!];
  bool get isBusy => queue.isBusy;
  bool get hasInstanceLock => _instanceLock != null;
  bool get canRestartForUpdate =>
      updates.ready &&
      !_quitting &&
      !queue.isBusy &&
      !scheduledBackupRunning &&
      !_unlocking;

  bool isWorkspaceUnlocked(String workspaceId) =>
      _sessions[workspaceId]?.isUnlocked ?? false;

  bool isWorkspaceScheduleRunning(String workspaceId) =>
      _runningScheduledWorkspaceId == workspaceId;

  WorkspaceScheduleState? scheduleStateFor(String workspaceId) {
    WorkspaceInfo? target;
    for (final workspace in workspaces) {
      if (workspace.id == workspaceId) {
        target = workspace;
        break;
      }
    }
    if (target == null) return null;
    return _buildScheduleState(target);
  }

  WorkspaceScheduleState _buildScheduleState(WorkspaceInfo workspace) {
    final id = workspace.id;
    return WorkspaceScheduleState(
      workspace: workspace,
      profile: _profiles[id],
      isActive: id == _activeWorkspaceId,
      isUnlocked: isWorkspaceUnlocked(id),
      isRunning: isWorkspaceScheduleRunning(id),
      runs: _scheduleRunsByWorkspace[id]?.runs ?? const [],
      loadError: _profileLoadErrors[id],
      storageError: _scheduleStorageErrors[id],
    );
  }

  List<WorkspaceScheduleState> get workspaceSchedules => List.unmodifiable([
    for (final workspace in workspaces) _buildScheduleState(workspace),
  ]);

  int get unlockedWorkspaceCount {
    var count = 0;
    for (final workspace in workspaces) {
      if (isWorkspaceUnlocked(workspace.id)) count++;
    }
    return count;
  }

  int get enabledScheduleCount {
    var count = 0;
    for (final workspace in workspaces) {
      if (_profiles[workspace.id]?.schedule.isEnabled == true) count++;
    }
    return count;
  }

  int get armedScheduleCount {
    var count = 0;
    for (final workspace in workspaces) {
      if (_profiles[workspace.id]?.schedule.isEnabled == true &&
          isWorkspaceUnlocked(workspace.id)) {
        count++;
      }
    }
    return count;
  }

  int get overdueLockedScheduleCount {
    final now = _now();
    var count = 0;
    for (final state in workspaceSchedules) {
      if (state.isOverdueLocked(now)) count++;
    }
    return count;
  }

  String? get coreVersion => _runtime?.version;
  CoreBinary? get binary => _runtime?.binary;
  CoreIntegrityResult? get integrity => _runtime?.integrity;

  Future<void> initialize() async {
    _phase = AppPhase.starting;
    _startupError = null;
    _notify();
    try {
      await paths.ensure();
      if (_acquireInstanceLock && _instanceLock == null) {
        _instanceLock = await InstanceLock.acquire(paths.instanceLockFile);
        if (_instanceLock == null) {
          _phase = AppPhase.alreadyRunning;
          _notify();
          return;
        }
      }
      await workspaceStore.initialize();
      final prefs = await preferencesStore.load();
      _themeMode = prefs.themeMode;
      _minimizeToTrayOnClose = prefs.minimizeToTrayOnClose;
      _showDockIcon = prefs.showDockIcon;
      updates.configure(prefs.updateMode);

      _runtime = await (_runtimeLoader ?? _loadRuntime)();
      await _loadAllWorkspaces();
      await _syncActiveWorkspace();
    } catch (error) {
      _startupError = _friendlyError(error);
      _phase = AppPhase.failed;
    }
    _syncScheduleTimer();
    _notify();
    unawaited(_checkScheduledBackups());
  }

  Future<void> _loadAllWorkspaces() async {
    final currentIds = {for (final workspace in workspaces) workspace.id};
    final removedIds = [
      for (final id in {
        ..._profiles.keys,
        ..._sessions.keys,
        ..._profileLoadErrors.keys,
        ..._scheduleRunsByWorkspace.keys,
        ..._scheduleStorageErrors.keys,
      })
        if (!currentIds.contains(id)) id,
    ];
    for (final id in removedIds) {
      _sessions.remove(id)?.lock();
      _profiles.remove(id);
      _profileLoadErrors.remove(id);
      _scheduleRunsByWorkspace.remove(id);
      _scheduleStorageErrors.remove(id);
    }

    for (final workspace in workspaces) {
      await _loadWorkspaceEntry(workspace);
    }
  }

  Future<void> _loadWorkspaceEntry(WorkspaceInfo workspace) async {
    final id = workspace.id;
    final store = ProfileStore(workspace.paths);
    try {
      var loaded = await store.load();
      if (loaded == null) {
        _sessions.remove(id)?.lock();
        _profiles.remove(id);
        _scheduleRunsByWorkspace.remove(id);
        _scheduleStorageErrors.remove(id);
        _profileLoadErrors[id] = '工作区缺少 profile.json';
        return;
      }
      if (!loaded.vaultInitialized) {
        _sessions.remove(id)?.lock();
        _profiles.remove(id);
        _scheduleRunsByWorkspace.remove(id);
        _scheduleStorageErrors.remove(id);
        _profileLoadErrors[id] = '本地控制平面缺少 vault.meta：${loaded.vaultDir}';
        return;
      }
      if (loaded.schedule.isEnabled && loaded.schedule.nextRunAt == null) {
        final next = loaded.schedule.nextAfter(_now());
        if (next != null) {
          loaded = loaded.copyWith(
            schedule: loaded.schedule.copyWith(
              nextRunAt: next,
              clearLastError: true,
            ),
          );
          try {
            await store.save(loaded);
          } catch (_) {
            // 定时计划不应阻塞启动；内存中的 nextRunAt 仍可使用。
          }
        }
      }
      _profiles[id] = loaded;
      _profileLoadErrors.remove(id);
      final runtime = _runtime;
      if (runtime != null) {
        final existing = _sessions[id];
        if (existing != null) {
          existing.updateProfile(loaded);
        } else {
          _sessions[id] = VaultSession(
            gateway: runtime.gateway,
            profile: loaded,
            queue: queue,
          );
        }
      }
      await _loadScheduleRunsFor(workspace);
    } catch (error) {
      _sessions.remove(id)?.lock();
      _profiles.remove(id);
      _profileLoadErrors[id] = _friendlyError(error);
    }
  }

  Future<void> _syncActiveWorkspace() async {
    _previewStatus = null;
    _targetLock = null;
    _unlockError = null;
    _unlockExit = null;

    if (workspaceStore.hasDraft || workspaceStore.activeWorkspace == null) {
      _phase = AppPhase.onboarding;
      return;
    }

    final active = workspaceStore.activeWorkspace!;
    final loadError = _profileLoadErrors[active.id];
    final loaded = _profiles[active.id];
    if (loadError != null || loaded == null) {
      throw ProfileStoreException(loadError ?? '无法加载当前工作区。');
    }

    final runtime = _runtime;
    if (runtime == null) {
      throw const WorkspaceStoreException('核心 sidecar 不可用，无法打开工作区。');
    }
    _sessions.putIfAbsent(
      active.id,
      () => VaultSession(
        gateway: runtime.gateway,
        profile: loaded,
        queue: queue,
      ),
    );
    await _loadPreviewStatus();
    await refreshTargetLock();
    await workspaceStore.refreshActiveMetadata(loaded);
    _phase = isWorkspaceUnlocked(active.id)
        ? AppPhase.unlocked
        : AppPhase.locked;
  }

  Future<CoreRuntime> _loadRuntime() {
    return CoreRuntime.load(
      allowEnvironmentOverride: _allowEnvironmentOverride,
    );
  }

  Future<void> retryStartup() async {
    if (queue.isBusy) return;
    _scheduleTimer?.cancel();
    _scheduleTimer = null;
    for (final session in _sessions.values) {
      session.lock();
    }
    _sessions.clear();
    _profiles.clear();
    _profileLoadErrors.clear();
    _scheduleRunsByWorkspace.clear();
    _scheduleStorageErrors.clear();
    _runningScheduledWorkspaceId = null;
    _lastScheduledBackupWorkspaceId = null;
    _lastScheduledBackupMessage = null;
    await initialize();
  }

  Future<OnboardingResult> createVault({
    required String sourceRoot,
    required String targetDir,
    required String password,
    VaultSettings settings = const VaultSettings(),
    OnboardingLog? onLog,
    OnboardingStepListener? onStep,
  }) async {
    final runtime = _runtime;
    if (runtime == null) {
      return const OnboardingResult(
        success: false,
        steps: [],
        error: '核心 sidecar 不可用，无法创建库。',
      );
    }
    final integrityError = await _integrityError();
    if (integrityError != null) {
      return OnboardingResult(
        success: false,
        steps: const [],
        error: integrityError,
      );
    }
    final activePaths = workspaceStore.activePaths;
    final store = workspaceStore.activeStore;
    if (activePaths == null || store == null) {
      return const OnboardingResult(
        success: false,
        steps: [],
        error: '没有可用于创建的工作区目录。',
      );
    }
    final service = OnboardingService(
      gateway: runtime.gateway,
      paths: activePaths,
      store: store,
      queue: queue,
    );
    final result = await service.create(
      sourceRoot: sourceRoot,
      targetDir: targetDir,
      password: password,
      settings: settings,
      onLog: onLog,
      onStep: onStep,
    );
    if (result.success && result.profile != null) {
      try {
        await workspaceStore.commitDraft(result.profile!);
        _workspaceSetupMode = null;
        final committedId = workspaceStore.activeWorkspace?.id;
        if (committedId != null) {
          _profiles[committedId] = result.profile!;
          _profileLoadErrors.remove(committedId);
          _scheduleRunsByWorkspace[committedId] = const ScheduleRunLog();
          _scheduleStorageErrors.remove(committedId);
          _sessions[committedId] = VaultSession(
            gateway: runtime.gateway,
            profile: result.profile!,
            queue: queue,
          );
        }
      } catch (error) {
        return OnboardingResult(
          success: false,
          steps: result.steps,
          error: '工作区已创建，但保存工作区索引失败：$error',
          profile: result.profile,
          key: result.key,
        );
      }
    }
    return result;
  }

  Future<OnboardingResult> joinVault({
    required String sourceRoot,
    required String targetDir,
    required String armorKey,
    required String password,
    VaultSettings settings = const VaultSettings(),
    OnboardingLog? onLog,
    OnboardingStepListener? onStep,
  }) async {
    final runtime = _runtime;
    if (runtime == null) {
      return const OnboardingResult(
        success: false,
        steps: [],
        error: '核心 sidecar 不可用，无法加入库。',
      );
    }
    final integrityError = await _integrityError();
    if (integrityError != null) {
      return OnboardingResult(
        success: false,
        steps: const [],
        error: integrityError,
      );
    }
    final activePaths = workspaceStore.activePaths;
    final store = workspaceStore.activeStore;
    if (activePaths == null || store == null) {
      return const OnboardingResult(
        success: false,
        steps: [],
        error: '没有可用于导入的工作区目录。',
      );
    }
    final service = OnboardingService(
      gateway: runtime.gateway,
      paths: activePaths,
      store: store,
      queue: queue,
    );
    final result = await service.join(
      sourceRoot: sourceRoot,
      targetDir: targetDir,
      armorKey: armorKey,
      password: password,
      settings: settings,
      onLog: onLog,
      onStep: onStep,
    );
    if (result.success && result.profile != null) {
      try {
        await workspaceStore.commitDraft(result.profile!);
        _workspaceSetupMode = null;
        final committedId = workspaceStore.activeWorkspace?.id;
        if (committedId != null) {
          _profiles[committedId] = result.profile!;
          _profileLoadErrors.remove(committedId);
          _scheduleRunsByWorkspace[committedId] = const ScheduleRunLog();
          _scheduleStorageErrors.remove(committedId);
          _sessions[committedId] = VaultSession(
            gateway: runtime.gateway,
            profile: result.profile!,
            queue: queue,
          );
        }
      } catch (error) {
        return OnboardingResult(
          success: false,
          steps: result.steps,
          error: '工作区已导入，但保存工作区索引失败：$error',
          profile: result.profile,
          key: result.key,
        );
      }
    }
    return result;
  }

  /// 在 onboarding 成功页点击“进入应用”后调用：建立会话并解锁。
  Future<UnlockOutcome> activateProfile(
    Profile profile,
    String password,
  ) async {
    final runtime = _runtime;
    if (runtime == null) {
      return const UnlockOutcome(success: false, message: '核心 sidecar 不可用。');
    }
    if (workspaceStore.hasDraft) {
      try {
        await workspaceStore.commitDraft(profile);
      } catch (error) {
        return UnlockOutcome(success: false, message: '保存工作区索引失败：$error');
      }
    }
    _workspaceSetupMode = null;
    await workspaceStore.refreshActiveMetadata(profile);
    final active = workspaceStore.activeWorkspace;
    if (active == null) {
      return const UnlockOutcome(success: false, message: '没有活动工作区。');
    }
    _profiles[active.id] = profile;
    _profileLoadErrors.remove(active.id);
    await _loadScheduleRunsFor(active);
    final existing = _sessions[active.id];
    if (existing != null) {
      existing.updateProfile(profile);
    } else {
      _sessions[active.id] = VaultSession(
        gateway: runtime.gateway,
        profile: profile,
        queue: queue,
      );
    }
    final outcome = await unlock(password);
    if (outcome.success) {
      _workspaceRevision++;
      _phase = AppPhase.unlocked;
      _unlockError = null;
      _unlockExit = null;
      _syncScheduleTimer();
      _notify();
    }
    return outcome;
  }

  Future<UnlockOutcome> unlock(String password) async {
    final activeId = _activeWorkspaceId;
    final current = activeId == null ? null : _profiles[activeId];
    final currentSession = activeId == null ? null : _sessions[activeId];
    if (activeId == null || current == null || currentSession == null) {
      return const UnlockOutcome(success: false, message: '没有可解锁的 profile。');
    }
    _unlocking = true;
    _unlockError = null;
    _unlockExit = null;
    _notify();
    try {
      final integrityError = await _integrityError();
      if (integrityError != null) {
        _unlockError = integrityError;
        return UnlockOutcome(success: false, message: integrityError);
      }
      final result = await currentSession.unlock(
        password,
        queueLabel: workspaces.length > 1 ? '解锁 · ${current.name}' : '解锁',
      );
      final ok =
          result.isSuccess && !result.protocolError && result.jsonList != null;
      if (ok) {
        _phase = AppPhase.unlocked;
        _unlockError = null;
        _unlockExit = null;
        _syncScheduleTimer();
        unawaited(_checkScheduledBackups());
      } else {
        _unlockError = _resultMessage(result);
        _unlockExit = result.exit;
      }
      return UnlockOutcome(
        success: ok,
        result: result,
        message: ok ? null : _unlockError,
      );
    } catch (error) {
      _unlockError = '$error';
      return UnlockOutcome(success: false, message: _unlockError);
    } finally {
      _unlocking = false;
      _notify();
    }
  }

  Future<UnlockOutcome> unlockWorkspace(
    String workspaceId,
    String password,
  ) async {
    if (workspaceId == _activeWorkspaceId) {
      return unlock(password);
    }
    if (queue.isBusy || _unlocking) {
      return const UnlockOutcome(
        success: false,
        message: '命令运行中，结束后再解锁工作区。',
      );
    }
    final current = _profiles[workspaceId];
    final targetSession = _sessions[workspaceId];
    if (current == null || targetSession == null) {
      final loadError = _profileLoadErrors[workspaceId];
      return UnlockOutcome(
        success: false,
        message: loadError ?? '找不到指定工作区的配置。',
      );
    }
    if (targetSession.isUnlocked) {
      return const UnlockOutcome(success: true);
    }
    _unlocking = true;
    _notify();
    try {
      final integrityError = await _integrityError();
      if (integrityError != null) {
        return UnlockOutcome(success: false, message: integrityError);
      }
      final result = await targetSession.unlock(
        password,
        queueLabel: '解锁 · ${current.name}',
      );
      final ok =
          result.isSuccess && !result.protocolError && result.jsonList != null;
      if (ok) {
        _syncScheduleTimer();
        unawaited(_checkScheduledBackups());
        return UnlockOutcome(success: true, result: result);
      }
      return UnlockOutcome(
        success: false,
        result: result,
        message: _resultMessage(result),
      );
    } catch (error) {
      return UnlockOutcome(success: false, message: '$error');
    } finally {
      _unlocking = false;
      _notify();
    }
  }

  bool lock() {
    if (queue.isBusy) return false;
    final activeId = _activeWorkspaceId;
    if (activeId != null) {
      return lockWorkspace(activeId);
    }
    _phase = AppPhase.locked;
    _unlockError = null;
    _unlockExit = null;
    _syncScheduleTimer();
    _notify();
    return true;
  }

  bool lockWorkspace(String workspaceId) {
    if (queue.isBusy) return false;
    _sessions[workspaceId]?.lock();
    if (workspaceId == _activeWorkspaceId) {
      _phase = AppPhase.locked;
      _unlockError = null;
      _unlockExit = null;
    }
    _syncScheduleTimer();
    _notify();
    return true;
  }

  bool lockAll() {
    if (queue.isBusy) return false;
    for (final item in _sessions.values) {
      item.lock();
    }
    if (_activeWorkspaceId != null && _phase == AppPhase.unlocked) {
      _phase = AppPhase.locked;
      _unlockError = null;
      _unlockExit = null;
    }
    _syncScheduleTimer();
    _notify();
    return true;
  }

  void markDataChanged() {
    _dataRevision++;
    _notify();
  }

  void requestRefresh() {
    _refreshRevision++;
    _notify();
  }

  Future<void> refreshPreviewStatus() async {
    await _loadPreviewStatus();
    await refreshTargetLock();
    _notify();
  }

  Future<void> refreshTargetLock() async {
    final current = profile;
    if (current == null) {
      _targetLock = null;
      return;
    }
    try {
      _targetLock = await TargetLockInfo.inspect(current.targetDir);
    } catch (_) {
      _targetLock = null;
    }
    _notify();
  }

  Future<void> _loadPreviewStatus() async {
    final currentSession = session;
    if (currentSession == null) return;
    try {
      final result = await currentSession.status();
      final map = result.jsonMap;
      if (result.isSuccess && map != null) {
        _previewStatus = VaultStatus.fromJson(map);
      }
    } catch (_) {
      _previewStatus = null;
    }
  }

  AppPreferences get _currentPreferences => AppPreferences(
    themeMode: _themeMode,
    minimizeToTrayOnClose: _minimizeToTrayOnClose,
    showDockIcon: _showDockIcon,
    updateMode: updates.mode,
  );

  Future<void> setUpdateMode(UpdateMode mode) async {
    if (updates.mode == mode || _quitting) return;
    await preferencesStore.save(_currentPreferences.copyWith(updateMode: mode));
    updates.configure(mode);
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    if (_themeMode == mode) return;
    final previous = _themeMode;
    _themeMode = mode;
    _notify();
    try {
      await preferencesStore.save(_currentPreferences);
    } catch (error) {
      _themeMode = previous;
      _notify();
      throw StateError('无法保存外观设置：$error');
    }
  }

  Future<void> setMinimizeToTrayOnClose(bool enabled) async {
    if (_minimizeToTrayOnClose == enabled) return;
    final previous = _minimizeToTrayOnClose;
    _minimizeToTrayOnClose = enabled;
    _notify();
    try {
      await preferencesStore.save(_currentPreferences);
    } catch (error) {
      _minimizeToTrayOnClose = previous;
      _notify();
      throw StateError('无法保存托盘设置：$error');
    }
  }

  Future<void> setShowDockIcon(bool visible) async {
    if (_showDockIcon == visible) return;
    final previous = _showDockIcon;
    _showDockIcon = visible;
    _notify();
    try {
      await preferencesStore.save(_currentPreferences);
    } catch (error) {
      _showDockIcon = previous;
      _notify();
      throw StateError('无法保存任务栏图标设置：$error');
    }
  }

  Future<void> updateVaultSettings(VaultSettings settings) async {
    if (queue.isBusy) throw StateError('运行中的命令结束后才能修改参数。');
    final activeId = _activeWorkspaceId;
    final current = activeId == null ? null : _profiles[activeId];
    if (activeId == null || current == null) {
      throw StateError('没有活动 profile。');
    }
    final error = settings.validate();
    if (error != null) throw ArgumentError(error);
    final updated = current.copyWith(settings: settings);
    await profileStore.saveWithConfig(updated);
    _profiles[activeId] = updated;
    _sessions[activeId]?.updateProfile(updated);
    _notify();
  }

  Future<void> updateBackupSchedule(BackupSchedule schedule) async {
    final activeId = _activeWorkspaceId;
    if (activeId == null || _profiles[activeId] == null) {
      throw StateError('没有活动 profile。');
    }
    await updateBackupScheduleFor(activeId, schedule);
  }

  Future<void> updateBackupScheduleFor(
    String workspaceId,
    BackupSchedule schedule,
  ) async {
    if (_runningScheduledWorkspaceId == workspaceId) {
      throw StateError('该工作区的定时备份正在运行，结束后再修改计划。');
    }
    WorkspaceInfo? workspace;
    for (final item in workspaces) {
      if (item.id == workspaceId) {
        workspace = item;
        break;
      }
    }
    final current = _profiles[workspaceId];
    if (workspace == null || current == null) {
      throw StateError('找不到指定工作区或配置不可用。');
    }
    final error = schedule.validate();
    if (error != null) throw ArgumentError(error);
    final next = schedule.isEnabled ? schedule.nextAfter(_now()) : null;
    final normalized = schedule.copyWith(
      nextRunAt: next,
      clearNextRunAt: next == null,
      clearLastError: true,
    );
    final updated = current.copyWith(schedule: normalized);
    await ProfileStore(workspace.paths).save(updated);
    _profiles[workspaceId] = updated;
    _sessions[workspaceId]?.updateProfile(updated);
    _syncScheduleTimer();
    _notify();
    unawaited(_checkScheduledBackups());
  }

  void _syncScheduleTimer() {
    final anyEnabled = _profiles.values.any((item) => item.schedule.isEnabled);
    if (!anyEnabled) {
      _scheduleTimer?.cancel();
      _scheduleTimer = null;
      return;
    }
    _scheduleTimer ??= Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(_checkScheduledBackups());
    });
  }

  @visibleForTesting
  Future<void> checkScheduledBackupsNow() => _checkScheduledBackups();

  Future<void> _checkScheduledBackups() async {
    if (_disposed ||
        _quitting ||
        _checkingSchedule ||
        _runningScheduledWorkspaceId != null) {
      return;
    }
    if (_phase == AppPhase.starting ||
        _phase == AppPhase.alreadyRunning ||
        _phase == AppPhase.failed ||
        _phase == AppPhase.onboarding) {
      return;
    }
    if (queue.isBusy) return;

    _checkingSchedule = true;
    try {
      final attempted = <String>{};
      while (!_disposed && !_quitting) {
        if (_phase == AppPhase.onboarding ||
            _phase == AppPhase.failed ||
            queue.isBusy) {
          break;
        }
        final nextId = _pickNextDueWorkspace(_now(), attempted);
        if (nextId == null) break;
        attempted.add(nextId);
        await _runScheduledBackupFor(nextId);
      }
    } finally {
      _checkingSchedule = false;
    }
  }

  String? _pickNextDueWorkspace(DateTime now, Set<String> attempted) {
    final due = <(WorkspaceInfo, DateTime)>[];
    for (final workspace in workspaces) {
      final id = workspace.id;
      if (attempted.contains(id)) continue;
      final current = _profiles[id];
      final targetSession = _sessions[id];
      if (current == null ||
          targetSession == null ||
          !targetSession.isUnlocked) {
        continue;
      }
      final schedule = current.schedule;
      final next = schedule.nextRunAt;
      if (!schedule.isEnabled || next == null) continue;
      final nextLocal = next.toLocal();
      if (nextLocal.isAfter(now)) continue;
      due.add((workspace, nextLocal));
    }
    if (due.isEmpty) return null;
    due.sort((a, b) {
      final byDue = a.$2.compareTo(b.$2);
      if (byDue != 0) return byDue;
      final byName = a.$1.name.compareTo(b.$1.name);
      if (byName != 0) return byName;
      return a.$1.id.compareTo(b.$1.id);
    });
    return due.first.$1.id;
  }

  Future<void> _runScheduledBackupFor(String workspaceId) async {
    WorkspaceInfo? workspace;
    for (final item in workspaces) {
      if (item.id == workspaceId) {
        workspace = item;
        break;
      }
    }
    final current = _profiles[workspaceId];
    final targetSession = _sessions[workspaceId];
    if (workspace == null ||
        current == null ||
        targetSession == null ||
        !targetSession.isUnlocked) {
      return;
    }
    final schedule = current.schedule;

    _runningScheduledWorkspaceId = workspaceId;
    _scheduleStorageErrors.remove(workspaceId);
    _notify();

    final startedAt = _now();
    final logLines = <String>['▶ 定时备份开始'];
    var message = '';
    try {
      CoreResult result;
      try {
        result = await targetSession.backup(
          message: '定时备份',
          queueLabel: '定时备份 · ${current.name}',
          onStderr: (line) {
            logLines.add(line);
            if (logLines.length > ScheduledBackupRun.maxLogLines) {
              logLines.removeRange(
                0,
                logLines.length - ScheduledBackupRun.maxLogLines,
              );
            }
          },
        );
      } catch (error) {
        if (_disposed) return;
        final completed = _now();
        message = '定时备份失败 · $error';
        await _recordScheduledRunFor(
          workspace,
          ScheduledBackupRun(
            startedAt: startedAt,
            finishedAt: completed,
            outcome: ScheduledBackupOutcome.failure,
            message: message,
            detail: '$error',
            log: ScheduledBackupRun.clampLog([...logLines, '✗ 定时备份异常：$error']),
          ),
        );
        await _persistScheduleAfterRunFor(
          workspace,
          schedule,
          completed,
          error: '$error',
        );
        return;
      }
      if (_disposed) return;

      final completed = _now();
      if (result.isSuccess) {
        if (workspaceId == _activeWorkspaceId) {
          await _loadPreviewStatus();
          await refreshTargetLock();
          _dataRevision++;
        }
        BackupSummary? summary;
        try {
          summary = result.jsonMap == null
              ? null
              : BackupSummary.fromJson(result.jsonMap!);
        } catch (_) {
          summary = null;
        }
        message = summary == null ? '定时备份完成' : '定时备份完成 · seq ${summary.seq}';
        await _recordScheduledRunFor(
          workspace,
          ScheduledBackupRun(
            startedAt: startedAt,
            finishedAt: completed,
            outcome: ScheduledBackupOutcome.success,
            message: message,
            exitCode: result.exitCode,
            seq: summary?.seq,
            log: ScheduledBackupRun.clampLog([...logLines, '✓ $message']),
          ),
        );
        await _persistScheduleAfterRunFor(workspace, schedule, completed);
      } else {
        final error = _resultMessage(result);
        message = '定时备份失败 · ${result.exit.label}';
        await _recordScheduledRunFor(
          workspace,
          ScheduledBackupRun(
            startedAt: startedAt,
            finishedAt: completed,
            outcome: ScheduledBackupOutcome.failure,
            message: message,
            exitCode: result.exitCode,
            detail: error,
            log: ScheduledBackupRun.clampLog([
              ...logLines,
              '✗ ${result.exit.label}（exit ${result.exitCode}）',
              ...error.split('\n'),
            ]),
          ),
        );
        await _persistScheduleAfterRunFor(
          workspace,
          schedule,
          completed,
          error: error,
        );
      }
    } finally {
      if (!_disposed) {
        _runningScheduledWorkspaceId = null;
        _lastScheduledBackupWorkspaceId = workspaceId;
        _lastScheduledBackupMessage = workspaces.length > 1
            ? '${current.name} · $message'
            : message;
        _scheduledBackupRevision++;
        _notify();
      }
    }
  }

  Future<void> _recordScheduledRunFor(
    WorkspaceInfo workspace,
    ScheduledBackupRun run,
  ) async {
    final id = workspace.id;
    final current = _scheduleRunsByWorkspace[id] ?? const ScheduleRunLog();
    final updated = current.add(run);
    _scheduleRunsByWorkspace[id] = updated;
    _notify();
    final store = ScheduleRunLogStore(workspace.paths);
    try {
      await store.save(updated);
    } catch (error) {
      _scheduleStorageErrors[id] = '无法写入定时备份执行记录：$error';
      _notify();
    }
  }

  Future<void> _persistScheduleAfterRunFor(
    WorkspaceInfo workspace,
    BackupSchedule schedule,
    DateTime completed, {
    String? error,
  }) async {
    final id = workspace.id;
    final nextSchedule = schedule.copyWith(
      lastRunAt: completed,
      nextRunAt: schedule.nextAfter(completed),
      lastError: error,
      clearLastError: error == null,
    );
    final current = _profiles[id];
    if (current == null) return;
    final updated = current.copyWith(schedule: nextSchedule);
    _profiles[id] = updated;
    _sessions[id]?.updateProfile(updated);
    _notify();
    try {
      await ProfileStore(workspace.paths).save(updated);
    } catch (failure) {
      _scheduleStorageErrors[id] = '无法保存定时计划状态：$failure';
      _notify();
    }
  }

  Future<void> _loadScheduleRunsFor(WorkspaceInfo workspace) async {
    final store = ScheduleRunLogStore(workspace.paths);
    try {
      _scheduleRunsByWorkspace[workspace.id] = await store.load();
      _scheduleStorageErrors.remove(workspace.id);
    } catch (error) {
      _scheduleRunsByWorkspace.putIfAbsent(
        workspace.id,
        () => const ScheduleRunLog(),
      );
      _scheduleStorageErrors[workspace.id] = '无法读取定时备份执行记录：$error';
    }
  }

  Future<void> updateSessionLimit(int mib) async {
    final current = profile;
    if (current == null) throw StateError('没有活动 profile。');
    await updateVaultSettings(current.settings.copyWith(sessionMaxMib: mib));
  }

  Future<void> forgetProfile() => resetLocalConfig();

  /// 删除本地 profile/config/控制平面；TargetDir 与其他备份数据不受影响。
  Future<void> resetLocalConfig() async {
    if (queue.isBusy) throw StateError('运行中的命令结束后才能移除配置。');
    final removedId = _activeWorkspaceId;
    if (removedId != null) {
      _sessions.remove(removedId)?.lock();
      _profiles.remove(removedId);
      _profileLoadErrors.remove(removedId);
      _scheduleRunsByWorkspace.remove(removedId);
      _scheduleStorageErrors.remove(removedId);
    }
    _previewStatus = null;
    _targetLock = null;
    _unlockError = null;
    _unlockExit = null;
    _workspaceSetupMode = null;
    await workspaceStore.forgetActive();
    if (_runtime == null) {
      _phase = AppPhase.failed;
      _startupError = '本地配置已移除，但核心 sidecar 仍不可用。';
    } else {
      final nextActive = workspaceStore.activeWorkspace;
      if (nextActive != null &&
          !_profiles.containsKey(nextActive.id) &&
          !_profileLoadErrors.containsKey(nextActive.id)) {
        await _loadWorkspaceEntry(nextActive);
      }
      await _syncActiveWorkspace();
      _startupError = null;
    }
    _workspaceRevision++;
    _syncScheduleTimer();
    _notify();
    unawaited(_checkScheduledBackups());
  }

  Future<void> beginWorkspaceSetup(WorkspaceSetupMode mode) async {
    if (queue.isBusy || _unlocking) {
      throw StateError('运行中的命令结束后才能切换工作区。');
    }
    _previewStatus = null;
    _targetLock = null;
    _unlockError = null;
    _unlockExit = null;
    await workspaceStore.beginDraft();
    _workspaceSetupMode = mode;
    _startupError = null;
    _workspaceRevision++;
    _phase = AppPhase.onboarding;
    _notify();
  }

  Future<void> cancelWorkspaceSetup() async {
    if (queue.isBusy) throw StateError('运行中的命令结束后才能返回。');
    _workspaceSetupMode = null;
    if (workspaceStore.hasDraft) {
      await workspaceStore.cancelDraft();
    }
    _previewStatus = null;
    _targetLock = null;
    _unlockError = null;
    _unlockExit = null;
    try {
      final active = workspaceStore.activeWorkspace;
      if (active != null &&
          !_profiles.containsKey(active.id) &&
          !_profileLoadErrors.containsKey(active.id)) {
        await _loadWorkspaceEntry(active);
      }
      await _syncActiveWorkspace();
      _startupError = null;
    } catch (error) {
      _startupError = _friendlyError(error);
      _phase = AppPhase.failed;
    }
    _workspaceRevision++;
    _syncScheduleTimer();
    _notify();
    unawaited(_checkScheduledBackups());
  }

  Future<String?> switchWorkspace(String id) async {
    if (queue.isBusy || _unlocking) return '命令运行中，结束后才能切换工作区。';
    if (workspaceStore.activeWorkspace?.id == id) return null;
    _previewStatus = null;
    _targetLock = null;
    _unlockError = null;
    _unlockExit = null;
    _workspaceSetupMode = null;
    try {
      await workspaceStore.switchTo(id);
      final target = workspaceStore.activeWorkspace;
      if (target != null &&
          (!_profiles.containsKey(target.id) ||
              _profileLoadErrors.containsKey(target.id))) {
        await _loadWorkspaceEntry(target);
      }
      await _syncActiveWorkspace();
      _startupError = null;
      _workspaceRevision++;
      _syncScheduleTimer();
      _notify();
      unawaited(_checkScheduledBackups());
      return null;
    } catch (error) {
      _startupError = _friendlyError(error);
      _phase = AppPhase.failed;
      _notify();
      return _startupError;
    }
  }

  Future<void> quit({bool force = false, bool restartForUpdate = false}) async {
    if (_quitting || (restartForUpdate && !canRestartForUpdate)) return;
    final install =
        !force &&
        canRestartForUpdate &&
        (restartForUpdate || updates.installOnQuit);
    if (queue.isBusy && !force) throw StateError('仍有命令在运行。');
    _quitting = true;
    try {
      if (install) {
        // 在第一次 await 前占用队列，避免校验和解包期间启动新的 sidecar。
        await queue.run('正在准备更新', (_) async {
          final launched = await updates.launchInstaller(
            relaunch: restartForUpdate,
          );
          if (!launched) {
            if (restartForUpdate) return;
            await onAutomaticUpdateError?.call(updates.error!);
          }
          await _finishQuit();
        });
        return;
      }
      if (queue.isBusy) {
        await queue.cancelCurrent();
        await queue.waitForIdle();
      }
      await _finishQuit();
    } finally {
      _quitting = false;
    }
  }

  Future<void> _finishQuit() async {
    for (final item in _sessions.values) {
      item.lock();
    }
    await updates.close();
    final beforeQuit = onBeforeQuit;
    if (beforeQuit != null) {
      try {
        await beforeQuit();
      } catch (_) {
        // 退出清理失败不应阻止进程结束。
      }
    }
    await _instanceLock?.release();
    _instanceLock = null;
    exitProcess(0);
  }

  Future<String?> _integrityError() async {
    final runtime = _runtime;
    if (runtime == null) return '核心 sidecar 不可用。';
    try {
      final integrity = await runtime.binary.verifyIntegrity();
      if (integrity.isAcceptable) return null;
      return 'sidecar 完整性校验失败（${integrity.status.name}），已拒绝执行。';
    } catch (error) {
      return 'sidecar 完整性校验失败：$error';
    }
  }

  String _resultMessage(CoreResult result) {
    final summary = result.errorSummary;
    final extra = summary == result.exit.label ? '' : '\n$summary';
    return '${result.exit.label}（exit ${result.exitCode}）· ${result.exit.guidance}$extra';
  }

  String _friendlyError(Object error) {
    if (error is CoreRuntimeException) return error.message;
    if (error is ProfileStoreException) return error.message;
    if (error is FileSystemException) {
      return '${error.message}：${error.path ?? ''}';
    }
    return '$error';
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    updates.dispose();
    _scheduleTimer?.cancel();
    _scheduleTimer = null;
    for (final item in _sessions.values) {
      item.lock();
    }
    queue.dispose();
    unawaited(_instanceLock?.release());
    super.dispose();
  }
}

typedef CoreRuntimeLoader = Future<CoreRuntime> Function();
