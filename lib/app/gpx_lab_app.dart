import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../core/core_engine.dart';
import '../port/auth_port.dart';
import '../port/device_platform_io_port.dart';
import '../port/firebase_auth_port.dart';
import '../port/platform_io_port.dart';
import 'activity_sticker_style.dart';
import 'gpx_lab_theme.dart';
import 'health_import_sheet.dart';
import 'onboarding_screen.dart';
import 'onboarding_visuals.dart';
import 'start_screen.dart';
import 'workbench_screen.dart';

class GpxLabApp extends StatefulWidget {
  const GpxLabApp({
    super.key,
    this.platformIoPort,
    this.authPort,
    this.onboardingVisuals = const OnboardingVisuals(),
    this.platformTimeout = const Duration(seconds: 15),
    this.isolateTimeout = const Duration(seconds: 30),
    this.healthWorkoutPayloadTimeout = const Duration(seconds: 95),
    this.healthPermissionTimeout = const Duration(seconds: 65),
    this.interactiveTimeout = const Duration(minutes: 5),
  });

  final PlatformIoPort? platformIoPort;
  final AuthPort? authPort;
  final OnboardingVisuals onboardingVisuals;
  final Duration platformTimeout;
  final Duration isolateTimeout;
  final Duration healthWorkoutPayloadTimeout;
  final Duration healthPermissionTimeout;
  final Duration interactiveTimeout;

  @override
  State<GpxLabApp> createState() => _GpxLabAppState();
}

class _GpxLabAppState extends State<GpxLabApp> {
  UnitSystem _unitSystem = UnitSystem.metric;
  ThemeMode _themeMode = ThemeMode.system;

  void _applyPreferences(UnitSystem unitSystem, ThemeMode themeMode) {
    if (_unitSystem == unitSystem && _themeMode == themeMode) return;
    setState(() {
      _unitSystem = unitSystem;
      _themeMode = themeMode;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: GpxLabTheme.appName,
      themeMode: _themeMode,
      theme: GpxLabTheme.light(),
      darkTheme: GpxLabTheme.dark(),
      home: _GpxLabShell(
        platformIoPort: widget.platformIoPort ?? const DevicePlatformIoPort(),
        authPort: widget.authPort ?? FirebaseAuthPort.createDefault(),
        onboardingVisuals: widget.onboardingVisuals,
        platformTimeout: widget.platformTimeout,
        isolateTimeout: widget.isolateTimeout,
        healthWorkoutPayloadTimeout: widget.healthWorkoutPayloadTimeout,
        healthPermissionTimeout: widget.healthPermissionTimeout,
        interactiveTimeout: widget.interactiveTimeout,
        unitSystem: _unitSystem,
        themeMode: _themeMode,
        onPreferencesLoaded: _applyPreferences,
        onUnitSystemChanged: (units) => setState(() => _unitSystem = units),
        onThemeModeChanged: (mode) => setState(() => _themeMode = mode),
      ),
    );
  }
}

class _GpxLabShell extends StatefulWidget {
  const _GpxLabShell({
    required this.platformIoPort,
    required this.authPort,
    required this.onboardingVisuals,
    required this.platformTimeout,
    required this.isolateTimeout,
    required this.healthWorkoutPayloadTimeout,
    required this.healthPermissionTimeout,
    required this.interactiveTimeout,
    required this.unitSystem,
    required this.themeMode,
    required this.onPreferencesLoaded,
    required this.onUnitSystemChanged,
    required this.onThemeModeChanged,
  });

  final PlatformIoPort platformIoPort;
  final AuthPort authPort;
  final OnboardingVisuals onboardingVisuals;
  final Duration platformTimeout;
  final Duration isolateTimeout;
  final Duration healthWorkoutPayloadTimeout;
  final Duration healthPermissionTimeout;
  final Duration interactiveTimeout;
  final UnitSystem unitSystem;
  final ThemeMode themeMode;
  final void Function(UnitSystem unitSystem, ThemeMode themeMode)
  onPreferencesLoaded;
  final ValueChanged<UnitSystem> onUnitSystemChanged;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  State<_GpxLabShell> createState() => _GpxLabShellState();
}

class _GpxLabShellState extends State<_GpxLabShell> {
  ParseResult? _parseResult;
  String? _sourceFileName;
  ActivityEdit? _initialEdit;
  String? _activeSessionId;
  List<BlendSource>? _blendSources;
  BlendConfiguration? _blendConfig;
  List<StitchSource>? _stitchSources;
  List<StitchedPartInfo>? _stitchParts;
  StitchConfiguration? _stitchConfig;
  List<RecentSession> _recentSessions = const [];
  Future<void>? _initialLoadFuture;
  Future<void> _persistQueue = Future<void>.value();
  Future<void> _prefsWriteQueue = Future<void>.value();
  bool _historyLoadFailed = false;
  int _sessionSeq = 0;
  int _workbenchInstanceId = 0;
  bool _isInitialized = false;
  bool _incomingBatchHandled = false;
  bool _showOnboarding = false;
  bool _isReplayingOnboarding = false;
  bool _includeHealthStep = false;
  bool _onboardingCompleted = false;
  bool _healthConnected = false;
  late UnitSystem _currentUnitSystem = widget.unitSystem;
  late ThemeMode _currentThemeMode = widget.themeMode;
  ActivityStickerAppearance _stickerAppearance =
      const ActivityStickerAppearance();
  late AuthState _authState;
  bool _isLoading = false;
  String? _errorMessage;
  StreamSubscription<IncomingSourceBatch>? _incomingSub;
  StreamSubscription<AuthState>? _authSub;

  bool get _canPersistHistory =>
      !widget.authPort.isHistoryGatingActive || _authState.isSignedIn;

  String? get _historyAccountId =>
      widget.authPort.isHistoryGatingActive ? _authState.account?.id : null;

  @override
  void initState() {
    super.initState();
    _subscribeToAuth(widget.authPort);
    _incomingSub = widget.platformIoPort.incomingSourceBatches.listen(
      _handleIncomingBatch,
      onError: (Object e) =>
          debugPrint('Incoming files stream error: ${e.runtimeType}'),
    );
    _initialLoadFuture = _loadRecentSessions();
    _initializeShell();
  }

  @override
  void didUpdateWidget(covariant _GpxLabShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.unitSystem != widget.unitSystem) {
      _currentUnitSystem = widget.unitSystem;
    }
    if (oldWidget.themeMode != widget.themeMode) {
      _currentThemeMode = widget.themeMode;
    }
    if (oldWidget.platformIoPort != widget.platformIoPort) {
      _incomingSub?.cancel();
      _incomingSub = widget.platformIoPort.incomingSourceBatches.listen(
        _handleIncomingBatch,
        onError: (Object e) =>
            debugPrint('Incoming files stream error: ${e.runtimeType}'),
      );
      _initialLoadFuture = _loadRecentSessions();
    }
    if (oldWidget.authPort != widget.authPort) {
      _authSub?.cancel();
      _subscribeToAuth(widget.authPort);
      _initialLoadFuture = _loadRecentSessions();
    }
  }

  @override
  void dispose() {
    _incomingSub?.cancel();
    _authSub?.cancel();
    super.dispose();
  }

  void _subscribeToAuth(AuthPort authPort) {
    _authState = authPort.currentState;
    _authSub = authPort.authStateChanges.listen((nextState) {
      if (!mounted) return;
      final wasSignedIn = _authState.isSignedIn;
      final previousAccountId = _authState.account?.id;
      setState(() {
        _authState = nextState;
        if (authPort.isHistoryGatingActive && !nextState.isSignedIn) {
          _recentSessions = const [];
          _activeSessionId = null;
        } else if (authPort.isHistoryGatingActive &&
            nextState.account?.id != previousAccountId) {
          _activeSessionId = null;
        }
      });
      if (authPort.isHistoryGatingActive &&
          nextState.isSignedIn &&
          (!wasSignedIn || nextState.account?.id != previousAccountId)) {
        _initialLoadFuture = _loadRecentSessions();
      }
    }, onError: (Object e) {
      debugPrint('Auth state stream error: ${e.runtimeType}');
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Account session could not be verified. Please sign in again if needed.';
      });
    });
  }

  Future<bool> _checkHealthStepAvailable() async {
    try {
      final availability = await widget.platformIoPort
          .checkHealthAvailability()
          .timeout(widget.platformTimeout);
      return availability != HealthPlatformAvailability.unavailable;
    } catch (_) {
      return false;
    }
  }

  Future<void> _initializeShell() async {
    try {
      String? rawPrefs;
      try {
        rawPrefs = await widget.platformIoPort
            .readAppPreferences()
            .timeout(widget.platformTimeout);
      } catch (_) {
        rawPrefs = null;
      }
      if (!mounted) return;

      final prefs = CoreEngine.decodeAppPreferences(rawPrefs);
      _onboardingCompleted = prefs.onboardingCompleted;
      _healthConnected = prefs.healthConnected;
      _currentUnitSystem = prefs.unitSystem;
      _currentThemeMode = prefs.themeMode.toFlutterThemeMode();
      _stickerAppearance = ActivityStickerAppearance(
        inkMode: prefs.stickerInkMode,
        accent: prefs.stickerAccent,
        showWatermark: prefs.stickerShowWatermark,
      );
      widget.onPreferencesLoaded(_currentUnitSystem, _currentThemeMode);

      try {
        await _initialLoadFuture?.timeout(widget.platformTimeout);
      } catch (_) {
        // Recover cleanly if initial history loading fails.
      }
      if (!mounted) return;

      IncomingSourceBatch? initialBatch;
      try {
        initialBatch = await widget.platformIoPort
            .consumeInitialIncomingSources()
            .timeout(widget.platformTimeout);
      } catch (_) {
        initialBatch = null;
      }
      if (!mounted) return;

      if (initialBatch != null && !initialBatch.isEmpty) {
        setState(() {
          _isInitialized = true;
          _showOnboarding = false;
        });
        await _handleIncomingBatch(initialBatch);
        return;
      }

      if (!prefs.onboardingCompleted &&
          !_incomingBatchHandled &&
          _parseResult == null &&
          _errorMessage == null &&
          !_isLoading) {
        final includeHealth = await _checkHealthStepAvailable();
        if (!mounted) return;
        setState(() {
          _includeHealthStep = includeHealth;
          _showOnboarding = true;
          _isInitialized = true;
        });
        return;
      }

      setState(() {
        _showOnboarding = false;
        _isInitialized = true;
      });
    } finally {
      if (mounted && !_isInitialized) {
        setState(() => _isInitialized = true);
      }
    }
  }

  Future<void> _persistPreferences({
    bool? onboardingCompleted,
    bool? healthConnected,
  }) {
    final encoded = CoreEngine.encodeAppPreferences(
      AppPreferences(
        unitSystem: _currentUnitSystem,
        themeMode: _currentThemeMode.toAppThemeMode(),
        onboardingCompleted: onboardingCompleted ?? _onboardingCompleted,
        healthConnected: healthConnected ?? _healthConnected,
        stickerInkMode: _stickerAppearance.inkMode,
        stickerAccent: _stickerAppearance.accent,
        stickerShowWatermark: _stickerAppearance.showWatermark,
      ),
    );
    _prefsWriteQueue = _prefsWriteQueue.catchError((Object _) {}).then((
      _,
    ) async {
      try {
        await widget.platformIoPort
            .writeAppPreferences(encoded)
            .timeout(widget.platformTimeout);
      } catch (e) {
        // Keep queue healthy on transient disk I/O errors.
        debugPrint('Preferences persistence failed: ${e.runtimeType}');
      }
    });
    return _prefsWriteQueue;
  }

  void _handleUnitSystemChanged(UnitSystem next) {
    _currentUnitSystem = next;
    widget.onUnitSystemChanged(next);
    unawaited(_persistPreferences());
  }

  void _handleThemeModeChanged(ThemeMode next) {
    _currentThemeMode = next;
    widget.onThemeModeChanged(next);
    unawaited(_persistPreferences());
  }

  void _handleStickerAppearanceChanged(ActivityStickerAppearance next) {
    if (_stickerAppearance == next) return;
    setState(() => _stickerAppearance = next);
    unawaited(_persistPreferences());
  }

  void _handleHealthConnected() {
    if (_healthConnected) return;
    setState(() => _healthConnected = true);
    unawaited(_persistPreferences(healthConnected: true));
  }

  Future<void> _completeOrSkipOnboarding() async {
    final shouldPersistCompletion =
        !_isReplayingOnboarding || !_onboardingCompleted;
    if (shouldPersistCompletion) {
      _onboardingCompleted = true;
    }
    final latestAuthState = widget.authPort.currentState;
    final wasAbleToPersistHistory = _canPersistHistory;
    final accountChanged =
        latestAuthState.account?.id != _authState.account?.id;
    final shouldReconcileAuth =
        latestAuthState.isSignedIn &&
        (!_authState.isSignedIn || accountChanged);
    setState(() {
      if (shouldReconcileAuth) {
        _authState = latestAuthState;
      }
      _showOnboarding = false;
      _isReplayingOnboarding = false;
    });
    if (shouldReconcileAuth &&
        ((!wasAbleToPersistHistory && _canPersistHistory) ||
            (widget.authPort.isHistoryGatingActive && accountChanged))) {
      _initialLoadFuture = _loadRecentSessions();
    }
    if (shouldPersistCompletion) {
      await _persistPreferences(onboardingCompleted: true);
    }
  }

  Future<void> _startReplayOnboarding() async {
    final includeHealth = await _checkHealthStepAvailable();
    if (!mounted) return;
    setState(() {
      _isReplayingOnboarding = true;
      _includeHealthStep = includeHealth;
      _showOnboarding = true;
    });
  }

  Future<void> _loadRecentSessions() async {
    if (!_canPersistHistory) {
      _historyLoadFailed = false;
      if (mounted) {
        setState(() => _recentSessions = const []);
      } else {
        _recentSessions = const [];
      }
      return;
    }
    final targetAccountId = _historyAccountId;
    String? raw;
    var readFailed = false;
    try {
      raw = await widget.platformIoPort
          .readRecentSessionsIndex(accountId: targetAccountId)
          .timeout(widget.platformTimeout);
    } catch (_) {
      raw = null;
      readFailed = true;
    }
    if (!mounted ||
        !_canPersistHistory ||
        _historyAccountId != targetAccountId) {
      return;
    }
    if (readFailed) {
      _historyLoadFailed = true;
      setState(() => _recentSessions = const []);
      return;
    }
    if (raw == null || raw.trim().isEmpty) {
      _historyLoadFailed = false;
      setState(() => _recentSessions = const []);
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map && decoded is! List) {
        _historyLoadFailed = true;
        setState(() => _recentSessions = const []);
        return;
      }
    } catch (_) {
      _historyLoadFailed = true;
      setState(() => _recentSessions = const []);
      return;
    }
    _historyLoadFailed = false;
    setState(() {
      _recentSessions = CoreEngine.decodeRecentSessions(raw!);
    });
  }

  void _showStorageErrorSnackBar() {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text('Could not remove local files completely. Try again.'),
      ),
    );
  }

  Future<bool> _persistRecentSessions(
    List<RecentSession> nextSessions, {
    required String? accountId,
    List<RecentSession> pruned = const [],
  }) {
    final encoded = CoreEngine.encodeRecentSessions(nextSessions);
    final prunedIds = [for (final removed in pruned) removed.id];
    var succeeded = true;
    final task = _persistQueue.catchError((Object _) {}).then((_) async {
      try {
        await widget.platformIoPort
            .writeRecentSessionsIndex(encoded, accountId: accountId)
            .timeout(widget.platformTimeout);
        for (final id in prunedIds) {
          await widget.platformIoPort
              .deleteRecentSessionFiles(id, accountId: accountId)
              .timeout(widget.platformTimeout);
        }
      } catch (e) {
        succeeded = false;
        // Keep queue healthy on transient disk I/O errors so subsequent saves succeed.
        debugPrint('Recent Sessions persistence failed: ${e.runtimeType}');
      }
    });
    _persistQueue = task;
    return task.then((_) => succeeded);
  }

  static String _sanitizeStoredFileName(int index, String fileName) {
    final safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    return '${index}_${safe.isEmpty ? 'source.gpx' : safe}';
  }

  Future<String?> _recordNewSession({
    required RecentSessionMode mode,
    required List<PickedSourceFile> files,
    required ParseResult result,
    BlendConfiguration? blendConfig,
    StitchConfiguration? stitchConfig,
  }) async {
    try {
      await _initialLoadFuture?.timeout(widget.platformTimeout);
    } catch (_) {}
    if (!_canPersistHistory || _historyLoadFailed) return null;
    final targetAccountId = _historyAccountId;
    final now = DateTime.now().toUtc();
    final sessionId = 'session-${now.microsecondsSinceEpoch}-${_sessionSeq++}';
    final refs = <RecentSessionSourceRef>[];
    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      final storedName = _sanitizeStoredFileName(i, file.fileName);
      await widget.platformIoPort
          .writeRecentSessionSourceFile(
            sessionId: sessionId,
            storedFileName: storedName,
            bytes: file.bytes,
            accountId: targetAccountId,
          )
          .timeout(widget.platformTimeout);
      if (!_canPersistHistory || _historyAccountId != targetAccountId) {
        await widget.platformIoPort
            .deleteRecentSessionFiles(sessionId, accountId: targetAccountId)
            .timeout(widget.platformTimeout);
        return null;
      }
      refs.add(
        RecentSessionSourceRef(
          fileName: file.fileName,
          storedFileName: storedName,
        ),
      );
    }

    final distanceDiagnostics = CoreEngine.analyzeDistance(
      result.activity,
      isImperial: false,
    );

    if (!_canPersistHistory || _historyAccountId != targetAccountId) {
      await widget.platformIoPort
          .deleteRecentSessionFiles(sessionId, accountId: targetAccountId)
          .timeout(widget.platformTimeout);
      return null;
    }

    final session = RecentSession(
      id: sessionId,
      mode: mode,
      sources: List.unmodifiable(refs),
      title: result.activity.title,
      sportType: result.activity.sportType,
      activityStartTime: result.summary.startTime,
      distanceMeters: distanceDiagnostics.effectiveDistanceMeters,
      duration: result.summary.duration,
      createdAt: now,
      updatedAt: now,
      status: RecentSessionStatus.imported,
      blendConfig: blendConfig,
      stitchConfig: stitchConfig,
    );

    final upsertResult = CoreEngine.upsertRecentSession(
      _recentSessions,
      session,
    );
    if (mounted) {
      setState(() {
        _recentSessions = upsertResult.sessions;
      });
    } else {
      _recentSessions = upsertResult.sessions;
    }
    await _persistRecentSessions(
      upsertResult.sessions,
      accountId: targetAccountId,
      pruned: upsertResult.pruned,
    );
    return sessionId;
  }

  void _updateActiveSession(
    WorkbenchSessionSnapshot snapshot, {
    required RecentSessionStatus status,
    String? sessionId,
    ExportFormat? lastExportFormat,
    bool clearLastExportFormat = false,
  }) {
    final targetSessionId = sessionId ?? _activeSessionId;
    if (targetSessionId == _activeSessionId) {
      _initialEdit = snapshot.edit;
      if (snapshot.blendConfig != null) {
        _blendConfig = snapshot.blendConfig;
      }
      if (snapshot.stitchConfig != null) {
        _stitchConfig = snapshot.stitchConfig;
      }
    }
    if (!_canPersistHistory || _historyLoadFailed) return;
    final targetAccountId = _historyAccountId;
    if (targetSessionId == null) return;
    final idx = _recentSessions.indexWhere((s) => s.id == targetSessionId);
    if (idx == -1) return;

    final updated = _recentSessions[idx].copyWith(
      title: snapshot.title,
      sportType: snapshot.sportType,
      distanceMeters: snapshot.distanceMeters,
      duration: snapshot.duration,
      edit: snapshot.edit,
      blendConfig: snapshot.blendConfig,
      stitchConfig: snapshot.stitchConfig,
      status: status,
      lastExportFormat: lastExportFormat,
      clearLastExportFormat: clearLastExportFormat,
      updatedAt: DateTime.now().toUtc(),
    );

    final upsertResult = CoreEngine.upsertRecentSession(
      _recentSessions,
      updated,
    );
    _recentSessions = upsertResult.sessions;
    if (mounted) {
      final phase = SchedulerBinding.instance.schedulerPhase;
      if (phase == SchedulerPhase.persistentCallbacks ||
          phase == SchedulerPhase.transientCallbacks ||
          phase == SchedulerPhase.midFrameMicrotasks) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
      } else {
        setState(() {});
      }
    }
    unawaited(
      _persistRecentSessions(
        upsertResult.sessions,
        accountId: targetAccountId,
        pruned: upsertResult.pruned,
      ),
    );
  }

  void _handleSessionEdited(
    WorkbenchSessionSnapshot snapshot, {
    String? sessionId,
  }) {
    _updateActiveSession(
      snapshot,
      status: RecentSessionStatus.edited,
      sessionId: sessionId,
      clearLastExportFormat: true,
    );
  }

  Future<void> _handleActivityEnriched(
    Activity enrichedActivity,
    WorkbenchSessionSnapshot snapshot,
  ) async {
    _initialEdit = snapshot.edit;
    final currentResult = _parseResult;
    if (currentResult != null) {
      _parseResult = ParseResult(
        activity: enrichedActivity,
        summary: currentResult.summary,
        diagnostics: currentResult.diagnostics,
      );
    }
    if (!_canPersistHistory || _historyLoadFailed) return;
    final targetAccountId = _historyAccountId;
    final sessionId = _activeSessionId;
    if (sessionId == null) return;
    final idx = _recentSessions.indexWhere((s) => s.id == sessionId);
    if (idx == -1) return;

    final existing = _recentSessions[idx];
    if (existing.mode != RecentSessionMode.single) {
      _updateActiveSession(
        snapshot,
        status: RecentSessionStatus.edited,
        clearLastExportFormat: true,
      );
      return;
    }

    // Cache a lossless FIT snapshot of the enriched Activity so reopening this
    // Recent Session offline restores Heart Rate, Cadence, Calories, GPS, and
    // recorded distance intact.
    final ExportResult fitSnapshot;
    try {
      fitSnapshot = enrichedActivity.trackpoints.length <= 2000
          ? CoreEngine.exportFit(enrichedActivity, const ActivityEdit())
          : await CoreEngine.exportFitInIsolate(
              enrichedActivity,
              const ActivityEdit(),
            ).timeout(widget.isolateTimeout);
    } catch (e) {
      debugPrint('Enriched FIT snapshot export failed: ${e.runtimeType}');
      return;
    }
    if (!mounted ||
        !_canPersistHistory ||
        _historyAccountId != targetAccountId ||
        _activeSessionId != sessionId) {
      return;
    }

    final displayFileName = existing.sources.isNotEmpty
        ? existing.sources.first.fileName
        : _healthCacheFileName(enrichedActivity);
    const storedFileName = '0_enriched_health.fit';

    // Preserve full untruncated title & original description in RecentSession.edit
    // because FIT truncates titles to 32 bytes and omits descriptions.
    final preservedEdit = snapshot.edit.copyWith(
      title: snapshot.edit.title ?? enrichedActivity.title,
      description: snapshot.edit.description ?? enrichedActivity.description,
    );

    final task = _persistQueue.catchError((Object _) {}).then((_) async {
      if (!mounted ||
          !_canPersistHistory ||
          _historyAccountId != targetAccountId ||
          !_recentSessions.any((s) => s.id == sessionId)) {
        return;
      }
      try {
        await widget.platformIoPort
            .writeRecentSessionSourceFile(
              sessionId: sessionId,
              storedFileName: storedFileName,
              bytes: fitSnapshot.bytes,
              accountId: targetAccountId,
            )
            .timeout(widget.platformTimeout);
      } catch (e) {
        debugPrint('Enriched FIT write failed: ${e.runtimeType}');
        return;
      }
      if (!mounted ||
          !_canPersistHistory ||
          _historyAccountId != targetAccountId ||
          !_recentSessions.any((s) => s.id == sessionId)) {
        return;
      }

      final latestExisting = _recentSessions.firstWhere(
        (s) => s.id == sessionId,
        orElse: () => existing,
      );
      final updated = RecentSession(
        id: latestExisting.id,
        mode: RecentSessionMode.single,
        sources: List.unmodifiable([
          RecentSessionSourceRef(
            fileName: displayFileName,
            storedFileName: storedFileName,
          ),
        ]),
        title: snapshot.title,
        sportType: snapshot.sportType,
        activityStartTime: latestExisting.activityStartTime,
        distanceMeters: snapshot.distanceMeters,
        duration: snapshot.duration,
        createdAt: latestExisting.createdAt,
        updatedAt: DateTime.now().toUtc(),
        status: RecentSessionStatus.edited,
        edit: preservedEdit,
      );

      final upsertResult = CoreEngine.upsertRecentSession(
        _recentSessions,
        updated,
      );
      setState(() {
        _recentSessions = upsertResult.sessions;
      });
      try {
        await widget.platformIoPort
            .writeRecentSessionsIndex(
              CoreEngine.encodeRecentSessions(upsertResult.sessions),
              accountId: targetAccountId,
            )
            .timeout(widget.platformTimeout);
        for (final removed in upsertResult.pruned) {
          await widget.platformIoPort
              .deleteRecentSessionFiles(
                removed.id,
                accountId: targetAccountId,
              )
              .timeout(widget.platformTimeout);
        }
      } catch (e) {
        debugPrint('Recent Sessions persistence failed: ${e.runtimeType}');
      }
    });
    _persistQueue = task;
    await task;
  }

  void _handleSessionExported(
    WorkbenchSessionSnapshot snapshot,
    ExportFormat format,
  ) {
    _updateActiveSession(
      snapshot,
      status: RecentSessionStatus.exported,
      lastExportFormat: format,
    );
  }

  Future<void> _openRecentSession(RecentSession session) async {
    try {
      await _initialLoadFuture?.timeout(widget.platformTimeout);
    } catch (_) {
      // Proceed even if initial load failed or timed out.
    }
    if (!mounted || !_canPersistHistory) return;
    final openAccountId = _historyAccountId;
    bool isAborted() =>
        !mounted || !_canPersistHistory || _historyAccountId != openAccountId;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final pickedFiles = <PickedSourceFile>[];
      for (final ref in session.sources) {
        final bytes = await widget.platformIoPort
            .readRecentSessionSourceFile(
              sessionId: session.id,
              storedFileName: ref.storedFileName,
              accountId: openAccountId,
            )
            .timeout(widget.platformTimeout);
        if (isAborted()) return;
        if (bytes == null) {
          throw ActivityParseException(
            'Cached Source File "${ref.fileName}" is missing from local storage.',
          );
        }
        pickedFiles.add(PickedSourceFile(fileName: ref.fileName, bytes: bytes));
      }

      final parsedList = await _parsePickedFilesBounded(pickedFiles);
      if (isAborted()) return;

      final ParseResult nextResult;
      final String nextFileName;
      List<BlendSource>? nextBlendSources;
      BlendConfiguration? nextBlendConfig;
      List<StitchSource>? nextStitchSources;
      List<StitchedPartInfo>? nextStitchParts;
      StitchConfiguration? nextStitchConfig;

      if (session.mode == RecentSessionMode.blended &&
          pickedFiles.length >= 2) {
        final sources = <BlendSource>[
          for (var i = 0; i < pickedFiles.length; i++)
            BlendSource(
              id: 'source-$i',
              fileName: pickedFiles[i].fileName,
              activity: parsedList[i].activity,
              diagnostics: parsedList[i].diagnostics,
            ),
        ];
        final config =
            session.blendConfig ??
            CoreEngine.defaultBlendConfiguration(sources);
        final blended = await CoreEngine.blendActivitiesInIsolate(
          sources,
          config,
        ).timeout(widget.isolateTimeout);
        if (isAborted()) return;
        nextResult = blended;
        nextFileName = '${sources.length} Blended Files';
        nextBlendSources = sources;
        nextBlendConfig = config;
      } else if (session.mode == RecentSessionMode.stitched &&
          pickedFiles.length >= 2) {
        final sources = <StitchSource>[
          for (var i = 0; i < pickedFiles.length; i++)
            StitchSource(
              id: 'part-$i',
              fileName: pickedFiles[i].fileName,
              activity: parsedList[i].activity,
              diagnostics: parsedList[i].diagnostics,
            ),
        ];
        final config = session.stitchConfig ?? const StitchConfiguration();
        final stitched = await CoreEngine.stitchActivitiesInIsolate(
          sources,
          config,
        ).timeout(widget.isolateTimeout);
        if (isAborted()) return;
        nextResult = stitched.asParseResult;
        nextFileName = '${stitched.parts.length} Stitched Parts';
        nextStitchSources = sources;
        nextStitchParts = stitched.parts;
        nextStitchConfig = config;
      } else {
        nextResult = parsedList.first;
        nextFileName = pickedFiles.first.fileName;
      }

      if (isAborted()) return;
      final canPersist = !_historyLoadFailed;
      final touched = session.copyWith(updatedAt: DateTime.now().toUtc());
      final upsertResult = canPersist
          ? CoreEngine.upsertRecentSession(_recentSessions, touched)
          : null;

      setState(() {
        if (canPersist && upsertResult != null) {
          _recentSessions = upsertResult.sessions;
          _activeSessionId = session.id;
        } else {
          _activeSessionId = null;
        }
        _workbenchInstanceId++;
        _initialEdit = session.edit;
        _parseResult = nextResult;
        _sourceFileName = nextFileName;
        _blendSources = nextBlendSources;
        _blendConfig = nextBlendConfig;
        _stitchSources = nextStitchSources;
        _stitchParts = nextStitchParts;
        _stitchConfig = nextStitchConfig;
        _isLoading = false;
      });

      if (canPersist && upsertResult != null) {
        await _persistRecentSessions(
          upsertResult.sessions,
          accountId: openAccountId,
          pruned: upsertResult.pruned,
        );
      }
    } on ActivityParseException catch (e) {
      if (isAborted()) return;
      _resetToStartWithError(e.message);
    } catch (e) {
      if (isAborted()) return;
      _resetToStartWithError('Failed to reopen Recent Session: $e');
    } finally {
      if (mounted && _isLoading) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _deleteRecentSession(RecentSession session) async {
    final targetAccountId = _historyAccountId;
    try {
      await _initialLoadFuture?.timeout(widget.platformTimeout);
    } catch (_) {}
    if (!mounted ||
        !_canPersistHistory ||
        _historyAccountId != targetAccountId) {
      return;
    }
    if (!_recentSessions.any((s) => s.id == session.id)) return;
    final remaining = CoreEngine.removeRecentSession(
      _recentSessions,
      session.id,
    );
    setState(() {
      _recentSessions = remaining;
      if (_activeSessionId == session.id) {
        _activeSessionId = null;
      }
    });
    final persisted = await _persistRecentSessions(
      remaining,
      accountId: targetAccountId,
      pruned: [session],
    );
    if (!persisted) {
      _showStorageErrorSnackBar();
    }
  }

  Future<void> _clearHistory() async {
    final targetAccountId = _historyAccountId;
    try {
      await _initialLoadFuture?.timeout(widget.platformTimeout);
    } catch (_) {}
    if (!mounted ||
        !_canPersistHistory ||
        _historyAccountId != targetAccountId) {
      return;
    }
    _historyLoadFailed = false;
    setState(() {
      _recentSessions = const [];
      _activeSessionId = null;
    });
    var clearFailed = false;
    final task = _persistQueue.catchError((Object _) {}).then((_) async {
      try {
        await widget.platformIoPort
            .clearAllRecentSessionFiles(accountId: targetAccountId)
            .timeout(widget.platformTimeout);
      } catch (e) {
        clearFailed = true;
        // Keep queue healthy on transient cleanup errors.
        debugPrint('Recent Sessions clear failed: ${e.runtimeType}');
      }
    });
    _persistQueue = task;
    await task;
    if (clearFailed) {
      _showStorageErrorSnackBar();
    }
  }

  void _resetToStartWithError(
    String message, {
    bool fromIncomingBatch = false,
  }) {
    if (fromIncomingBatch) {
      _incomingBatchHandled = true;
    }
    setState(() {
      _parseResult = null;
      _sourceFileName = null;
      _initialEdit = null;
      _activeSessionId = null;
      _blendSources = null;
      _blendConfig = null;
      _stitchSources = null;
      _stitchParts = null;
      _stitchConfig = null;
      _showOnboarding = false;
      _isReplayingOnboarding = false;
      _isLoading = false;
      _errorMessage = message;
    });
  }

  static void _validateIncomingFile(PickedSourceFile picked) {
    final lower = picked.fileName.toLowerCase();
    final dotIndex = lower.lastIndexOf('.');
    if (dotIndex != -1) {
      final ext = lower.substring(dotIndex);
      if (ext != '.gpx' && ext != '.tcx' && ext != '.fit' && ext != '.kml') {
        throw ActivityParseException(
          'Unsupported file type "${picked.fileName}". '
          'GPX Lab only supports .gpx, .tcx, .fit, and .kml files.',
        );
      }
    }
  }

  Future<void> _handleIncomingBatch(IncomingSourceBatch batch) async {
    if (!mounted || batch.isEmpty) return;
    _incomingBatchHandled = true;
    if (batch.errors.isNotEmpty) {
      _resetToStartWithError(batch.errors.first, fromIncomingBatch: true);
      return;
    }

    setState(() {
      _showOnboarding = false;
      _isReplayingOnboarding = false;
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      for (final file in batch.files) {
        _validateIncomingFile(file);
      }

      if (batch.files.length == 1) {
        final picked = batch.files.single;
        final result = await _parsePickedFile(picked);
        if (!mounted) return;
        final sessionId = await _recordNewSession(
          mode: RecentSessionMode.single,
          files: [picked],
          result: result,
        );
        if (!mounted) return;
        setState(() {
          _workbenchInstanceId++;
          _parseResult = result;
          _sourceFileName = picked.fileName;
          _initialEdit = null;
          _activeSessionId = sessionId;
          _blendSources = null;
          _blendConfig = null;
          _stitchSources = null;
          _stitchParts = null;
          _stitchConfig = null;
          _isLoading = false;
        });
        return;
      }

      final parsedList = await _parsePickedFilesBounded(batch.files);
      if (!mounted) return;
      final entries = [
        for (var i = 0; i < batch.files.length; i++)
          (file: batch.files[i], parsed: parsedList[i]),
      ];
      setState(() => _isLoading = false);

      final suggestion = CoreEngine.suggestMultiFileMode(
        entries.map((e) => e.parsed.activity).toList(),
      );
      final chosen = await _showMultiFileModeDialog(
        entries.map((e) => e.file.fileName).toList(),
        suggestion,
      );
      if (!mounted || chosen == null) return;

      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });

      if (chosen == MultiFileCombinationMode.channelBlending) {
        await _applyBlendEntries(entries);
      } else {
        await _applyStitchEntries(entries);
      }
    } on ActivityParseException catch (e) {
      if (!mounted) return;
      _resetToStartWithError(e.message, fromIncomingBatch: true);
    } catch (e) {
      if (!mounted) return;
      _resetToStartWithError(
        'Failed to open shared Source File: $e',
        fromIncomingBatch: true,
      );
    } finally {
      if (mounted && _isLoading) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<MultiFileCombinationMode?> _showMultiFileModeDialog(
    List<String> fileNames,
    MultiFileModeSuggestion suggestion,
  ) {
    final recommendBlend =
        suggestion.recommendedMode == MultiFileCombinationMode.channelBlending;
    return showDialog<MultiFileCombinationMode>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final colors = theme.colorScheme;
        return AlertDialog(
          key: const Key('multi-file-mode-dialog'),
          title: Text('${fileNames.length} Source Files Received'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                recommendBlend
                    ? 'Timestamps overlap — Channel Blending is recommended to align sensors onto a Base Timeline.'
                    : 'Timestamps are sequential — Sequential Stitching is recommended to join parts into one Activity.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              _ModeChoiceCard(
                buttonKey: const Key('choose-blend-mode-button'),
                title: 'Channel Blending',
                subtitle: 'Combine overlapping sensors from the same workout.',
                icon: Icons.layers_outlined,
                isRecommended: recommendBlend,
                recommendationKey: recommendBlend
                    ? const Key('recommended-mode-channelBlending')
                    : null,
                colors: colors,
                onTap: () => Navigator.of(
                  dialogContext,
                ).pop(MultiFileCombinationMode.channelBlending),
              ),
              const SizedBox(height: 10),
              _ModeChoiceCard(
                buttonKey: const Key('choose-stitch-mode-button'),
                title: 'Sequential Stitching',
                subtitle: 'Concatenate back-to-back parts chronologically.',
                icon: Icons.timeline,
                isRecommended: !recommendBlend,
                recommendationKey: !recommendBlend
                    ? const Key('recommended-mode-sequentialStitching')
                    : null,
                colors: colors,
                onTap: () => Navigator.of(
                  dialogContext,
                ).pop(MultiFileCombinationMode.sequentialStitching),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );
  }

  static const int _maxConcurrentParseIsolates = 4;

  Future<List<ParseResult>> _parsePickedFilesBounded(
    List<PickedSourceFile> files,
  ) async {
    if (files.isEmpty) return const [];
    final results = List<ParseResult?>.filled(files.length, null);
    var nextIndex = 0;

    Future<void> worker() async {
      while (true) {
        final index = nextIndex++;
        if (index >= files.length) return;
        results[index] = await _parsePickedFile(files[index]);
      }
    }

    final workerCount = files.length < _maxConcurrentParseIsolates
        ? files.length
        : _maxConcurrentParseIsolates;
    await Future.wait([
      for (var i = 0; i < workerCount; i++) worker(),
    ]);
    return [for (final r in results) r!];
  }

  Future<ParseResult> _parsePickedFile(PickedSourceFile picked) {
    if (_isFitSource(picked)) {
      return CoreEngine.parseFitInIsolate(
        picked.bytes,
        fileName: picked.fileName,
      ).timeout(widget.isolateTimeout);
    }
    if (_isTcxSource(picked)) {
      return CoreEngine.parseTcxInIsolate(
        picked.bytes,
        fileName: picked.fileName,
      ).timeout(widget.isolateTimeout);
    }
    if (_isKmlSource(picked)) {
      return CoreEngine.parseKmlInIsolate(
        picked.bytes,
        fileName: picked.fileName,
      ).timeout(widget.isolateTimeout);
    }
    return CoreEngine.parseGpxInIsolate(
      picked.bytes,
      fileName: picked.fileName,
    ).timeout(widget.isolateTimeout);
  }

  Future<void> _importSourceFile() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final picked = await widget.platformIoPort
          .pickSourceFile()
          .timeout(widget.interactiveTimeout);
      if (picked == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      _validateIncomingFile(picked);

      final result = await _parsePickedFile(picked);
      if (!mounted) return;
      final sessionId = await _recordNewSession(
        mode: RecentSessionMode.single,
        files: [picked],
        result: result,
      );
      if (!mounted) return;
      setState(() {
        _workbenchInstanceId++;
        _parseResult = result;
        _sourceFileName = picked.fileName;
        _initialEdit = null;
        _activeSessionId = sessionId;
        _blendSources = null;
        _blendConfig = null;
        _stitchSources = null;
        _stitchParts = null;
        _stitchConfig = null;
        _isLoading = false;
      });
    } on ActivityParseException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Failed to import Source File: $e';
          _isLoading = false;
        });
      }
    } finally {
      if (mounted && _isLoading) {
        setState(() => _isLoading = false);
      }
    }
  }

  static String _healthCacheFileName(Activity activity) {
    final safeTitle = activity.title
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final stem = safeTitle.isEmpty ? 'health_workout' : safeTitle;
    return '$stem.fit';
  }

  Future<void> _importFromHealth() async {
    final selected = await showHealthImportSheet(
      context,
      platformIoPort: widget.platformIoPort,
      unitSystem: _currentUnitSystem,
      healthPermissionTimeout: widget.healthPermissionTimeout,
    );
    if (!mounted || selected == null) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final payload = await widget.platformIoPort
          .readHealthWorkoutPayload(selected)
          .timeout(widget.healthWorkoutPayloadTimeout);
      if (!mounted) return;

      final result = await CoreEngine.assembleHealthWorkoutInIsolate(
        payload,
      ).timeout(widget.isolateTimeout);
      if (!mounted) return;

      // Serialize a lossless FIT snapshot so this Health import persists
      // cleanly in Recent Sessions and reopens offline with all Channels intact.
      final fitSnapshot = await CoreEngine.exportFitInIsolate(
        result.activity,
        const ActivityEdit(),
      ).timeout(widget.isolateTimeout);
      if (!mounted) return;

      final fileName = _healthCacheFileName(result.activity);
      final cachedFile = PickedSourceFile(
        fileName: fileName,
        bytes: fitSnapshot.bytes,
      );

      final sessionId = await _recordNewSession(
        mode: RecentSessionMode.single,
        files: [cachedFile],
        result: result,
      );
      if (!mounted) return;

      if (!_healthConnected) {
        _healthConnected = true;
        unawaited(_persistPreferences(healthConnected: true));
      }

      setState(() {
        _workbenchInstanceId++;
        _parseResult = result;
        _sourceFileName = fileName;
        _initialEdit = null;
        _activeSessionId = sessionId;
        _blendSources = null;
        _blendConfig = null;
        _stitchSources = null;
        _stitchParts = null;
        _stitchConfig = null;
        _isLoading = false;
      });
    } on ActivityParseException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Failed to import workout from Health: $e';
        _isLoading = false;
      });
    } finally {
      if (mounted && _isLoading) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<List<({PickedSourceFile file, ParseResult parsed})>?>
  _pickAndParseMultipleSources({
    required String minCountError,
    required String failureAction,
  }) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final pickedList = await widget.platformIoPort
          .pickMultipleSourceFiles()
          .timeout(widget.interactiveTimeout);
      if (pickedList.isEmpty) {
        if (mounted) setState(() => _isLoading = false);
        return null;
      }
      if (pickedList.length < 2) {
        if (!mounted) return null;
        setState(() {
          _errorMessage = minCountError;
          _isLoading = false;
        });
        return null;
      }
      for (final file in pickedList) {
        _validateIncomingFile(file);
      }

      final parsedList = await _parsePickedFilesBounded(pickedList);
      return [
        for (var i = 0; i < pickedList.length; i++)
          (file: pickedList[i], parsed: parsedList[i]),
      ];
    } on ActivityParseException catch (e) {
      if (!mounted) return null;
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
      return null;
    } catch (e) {
      if (!mounted) return null;
      setState(() {
        _errorMessage = 'Failed to $failureAction Source Files: $e';
        _isLoading = false;
      });
      return null;
    }
  }

  Future<void> _importBlendSources() async {
    final entries = await _pickAndParseMultipleSources(
      minCountError: 'Select 2 or more Source Files to blend channels.',
      failureAction: 'blend',
    );
    if (entries == null || !mounted) return;
    await _applyBlendEntries(entries);
  }

  Future<void> _applyBlendEntries(
    List<({PickedSourceFile file, ParseResult parsed})> entries,
  ) async {
    try {
      final sources = <BlendSource>[
        for (var i = 0; i < entries.length; i++)
          BlendSource(
            id: 'source-$i',
            fileName: entries[i].file.fileName,
            activity: entries[i].parsed.activity,
            diagnostics: entries[i].parsed.diagnostics,
          ),
      ];
      final config = CoreEngine.defaultBlendConfiguration(sources);
      final blended = await CoreEngine.blendActivitiesInIsolate(
        sources,
        config,
      ).timeout(widget.isolateTimeout);
      if (!mounted) return;
      final sessionId = await _recordNewSession(
        mode: RecentSessionMode.blended,
        files: entries.map((e) => e.file).toList(),
        result: blended,
        blendConfig: config,
      );
      if (!mounted) return;
      setState(() {
        _workbenchInstanceId++;
        _parseResult = blended;
        _sourceFileName = '${sources.length} Blended Files';
        _initialEdit = null;
        _activeSessionId = sessionId;
        _blendSources = sources;
        _blendConfig = config;
        _stitchSources = null;
        _stitchParts = null;
        _stitchConfig = null;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Failed to blend Source Files: $e';
        _isLoading = false;
      });
    } finally {
      if (mounted && _isLoading) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _importStitchSources() async {
    final entries = await _pickAndParseMultipleSources(
      minCountError: 'Select 2 or more Source Files to stitch parts.',
      failureAction: 'stitch',
    );
    if (entries == null || !mounted) return;
    await _applyStitchEntries(entries);
  }

  Future<void> _applyStitchEntries(
    List<({PickedSourceFile file, ParseResult parsed})> entries,
  ) async {
    try {
      final sources = <StitchSource>[
        for (var i = 0; i < entries.length; i++)
          StitchSource(
            id: 'part-$i',
            fileName: entries[i].file.fileName,
            activity: entries[i].parsed.activity,
            diagnostics: entries[i].parsed.diagnostics,
          ),
      ];
      const config = StitchConfiguration();
      final stitched = await CoreEngine.stitchActivitiesInIsolate(
        sources,
        config,
      ).timeout(widget.isolateTimeout);
      if (!mounted) return;
      final sessionId = await _recordNewSession(
        mode: RecentSessionMode.stitched,
        files: entries.map((e) => e.file).toList(),
        result: stitched.asParseResult,
        stitchConfig: config,
      );
      if (!mounted) return;
      setState(() {
        _workbenchInstanceId++;
        _parseResult = stitched.asParseResult;
        _sourceFileName = '${stitched.parts.length} Stitched Parts';
        _initialEdit = null;
        _activeSessionId = sessionId;
        _blendSources = null;
        _blendConfig = null;
        _stitchSources = sources;
        _stitchParts = stitched.parts;
        _stitchConfig = config;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Failed to stitch Source Files: $e';
        _isLoading = false;
      });
    } finally {
      if (mounted && _isLoading) {
        setState(() => _isLoading = false);
      }
    }
  }

  static bool _isFitSource(PickedSourceFile file) {
    if (file.fileName.toLowerCase().endsWith('.fit')) return true;
    final bytes = file.bytes;
    return bytes.length >= 12 &&
        bytes[8] == 0x2E &&
        bytes[9] == 0x46 &&
        bytes[10] == 0x49 &&
        bytes[11] == 0x54;
  }

  static bool _isTcxSource(PickedSourceFile file) {
    if (file.fileName.toLowerCase().endsWith('.tcx')) return true;
    final bytes = file.bytes;
    final prefixLen = bytes.length < 512 ? bytes.length : 512;
    final head = utf8.decode(bytes.sublist(0, prefixLen), allowMalformed: true);
    return head.contains('<TrainingCenterDatabase');
  }

  static bool _isKmlSource(PickedSourceFile file) {
    if (file.fileName.toLowerCase().endsWith('.kml')) return true;
    final bytes = file.bytes;
    final prefixLen = bytes.length < 1024 ? bytes.length : 1024;
    final head = utf8.decode(bytes.sublist(0, prefixLen), allowMalformed: true);
    return RegExp(
      r'<kml[\s>]|http://www\.opengis\.net/kml/|http://earth\.google\.com/kml/',
    ).hasMatch(head);
  }

  @override
  Widget build(BuildContext context) {
    if (!_isInitialized) {
      return const Scaffold(
        key: Key('app-loading-frame'),
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final result = _parseResult;
    final boundSessionId = _activeSessionId;
    final activeScreen = result == null
        ? StartScreen(
            onImportTap: _importSourceFile,
            onHealthImportTap: _importFromHealth,
            onBlendTap: _importBlendSources,
            onStitchTap: _importStitchSources,
            recentSessions: _recentSessions,
            onOpenSession: _openRecentSession,
            onDeleteSession: _deleteRecentSession,
            onClearHistory: _clearHistory,
            unitSystem: _currentUnitSystem,
            themeMode: _currentThemeMode,
            onUnitSystemChanged: _handleUnitSystemChanged,
            onThemeModeChanged: _handleThemeModeChanged,
            onReplayOnboarding: _startReplayOnboarding,
            authPort: widget.authPort,
            authState: _authState,
            isLoading: _isLoading,
            errorMessage: _errorMessage,
          )
        : WorkbenchScreen(
            key: ValueKey(_workbenchInstanceId),
            initialResult: result,
            sourceFileName: _sourceFileName ?? 'activity.gpx',
            initialEdit: _initialEdit,
            onSessionEdited: (snapshot) =>
                _handleSessionEdited(snapshot, sessionId: boundSessionId),
            onActivityEnriched: _handleActivityEnriched,
            onSessionExported: _handleSessionExported,
            blendSources: _blendSources,
            initialBlendConfig: _blendConfig,
            stitchSources: _stitchSources,
            initialStitchParts: _stitchParts,
            initialStitchConfig: _stitchConfig,
            platformIoPort: widget.platformIoPort,
            authPort: widget.authPort,
            unitSystem: _currentUnitSystem,
            themeMode: _currentThemeMode,
            onUnitSystemChanged: _handleUnitSystemChanged,
            onThemeModeChanged: _handleThemeModeChanged,
            initialStickerAppearance: _stickerAppearance,
            onStickerAppearanceChanged: _handleStickerAppearanceChanged,
            onReplayOnboarding: _startReplayOnboarding,
            isolateTimeout: widget.isolateTimeout,
            healthPermissionTimeout: widget.healthPermissionTimeout,
            interactiveTimeout: widget.interactiveTimeout,
            onClose: () => setState(() {
              _parseResult = null;
              _sourceFileName = null;
              _initialEdit = null;
              _activeSessionId = null;
              _blendSources = null;
              _blendConfig = null;
              _stitchSources = null;
              _stitchParts = null;
              _stitchConfig = null;
              _errorMessage = null;
            }),
          );

    return Stack(
      children: [
        TickerMode(
          enabled: !_showOnboarding,
          child: Offstage(offstage: _showOnboarding, child: activeScreen),
        ),
        if (_showOnboarding)
          OnboardingScreen(
            platformIoPort: widget.platformIoPort,
            authPort: widget.authPort,
            unitSystem: _currentUnitSystem,
            themeMode: _currentThemeMode,
            includeHealthStep: _includeHealthStep,
            initialHealthConnected: _healthConnected,
            isReplay: _isReplayingOnboarding,
            visuals: widget.onboardingVisuals,
            onUnitSystemChanged: _handleUnitSystemChanged,
            onThemeModeChanged: _handleThemeModeChanged,
            onHealthConnected: _handleHealthConnected,
            onComplete: _completeOrSkipOnboarding,
            onSkip: _completeOrSkipOnboarding,
          ),
      ],
    );
  }
}

class _ModeChoiceCard extends StatelessWidget {
  const _ModeChoiceCard({
    required this.buttonKey,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.isRecommended,
    required this.recommendationKey,
    required this.colors,
    required this.onTap,
  });

  final Key buttonKey;
  final String title;
  final String subtitle;
  final IconData icon;
  final bool isRecommended;
  final Key? recommendationKey;
  final ColorScheme colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      color: isRecommended
          ? colors.primaryContainer
          : colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isRecommended ? colors.primary : colors.outlineVariant,
          width: isRecommended ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        key: buttonKey,
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(
                icon,
                color: isRecommended
                    ? colors.onPrimaryContainer
                    : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (isRecommended) ...[
                          const SizedBox(width: 8),
                          Container(
                            key: recommendationKey,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primary,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Recommended',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onPrimary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: isRecommended
                            ? colors.onPrimaryContainer
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
