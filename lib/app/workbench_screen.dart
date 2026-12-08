import 'dart:async';

import 'package:flutter/material.dart';

import '../core/core_engine.dart';
import '../port/auth_port.dart';
import '../port/platform_io_port.dart';
import 'activity_formatters.dart';
import 'activity_sticker_style.dart';
import 'channel_charts_section.dart';
import 'elevation_override_card.dart';
import 'lap_table_card.dart';
import 'pace_override_card.dart';
import 'quick_guide_sheet.dart';
import 'route_map_card.dart';
import 'settings_sheet.dart';
import 'sticker_studio_screen.dart';

/// Snapshot of the active Workbench edits and metrics reported back to the
/// app shell for in-place [RecentSession] persistence.
class WorkbenchSessionSnapshot {
  const WorkbenchSessionSnapshot({
    required this.title,
    required this.sportType,
    required this.distanceMeters,
    required this.duration,
    required this.edit,
    this.blendConfig,
    this.stitchConfig,
  });

  final String title;
  final SportType sportType;
  final double distanceMeters;
  final Duration duration;
  final ActivityEdit edit;
  final BlendConfiguration? blendConfig;
  final StitchConfiguration? stitchConfig;
}

class WorkbenchScreen extends StatefulWidget {
  const WorkbenchScreen({
    super.key,
    required this.initialResult,
    required this.sourceFileName,
    required this.platformIoPort,
    this.authPort,
    required this.onClose,
    this.initialEdit,
    this.onSessionEdited,
    this.onActivityEnriched,
    this.onSessionExported,
    this.blendSources,
    this.initialBlendConfig,
    this.stitchSources,
    this.initialStitchParts,
    this.initialStitchConfig,
    this.unitSystem = UnitSystem.metric,
    this.themeMode = ThemeMode.system,
    this.onUnitSystemChanged,
    this.onThemeModeChanged,
    this.initialStickerAppearance = const ActivityStickerAppearance(),
    this.onStickerAppearanceChanged,
    this.onReplayOnboarding,
    this.isolateTimeout = const Duration(seconds: 30),
    this.exportTimeout = const Duration(seconds: 30),
    this.healthPermissionTimeout = const Duration(seconds: 65),
    this.interactiveTimeout = const Duration(minutes: 5),
    this.blendRunner,
    this.stitchRunner,
    this.displayGeometryRunner,
  });

  final ParseResult initialResult;
  final String sourceFileName;
  final PlatformIoPort platformIoPort;
  final AuthPort? authPort;
  final VoidCallback onClose;
  final ActivityEdit? initialEdit;
  final ValueChanged<WorkbenchSessionSnapshot>? onSessionEdited;
  final Future<void> Function(
    Activity enrichedActivity,
    WorkbenchSessionSnapshot snapshot,
  )? onActivityEnriched;
  final void Function(WorkbenchSessionSnapshot snapshot, ExportFormat format)?
      onSessionExported;
  final List<BlendSource>? blendSources;
  final BlendConfiguration? initialBlendConfig;
  final List<StitchSource>? stitchSources;
  final List<StitchedPartInfo>? initialStitchParts;
  final StitchConfiguration? initialStitchConfig;
  final UnitSystem unitSystem;
  final ThemeMode themeMode;
  final ValueChanged<UnitSystem>? onUnitSystemChanged;
  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final ActivityStickerAppearance initialStickerAppearance;
  final ValueChanged<ActivityStickerAppearance>? onStickerAppearanceChanged;
  final VoidCallback? onReplayOnboarding;
  @visibleForTesting
  final Duration isolateTimeout;
  @visibleForTesting
  final Duration exportTimeout;
  @visibleForTesting
  final Duration healthPermissionTimeout;
  @visibleForTesting
  final Duration interactiveTimeout;
  @visibleForTesting
  final Future<ParseResult> Function(
    List<BlendSource> sources,
    BlendConfiguration config,
  )? blendRunner;
  @visibleForTesting
  final Future<StitchResult> Function(
    List<StitchSource> sources,
    StitchConfiguration config,
  )? stitchRunner;
  @visibleForTesting
  final Future<ActivityDisplayGeometry> Function(Activity activity)?
      displayGeometryRunner;

  @override
  State<WorkbenchScreen> createState() => _WorkbenchScreenState();
}

class _WorkbenchScreenState extends State<WorkbenchScreen>
    with WidgetsBindingObserver {
  int _selectedTab = 0;
  late ParseResult _activeResult;
  BlendConfiguration? _blendConfig;
  List<StitchedPartInfo>? _stitchParts;
  StitchConfiguration? _stitchConfig;
  late TextEditingController _titleController;
  late TextEditingController _descriptionController;
  late TextEditingController _fileNameController;
  late TextEditingController _distanceOverrideController;
  late TextEditingController _elevationGainController;
  late TextEditingController _elevationOffsetController;
  late TextEditingController _overallPaceMinController;
  late TextEditingController _overallPaceSecController;
  final Map<int, ({TextEditingController min, TextEditingController sec})>
      _splitPaceControllers =
      <int, ({TextEditingController min, TextEditingController sec})>{};
  late TextEditingController _caloriesController;
  late TextEditingController _deviceInfoController;
  bool _hasCustomFileName = false;
  bool _hasCustomCalories = false;
  bool _hasCustomDeviceInfo = false;
  late String _lastNotifiedTitle;
  late String _lastNotifiedDescription;
  late SportType _sportType;
  double? _distanceOverrideMeters;
  double? _elevationGainOverrideMeters;
  double? _elevationOffsetMeters;
  bool _tagBarometricCreator = true;
  String? _elevationGainErrorText;
  String? _elevationOffsetErrorText;
  PaceOverrideMode _paceOverrideMode = PaceOverrideMode.overall;
  double? _overallPaceSecondsPerKm;
  final Map<int, double> _splitPacesSecondsPerKm = <int, double>{};
  late double _paceSplitLengthMeters;
  bool _overallPaceInvalidZero = false;
  final Set<int> _invalidZeroSplitIndices = <int>{};
  ExportFormat _exportFormat = ExportFormat.fit;
  final Set<StrippableChannel> _strippedChannels = <StrippableChannel>{};
  bool _isExporting = false;
  String? _exportStatusMessage;
  bool _isPullingHealthBiometrics = false;
  String? _healthEnrichmentStatusMessage;
  bool _healthEnrichmentStatusIsError = false;
  bool _titleCopied = false;
  bool _descriptionCopied = false;
  ActivityDisplayGeometry? _displayGeometry;
  bool _geometryLoadFailed = false;
  int _geometryBuildGeneration = 0;
  int _multiFileConfigGeneration = 0;
  bool? _isMapTilesAvailable;
  late ActivityStickerAppearance _stickerAppearance;
  int? _manualAvgHeartRateBpm;
  Timer? _editPersistDebounce;
  bool _hasPendingSessionEdit = false;

  static const Duration _editPersistDebounceDuration =
      Duration(milliseconds: 300);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _activeResult = widget.initialResult;
    _stickerAppearance = widget.initialStickerAppearance;
    _blendConfig = widget.initialBlendConfig;
    _stitchParts = widget.initialStitchParts;
    _stitchConfig = widget.initialStitchConfig;
    final activity = _activeResult.activity;
    final initialEdit = widget.initialEdit;
    _titleController = TextEditingController(
      text: initialEdit?.title ?? activity.title,
    );
    _descriptionController = TextEditingController(
      text: initialEdit?.description ?? activity.description,
    );
    _sportType = initialEdit?.sportType ?? activity.sportType;
    _distanceOverrideMeters = initialEdit?.distanceOverrideMeters;
    _distanceOverrideController = TextEditingController(
      text: _distanceOverrideMeters != null
          ? formatDistanceInput(
              _distanceOverrideMeters!,
              units: widget.unitSystem,
            )
          : '',
    );
    _elevationGainOverrideMeters = initialEdit?.elevationGainOverrideMeters;
    _elevationOffsetMeters = initialEdit?.elevationOffsetMeters;
    _tagBarometricCreator = initialEdit?.tagBarometricCreator ?? true;
    _elevationGainController = TextEditingController(
      text: _elevationGainOverrideMeters != null
          ? formatElevationInput(
              _elevationGainOverrideMeters!,
              units: widget.unitSystem,
            )
          : '',
    );
    _elevationOffsetController = TextEditingController(
      text: _elevationOffsetMeters != null
          ? formatElevationInput(
              _elevationOffsetMeters!,
              units: widget.unitSystem,
            )
          : '',
    );

    final initialPace = initialEdit?.paceOverride;
    if (initialPace != null) {
      _paceOverrideMode = initialPace.mode;
      _overallPaceSecondsPerKm = initialPace.overallPaceSecondsPerKm;
      _splitPacesSecondsPerKm.addAll(initialPace.splitPacesSecondsPerKm);
      _paceSplitLengthMeters =
          initialPace.splitPacesSecondsPerKm.isNotEmpty &&
                  initialPace.splitLengthMeters.isFinite &&
                  initialPace.splitLengthMeters >=
                      PaceOverride.minSplitLengthMeters
              ? initialPace.splitLengthMeters
              : unitSplitLengthMeters(widget.unitSystem);
    } else {
      _paceSplitLengthMeters = unitSplitLengthMeters(widget.unitSystem);
    }

    _overallPaceMinController = TextEditingController();
    _overallPaceSecController = TextEditingController();
    if (_overallPaceSecondsPerKm != null &&
        _overallPaceSecondsPerKm!.isFinite &&
        _overallPaceSecondsPerKm! > 0) {
      _setPaceControllers(
        _overallPaceMinController,
        _overallPaceSecController,
        _overallPaceSecondsPerKm!,
        units: widget.unitSystem,
      );
    }

    if (initialEdit?.clearCalories == true) {
      _hasCustomCalories = true;
      _caloriesController = TextEditingController();
    } else if (initialEdit?.caloriesOverride != null) {
      _hasCustomCalories = true;
      _caloriesController = TextEditingController(
        text: initialEdit!.caloriesOverride.toString(),
      );
    } else {
      _caloriesController = TextEditingController(
        text: activity.calories?.toString() ?? '',
      );
    }

    if (initialEdit?.clearDeviceInfo == true) {
      _hasCustomDeviceInfo = true;
      _deviceInfoController = TextEditingController();
    } else if (initialEdit?.deviceInfoOverride != null) {
      _hasCustomDeviceInfo = true;
      _deviceInfoController = TextEditingController(
        text: initialEdit!.deviceInfoOverride!,
      );
    } else {
      _deviceInfoController = TextEditingController(
        text: activity.deviceInfo ?? '',
      );
    }

    if (initialEdit != null && initialEdit.strippedChannels.isNotEmpty) {
      _strippedChannels.addAll(initialEdit.strippedChannels);
    }
    _pruneOutOfRangeSplitOverrides();
    for (final entry in _splitPacesSecondsPerKm.entries) {
      final pair = _splitPaceControllers[entry.key];
      if (pair != null && entry.value.isFinite && entry.value > 0) {
        _setPaceControllers(
          pair.min,
          pair.sec,
          entry.value,
          units: _splitDisplayUnits,
        );
      }
    }

    _fileNameController = TextEditingController(text: _smartDefaultFileName);
    _lastNotifiedTitle = _titleController.text;
    _lastNotifiedDescription = _descriptionController.text;
    _titleController.addListener(_onTitleChanged);
    _descriptionController.addListener(_onDescriptionChanged);
    _loadVisualInspectorData();
  }

  @override
  void didUpdateWidget(covariant WorkbenchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialStickerAppearance != widget.initialStickerAppearance) {
      _stickerAppearance = widget.initialStickerAppearance;
    }
    if (oldWidget.unitSystem != widget.unitSystem) {
      if (_distanceOverrideMeters != null) {
        _distanceOverrideController.text = formatDistanceInput(
          _distanceOverrideMeters!,
          units: widget.unitSystem,
        );
      }
      if (_elevationGainOverrideMeters != null) {
        _elevationGainController.text = formatElevationInput(
          _elevationGainOverrideMeters!,
          units: widget.unitSystem,
        );
        _elevationGainErrorText = null;
      }
      if (_elevationOffsetMeters != null) {
        _elevationOffsetController.text = formatElevationInput(
          _elevationOffsetMeters!,
          units: widget.unitSystem,
        );
        _elevationOffsetErrorText = null;
      }
      if (_overallPaceSecondsPerKm != null) {
        _setPaceControllers(
          _overallPaceMinController,
          _overallPaceSecController,
          _overallPaceSecondsPerKm!,
          units: widget.unitSystem,
        );
        _overallPaceInvalidZero = false;
      }
      if (_splitPacesSecondsPerKm.isEmpty && _isSplitLengthMismatched) {
        _paceSplitLengthMeters = unitSplitLengthMeters(widget.unitSystem);
        _clearSplitPaceState();
        _syncSplitPaceControllers(_currentSplitCount());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _flushPendingSessionEdit();
    }
  }

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _onTitleChanged() {
    if (_titleController.text == _lastNotifiedTitle) return;
    _lastNotifiedTitle = _titleController.text;
    if (!_hasCustomFileName) {
      _fileNameController.text = _smartDefaultFileName;
    }
    _scheduleSessionEdited();
  }

  void _onDescriptionChanged() {
    if (_descriptionController.text == _lastNotifiedDescription) return;
    _lastNotifiedDescription = _descriptionController.text;
    _scheduleSessionEdited();
  }

  WorkbenchSessionSnapshot _buildSessionSnapshot() {
    final edit = _currentEdit;
    final persistedEdit = ActivityEdit(
      title: edit.title,
      description: edit.description,
      sportType: edit.sportType,
      distanceOverrideMeters: edit.distanceOverrideMeters,
      elevationGainOverrideMeters: edit.elevationGainOverrideMeters,
      elevationOffsetMeters: edit.elevationOffsetMeters,
      tagBarometricCreator: edit.tagBarometricCreator,
      paceOverride: edit.paceOverride,
      caloriesOverride: _hasCustomCalories ? edit.caloriesOverride : null,
      clearCalories: _hasCustomCalories ? edit.clearCalories : false,
      deviceInfoOverride:
          _hasCustomDeviceInfo ? edit.deviceInfoOverride : null,
      clearDeviceInfo: _hasCustomDeviceInfo ? edit.clearDeviceInfo : false,
      strippedChannels: edit.strippedChannels,
    );
    final effectiveSummary = CoreEngine.computeSummary(
      CoreEngine.applyEdits(_activeResult.activity, persistedEdit),
    );
    return WorkbenchSessionSnapshot(
      title: edit.title ?? _activeResult.activity.title,
      sportType: _sportType,
      distanceMeters: effectiveSummary.gpsDistanceMeters,
      duration: effectiveSummary.duration,
      edit: persistedEdit,
      blendConfig: _blendConfig,
      stitchConfig: _stitchConfig,
    );
  }

  void _notifySessionEdited() {
    _editPersistDebounce?.cancel();
    _editPersistDebounce = null;
    _hasPendingSessionEdit = false;
    widget.onSessionEdited?.call(_buildSessionSnapshot());
  }

  void _scheduleSessionEdited() {
    _hasPendingSessionEdit = true;
    _editPersistDebounce?.cancel();
    _editPersistDebounce = Timer(_editPersistDebounceDuration, () {
      _editPersistDebounce = null;
      if (!mounted || !_hasPendingSessionEdit) return;
      _hasPendingSessionEdit = false;
      widget.onSessionEdited?.call(_buildSessionSnapshot());
    });
  }

  void _flushPendingSessionEdit() {
    _editPersistDebounce?.cancel();
    _editPersistDebounce = null;
    if (!_hasPendingSessionEdit) return;
    _hasPendingSessionEdit = false;
    widget.onSessionEdited?.call(_buildSessionSnapshot());
  }

  List<String> get _missingBiometricLabels {
    if (widget.blendSources != null || widget.stitchSources != null) {
      return const [];
    }
    final activity = _activeResult.activity;
    if (activity.trackpoints.isEmpty) return const [];
    final missing = <String>[];
    if (!activity.availableChannels.contains(Channel.heartRate)) {
      missing.add('Heart Rate');
    }
    if (!activity.availableChannels.contains(Channel.cadence)) {
      missing.add('Cadence');
    }
    if (activity.calories == null && !_hasCustomCalories) {
      missing.add('Calories');
    }
    return missing;
  }

  bool get _canPullHealthBiometrics => _missingBiometricLabels.isNotEmpty;

  static String _formatPulledBiometricsSummary(
    Set<Channel> addedChannels,
    bool addedCalories,
  ) {
    final items = <String>[
      if (addedChannels.contains(Channel.heartRate)) 'Heart Rate',
      if (addedChannels.contains(Channel.cadence)) 'Cadence',
      if (addedCalories) 'Calories',
    ];
    if (items.isEmpty) {
      return 'No matching Health biometrics found for this Activity\'s timeframe.';
    }
    if (items.length == 1) {
      return 'Pulled ${items.first} from Health.';
    }
    if (items.length == 2) {
      return 'Pulled ${items[0]} and ${items[1]} from Health.';
    }
    return 'Pulled ${items[0]}, ${items[1]}, and ${items[2]} from Health.';
  }

  void _setHealthEnrichmentStatus(
    String message, {
    required bool isError,
    bool clearBusy = true,
  }) {
    setState(() {
      if (clearBusy) {
        _isPullingHealthBiometrics = false;
      }
      _healthEnrichmentStatusMessage = message;
      _healthEnrichmentStatusIsError = isError;
    });
  }

  static const Duration _maxBiometricsWindow = Duration(days: 7);

  Future<void> _pullBiometricsFromHealth() async {
    final activity = _activeResult.activity;
    if (_isPullingHealthBiometrics || activity.trackpoints.isEmpty) return;

    setState(() {
      _isPullingHealthBiometrics = true;
      _healthEnrichmentStatusMessage = null;
      _healthEnrichmentStatusIsError = false;
    });

    try {
      final availability = await widget.platformIoPort
          .checkHealthAvailability()
          .timeout(widget.isolateTimeout);
      if (!mounted) return;
      if (availability == HealthPlatformAvailability.unavailable) {
        _setHealthEnrichmentStatus(
          'On-device Health storage (Health Connect / Apple Health) is not available on this device.',
          isError: true,
        );
        return;
      }
      if (availability == HealthPlatformAvailability.updateRequired) {
        _setHealthEnrichmentStatus(
          'Health Connect requires an update before biometrics can be read.',
          isError: true,
        );
        return;
      }

      final permission = await widget.platformIoPort
          .requestHealthBiometricsPermissions()
          .timeout(widget.healthPermissionTimeout);
      if (!mounted) return;
      if (permission == HealthPermissionStatus.denied) {
        _setHealthEnrichmentStatus(
          'Health permission was denied. Grant read access to pull biometrics from Health.',
          isError: true,
        );
        return;
      }
      if (permission == HealthPermissionStatus.unavailable) {
        _setHealthEnrichmentStatus(
          'On-device Health storage is unavailable.',
          isError: true,
        );
        return;
      }

      var startTime = activity.trackpoints.first.timestamp.toUtc();
      var endTime = activity.trackpoints.last.timestamp.toUtc();
      if (endTime.isBefore(startTime)) {
        final tmp = startTime;
        startTime = endTime;
        endTime = tmp;
      }
      if (endTime.difference(startTime) > _maxBiometricsWindow) {
        _setHealthEnrichmentStatus(
          'This Activity\'s timestamps span more than 7 days and cannot be matched against Health biometrics.',
          isError: true,
        );
        return;
      }

      final rawPayload = await widget.platformIoPort
          .readHealthBiometrics(
            startTime: startTime,
            endTime: endTime,
          )
          .timeout(widget.isolateTimeout);
      if (!mounted) return;

      // Never overwrite user-edited or explicitly cleared Calories in the
      // enriched Activity or cached Recent Session snapshot.
      final payload = _hasCustomCalories
          ? HealthBiometricsPayload(
              startTime: rawPayload.startTime,
              endTime: rawPayload.endTime,
              heartRateSamples: rawPayload.heartRateSamples,
              cadenceSamples: rawPayload.cadenceSamples,
              stepIntervals: rawPayload.stepIntervals,
            )
          : rawPayload;

      final enrichment = activity.trackpoints.length <= 2000
          ? CoreEngine.enrichWithHealthBiometrics(
              activity,
              payload,
              baseDiagnostics: _activeResult.diagnostics,
            )
          : await CoreEngine.enrichWithHealthBiometricsInIsolate(
              activity,
              payload,
              baseDiagnostics: _activeResult.diagnostics,
            ).timeout(widget.isolateTimeout);
      if (!mounted) return;

      if (!enrichment.hasChanges) {
        _setHealthEnrichmentStatus(
          'No matching Health biometrics found for this Activity\'s timeframe.',
          isError: false,
        );
        return;
      }

      await _applyRecomputedResult(enrichment.parseResult);
      if (!mounted) return;

      _setHealthEnrichmentStatus(
        _formatPulledBiometricsSummary(
          enrichment.addedChannels,
          enrichment.addedCalories,
        ),
        isError: false,
        clearBusy: false,
      );

      _editPersistDebounce?.cancel();
      _editPersistDebounce = null;
      _hasPendingSessionEdit = false;
      final snapshot = _buildSessionSnapshot();
      if (widget.onActivityEnriched != null) {
        await widget.onActivityEnriched!(
          enrichment.parseResult.activity,
          snapshot,
        );
      } else {
        widget.onSessionEdited?.call(snapshot);
      }
    } catch (e) {
      debugPrint('Health biometrics pull failed: ${e.runtimeType}');
      if (!mounted) return;
      _setHealthEnrichmentStatus(
        'Could not pull biometrics from Health. Try again.',
        isError: true,
      );
    } finally {
      if (mounted && _isPullingHealthBiometrics) {
        setState(() => _isPullingHealthBiometrics = false);
      }
    }
  }

  Future<void> _loadVisualInspectorData() async {
    final effectiveActivity = _buildEffectiveActivity();
    final generation = ++_geometryBuildGeneration;
    final onlineFuture = widget.platformIoPort
        .isMapTilesAvailable()
        .timeout(widget.isolateTimeout)
        .catchError((Object e) {
      debugPrint('Map tiles check failed: ${e.runtimeType}');
      return false;
    });

    if (effectiveActivity.trackpoints.length <= 2000 &&
        widget.displayGeometryRunner == null) {
      try {
        final geometry = CoreEngine.buildDisplayGeometry(effectiveActivity);
        if (generation == _geometryBuildGeneration) {
          _displayGeometry = geometry;
          _geometryLoadFailed = false;
        }
      } catch (e) {
        debugPrint('Display geometry build failed: ${e.runtimeType}');
        if (generation == _geometryBuildGeneration) {
          _geometryLoadFailed = true;
        }
      }
      final isOnline = await onlineFuture;
      if (!mounted) return;
      setState(() => _isMapTilesAvailable = isOnline);
      return;
    }

    ActivityDisplayGeometry? geometry;
    var geometryFailed = false;
    try {
      geometry = await (widget.displayGeometryRunner ??
              CoreEngine.buildDisplayGeometryInIsolate)(effectiveActivity)
          .timeout(widget.isolateTimeout);
    } catch (e) {
      debugPrint('Display geometry build failed: ${e.runtimeType}');
      geometryFailed = true;
    }
    final isOnline = await onlineFuture;
    if (!mounted) return;
    setState(() {
      if (generation == _geometryBuildGeneration) {
        if (geometryFailed) {
          _geometryLoadFailed = true;
        } else {
          _displayGeometry = geometry;
          _geometryLoadFailed = false;
        }
      }
      _isMapTilesAvailable = isOnline;
    });
  }

  Future<void> _applyRecomputedResult(
    ParseResult nextResult, {
    bool syncSportType = false,
    List<StitchedPartInfo>? nextStitchParts,
    bool Function()? shouldApply,
  }) async {
    final effectiveNext = _buildEffectiveActivity(nextResult.activity);
    final generation = ++_geometryBuildGeneration;
    ActivityDisplayGeometry? geometry;
    var geometryFailed = false;
    try {
      geometry = effectiveNext.trackpoints.length <= 2000 &&
              widget.displayGeometryRunner == null
          ? CoreEngine.buildDisplayGeometry(effectiveNext)
          : await (widget.displayGeometryRunner ??
                  CoreEngine.buildDisplayGeometryInIsolate)(effectiveNext)
              .timeout(widget.isolateTimeout);
    } catch (e) {
      debugPrint('Display geometry build failed: ${e.runtimeType}');
      geometryFailed = true;
    }
    if (!mounted || (shouldApply != null && !shouldApply())) return;
    setState(() {
      _activeResult = nextResult;
      if (syncSportType) {
        _sportType = nextResult.activity.sportType;
      }
      if (nextStitchParts != null) {
        _stitchParts = nextStitchParts;
      }
      if (generation == _geometryBuildGeneration) {
        if (geometryFailed) {
          _displayGeometry = null;
          _geometryLoadFailed = true;
        } else {
          _displayGeometry = geometry;
          _geometryLoadFailed = false;
        }
      }
      if (!_hasCustomFileName) {
        _fileNameController.text = _smartDefaultFileName;
      }
      if (!_hasCustomCalories) {
        _caloriesController.text =
            nextResult.activity.calories?.toString() ?? '';
      }
      if (!_hasCustomDeviceInfo) {
        _deviceInfoController.text = nextResult.activity.deviceInfo ?? '';
      }
      _pruneOutOfRangeSplitOverrides(nextResult.activity);
    });
  }

  Future<void> _updateBlendConfig(BlendConfiguration nextConfig) async {
    final sources = widget.blendSources;
    if (sources == null) return;
    final gen = ++_multiFileConfigGeneration;
    setState(() => _blendConfig = nextConfig);
    try {
      final blended = await (widget.blendRunner ??
              CoreEngine.blendActivitiesInIsolate)(
        sources,
        nextConfig,
      ).timeout(widget.isolateTimeout);
      if (!mounted || gen != _multiFileConfigGeneration) return;
      await _applyRecomputedResult(
        blended,
        syncSportType: true,
        shouldApply: () => gen == _multiFileConfigGeneration,
      );
      if (!mounted || gen != _multiFileConfigGeneration) return;
      _notifySessionEdited();
    } catch (e) {
      debugPrint('Blend recomputation failed: ${e.runtimeType}');
      if (!mounted || gen != _multiFileConfigGeneration) return;
      _showErrorSnackBar('Could not update blended activity. Try again.');
    }
  }

  Future<void> _updateStitchConfig(StitchConfiguration nextConfig) async {
    final sources = widget.stitchSources;
    if (sources == null) return;
    final gen = ++_multiFileConfigGeneration;
    setState(() => _stitchConfig = nextConfig);
    try {
      final stitched = await (widget.stitchRunner ??
              CoreEngine.stitchActivitiesInIsolate)(
        sources,
        nextConfig,
      ).timeout(widget.isolateTimeout);
      if (!mounted || gen != _multiFileConfigGeneration) return;
      await _applyRecomputedResult(
        stitched.asParseResult,
        nextStitchParts: stitched.parts,
        shouldApply: () => gen == _multiFileConfigGeneration,
      );
      if (!mounted || gen != _multiFileConfigGeneration) return;
      _notifySessionEdited();
    } catch (e) {
      debugPrint('Stitch recomputation failed: ${e.runtimeType}');
      if (!mounted || gen != _multiFileConfigGeneration) return;
      _showErrorSnackBar('Could not update stitched activity. Try again.');
    }
  }

  void _onBaseTimelineChanged(String? newBaseId) {
    final current = _blendConfig;
    final sources = widget.blendSources;
    if (current == null || sources == null || newBaseId == null) return;
    if (newBaseId == current.baseSourceId) return;

    final oldBaseId = current.baseSourceId;
    final newBase = sources.firstWhere(
      (s) => s.id == newBaseId,
      orElse: () => sources.first,
    );
    final nextChannels = Map<Channel, String?>.from(current.channelSources);
    for (final channel in Channel.values) {
      if (nextChannels[channel] == oldBaseId &&
          newBase.activity.availableChannels.contains(channel)) {
        nextChannels[channel] = newBaseId;
      }
    }

    _updateBlendConfig(
      current.copyWith(
        baseSourceId: newBaseId,
        channelSources: Map.unmodifiable(nextChannels),
        lapsSourceId:
            current.lapsSourceId == oldBaseId ? newBaseId : current.lapsSourceId,
        caloriesSourceId: current.caloriesSourceId == oldBaseId
            ? newBaseId
            : current.caloriesSourceId,
        sportTypeSourceId: current.sportTypeSourceId == oldBaseId
            ? newBaseId
            : current.sportTypeSourceId,
        deviceInfoSourceId: current.deviceInfoSourceId == oldBaseId
            ? newBaseId
            : current.deviceInfoSourceId,
      ),
    );
  }

  void _onBlendChannelChanged(Channel channel, String? sourceId) {
    final current = _blendConfig;
    if (current == null || sourceId == null) return;
    final nextChannels = Map<Channel, String?>.from(current.channelSources);
    nextChannels[channel] = sourceId;
    _updateBlendConfig(
      current.copyWith(channelSources: Map.unmodifiable(nextChannels)),
    );
  }

  void _handleClose() {
    _flushPendingSessionEdit();
    widget.onClose();
  }

  @override
  void dispose() {
    _flushPendingSessionEdit();
    _editPersistDebounce?.cancel();
    _editPersistDebounce = null;
    _hasPendingSessionEdit = false;
    WidgetsBinding.instance.removeObserver(this);
    _titleController.removeListener(_onTitleChanged);
    _descriptionController.removeListener(_onDescriptionChanged);
    _titleController.dispose();
    _descriptionController.dispose();
    _fileNameController.dispose();
    _distanceOverrideController.dispose();
    _elevationGainController.dispose();
    _elevationOffsetController.dispose();
    _overallPaceMinController.dispose();
    _overallPaceSecController.dispose();
    for (final pair in _splitPaceControllers.values) {
      pair.min.dispose();
      pair.sec.dispose();
    }
    _splitPaceControllers.clear();
    _caloriesController.dispose();
    _deviceInfoController.dispose();
    super.dispose();
  }

  bool get _isDeviceInfoCleared {
    final hadDeviceInfo =
        (_activeResult.activity.deviceInfo ?? '').trim().isNotEmpty;
    return hadDeviceInfo && _deviceInfoController.text.trim().isEmpty;
  }

  static int? _parseNonNegativeCalories(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final asInt = int.tryParse(trimmed);
    return (asInt != null && asInt >= 0) ? asInt : null;
  }

  String? get _caloriesErrorText {
    final raw = _caloriesController.text.trim();
    if (raw.isEmpty) return null;
    return _parseNonNegativeCalories(raw) == null
        ? 'Enter a whole number (0 or greater)'
        : null;
  }

  bool get _hasInvalidCalories => _caloriesErrorText != null;

  UnitSystem get _splitDisplayUnits =>
      (_paceSplitLengthMeters - PaceOverride.imperialSplitLengthMeters).abs() <
              1.0
          ? UnitSystem.imperial
          : UnitSystem.metric;

  bool get _isSplitLengthMismatched =>
      (_paceSplitLengthMeters - unitSplitLengthMeters(widget.unitSystem))
          .abs() >
      1.0;

  bool get _hasSplitUnitMismatch =>
      _splitPacesSecondsPerKm.isNotEmpty && _isSplitLengthMismatched;

  static void _setPaceControllers(
    TextEditingController minController,
    TextEditingController secController,
    double secondsPerKm, {
    required UnitSystem units,
  }) {
    final formatted = splitPaceMinutesSeconds(secondsPerKm, units: units);
    minController.text = '${formatted.minutes}';
    secController.text = formatted.seconds.toString().padLeft(2, '0');
  }

  bool _isPaceOverrideEnabledFor(Activity activity) {
    if (activity.trackpoints.length < 2) return false;
    final effectiveDistance = CoreEngine.analyzeDistance(
      activity,
      isImperial: false,
      distanceOverrideMeters: _distanceOverrideMeters,
    ).effectiveDistanceMeters;
    return effectiveDistance.isFinite && effectiveDistance > 0;
  }

  bool get _isPaceOverrideEnabled =>
      _isPaceOverrideEnabledFor(_activeResult.activity);

  PaceOverride? _paceOverrideFor(Activity activity) {
    if (!_isPaceOverrideEnabledFor(activity)) return null;
    final candidate = PaceOverride(
      mode: _paceOverrideMode,
      overallPaceSecondsPerKm: _overallPaceSecondsPerKm,
      splitPacesSecondsPerKm: Map.unmodifiable(_splitPacesSecondsPerKm),
      splitLengthMeters: _paceSplitLengthMeters,
    );
    return candidate.isActive ? candidate : null;
  }

  PaceOverride? get _currentPaceOverride =>
      _paceOverrideFor(_activeResult.activity);

  String? get _overallPaceErrorText =>
      _overallPaceInvalidZero ? 'Pace must be greater than 0:00' : null;

  static bool _isZeroPaceInput(String minutesRaw, String secondsRaw) {
    final minTrimmed = minutesRaw.trim();
    final secTrimmed = secondsRaw.trim();
    if (minTrimmed.isEmpty && secTrimmed.isEmpty) return false;
    final mins = minTrimmed.isEmpty ? 0 : int.tryParse(minTrimmed);
    final secs = secTrimmed.isEmpty ? 0 : int.tryParse(secTrimmed);
    return mins != null &&
        secs != null &&
        mins >= 0 &&
        secs >= 0 &&
        (mins * 60 + secs.clamp(0, 59)) == 0;
  }

  int _currentSplitCount([Activity? activity]) {
    return CoreEngine.computePaceSplits(
      activity ?? _activeResult.activity,
      distanceOverrideMeters: _distanceOverrideMeters,
      splitLengthMeters: _paceSplitLengthMeters,
    ).length;
  }

  void _syncSplitPaceControllers(int splitCount) {
    final cappedCount = splitCount.clamp(0, PaceOverride.maxPaceSplits);
    final keysToRemove = [
      for (final key in _splitPaceControllers.keys)
        if (key < 1 || key > cappedCount) key,
    ];
    for (final key in keysToRemove) {
      final pair = _splitPaceControllers.remove(key);
      pair?.min.dispose();
      pair?.sec.dispose();
    }
    for (var i = 1; i <= cappedCount; i++) {
      _splitPaceControllers.putIfAbsent(
        i,
        () => (
          min: TextEditingController(),
          sec: TextEditingController(),
        ),
      );
    }
  }

  void _pruneOutOfRangeSplitOverrides([Activity? activity]) {
    var splitCount = _currentSplitCount(activity);
    _splitPacesSecondsPerKm.removeWhere(
      (index, _) => index < 1 || index > splitCount,
    );
    _invalidZeroSplitIndices.removeWhere(
      (index) => index < 1 || index > splitCount,
    );
    if (_splitPacesSecondsPerKm.isEmpty && _isSplitLengthMismatched) {
      _paceSplitLengthMeters = unitSplitLengthMeters(widget.unitSystem);
      _clearSplitPaceState();
      splitCount = _currentSplitCount(activity);
    }
    _syncSplitPaceControllers(splitCount);
  }

  ActivityEdit _buildEditFor(Activity activity) {
    final rawCaloriesText = _caloriesController.text.trim();
    final parsedCalories = _parseNonNegativeCalories(rawCaloriesText);
    final clearCalories = rawCaloriesText.isEmpty &&
        (activity.calories != null || _hasCustomCalories);
    final rawDeviceInfoText = _deviceInfoController.text.trim();

    return ActivityEdit(
      title: _titleController.text.trim().isEmpty
          ? activity.title
          : _titleController.text.trim(),
      description: _descriptionController.text.trim(),
      sportType: _sportType,
      distanceOverrideMeters: _distanceOverrideMeters,
      elevationGainOverrideMeters: _elevationGainOverrideMeters,
      elevationOffsetMeters: _elevationOffsetMeters,
      tagBarometricCreator: _tagBarometricCreator,
      paceOverride: _paceOverrideFor(activity),
      caloriesOverride: parsedCalories,
      clearCalories: clearCalories,
      deviceInfoOverride:
          rawDeviceInfoText.isNotEmpty ? rawDeviceInfoText : null,
      clearDeviceInfo: _isDeviceInfoCleared,
      strippedChannels: Set.unmodifiable(_strippedChannels),
    );
  }

  ActivityEdit get _currentEdit => _buildEditFor(_activeResult.activity);

  ActivityEdit _buildPreviewEdit([ActivityEdit? baseEdit]) {
    final edit = baseEdit ?? _currentEdit;
    if (_hasInvalidCalories && !edit.clearCalories) {
      return edit.copyWith(clearCalories: true);
    }
    return edit;
  }

  Activity _buildEffectiveActivity([Activity? sourceActivity]) {
    final activity = sourceActivity ?? _activeResult.activity;
    return CoreEngine.applyEdits(
      activity,
      _buildPreviewEdit(_buildEditFor(activity)),
    );
  }

  void _recomputeEffectiveGeometry(Activity effectiveActivity) {
    final generation = ++_geometryBuildGeneration;
    if (effectiveActivity.trackpoints.length <= 2000 &&
        widget.displayGeometryRunner == null) {
      try {
        final geometry = CoreEngine.buildDisplayGeometry(effectiveActivity);
        setState(() {
          if (generation == _geometryBuildGeneration) {
            _displayGeometry = geometry;
            _geometryLoadFailed = false;
          }
        });
      } catch (e) {
        debugPrint('Display geometry recomputation failed: ${e.runtimeType}');
        setState(() {
          if (generation == _geometryBuildGeneration) {
            _geometryLoadFailed = true;
          }
        });
        _showErrorSnackBar('Could not update route preview.');
      }
      return;
    }
    unawaited(
      (widget.displayGeometryRunner ??
              CoreEngine.buildDisplayGeometryInIsolate)(effectiveActivity)
          .timeout(widget.isolateTimeout)
          .then(
        (geometry) {
          if (!mounted || generation != _geometryBuildGeneration) return;
          setState(() {
            _displayGeometry = geometry;
            _geometryLoadFailed = false;
          });
        },
        onError: (Object e) {
          debugPrint(
            'Display geometry recomputation failed: ${e.runtimeType}',
          );
          if (!mounted || generation != _geometryBuildGeneration) return;
          setState(() {
            _geometryLoadFailed = true;
          });
          _showErrorSnackBar('Could not update route preview.');
        },
      ),
    );
  }

  void _onCaloriesChanged(String value) {
    setState(() {
      _hasCustomCalories = true;
    });
    _scheduleSessionEdited();
  }

  void _clearCalories() {
    setState(() {
      _hasCustomCalories = true;
      _caloriesController.clear();
    });
    _notifySessionEdited();
  }

  void _onDeviceInfoChanged(String value) {
    setState(() {
      _hasCustomDeviceInfo = true;
    });
    _scheduleSessionEdited();
  }

  void _clearDeviceInfo() {
    setState(() {
      _hasCustomDeviceInfo = true;
      _deviceInfoController.clear();
    });
    _notifySessionEdited();
  }

  void _toggleStrippableChannel(StrippableChannel channel, bool keep) {
    setState(() {
      if (keep) {
        _strippedChannels.remove(channel);
      } else {
        _strippedChannels.add(channel);
      }
    });
    _recomputeEffectiveGeometry(_buildEffectiveActivity());
    _notifySessionEdited();
  }

  void _setDistanceOverride(double targetMeters) {
    setState(() {
      _distanceOverrideMeters = targetMeters;
      _distanceOverrideController.text = formatDistanceInput(
        targetMeters,
        units: widget.unitSystem,
      );
      _pruneOutOfRangeSplitOverrides();
    });
    _recomputeEffectiveGeometry(_buildEffectiveActivity());
    _notifySessionEdited();
  }

  void _onDistanceOverrideChanged(String raw) {
    final previousDistance = _distanceOverrideMeters;
    final parsed = parseDistanceOverrideMeters(
      raw,
      units: widget.unitSystem,
    );
    final changed = parsed != previousDistance;
    setState(() {
      _distanceOverrideMeters = parsed;
      if (changed) {
        _pruneOutOfRangeSplitOverrides();
      }
    });
    if (changed) {
      _recomputeEffectiveGeometry(_buildEffectiveActivity());
      _scheduleSessionEdited();
    }
  }

  void _clearDistanceOverride() {
    setState(() {
      _distanceOverrideMeters = null;
      _distanceOverrideController.clear();
      _pruneOutOfRangeSplitOverrides();
    });
    _recomputeEffectiveGeometry(_buildEffectiveActivity());
    _notifySessionEdited();
  }

  void _onElevationGainChanged(String raw) {
    final previousGain = _elevationGainOverrideMeters;
    final trimmed = raw.trim();
    final parsed =
        parseElevationGainMeters(trimmed, units: widget.unitSystem);
    setState(() {
      _elevationGainOverrideMeters = parsed;
      _elevationGainErrorText = (trimmed.isNotEmpty && parsed == null)
          ? 'Enter 0 or a positive number'
          : null;
    });
    if (parsed != previousGain) {
      _recomputeEffectiveGeometry(_buildEffectiveActivity());
      _scheduleSessionEdited();
    }
  }

  void _clearElevationGain() {
    setState(() {
      _elevationGainOverrideMeters = null;
      _elevationGainErrorText = null;
      _elevationGainController.clear();
    });
    _recomputeEffectiveGeometry(_buildEffectiveActivity());
    _notifySessionEdited();
  }

  void _onElevationOffsetChanged(String raw) {
    final previousOffset = _elevationOffsetMeters;
    final trimmed = raw.trim();
    final parsed =
        parseElevationOffsetMeters(trimmed, units: widget.unitSystem);
    final isPartialSign = trimmed == '-' || trimmed == '+';
    setState(() {
      _elevationOffsetMeters = parsed;
      _elevationOffsetErrorText =
          (trimmed.isNotEmpty && !isPartialSign && parsed == null)
              ? 'Enter a valid number'
              : null;
    });
    if (parsed != previousOffset) {
      _recomputeEffectiveGeometry(_buildEffectiveActivity());
      _scheduleSessionEdited();
    }
  }

  void _clearElevationOffset() {
    setState(() {
      _elevationOffsetMeters = null;
      _elevationOffsetErrorText = null;
      _elevationOffsetController.clear();
    });
    _recomputeEffectiveGeometry(_buildEffectiveActivity());
    _notifySessionEdited();
  }

  void _onTagBarometricCreatorChanged(bool value) {
    if (_tagBarometricCreator == value) return;
    setState(() {
      _tagBarometricCreator = value;
    });
    _notifySessionEdited();
  }

  void _onPaceOverrideModeChanged(PaceOverrideMode mode) {
    if (_paceOverrideMode == mode) return;
    setState(() {
      _paceOverrideMode = mode;
      if (mode == PaceOverrideMode.perSplit) {
        _syncSplitPaceControllers(_currentSplitCount());
      }
    });
    _recomputeEffectiveGeometry(_buildEffectiveActivity());
    _notifySessionEdited();
  }

  void _onOverallPaceChanged() {
    final previousPace = _overallPaceSecondsPerKm;
    final minRaw = _overallPaceMinController.text;
    final secRaw = _overallPaceSecController.text;
    final isZero = _isZeroPaceInput(minRaw, secRaw);
    final parsed = parsePaceMinutesSeconds(
      minutesRaw: minRaw,
      secondsRaw: secRaw,
      units: widget.unitSystem,
    );
    setState(() {
      _overallPaceInvalidZero = isZero;
      _overallPaceSecondsPerKm = parsed;
    });
    if (parsed != previousPace) {
      _recomputeEffectiveGeometry(_buildEffectiveActivity());
      _scheduleSessionEdited();
    }
  }

  void _clearOverallPaceOverride() {
    setState(() {
      _overallPaceInvalidZero = false;
      _overallPaceSecondsPerKm = null;
      _overallPaceMinController.clear();
      _overallPaceSecController.clear();
    });
    _recomputeEffectiveGeometry(_buildEffectiveActivity());
    _notifySessionEdited();
  }

  void _onSplitPaceChanged(int splitIndex) {
    final pair = _splitPaceControllers[splitIndex];
    if (pair == null) return;
    final previousPace = _splitPacesSecondsPerKm[splitIndex];
    final minRaw = pair.min.text;
    final secRaw = pair.sec.text;
    final isZero = _isZeroPaceInput(minRaw, secRaw);
    final parsed = parsePaceMinutesSeconds(
      minutesRaw: minRaw,
      secondsRaw: secRaw,
      units: _splitDisplayUnits,
    );
    final nextPace = isZero ? null : parsed;
    setState(() {
      if (isZero) {
        _invalidZeroSplitIndices.add(splitIndex);
        _splitPacesSecondsPerKm.remove(splitIndex);
      } else {
        _invalidZeroSplitIndices.remove(splitIndex);
        if (parsed != null) {
          _splitPacesSecondsPerKm[splitIndex] = parsed;
        } else {
          _splitPacesSecondsPerKm.remove(splitIndex);
        }
      }
    });
    if (nextPace != previousPace) {
      _recomputeEffectiveGeometry(_buildEffectiveActivity());
      _scheduleSessionEdited();
    }
  }

  void _resetSplitPace(int splitIndex) {
    final pair = _splitPaceControllers[splitIndex];
    setState(() {
      _splitPacesSecondsPerKm.remove(splitIndex);
      _invalidZeroSplitIndices.remove(splitIndex);
      pair?.min.clear();
      pair?.sec.clear();
      if (_splitPacesSecondsPerKm.isEmpty && _isSplitLengthMismatched) {
        _paceSplitLengthMeters = unitSplitLengthMeters(widget.unitSystem);
        _clearSplitPaceState();
        _syncSplitPaceControllers(_currentSplitCount());
      }
    });
    _recomputeEffectiveGeometry(_buildEffectiveActivity());
    _notifySessionEdited();
  }

  void _clearSplitPaceState() {
    _splitPacesSecondsPerKm.clear();
    _invalidZeroSplitIndices.clear();
    for (final pair in _splitPaceControllers.values) {
      pair.min.clear();
      pair.sec.clear();
    }
  }

  void _clearAllSplitPaces() {
    setState(() {
      _clearSplitPaceState();
      if (_isSplitLengthMismatched) {
        _paceSplitLengthMeters = unitSplitLengthMeters(widget.unitSystem);
        _syncSplitPaceControllers(_currentSplitCount());
      }
    });
    _recomputeEffectiveGeometry(_buildEffectiveActivity());
    _notifySessionEdited();
  }

  void _resetPaceSplitUnit() {
    setState(() {
      _paceSplitLengthMeters = unitSplitLengthMeters(widget.unitSystem);
      _clearSplitPaceState();
      _syncSplitPaceControllers(_currentSplitCount());
    });
    _recomputeEffectiveGeometry(_buildEffectiveActivity());
    _notifySessionEdited();
  }

  String get _smartDefaultFileName => buildSmartExportFileName(
        startTime: _activeResult.summary.startTime,
        title: _currentEdit.title ?? _activeResult.activity.title,
        extension: _exportFormat.extension,
      );

  String get _resolvedExportFileName => sanitizeExportFileName(
        _fileNameController.text,
        extension: _exportFormat.extension,
        fallback: _smartDefaultFileName,
      );

  Future<ExportResult> _buildExportResult() {
    switch (_exportFormat) {
      case ExportFormat.fit:
        return CoreEngine.exportFitInIsolate(
          _activeResult.activity,
          _currentEdit,
        );
      case ExportFormat.tcx:
        return CoreEngine.exportTcxInIsolate(
          _activeResult.activity,
          _currentEdit,
        );
      case ExportFormat.gpx:
        return CoreEngine.exportGpxInIsolate(
          _activeResult.activity,
          _currentEdit,
        );
      case ExportFormat.kml:
        return CoreEngine.exportKmlInIsolate(
          _activeResult.activity,
          _currentEdit,
        );
    }
  }

  Future<void> _handleSave() async {
    setState(() {
      _isExporting = true;
      _exportStatusMessage = null;
    });
    try {
      final fileName = _resolvedExportFileName;
      final result = await _buildExportResult().timeout(widget.exportTimeout);
      final saved = await widget.platformIoPort
          .saveExportFile(
            suggestedFileName: fileName,
            bytes: result.bytes,
          )
          .timeout(widget.interactiveTimeout);
      if (!mounted) return;
      if (saved) {
        _editPersistDebounce?.cancel();
        _editPersistDebounce = null;
        _hasPendingSessionEdit = false;
        widget.onSessionExported?.call(_buildSessionSnapshot(), _exportFormat);
      }
      setState(() {
        _exportStatusMessage = saved
            ? 'Export File saved as $fileName.'
            : 'Save cancelled.';
      });
    } catch (e) {
      debugPrint('Export save failed: ${e.runtimeType}');
      if (!mounted) return;
      setState(() {
        _exportStatusMessage = 'Could not save Export File. Try again.';
      });
      _showErrorSnackBar('Could not save Export File. Try again.');
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  Future<void> _handleShare() async {
    setState(() {
      _isExporting = true;
      _exportStatusMessage = null;
    });
    try {
      final fileName = _resolvedExportFileName;
      final result = await _buildExportResult().timeout(widget.exportTimeout);
      await widget.platformIoPort
          .shareExportFile(
            fileName: fileName,
            bytes: result.bytes,
          )
          .timeout(widget.interactiveTimeout);
      if (!mounted) return;
      _editPersistDebounce?.cancel();
      _editPersistDebounce = null;
      _hasPendingSessionEdit = false;
      widget.onSessionExported?.call(_buildSessionSnapshot(), _exportFormat);
      setState(() {
        _exportStatusMessage = 'Shared $fileName.';
      });
    } catch (e) {
      debugPrint('Export share failed: ${e.runtimeType}');
      if (!mounted) return;
      setState(() {
        _exportStatusMessage = 'Could not share Export File. Try again.';
      });
      _showErrorSnackBar('Could not share Export File. Try again.');
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  Future<void> _copyTitle() async {
    final title = _currentEdit.title ?? _activeResult.activity.title;
    try {
      await widget.platformIoPort
          .copyToClipboard(title)
          .timeout(widget.exportTimeout);
      if (!mounted) return;
      setState(() {
        _titleCopied = true;
        _descriptionCopied = false;
      });
    } catch (e) {
      debugPrint('Copy title failed: ${e.runtimeType}');
      _showErrorSnackBar('Could not copy title to clipboard.');
    }
  }

  Future<void> _copyDescription() async {
    final description = _currentEdit.description ?? '';
    try {
      await widget.platformIoPort
          .copyToClipboard(description)
          .timeout(widget.exportTimeout);
      if (!mounted) return;
      setState(() {
        _descriptionCopied = true;
        _titleCopied = false;
      });
    } catch (e) {
      debugPrint('Copy description failed: ${e.runtimeType}');
      _showErrorSnackBar('Could not copy description to clipboard.');
    }
  }

  Future<void> _openStravaUploadPage() async {
    try {
      final launched = await widget.platformIoPort
          .launchExternalUrl(
            Uri.parse('https://www.strava.com/upload/select'),
          )
          .timeout(widget.exportTimeout);
      if (!mounted || launched) return;
      setState(() {
        _exportStatusMessage = 'Could not open Strava upload page.';
      });
      _showErrorSnackBar('Could not open Strava upload page.');
    } catch (e) {
      debugPrint('Open Strava upload page failed: ${e.runtimeType}');
      if (!mounted) return;
      setState(() {
        _exportStatusMessage = 'Could not open Strava upload page.';
      });
      _showErrorSnackBar('Could not open Strava upload page.');
    }
  }

  Future<void> _openStickerStudio() async {
    final effectiveActivity = _buildEffectiveActivity();
    final effectiveSummary = CoreEngine.computeSummary(effectiveActivity);
    final geometry =
        _displayGeometry ?? CoreEngine.buildDisplayGeometry(effectiveActivity);
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => StickerStudioScreen(
          activity: effectiveActivity,
          summary: effectiveSummary,
          geometry: geometry,
          unitSystem: widget.unitSystem,
          platformIoPort: widget.platformIoPort,
          initialAppearance: _stickerAppearance,
          onAppearanceChanged: (next) {
            if (!mounted) return;
            setState(() => _stickerAppearance = next);
            widget.onStickerAppearanceChanged?.call(next);
          },
          initialManualAvgHeartRateBpm: _manualAvgHeartRateBpm,
          onManualAvgHeartRateChanged: (bpm) {
            if (!mounted) return;
            setState(() => _manualAvgHeartRateBpm = bpm);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final diagnostics = _activeResult.diagnostics;
    final edit = _currentEdit;
    final previewEdit = _buildPreviewEdit(edit);
    final effectiveActivity =
        CoreEngine.applyEdits(_activeResult.activity, previewEdit);
    final effectiveSummary = CoreEngine.computeSummary(effectiveActivity);
    final distanceDiagnostics = CoreEngine.analyzeDistance(
      _activeResult.activity,
      isImperial: widget.unitSystem == UnitSystem.imperial,
      distanceOverrideMeters: _distanceOverrideMeters,
    );
    final isPaceOverrideEnabled = _isPaceOverrideEnabled;
    final paceSplits =
        isPaceOverrideEnabled && _paceOverrideMode == PaceOverrideMode.perSplit
            ? CoreEngine.computePaceSplits(
                _activeResult.activity,
                distanceOverrideMeters: _distanceOverrideMeters,
                paceOverride: _currentPaceOverride,
                splitLengthMeters: _paceSplitLengthMeters,
              )
            : const <PaceSplit>[];
    final splitMinutesControllers = {
      for (final entry in _splitPaceControllers.entries)
        entry.key: entry.value.min,
    };
    final splitSecondsControllers = {
      for (final entry in _splitPaceControllers.entries)
        entry.key: entry.value.sec,
    };
    final splitErrorTexts = {
      for (final index in _invalidZeroSplitIndices)
        index: 'Pace must be greater than 0:00',
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(_currentEdit.title ?? _activeResult.activity.title),
        leading: IconButton(
          tooltip: 'Back to Start',
          icon: const Icon(Icons.arrow_back),
          onPressed: _handleClose,
        ),
        actions: [
          IconButton(
            key: const Key('settings-button'),
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {
              _flushPendingSessionEdit();
              showSettingsSheet(
                context,
                initialUnitSystem: widget.unitSystem,
                initialThemeMode: widget.themeMode,
                onUnitSystemChanged: (u) => widget.onUnitSystemChanged?.call(u),
                onThemeModeChanged: (m) => widget.onThemeModeChanged?.call(m),
                onOpenQuickGuide: () => showQuickGuideSheet(context),
                onReplayOnboarding: widget.onReplayOnboarding,
                authPort: widget.authPort,
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          if (diagnostics.isNotEmpty) _DiagnosticBanner(diagnostics: diagnostics),
          Expanded(
            child: IndexedStack(
              index: _selectedTab,
              children: [
                _OverviewTab(
                  activity: effectiveActivity,
                  summary: effectiveSummary,
                  distanceDiagnostics: distanceDiagnostics,
                  distanceOverrideMeters: _distanceOverrideMeters,
                  onSetDistanceOverride: _setDistanceOverride,
                  onClearDistanceOverride: _clearDistanceOverride,
                  sourceFileName: widget.sourceFileName,
                  currentTitle: _currentEdit.title ?? _activeResult.activity.title,
                  currentSportType: _sportType,
                  displayGeometry: _displayGeometry,
                  geometryLoadFailed: _geometryLoadFailed,
                  isMapTilesAvailable: _isMapTilesAvailable,
                  unitSystem: widget.unitSystem,
                  missingBiometricLabels: _missingBiometricLabels,
                  isPullingHealthBiometrics: _isPullingHealthBiometrics,
                  healthEnrichmentStatusMessage: _healthEnrichmentStatusMessage,
                  healthEnrichmentStatusIsError: _healthEnrichmentStatusIsError,
                  onPullHealthBiometrics: _pullBiometricsFromHealth,
                ),
                _EditTab(
                  titleController: _titleController,
                  descriptionController: _descriptionController,
                  distanceOverrideController: _distanceOverrideController,
                  hasDistanceOverride: _distanceOverrideMeters != null,
                  unitSystem: widget.unitSystem,
                  onDistanceOverrideChanged: _onDistanceOverrideChanged,
                  onClearDistanceOverride: _clearDistanceOverride,
                  elevationGainController: _elevationGainController,
                  elevationOffsetController: _elevationOffsetController,
                  hasElevationGainOverride:
                      _elevationGainOverrideMeters != null,
                  hasElevationOffsetOverride: _elevationOffsetMeters != null,
                  hasActiveElevationOverride:
                      _currentEdit.hasActiveElevationOverride,
                  tagBarometricCreator: _tagBarometricCreator,
                  onTagBarometricCreatorChanged: _onTagBarometricCreatorChanged,
                  elevationGainErrorText: _elevationGainErrorText,
                  elevationOffsetErrorText: _elevationOffsetErrorText,
                  onElevationGainChanged: _onElevationGainChanged,
                  onClearElevationGain: _clearElevationGain,
                  onElevationOffsetChanged: _onElevationOffsetChanged,
                  onClearElevationOffset: _clearElevationOffset,
                  isPaceOverrideEnabled: isPaceOverrideEnabled,
                  paceOverrideMode: _paceOverrideMode,
                  splitDisplayUnits: _splitDisplayUnits,
                  effectiveSummary: effectiveSummary,
                  overallPaceMinutesController: _overallPaceMinController,
                  overallPaceSecondsController: _overallPaceSecController,
                  hasActiveOverallPaceOverride:
                      _overallPaceSecondsPerKm != null &&
                          _overallPaceSecondsPerKm!.isFinite &&
                          _overallPaceSecondsPerKm! > 0,
                  overallPaceErrorText: _overallPaceErrorText,
                  onPaceOverrideModeChanged: _onPaceOverrideModeChanged,
                  onOverallPaceChanged: _onOverallPaceChanged,
                  onClearOverallPace: _clearOverallPaceOverride,
                  paceSplits: paceSplits,
                  splitMinutesControllers: splitMinutesControllers,
                  splitSecondsControllers: splitSecondsControllers,
                  splitErrorTexts: splitErrorTexts,
                  onSplitPaceChanged: _onSplitPaceChanged,
                  onResetSplitPace: _resetSplitPace,
                  onClearAllSplitPaces: _clearAllSplitPaces,
                  onResetPaceSplitUnit: _resetPaceSplitUnit,
                  hasActiveSplitPaceOverrides:
                      _splitPacesSecondsPerKm.values.any(
                    (p) => p.isFinite && p > 0,
                  ),
                  hasSplitUnitMismatch: _hasSplitUnitMismatch,
                  caloriesController: _caloriesController,
                  caloriesErrorText: _caloriesErrorText,
                  onCaloriesChanged: _onCaloriesChanged,
                  onClearCalories: _clearCalories,
                  deviceInfoController: _deviceInfoController,
                  isDeviceInfoCleared: _isDeviceInfoCleared,
                  onDeviceInfoChanged: _onDeviceInfoChanged,
                  onClearDeviceInfo: _clearDeviceInfo,
                  sportType: _sportType,
                  activity: _activeResult.activity,
                  strippedChannels: _strippedChannels,
                  onToggleChannel: _toggleStrippableChannel,
                  onSportChanged: (sport) {
                    if (sport != null) {
                      setState(() => _sportType = sport);
                      _notifySessionEdited();
                    }
                  },
                  canPullHealthBiometrics: _canPullHealthBiometrics,
                  isPullingHealthBiometrics: _isPullingHealthBiometrics,
                  healthEnrichmentStatusMessage: _healthEnrichmentStatusMessage,
                  healthEnrichmentStatusIsError: _healthEnrichmentStatusIsError,
                  onPullHealthBiometrics: _pullBiometricsFromHealth,
                  blendSources: widget.blendSources,
                  blendConfig: _blendConfig,
                  onBaseTimelineChanged: _onBaseTimelineChanged,
                  onBlendChannelChanged: _onBlendChannelChanged,
                  onBlendMetadataChanged: _updateBlendConfig,
                  stitchParts: _stitchParts,
                  stitchConfig: _stitchConfig,
                  onRemoveGapChanged: (removeGap) {
                    final current = _stitchConfig;
                    if (current == null) return;
                    _updateStitchConfig(current.copyWith(removeGap: removeGap));
                  },
                ),
                _ExportTab(
                  exportFormat: _exportFormat,
                  hasDistanceOverride: _distanceOverrideMeters != null,
                  hasInvalidCalories: _hasInvalidCalories,
                  exportWarnings: CoreEngine.analyzeExportWarnings(
                    _activeResult.activity,
                    _currentEdit,
                    _exportFormat,
                  ),
                  fileNameController: _fileNameController,
                  isExporting: _isExporting,
                  statusMessage: _exportStatusMessage,
                  onFileNameChanged: (value) {
                    _hasCustomFileName = value.trim().isNotEmpty;
                  },
                  onFormatChanged: (format) {
                    setState(() {
                      _exportFormat = format;
                      _exportStatusMessage = null;
                      if (_hasCustomFileName) {
                        _fileNameController.text = sanitizeExportFileName(
                          _fileNameController.text,
                          extension: format.extension,
                          fallback: _smartDefaultFileName,
                        );
                      } else {
                        _fileNameController.text = _smartDefaultFileName;
                      }
                    });
                  },
                  onSave: _handleSave,
                  onShare: _handleShare,
                  titleCopied: _titleCopied,
                  descriptionCopied: _descriptionCopied,
                  onCopyTitle: _copyTitle,
                  onCopyDescription: _copyDescription,
                  onOpenStravaUpload: _openStravaUploadPage,
                  onOpenStickerStudio: _openStickerStudio,
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedTab,
        onDestinationSelected: (index) => setState(() => _selectedTab = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.analytics_outlined),
            selectedIcon: Icon(Icons.analytics),
            label: 'Overview',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune),
            label: 'Edit & Channels',
          ),
          NavigationDestination(
            icon: Icon(Icons.ios_share_outlined),
            selectedIcon: Icon(Icons.ios_share),
            label: 'Export',
          ),
        ],
      ),
    );
  }
}

class _DiagnosticBanner extends StatelessWidget {
  const _DiagnosticBanner({required this.diagnostics});

  final List<Diagnostic> diagnostics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, color: colors.onSecondaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final d in diagnostics)
                    Text(
                      d.message,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSecondaryContainer,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverviewTab extends StatelessWidget {
  const _OverviewTab({
    required this.activity,
    required this.summary,
    required this.distanceDiagnostics,
    required this.distanceOverrideMeters,
    required this.onSetDistanceOverride,
    required this.onClearDistanceOverride,
    required this.sourceFileName,
    required this.currentTitle,
    required this.currentSportType,
    required this.displayGeometry,
    required this.geometryLoadFailed,
    required this.isMapTilesAvailable,
    required this.unitSystem,
    required this.missingBiometricLabels,
    required this.isPullingHealthBiometrics,
    required this.healthEnrichmentStatusMessage,
    required this.healthEnrichmentStatusIsError,
    required this.onPullHealthBiometrics,
  });

  final Activity activity;
  final ActivitySummary summary;
  final DistanceDiagnostics distanceDiagnostics;
  final double? distanceOverrideMeters;
  final ValueChanged<double> onSetDistanceOverride;
  final VoidCallback onClearDistanceOverride;
  final String sourceFileName;
  final String currentTitle;
  final SportType currentSportType;
  final ActivityDisplayGeometry? displayGeometry;
  final bool geometryLoadFailed;
  final bool? isMapTilesAvailable;
  final UnitSystem unitSystem;
  final List<String> missingBiometricLabels;
  final bool isPullingHealthBiometrics;
  final String? healthEnrichmentStatusMessage;
  final bool healthEnrichmentStatusIsError;
  final VoidCallback onPullHealthBiometrics;

  @override
  Widget build(BuildContext context) {
    final distanceText =
        formatDistance(summary.gpsDistanceMeters, units: unitSystem);
    final durationText = formatDuration(summary.duration);
    final paceText = summary.avgPaceSecondsPerKm != null
        ? formatPace(summary.avgPaceSecondsPerKm!, units: unitSystem)
        : '—';
    final elevationText =
        formatElevation(summary.elevationGainMeters, units: unitSystem);
    final avgHrText =
        summary.avgHeartRateBpm != null ? '${summary.avgHeartRateBpm} bpm' : '—';
    final maxHrText =
        summary.maxHeartRateBpm != null ? '${summary.maxHeartRateBpm} bpm' : '—';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  currentTitle,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  '${currentSportType.displayName} • $sourceFileName',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (displayGeometry != null)
          RouteMapCard(
            routePoints: displayGeometry!.routePoints,
            isOnline: isMapTilesAvailable,
          )
        else if (geometryLoadFailed)
          Card(
            key: const Key('geometry-load-error-card'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Could not build route preview for this Activity.',
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          const Card(
            child: SizedBox(
              height: 240,
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              _StatRow(label: 'Distance', value: distanceText),
              const Divider(height: 1),
              _StatRow(label: 'Duration', value: durationText),
              const Divider(height: 1),
              _StatRow(label: 'Average Pace', value: paceText),
              const Divider(height: 1),
              _StatRow(
                label: 'Elevation Gain',
                value: elevationText,
              ),
              const Divider(height: 1),
              _StatRow(label: 'Average Heart Rate', value: avgHrText),
              const Divider(height: 1),
              _StatRow(label: 'Max Heart Rate', value: maxHrText),
              const Divider(height: 1),
              _StatRow(
                label: 'Trackpoints',
                value: '${summary.trackpointCount}',
              ),
              const Divider(height: 1),
              _StatRow(
                label: 'Laps',
                value: '${summary.lapCount}',
              ),
              if (summary.calories != null) ...[
                const Divider(height: 1),
                _StatRow(
                  label: 'Calories',
                  value: '${summary.calories} kcal',
                ),
              ],
              if (summary.deviceInfo != null) ...[
                const Divider(height: 1),
                _StatRow(
                  label: 'Device',
                  value: summary.deviceInfo!,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _StravaTaxCard(
          diagnostics: distanceDiagnostics,
          distanceOverrideMeters: distanceOverrideMeters,
          unitSystem: unitSystem,
          onSetDistanceOverride: onSetDistanceOverride,
          onClearDistanceOverride: onClearDistanceOverride,
        ),
        if (displayGeometry != null) ...[
          const SizedBox(height: 12),
          ChannelChartsSection(
            geometry: displayGeometry!,
            unitSystem: unitSystem,
          ),
        ],
        if (activity.laps.isNotEmpty) ...[
          const SizedBox(height: 12),
          LapTableCard(
            laps: activity.laps,
            unitSystem: unitSystem,
          ),
        ],
        if (missingBiometricLabels.isNotEmpty ||
            healthEnrichmentStatusMessage != null) ...[
          const SizedBox(height: 12),
          _HealthBiometricsEnrichmentCard(
            missingLabels: missingBiometricLabels,
            isPulling: isPullingHealthBiometrics,
            statusMessage: healthEnrichmentStatusMessage,
            statusIsError: healthEnrichmentStatusIsError,
            onPull: onPullHealthBiometrics,
          ),
        ],
      ],
    );
  }
}

class _HealthBiometricsEnrichmentCard extends StatelessWidget {
  const _HealthBiometricsEnrichmentCard({
    required this.missingLabels,
    required this.isPulling,
    required this.statusMessage,
    required this.statusIsError,
    required this.onPull,
  });

  final List<String> missingLabels;
  final bool isPulling;
  final String? statusMessage;
  final bool statusIsError;
  final VoidCallback onPull;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasMissing = missingLabels.isNotEmpty;

    return Card(
      key: const Key('overview-health-enrichment-card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hasMissing) ...[
              Row(
                children: [
                  Icon(
                    Icons.monitor_heart_outlined,
                    size: 20,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Missing ${missingLabels.join(', ')}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Pull matching biometrics from on-device Health Connect / Apple Health without modifying your route or recorded distance.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                key: const Key('overview-pull-health-biometrics-button'),
                onPressed: isPulling ? null : onPull,
                icon: isPulling
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.favorite_outline),
                label: Text(
                  isPulling
                      ? 'Pulling from Health...'
                      : 'Pull Biometrics from Health',
                ),
              ),
            ],
            if (statusMessage != null) ...[
              if (hasMissing) const SizedBox(height: 10),
              Text(
                statusMessage!,
                key: const Key('health-enrichment-status-message'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: statusIsError
                          ? scheme.error
                          : scheme.onSurfaceVariant,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StravaTaxCard extends StatelessWidget {
  const _StravaTaxCard({
    required this.diagnostics,
    required this.distanceOverrideMeters,
    required this.unitSystem,
    required this.onSetDistanceOverride,
    required this.onClearDistanceOverride,
  });

  final DistanceDiagnostics diagnostics;
  final double? distanceOverrideMeters;
  final UnitSystem unitSystem;
  final ValueChanged<double> onSetDistanceOverride;
  final VoidCallback onClearDistanceOverride;

  Future<void> _openQuickOverrideDialog(BuildContext context) async {
    final result = await showDialog<_QuickOverrideDialogResult>(
      context: context,
      builder: (_) => _QuickDistanceOverrideDialog(
        initialMeters: distanceOverrideMeters,
        fallbackHintMeters: diagnostics.effectiveDistanceMeters,
        unitSystem: unitSystem,
      ),
    );
    if (result == null) return;
    if (result.cleared) {
      onClearDistanceOverride();
    } else if (result.meters != null) {
      onSetDistanceOverride(result.meters!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final unitSuffix = distanceUnitLabel(unitSystem);
    final recordedText = diagnostics.recordedDistanceMeters != null
        ? formatPreciseDistance(
            diagnostics.recordedDistanceMeters!,
            units: unitSystem,
          )
        : '—';
    final gpsText = diagnostics.gpsDistanceMeters > 0
        ? formatDistance(diagnostics.gpsDistanceMeters, units: unitSystem)
        : '—';
    final predictedText =
        '${diagnostics.predictedStravaDisplayValue.toStringAsFixed(2)} $unitSuffix';
    final taxText = diagnostics.stravaTaxMeters != null
        ? '${diagnostics.stravaTaxMeters! >= 0 ? '+' : ''}${formatPreciseDistance(diagnostics.stravaTaxMeters!, units: unitSystem)}'
        : '—';

    final lacksRecordedDistance = diagnostics.recordedDistanceMeters == null;
    final hasStravaTaxDiscrepancy =
        diagnostics.stravaTaxMeters != null &&
        diagnostics.stravaTaxMeters!.abs() >= 0.5;
    final showQuickOverride =
        lacksRecordedDistance ||
        hasStravaTaxDiscrepancy ||
        distanceOverrideMeters != null;
    final reminderText = distanceOverrideMeters != null
        ? 'Export as FIT or TCX so Strava honors your Distance Override (GPX drops distance).'
        : lacksRecordedDistance
            ? 'This Source File lacks recorded distance. Set a Distance Override and export as FIT or TCX so Strava honors it.'
            : 'Recorded distance differs from raw GPS. Export as FIT or TCX so Strava honors recorded distance or any Distance Override.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          key: const Key('strava-tax-card'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Text(
                  'Strava Tax Diagnostics',
                  style: theme.textTheme.titleSmall,
                ),
              ),
              _StatRow(label: 'Recorded Distance', value: recordedText),
              const Divider(height: 1),
              _StatRow(label: 'GPS Distance (2D Haversine)', value: gpsText),
              const Divider(height: 1),
              _StatRow(label: 'Strava Tax Discrepancy', value: taxText),
              const Divider(height: 1),
              _StatRow(
                label: 'Predicted Strava Display',
                value: predictedText,
              ),
              if (distanceOverrideMeters != null) ...[
                const Divider(height: 1),
                _StatRow(
                  label: 'Distance Override',
                  value: formatDistance(
                    distanceOverrideMeters!,
                    units: unitSystem,
                  ),
                ),
              ],
              if (showQuickOverride) ...[
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 18,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              reminderText,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        key: const Key('overview-set-distance-override-button'),
                        onPressed: () => _openQuickOverrideDialog(context),
                        icon: const Icon(Icons.straighten),
                        label: const Text('Set Distance Override'),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (diagnostics.dropsMilestone &&
            diagnostics.nudgeTargetMeters != null &&
            diagnostics.nudgeTargetDisplayValue != null) ...[
          const SizedBox(height: 12),
          Card(
            key: const Key('strava-truncation-warning-card'),
            color: colors.tertiaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: colors.onTertiaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Strava Floor-Truncation Warning',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colors.onTertiaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Strava rounds down to 2 decimals ($predictedText), which drops the ${diagnostics.nudgeTargetDisplayValue!.toStringAsFixed(2)} $unitSuffix milestone.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onTertiaryContainer,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.tonalIcon(
                    key: const Key('nudge-distance-override-button'),
                    onPressed: () =>
                        onSetDistanceOverride(diagnostics.nudgeTargetMeters!),
                    icon: const Icon(Icons.auto_fix_high),
                    label: Text(
                      'Nudge to ${diagnostics.nudgeTargetDisplayValue!.toStringAsFixed(2)} $unitSuffix',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _QuickOverrideDialogResult {
  const _QuickOverrideDialogResult({this.meters, this.cleared = false});

  final double? meters;
  final bool cleared;
}

class _QuickDistanceOverrideDialog extends StatefulWidget {
  const _QuickDistanceOverrideDialog({
    required this.initialMeters,
    required this.fallbackHintMeters,
    required this.unitSystem,
  });

  final double? initialMeters;
  final double fallbackHintMeters;
  final UnitSystem unitSystem;

  @override
  State<_QuickDistanceOverrideDialog> createState() =>
      _QuickDistanceOverrideDialogState();
}

class _QuickDistanceOverrideDialogState
    extends State<_QuickDistanceOverrideDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.initialMeters != null
          ? formatDistanceInput(widget.initialMeters!, units: widget.unitSystem)
          : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty && widget.initialMeters != null) {
      Navigator.of(context).pop(const _QuickOverrideDialogResult(cleared: true));
      return;
    }
    final parsed = parseDistanceOverrideMeters(
      trimmed,
      units: widget.unitSystem,
    );
    if (parsed == null) {
      setState(() {
        _errorText =
            'Enter a positive distance in ${distanceUnitLabel(widget.unitSystem)}.';
      });
      return;
    }
    Navigator.of(context).pop(_QuickOverrideDialogResult(meters: parsed));
  }

  @override
  Widget build(BuildContext context) {
    final unitSuffix = distanceUnitLabel(widget.unitSystem);
    return AlertDialog(
      key: const Key('overview-distance-override-dialog'),
      title: const Text('Set Distance Override'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Export as FIT or TCX so Strava honors your Distance Override (GPX drops distance).',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('overview-distance-override-field'),
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'Target Distance ($unitSuffix)',
              hintText: formatDistanceInput(
                widget.fallbackHintMeters,
                units: widget.unitSystem,
              ),
              errorText: _errorText,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        if (widget.initialMeters != null)
          TextButton(
            key: const Key('overview-clear-distance-override-button'),
            onPressed: () => Navigator.of(context).pop(
              const _QuickOverrideDialogResult(cleared: true),
            ),
            child: const Text('Clear'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('overview-apply-distance-override-button'),
          onPressed: _submit,
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _SequentialStitchingSection extends StatelessWidget {
  const _SequentialStitchingSection({
    required this.parts,
    required this.config,
    required this.unitSystem,
    required this.onRemoveGapChanged,
  });

  final List<StitchedPartInfo> parts;
  final StitchConfiguration config;
  final UnitSystem unitSystem;
  final ValueChanged<bool> onRemoveGapChanged;

  static String _formatUtcTime(DateTime dt) {
    final u = dt.toUtc();
    final hh = u.hour.toString().padLeft(2, '0');
    final mm = u.minute.toString().padLeft(2, '0');
    final ss = u.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss UTC';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Sequential Stitching',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              for (var i = 0; i < parts.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                ListTile(
                  key: Key('stitch-part-$i'),
                  leading: CircleAvatar(
                    radius: 14,
                    child: Text('${i + 1}'),
                  ),
                  title: Text('Part ${i + 1}: ${parts[i].fileName}'),
                  subtitle: Text(
                    '${_formatUtcTime(parts[i].effectiveStartTime)} – ${_formatUtcTime(parts[i].effectiveEndTime)} • '
                    '${formatDistance(parts[i].distanceMeters, units: unitSystem)} • '
                    '${parts[i].keptTrackpointCount} pts'
                    '${parts[i].trimmedHeadCount > 0 ? ' (trimmed ${parts[i].trimmedHeadCount})' : ''}',
                  ),
                ),
              ],
              const Divider(height: 1),
              SwitchListTile(
                key: const Key('stitch-remove-gap-switch'),
                title: const Text('Remove gap'),
                subtitle: const Text(
                  'Shift subsequent parts flush against the preceding part for continuous elapsed time.',
                ),
                value: config.removeGap,
                onChanged: onRemoveGapChanged,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChannelBlendingSection extends StatelessWidget {
  const _ChannelBlendingSection({
    required this.sources,
    required this.config,
    required this.onBaseTimelineChanged,
    required this.onChannelChanged,
    required this.onMetadataChanged,
  });

  final List<BlendSource> sources;
  final BlendConfiguration config;
  final ValueChanged<String?> onBaseTimelineChanged;
  final void Function(Channel channel, String? sourceId) onChannelChanged;
  final ValueChanged<BlendConfiguration> onMetadataChanged;

  static String _channelLabel(Channel channel) {
    switch (channel) {
      case Channel.gps:
        return 'GPS Position';
      case Channel.elevation:
        return 'Elevation';
      case Channel.distance:
        return 'Cumulative Distance';
      case Channel.heartRate:
        return 'Heart Rate';
      case Channel.cadence:
        return 'Cadence';
      case Channel.power:
        return 'Power';
      case Channel.temperature:
        return 'Temperature';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Channel Blending',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  key: const Key('blend-base-timeline-dropdown'),
                  initialValue: config.baseSourceId,
                  decoration: const InputDecoration(
                    labelText: 'Base Timeline',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final s in sources)
                      DropdownMenuItem(
                        value: s.id,
                        child: Text(
                          '${s.fileName} (${s.activity.trackpoints.length} pts)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: onBaseTimelineChanged,
                ),
                const SizedBox(height: 16),
                Text(
                  'Telemetry Channels (±5s alignment)',
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                for (final channel in Channel.values) ...[
                  Builder(
                    builder: (context) {
                      final matching = sources
                          .where(
                            (s) => s.activity.availableChannels.contains(channel),
                          )
                          .toList();
                      if (matching.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            '${_channelLabel(channel)}: Not present in any Source File',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        );
                      }
                      final selectedId = config.channelSources[channel];
                      final effectiveValue = matching.any((s) => s.id == selectedId)
                          ? selectedId
                          : matching.first.id;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: DropdownButtonFormField<String>(
                          key: Key('blend-channel-${channel.name}-dropdown'),
                          initialValue: effectiveValue,
                          decoration: InputDecoration(
                            labelText: _channelLabel(channel),
                            border: const OutlineInputBorder(),
                          ),
                          items: [
                            for (final s in matching)
                              DropdownMenuItem(
                                value: s.id,
                                child: Text(
                                  s.fileName,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (id) => onChannelChanged(channel, id),
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  'Activity Metadata Sources',
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('blend-meta-laps-dropdown'),
                  initialValue: config.lapsSourceId ?? config.baseSourceId,
                  decoration: const InputDecoration(
                    labelText: 'Laps Source',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final s in sources)
                      DropdownMenuItem(
                        value: s.id,
                        child: Text(
                          '${s.fileName} (${s.activity.laps.length} laps)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (id) {
                    if (id != null) {
                      onMetadataChanged(config.copyWith(lapsSourceId: id));
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('blend-meta-calories-dropdown'),
                  initialValue: config.caloriesSourceId ?? config.baseSourceId,
                  decoration: const InputDecoration(
                    labelText: 'Calories Source',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final s in sources)
                      DropdownMenuItem(
                        value: s.id,
                        child: Text(
                          '${s.fileName} (${s.activity.calories ?? '—'} kcal)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (id) {
                    if (id != null) {
                      onMetadataChanged(config.copyWith(caloriesSourceId: id));
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('blend-meta-sport-dropdown'),
                  initialValue: config.sportTypeSourceId ?? config.baseSourceId,
                  decoration: const InputDecoration(
                    labelText: 'Sport Type Source',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final s in sources)
                      DropdownMenuItem(
                        value: s.id,
                        child: Text(
                          '${s.fileName} (${s.activity.sportType.displayName})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (id) {
                    if (id != null) {
                      onMetadataChanged(config.copyWith(sportTypeSourceId: id));
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('blend-meta-device-dropdown'),
                  initialValue: config.deviceInfoSourceId ?? config.baseSourceId,
                  decoration: const InputDecoration(
                    labelText: 'Device Info Source',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final s in sources)
                      DropdownMenuItem(
                        value: s.id,
                        child: Text(
                          '${s.fileName} (${s.activity.deviceInfo ?? '—'})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (id) {
                    if (id != null) {
                      onMetadataChanged(config.copyWith(deviceInfoSourceId: id));
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      title: Text(label),
      trailing: Text(
        value,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

class _EditTab extends StatelessWidget {
  const _EditTab({
    required this.titleController,
    required this.descriptionController,
    required this.distanceOverrideController,
    required this.hasDistanceOverride,
    required this.unitSystem,
    required this.onDistanceOverrideChanged,
    required this.onClearDistanceOverride,
    required this.elevationGainController,
    required this.elevationOffsetController,
    required this.hasElevationGainOverride,
    required this.hasElevationOffsetOverride,
    required this.hasActiveElevationOverride,
    required this.tagBarometricCreator,
    required this.onTagBarometricCreatorChanged,
    this.elevationGainErrorText,
    this.elevationOffsetErrorText,
    required this.onElevationGainChanged,
    required this.onClearElevationGain,
    required this.onElevationOffsetChanged,
    required this.onClearElevationOffset,
    required this.isPaceOverrideEnabled,
    required this.paceOverrideMode,
    required this.splitDisplayUnits,
    required this.effectiveSummary,
    required this.overallPaceMinutesController,
    required this.overallPaceSecondsController,
    required this.hasActiveOverallPaceOverride,
    this.overallPaceErrorText,
    required this.onPaceOverrideModeChanged,
    required this.onOverallPaceChanged,
    required this.onClearOverallPace,
    required this.paceSplits,
    required this.splitMinutesControllers,
    required this.splitSecondsControllers,
    required this.splitErrorTexts,
    required this.onSplitPaceChanged,
    required this.onResetSplitPace,
    required this.onClearAllSplitPaces,
    required this.onResetPaceSplitUnit,
    required this.hasActiveSplitPaceOverrides,
    required this.hasSplitUnitMismatch,
    required this.caloriesController,
    this.caloriesErrorText,
    required this.onCaloriesChanged,
    required this.onClearCalories,
    required this.deviceInfoController,
    required this.isDeviceInfoCleared,
    required this.onDeviceInfoChanged,
    required this.onClearDeviceInfo,
    required this.sportType,
    required this.activity,
    required this.strippedChannels,
    required this.onToggleChannel,
    required this.onSportChanged,
    required this.canPullHealthBiometrics,
    required this.isPullingHealthBiometrics,
    required this.healthEnrichmentStatusMessage,
    required this.healthEnrichmentStatusIsError,
    required this.onPullHealthBiometrics,
    this.blendSources,
    this.blendConfig,
    this.onBaseTimelineChanged,
    this.onBlendChannelChanged,
    this.onBlendMetadataChanged,
    this.stitchParts,
    this.stitchConfig,
    this.onRemoveGapChanged,
  });

  final TextEditingController titleController;
  final TextEditingController descriptionController;
  final TextEditingController distanceOverrideController;
  final bool hasDistanceOverride;
  final UnitSystem unitSystem;
  final ValueChanged<String> onDistanceOverrideChanged;
  final VoidCallback onClearDistanceOverride;
  final TextEditingController elevationGainController;
  final TextEditingController elevationOffsetController;
  final bool hasElevationGainOverride;
  final bool hasElevationOffsetOverride;
  final bool hasActiveElevationOverride;
  final bool tagBarometricCreator;
  final ValueChanged<bool> onTagBarometricCreatorChanged;
  final String? elevationGainErrorText;
  final String? elevationOffsetErrorText;
  final ValueChanged<String> onElevationGainChanged;
  final VoidCallback onClearElevationGain;
  final ValueChanged<String> onElevationOffsetChanged;
  final VoidCallback onClearElevationOffset;
  final bool isPaceOverrideEnabled;
  final PaceOverrideMode paceOverrideMode;
  final UnitSystem splitDisplayUnits;
  final ActivitySummary effectiveSummary;
  final TextEditingController overallPaceMinutesController;
  final TextEditingController overallPaceSecondsController;
  final bool hasActiveOverallPaceOverride;
  final String? overallPaceErrorText;
  final ValueChanged<PaceOverrideMode> onPaceOverrideModeChanged;
  final VoidCallback onOverallPaceChanged;
  final VoidCallback onClearOverallPace;
  final List<PaceSplit> paceSplits;
  final Map<int, TextEditingController> splitMinutesControllers;
  final Map<int, TextEditingController> splitSecondsControllers;
  final Map<int, String?> splitErrorTexts;
  final ValueChanged<int> onSplitPaceChanged;
  final ValueChanged<int> onResetSplitPace;
  final VoidCallback onClearAllSplitPaces;
  final VoidCallback onResetPaceSplitUnit;
  final bool hasActiveSplitPaceOverrides;
  final bool hasSplitUnitMismatch;
  final TextEditingController caloriesController;
  final String? caloriesErrorText;
  final ValueChanged<String> onCaloriesChanged;
  final VoidCallback onClearCalories;
  final TextEditingController deviceInfoController;
  final bool isDeviceInfoCleared;
  final ValueChanged<String> onDeviceInfoChanged;
  final VoidCallback onClearDeviceInfo;
  final SportType sportType;
  final Activity activity;
  final Set<StrippableChannel> strippedChannels;
  final void Function(StrippableChannel channel, bool keep) onToggleChannel;
  final ValueChanged<SportType?> onSportChanged;
  final bool canPullHealthBiometrics;
  final bool isPullingHealthBiometrics;
  final String? healthEnrichmentStatusMessage;
  final bool healthEnrichmentStatusIsError;
  final VoidCallback onPullHealthBiometrics;
  final List<BlendSource>? blendSources;
  final BlendConfiguration? blendConfig;
  final ValueChanged<String?>? onBaseTimelineChanged;
  final void Function(Channel channel, String? sourceId)? onBlendChannelChanged;
  final ValueChanged<BlendConfiguration>? onBlendMetadataChanged;
  final List<StitchedPartInfo>? stitchParts;
  final StitchConfiguration? stitchConfig;
  final ValueChanged<bool>? onRemoveGapChanged;

  bool _isChannelPresent(StrippableChannel channel) {
    switch (channel) {
      case StrippableChannel.heartRate:
        return activity.availableChannels.contains(Channel.heartRate);
      case StrippableChannel.gps:
        return activity.availableChannels.contains(Channel.gps);
      case StrippableChannel.elevation:
        return activity.availableChannels.contains(Channel.elevation);
      case StrippableChannel.cadence:
        return activity.availableChannels.contains(Channel.cadence);
      case StrippableChannel.power:
        return activity.availableChannels.contains(Channel.power);
      case StrippableChannel.temperature:
        return activity.availableChannels.contains(Channel.temperature);
      case StrippableChannel.calories:
        return activity.calories != null;
      case StrippableChannel.laps:
        return activity.laps.isNotEmpty;
      case StrippableChannel.deviceInfo:
        return activity.deviceInfo != null &&
            activity.deviceInfo!.trim().isNotEmpty;
    }
  }

  @override
  Widget build(BuildContext context) {
    final unitSuffix = distanceUnitLabel(unitSystem);
    return ListView(
      key: const Key('edit-tab-list'),
      padding: const EdgeInsets.all(16),
      children: [
        if (blendSources != null &&
            blendSources!.length >= 2 &&
            blendConfig != null) ...[
          _ChannelBlendingSection(
            sources: blendSources!,
            config: blendConfig!,
            onBaseTimelineChanged: onBaseTimelineChanged!,
            onChannelChanged: onBlendChannelChanged!,
            onMetadataChanged: onBlendMetadataChanged!,
          ),
          const SizedBox(height: 20),
        ],
        if (stitchParts != null &&
            stitchParts!.length >= 2 &&
            stitchConfig != null) ...[
          _SequentialStitchingSection(
            parts: stitchParts!,
            config: stitchConfig!,
            unitSystem: unitSystem,
            onRemoveGapChanged: onRemoveGapChanged!,
          ),
          const SizedBox(height: 20),
        ],
        TextField(
          key: const Key('edit-title-field'),
          controller: titleController,
          decoration: const InputDecoration(
            labelText: 'Activity Title',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('edit-description-field'),
          controller: descriptionController,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Description',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<SportType>(
          key: const Key('edit-sport-dropdown'),
          initialValue: sportType,
          decoration: const InputDecoration(
            labelText: 'Sport Type',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final sport in SportType.values)
              DropdownMenuItem(
                value: sport,
                child: Text(sport.displayName),
              ),
          ],
          onChanged: onSportChanged,
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('edit-distance-override-field'),
          controller: distanceOverrideController,
          onChanged: onDistanceOverrideChanged,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Distance Override ($unitSuffix)',
            hintText: 'Leave empty to keep original distance',
            border: const OutlineInputBorder(),
            suffixIcon: hasDistanceOverride ||
                    distanceOverrideController.text.isNotEmpty
                ? IconButton(
                    key: const Key('clear-distance-override-button'),
                    tooltip: 'Clear Distance Override',
                    icon: const Icon(Icons.clear),
                    onPressed: onClearDistanceOverride,
                  )
                : null,
          ),
        ),
        const SizedBox(height: 16),
        ElevationOverrideCard(
          gainController: elevationGainController,
          offsetController: elevationOffsetController,
          unitSystem: unitSystem,
          isElevationStripped:
              strippedChannels.contains(StrippableChannel.elevation),
          hasGainOverride: hasElevationGainOverride,
          hasOffsetOverride: hasElevationOffsetOverride,
          hasActiveOverride: hasActiveElevationOverride,
          tagBarometricCreator: tagBarometricCreator,
          isDeviceInfoCleared:
              isDeviceInfoCleared ||
              strippedChannels.contains(StrippableChannel.deviceInfo),
          onTagBarometricCreatorChanged: onTagBarometricCreatorChanged,
          gainErrorText: elevationGainErrorText,
          offsetErrorText: elevationOffsetErrorText,
          onGainChanged: onElevationGainChanged,
          onClearGain: onClearElevationGain,
          onOffsetChanged: onElevationOffsetChanged,
          onClearOffset: onClearElevationOffset,
        ),
        const SizedBox(height: 16),
        PaceOverrideCard(
          isEnabled: isPaceOverrideEnabled,
          mode: paceOverrideMode,
          unitSystem: unitSystem,
          splitDisplayUnits: splitDisplayUnits,
          effectiveSummary: effectiveSummary,
          overallMinutesController: overallPaceMinutesController,
          overallSecondsController: overallPaceSecondsController,
          hasActiveOverallOverride: hasActiveOverallPaceOverride,
          overallPaceErrorText: overallPaceErrorText,
          onModeChanged: onPaceOverrideModeChanged,
          onOverallPaceChanged: onOverallPaceChanged,
          onClearOverall: onClearOverallPace,
          splits: paceSplits,
          splitMinutesControllers: splitMinutesControllers,
          splitSecondsControllers: splitSecondsControllers,
          splitErrorTexts: splitErrorTexts,
          onSplitPaceChanged: onSplitPaceChanged,
          onResetSplit: onResetSplitPace,
          onClearAllSplits: onClearAllSplitPaces,
          onResetSplitUnit: onResetPaceSplitUnit,
          hasActiveSplitOverrides: hasActiveSplitPaceOverrides,
          hasSplitUnitMismatch: hasSplitUnitMismatch,
          savedSplitLengthLabel:
              splitDisplayUnits == UnitSystem.imperial ? '1 mi' : '1 km',
          currentSplitLengthLabel:
              unitSystem == UnitSystem.imperial ? '1 mi' : '1 km',
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('edit-calories-field'),
          controller: caloriesController,
          onChanged: onCaloriesChanged,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Calories (kcal)',
            hintText: 'Leave empty to omit calories',
            errorText: caloriesErrorText,
            border: const OutlineInputBorder(),
            suffixIcon: caloriesController.text.isNotEmpty
                ? IconButton(
                    key: const Key('clear-calories-button'),
                    tooltip: 'Clear Calories',
                    icon: const Icon(Icons.clear),
                    onPressed: onClearCalories,
                  )
                : null,
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('edit-device-info-field'),
          controller: deviceInfoController,
          onChanged: onDeviceInfoChanged,
          decoration: InputDecoration(
            labelText: 'Device / Creator Info',
            hintText: 'Leave empty to omit device info',
            border: const OutlineInputBorder(),
            suffixIcon: deviceInfoController.text.isNotEmpty
                ? IconButton(
                    key: const Key('clear-device-info-button'),
                    tooltip: 'Clear Device / Creator Info',
                    icon: const Icon(Icons.clear),
                    onPressed: onClearDeviceInfo,
                  )
                : null,
          ),
        ),
        if (isDeviceInfoCleared)
          Padding(
            key: const Key('device-info-strip-note'),
            padding: const EdgeInsets.only(top: 8),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.tertiaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 18,
                    color: Theme.of(context).colorScheme.onTertiaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Clearing Device / Creator Info means target platforms such as Strava may apply automatic elevation correction or re-evaluate stats.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onTertiaryContainer,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 20),
        Text(
          'Channel Controls (Keep / Strip)',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Builder(
          builder: (context) {
            final sensorAndLapChannels = StrippableChannel.values.where(
              (c) =>
                  c != StrippableChannel.calories &&
                  c != StrippableChannel.deviceInfo,
            );
            final presentChannels = [
              for (final ch in sensorAndLapChannels)
                if (_isChannelPresent(ch)) ch,
            ];
            final absentChannels = [
              for (final ch in sensorAndLapChannels)
                if (ch != StrippableChannel.laps && !_isChannelPresent(ch)) ch,
            ];

            Widget buildChannelTile(StrippableChannel channel, bool isPresent) {
              final isKept = !strippedChannels.contains(channel);
              final subtitleText = !isPresent
                  ? 'Not in this Source File'
                  : (channel == StrippableChannel.laps &&
                          activity.laps.length > 1)
                      ? 'Present (${activity.laps.length} Laps)'
                      : (isKept
                          ? 'Present — keep on export'
                          : 'Present — stripped on export');
              return SwitchListTile(
                key: Key('channel-toggle-${channel.name}'),
                title: Text(channel.displayName),
                subtitle: Text(subtitleText),
                value: isPresent && isKept,
                onChanged:
                    isPresent ? (keep) => onToggleChannel(channel, keep) : null,
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (presentChannels.isNotEmpty)
                  Card(
                    child: Column(
                      children: [
                        for (final channel in presentChannels)
                          buildChannelTile(channel, true),
                      ],
                    ),
                  ),
                if (absentChannels.isNotEmpty) ...[
                  if (presentChannels.isNotEmpty) const SizedBox(height: 8),
                  Card(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.45),
                    child: ExpansionTile(
                      key: const Key('absent-channels-section'),
                      initiallyExpanded: false,
                      title: Text(
                        'Not in this Source File',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                      subtitle: Text(
                        '${absentChannels.length} absent',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'These channels were not recorded in this Source File. You can pull matching biometrics from Health or add them from another Source File using Channel Blending.',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                              if (canPullHealthBiometrics) ...[
                                const SizedBox(height: 10),
                                OutlinedButton.icon(
                                  key: const Key(
                                    'absent-channels-pull-health-biometrics-button',
                                  ),
                                  onPressed: isPullingHealthBiometrics
                                      ? null
                                      : onPullHealthBiometrics,
                                  icon: isPullingHealthBiometrics
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.favorite_outline),
                                  label: Text(
                                    isPullingHealthBiometrics
                                        ? 'Pulling from Health...'
                                        : 'Pull Biometrics from Health',
                                  ),
                                ),
                              ],
                              if (healthEnrichmentStatusMessage != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  healthEnrichmentStatusMessage!,
                                  key: const Key(
                                    'absent-channels-health-status-message',
                                  ),
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: healthEnrichmentStatusIsError
                                            ? Theme.of(context)
                                                .colorScheme
                                                .error
                                            : Theme.of(context)
                                                .colorScheme
                                                .onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        for (final channel in absentChannels)
                          buildChannelTile(channel, false),
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ExportTab extends StatelessWidget {
  const _ExportTab({
    required this.exportFormat,
    required this.hasDistanceOverride,
    this.hasInvalidCalories = false,
    required this.exportWarnings,
    required this.fileNameController,
    required this.isExporting,
    required this.statusMessage,
    required this.onFileNameChanged,
    required this.onFormatChanged,
    required this.onSave,
    required this.onShare,
    required this.titleCopied,
    required this.descriptionCopied,
    required this.onCopyTitle,
    required this.onCopyDescription,
    required this.onOpenStravaUpload,
    required this.onOpenStickerStudio,
  });

  final ExportFormat exportFormat;
  final bool hasDistanceOverride;
  final bool hasInvalidCalories;
  final List<ExportWarning> exportWarnings;
  final TextEditingController fileNameController;
  final bool isExporting;
  final String? statusMessage;
  final ValueChanged<String> onFileNameChanged;
  final ValueChanged<ExportFormat> onFormatChanged;
  final VoidCallback onSave;
  final VoidCallback onShare;
  final bool titleCopied;
  final bool descriptionCopied;
  final VoidCallback onCopyTitle;
  final VoidCallback onCopyDescription;
  final VoidCallback onOpenStravaUpload;
  final VoidCallback onOpenStickerStudio;

  bool _isProminentDistanceOverrideWarning(ExportWarning w) =>
      hasDistanceOverride &&
      ((exportFormat == ExportFormat.gpx &&
              w.code == ExportWarningCode.gpxDropsCumulativeDistance) ||
          (exportFormat == ExportFormat.kml &&
              w.code == ExportWarningCode.kmlDropsCumulativeDistance));

  @override
  Widget build(BuildContext context) {
    final shortLabel = exportFormat.extension.toUpperCase();
    final hasBlockingWarning = exportWarnings.any((w) => w.isBlocking);
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return ListView(
      key: const Key('export-tab-list'),
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<ExportFormat>(
          key: const Key('export-format-selector'),
          segments: [
            for (final format in ExportFormat.values)
              ButtonSegment<ExportFormat>(
                value: format,
                label: Text(format.extension.toUpperCase()),
              ),
          ],
          selected: {exportFormat},
          onSelectionChanged: (selection) {
            if (selection.isNotEmpty) {
              onFormatChanged(selection.first);
            }
          },
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('export-filename-field'),
          controller: fileNameController,
          onChanged: onFileNameChanged,
          decoration: InputDecoration(
            labelText: 'Export File (${exportFormat.displayName})',
            prefixIcon: const Icon(Icons.description_outlined),
            border: const OutlineInputBorder(),
          ),
        ),
        for (final warning in exportWarnings.where(
          (w) => w.isBlocking || _isProminentDistanceOverrideWarning(w),
        )) ...[
          const SizedBox(height: 12),
          _ExportWarningCard(
            key: warning.isBlocking
                ? const Key('export-blocking-warning')
                : Key(
                    exportFormat == ExportFormat.kml
                        ? 'kml-distance-override-warning'
                        : 'gpx-distance-override-warning',
                  ),
            warning: warning,
          ),
        ],
        if (hasInvalidCalories) ...[
          const SizedBox(height: 12),
          Card(
            key: const Key('export-invalid-calories-warning'),
            color: colors.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 18,
                    color: colors.onErrorContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Fix or clear the invalid Calories value in Edit & Channels before exporting.',
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed:
              (isExporting || hasBlockingWarning || hasInvalidCalories)
                  ? null
                  : onSave,
          icon: const Icon(Icons.save_alt),
          label: Text('Save $shortLabel'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed:
              (isExporting || hasBlockingWarning || hasInvalidCalories)
                  ? null
                  : onShare,
          icon: const Icon(Icons.share),
          label: Text('Share $shortLabel'),
        ),
        if (statusMessage != null) ...[
          const SizedBox(height: 16),
          Card(
            color: colors.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                statusMessage!,
                style: TextStyle(
                  color: colors.onPrimaryContainer,
                ),
              ),
            ),
          ),
        ],
        if (exportFormat != ExportFormat.kml) ...[
          const SizedBox(height: 20),
          Card(
            key: const Key('strava-upload-helper-card'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Strava Upload Helper',
                    style: textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Copy your edited metadata and open Strava\'s manual upload page.',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('copy-title-button'),
                        onPressed: onCopyTitle,
                        icon: Icon(
                          titleCopied ? Icons.check : Icons.content_copy,
                          size: 18,
                        ),
                        label: const Text('Copy Title'),
                      ),
                      OutlinedButton.icon(
                        key: const Key('copy-description-button'),
                        onPressed: onCopyDescription,
                        icon: Icon(
                          descriptionCopied ? Icons.check : Icons.content_copy,
                          size: 18,
                        ),
                        label: const Text('Copy Description'),
                      ),
                    ],
                  ),
                  if (titleCopied || descriptionCopied) ...[
                    const SizedBox(height: 8),
                    Text(
                      titleCopied ? 'Title copied' : 'Description copied',
                      style: textTheme.labelMedium?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    key: const Key('open-strava-upload-button'),
                    onPressed: onOpenStravaUpload,
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Open Strava Upload Page'),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        Card(
          key: const Key('activity-stickers-export-card'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Activity Stickers',
                  style: textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  'Create transparent Activity Stickers with your route, Pace Splits, and stats.',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  key: const Key('open-sticker-studio-button'),
                  onPressed: onOpenStickerStudio,
                  icon: const Icon(Icons.auto_awesome_outlined),
                  label: const Text('Create Activity Stickers'),
                ),
              ],
            ),
          ),
        ),
        for (final warning in exportWarnings.where(
          (w) => !w.isBlocking && !_isProminentDistanceOverrideWarning(w),
        )) ...[
          const SizedBox(height: 12),
          _ExportWarningCard(
            key: Key('export-warning-${warning.code.name}'),
            warning: warning,
          ),
        ],
      ],
    );
  }
}

class _ExportWarningCard extends StatelessWidget {
  const _ExportWarningCard({
    super.key,
    required this.warning,
  });

  final ExportWarning warning;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      color: warning.isBlocking
          ? colors.errorContainer
          : colors.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              warning.isBlocking ? Icons.block : Icons.warning_amber_rounded,
              color: warning.isBlocking
                  ? colors.onErrorContainer
                  : colors.onTertiaryContainer,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                warning.message,
                style: textTheme.bodySmall?.copyWith(
                  color: warning.isBlocking
                      ? colors.onErrorContainer
                      : colors.onTertiaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
