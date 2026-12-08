import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/core_engine.dart';
import '../port/platform_io_port.dart';
import 'activity_sticker_style.dart';
import 'activity_sticker_widgets.dart';

/// Full-screen studio for browsing, customizing, and exporting transparent PNG
/// Activity Stickers for the active Activity.
class StickerStudioScreen extends StatefulWidget {
  const StickerStudioScreen({
    super.key,
    required this.activity,
    required this.summary,
    required this.geometry,
    required this.unitSystem,
    required this.platformIoPort,
    this.initialAppearance = const ActivityStickerAppearance(),
    this.onAppearanceChanged,
    this.initialManualAvgHeartRateBpm,
    this.onManualAvgHeartRateChanged,
    this.rasterizer,
    this.actionTimeout = const Duration(seconds: 15),
  });

  final Activity activity;
  final ActivitySummary summary;
  final ActivityDisplayGeometry geometry;
  final UnitSystem unitSystem;
  final PlatformIoPort platformIoPort;
  final ActivityStickerAppearance initialAppearance;
  final ValueChanged<ActivityStickerAppearance>? onAppearanceChanged;
  final int? initialManualAvgHeartRateBpm;
  final ValueChanged<int?>? onManualAvgHeartRateChanged;
  final Future<Uint8List> Function(GlobalKey boundaryKey)? rasterizer;
  final Duration actionTimeout;

  @override
  State<StickerStudioScreen> createState() => _StickerStudioScreenState();
}

class _StickerStudioScreenState extends State<StickerStudioScreen> {
  final GlobalKey _exportBoundaryKey = GlobalKey();
  late ActivityStickerAppearance _appearance;
  late ActivityStickerData _stickerData;
  late ActivityStickerTemplate _selectedTemplate;
  late TextEditingController _manualHrController;
  int? _manualHrBpm;
  String? _manualHrErrorText;
  bool _isActionInFlight = false;

  @override
  void initState() {
    super.initState();
    _appearance = widget.initialAppearance;
    _manualHrBpm = widget.initialManualAvgHeartRateBpm;
    _manualHrController = TextEditingController(
      text: _manualHrBpm != null ? _manualHrBpm.toString() : '',
    );
    _stickerData = _buildStickerData();
    _selectedTemplate = _stickerData.defaultSelectedTemplate;
  }

  @override
  void didUpdateWidget(covariant StickerStudioScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialAppearance != widget.initialAppearance) {
      _appearance = widget.initialAppearance;
    }
    final inputsChanged = oldWidget.activity != widget.activity ||
        oldWidget.summary != widget.summary ||
        oldWidget.geometry != widget.geometry ||
        oldWidget.unitSystem != widget.unitSystem;
    if (inputsChanged) {
      _stickerData = _buildStickerData();
      if (!(_stickerData.templateStatuses[_selectedTemplate]?.isEligible ??
          false)) {
        _selectedTemplate = _stickerData.defaultSelectedTemplate;
      }
    }
  }

  @override
  void dispose() {
    _manualHrController.dispose();
    super.dispose();
  }

  ActivityStickerData _buildStickerData() {
    return CoreEngine.buildActivityStickerData(
      activity: widget.activity,
      summary: widget.summary,
      geometry: widget.geometry,
      unitSystem: widget.unitSystem,
      manualAvgHeartRateBpm: _manualHrBpm,
    );
  }

  ActivityStickerTemplate _resolveSelectedTemplate(ActivityStickerData data) {
    if (data.templateStatuses[_selectedTemplate]?.isEligible ?? false) {
      return _selectedTemplate;
    }
    return data.defaultSelectedTemplate;
  }

  void _updateAppearance(ActivityStickerAppearance next) {
    if (_appearance == next) return;
    setState(() => _appearance = next);
    widget.onAppearanceChanged?.call(next);
  }

  void _onManualHrChanged(String raw) {
    final trimmed = raw.trim();
    final parsed = ActivityStickerData.parseManualHeartRateBpm(trimmed);
    final hrChanged = _manualHrBpm != parsed;
    setState(() {
      _manualHrBpm = parsed;
      _manualHrErrorText =
          (trimmed.isNotEmpty && parsed == null) ? 'Enter 30 to 250 bpm' : null;
      if (hrChanged) {
        _stickerData = _buildStickerData();
      }
    });
    widget.onManualAvgHeartRateChanged?.call(parsed);
  }

  void _clearManualHr() {
    _manualHrController.clear();
    final hrChanged = _manualHrBpm != null;
    setState(() {
      _manualHrBpm = null;
      _manualHrErrorText = null;
      if (hrChanged) {
        _stickerData = _buildStickerData();
      }
    });
    widget.onManualAvgHeartRateChanged?.call(null);
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _runImageAction(
    Future<void> Function(
      Uint8List pngBytes,
      String fileName,
    ) perform, {
    required String errorMessage,
  }) async {
    if (_isActionInFlight) return;
    final data = _stickerData;
    final selected = _resolveSelectedTemplate(data);
    if (!(data.templateStatuses[selected]?.isEligible ?? false)) return;

    setState(() => _isActionInFlight = true);
    try {
      final capture =
          widget.rasterizer ?? ActivityStickerRasterizer.captureBoundary;
      final pngBytes = await capture(_exportBoundaryKey);
      final fileName = ActivityStickerRasterizer.buildStickerFileName(
        data,
        selected,
      );
      await perform(pngBytes, fileName);
    } catch (e) {
      debugPrint('Activity Sticker export failed: ${e.runtimeType}');
      _showSnackBar(errorMessage);
    } finally {
      if (mounted) {
        setState(() => _isActionInFlight = false);
      }
    }
  }

  Future<void> _handleSave() {
    return _runImageAction(
      (pngBytes, fileName) async {
        final result = await widget.platformIoPort
            .saveImageToGallery(fileName: fileName, pngBytes: pngBytes)
            .timeout(widget.actionTimeout);
        if (!mounted) return;
        switch (result.status) {
          case ImageSaveStatus.saved:
            _showSnackBar('Activity Sticker saved to Photos.');
          case ImageSaveStatus.permissionDenied:
            _showSnackBar(
              result.message ??
                  'Photo library permission denied. Allow access in Settings to save Activity Stickers.',
            );
          case ImageSaveStatus.unavailable:
            _showSnackBar(
              result.message ??
                  'Saving Activity Stickers to Photos is unavailable on this device.',
            );
          case ImageSaveStatus.failed:
            _showSnackBar(
              result.message ?? 'Could not save Activity Sticker. Try again.',
            );
        }
      },
      errorMessage: 'Could not save Activity Sticker. Try again.',
    );
  }

  Future<void> _handleCopy() {
    return _runImageAction(
      (pngBytes, fileName) async {
        final result = await widget.platformIoPort
            .copyImageToClipboard(pngBytes: pngBytes, fileName: fileName)
            .timeout(widget.actionTimeout);
        if (!mounted) return;
        if (result.copied) {
          _showSnackBar('Activity Sticker PNG copied to clipboard.');
        } else {
          _showSnackBar(
            result.message ?? 'Could not copy Activity Sticker to clipboard.',
          );
        }
      },
      errorMessage: 'Could not copy Activity Sticker to clipboard.',
    );
  }

  Future<void> _handleShare() {
    return _runImageAction(
      (pngBytes, fileName) async {
        await widget.platformIoPort
            .shareImageFile(fileName: fileName, pngBytes: pngBytes)
            .timeout(widget.actionTimeout);
        if (!mounted) return;
        _showSnackBar('Activity Sticker ready to share.');
      },
      errorMessage: 'Could not share Activity Sticker. Try again.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = _stickerData;
    final selectedTemplate = _resolveSelectedTemplate(data);
    final isSelectedEligible =
        data.templateStatuses[selectedTemplate]?.isEligible ?? false;
    final canExport = isSelectedEligible && !_isActionInFlight;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sticker Studio'),
      ),
      body: Stack(
        children: [
          // Off-screen-occluded full-scale RepaintBoundary with zero checkerboard
          // behind the Activity Sticker so PNG capture stays cleanly transparent.
          if (isSelectedEligible)
            Positioned(
              left: 0,
              top: 0,
              child: ExcludeSemantics(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    key: _exportBoundaryKey,
                    child: ActivityStickerView(
                      template: selectedTemplate,
                      data: data,
                      appearance: _appearance,
                    ),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: ColoredBox(
              color: theme.scaffoldBackgroundColor,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildCustomizationCard(context, data),
                    const SizedBox(height: 16),
                    GridView.count(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisCount: 2,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 0.80,
                      children: [
                        for (final template in ActivityStickerTemplate.values)
                          _StickerTemplateCard(
                            key: Key('sticker-card-${template.name}'),
                            template: template,
                            label: _templateLabel(template),
                            data: data,
                            appearance: _appearance,
                            status: data.templateStatuses[template]!,
                            isSelected: isSelectedEligible &&
                                selectedTemplate == template,
                            onTap: () => setState(
                              () => _selectedTemplate = template,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _buildBottomActionBar(context, canExport),
    );
  }

  Widget _buildCustomizationCard(
    BuildContext context,
    ActivityStickerData data,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Ink',
                  style: textTheme.labelLarge,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        key: const Key('sticker-ink-dark-button'),
                        label: const Text('White Ink'),
                        selected:
                            _appearance.inkMode == StickerInkMode.darkBackground,
                        onSelected: (_) => _updateAppearance(
                          _appearance.copyWith(
                            inkMode: StickerInkMode.darkBackground,
                          ),
                        ),
                      ),
                      ChoiceChip(
                        key: const Key('sticker-ink-light-button'),
                        label: const Text('Dark Ink'),
                        selected:
                            _appearance.inkMode ==
                            StickerInkMode.lightBackground,
                        onSelected: (_) => _updateAppearance(
                          _appearance.copyWith(
                            inkMode: StickerInkMode.lightBackground,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  'Accent',
                  style: textTheme.labelLarge,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final preset in StickerAccentPreset.values)
                        _AccentSwatchButton(
                          key: Key('sticker-accent-${preset.name}'),
                          color: _accentColorFor(preset, _appearance.inkMode),
                          tooltip: _accentLabel(preset),
                          isSelected: _appearance.accent == preset,
                          onTap: () => _updateAppearance(
                            _appearance.copyWith(accent: preset),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'GPX Lab Watermark',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.onSurface,
                  ),
                ),
                Switch(
                  key: const Key('sticker-watermark-switch'),
                  value: _appearance.showWatermark,
                  onChanged: (value) => _updateAppearance(
                    _appearance.copyWith(showWatermark: value),
                  ),
                ),
              ],
            ),
            if (!data.hasRealHeartRate) ...[
              const SizedBox(height: 8),
              TextField(
                key: const Key('sticker-manual-hr-field'),
                controller: _manualHrController,
                keyboardType: TextInputType.number,
                onChanged: _onManualHrChanged,
                decoration: InputDecoration(
                  labelText: 'Manual Avg HR (bpm)',
                  hintText: '30 to 250 bpm',
                  helperText:
                      'Used on Activity Stickers only. Export Files stay unchanged.',
                  errorText: _manualHrErrorText,
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: _manualHrController.text.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear Manual Avg HR',
                          icon: const Icon(Icons.clear),
                          onPressed: _clearManualHr,
                        )
                      : null,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBottomActionBar(BuildContext context, bool canExport) {
    final colors = Theme.of(context).colorScheme;
    const buttonPadding = EdgeInsets.symmetric(horizontal: 10, vertical: 12);

    return Material(
      color: colors.surfaceContainerLow,
      elevation: 4,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: const Key('sticker-save-button'),
                  style: FilledButton.styleFrom(padding: buttonPadding),
                  onPressed: canExport ? _handleSave : null,
                  icon: const Icon(Icons.save_alt, size: 18),
                  label: const Text('Save'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('sticker-copy-button'),
                  style: OutlinedButton.styleFrom(padding: buttonPadding),
                  onPressed: canExport ? _handleCopy : null,
                  icon: const Icon(Icons.content_copy, size: 18),
                  label: const Text('Copy'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('sticker-share-button'),
                  style: OutlinedButton.styleFrom(padding: buttonPadding),
                  onPressed: canExport ? _handleShare : null,
                  icon: const Icon(Icons.share, size: 18),
                  label: const Text('Share'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Color _accentColorFor(
    StickerAccentPreset preset,
    StickerInkMode inkMode,
  ) {
    return ActivityStickerPalette.fromAppearance(
      ActivityStickerAppearance(inkMode: inkMode, accent: preset),
    ).accentColor;
  }

  static String _accentLabel(StickerAccentPreset preset) => switch (preset) {
        StickerAccentPreset.skyBlue => 'Sky Blue',
        StickerAccentPreset.gpxBlue => 'GPX Blue',
        StickerAccentPreset.orange => 'Orange',
        StickerAccentPreset.emerald => 'Emerald',
        StickerAccentPreset.monochrome => 'Monochrome',
      };

  static String _templateLabel(ActivityStickerTemplate template) =>
      switch (template) {
        ActivityStickerTemplate.verticalStackRoute => 'Vertical + Route',
        ActivityStickerTemplate.paceSplitBars => 'Pace Splits',
        ActivityStickerTemplate.horizontalThreeStatStrip => '3-Stat Strip',
        ActivityStickerTemplate.telemetrySixGrid => '2x3 Telemetry',
        ActivityStickerTemplate.routeThreeStatBar => 'Route + Stats',
        ActivityStickerTemplate.sixStatOverRoute => 'Stats Over Route',
        ActivityStickerTemplate.bigHeroMetric => 'Big Hero',
        ActivityStickerTemplate.splitRouteStats => 'Split Route',
        ActivityStickerTemplate.minimalCornerBar => 'Corner Bar',
        ActivityStickerTemplate.cleanSixStatStack => '6-Stat Stack',
      };
}

class _AccentSwatchButton extends StatelessWidget {
  const _AccentSwatchButton({
    super.key,
    required this.color,
    required this.tooltip,
    required this.isSelected,
    required this.onTap,
  });

  final Color color;
  final String tooltip;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final checkColor =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
            ? Colors.white
            : Colors.black;

    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          width: 34,
          height: 34,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: isSelected ? colors.primary : colors.outlineVariant,
              width: isSelected ? 2.5 : 1.0,
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
            child: isSelected
                ? Icon(Icons.check, size: 16, color: checkColor)
                : null,
          ),
        ),
      ),
    );
  }
}

class _StickerTemplateCard extends StatelessWidget {
  const _StickerTemplateCard({
    super.key,
    required this.template,
    required this.label,
    required this.data,
    required this.appearance,
    required this.status,
    required this.isSelected,
    required this.onTap,
  });

  final ActivityStickerTemplate template;
  final String label;
  final ActivityStickerData data;
  final ActivityStickerAppearance appearance;
  final StickerTemplateStatus status;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;
    final isEligible = status.isEligible;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isSelected ? colors.primary : colors.outlineVariant,
          width: isSelected ? 2.5 : 1.0,
        ),
      ),
      child: InkWell(
        onTap: isEligible ? onTap : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(
                    painter: _CheckerboardPainter(inkMode: appearance.inkMode),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Opacity(
                      opacity: isEligible ? 1.0 : 0.35,
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: ActivityStickerView(
                          template: template,
                          data: data,
                          appearance: appearance,
                        ),
                      ),
                    ),
                  ),
                  if (!isEligible && status.disabledReason != null)
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest.withValues(
                            alpha: 0.92,
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          status.disabledReason!,
                          style: textTheme.labelSmall?.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              color: isSelected
                  ? colors.primaryContainer
                  : colors.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelMedium?.copyWith(
                        color: isSelected
                            ? colors.onPrimaryContainer
                            : colors.onSurface,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                  ),
                  if (isSelected)
                    Icon(
                      Icons.check_circle,
                      size: 16,
                      color: colors.primary,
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

class _CheckerboardPainter extends CustomPainter {
  const _CheckerboardPainter({required this.inkMode});

  static const double _squareSize = 12.0;

  final StickerInkMode inkMode;

  @override
  void paint(Canvas canvas, Size size) {
    final isDarkBg = inkMode == StickerInkMode.darkBackground;
    final evenColor =
        isDarkBg ? const Color(0xFF1E242E) : const Color(0xFFE2E8F0);
    final oddColor =
        isDarkBg ? const Color(0xFF29303C) : const Color(0xFFF1F5F9);

    final evenPaint = Paint()..color = evenColor;
    final oddPaint = Paint()..color = oddColor;

    canvas.drawRect(Offset.zero & size, evenPaint);

    final cols = (size.width / _squareSize).ceil();
    final rows = (size.height / _squareSize).ceil();
    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        if ((row + col).isOdd) {
          canvas.drawRect(
            Rect.fromLTWH(
              col * _squareSize,
              row * _squareSize,
              _squareSize,
              _squareSize,
            ),
            oddPaint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CheckerboardPainter oldDelegate) {
    return oldDelegate.inkMode != inkMode;
  }
}
