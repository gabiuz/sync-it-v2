import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/core_engine.dart';
import 'activity_formatters.dart';
import 'activity_sticker_style.dart';
import 'gpx_lab_assets.dart';

/// Compact GPX Lab SVG emblem and uppercase wordmark used as the Activity
/// Sticker watermark lockup.
class StickerBrandLockup extends StatelessWidget {
  const StickerBrandLockup({
    super.key,
    this.appearance = const ActivityStickerAppearance(),
    this.iconSize = 14.0,
    this.fontSize = 11.5,
  });

  final ActivityStickerAppearance appearance;
  final double iconSize;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final palette = ActivityStickerPalette.fromAppearance(appearance);
    final svgAsset = appearance.inkMode == StickerInkMode.darkBackground
        ? GpxLabAssets.logoDark
        : GpxLabAssets.logo;

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SvgPicture.asset(
          svgAsset,
          width: iconSize,
          height: iconSize,
          fit: BoxFit.contain,
          colorFilter: ColorFilter.mode(
            palette.primaryInk,
            BlendMode.srcIn,
          ),
          semanticsLabel: 'GPX Lab mark',
        ),
        const SizedBox(width: 5),
        Text(
          'GPX LAB',
          style: palette.textStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.9,
          ),
        ),
      ],
    );
  }
}

/// Renders one of the 10 Activity Sticker layouts over a tightly cropped,
/// fully transparent surface with `20 px` balanced logical padding.
class ActivityStickerView extends StatelessWidget {
  const ActivityStickerView({
    super.key,
    required this.template,
    required this.data,
    this.appearance = const ActivityStickerAppearance(),
  });

  static const double outerPadding = 20.0;

  final ActivityStickerTemplate template;
  final ActivityStickerData data;
  final ActivityStickerAppearance appearance;

  @override
  Widget build(BuildContext context) {
    final palette = ActivityStickerPalette.fromAppearance(appearance);
    final content = switch (template) {
      ActivityStickerTemplate.verticalStackRoute =>
        _buildVerticalStackRoute(palette),
      ActivityStickerTemplate.paceSplitBars => _buildPaceSplitBars(palette),
      ActivityStickerTemplate.horizontalThreeStatStrip =>
        _buildHorizontalThreeStatStrip(palette),
      ActivityStickerTemplate.telemetrySixGrid =>
        _buildTelemetrySixGrid(palette),
      ActivityStickerTemplate.routeThreeStatBar =>
        _buildRouteThreeStatBar(palette),
      ActivityStickerTemplate.sixStatOverRoute =>
        _buildSixStatOverRoute(palette),
      ActivityStickerTemplate.bigHeroMetric => _buildBigHeroMetric(palette),
      ActivityStickerTemplate.splitRouteStats => _buildSplitRouteStats(palette),
      ActivityStickerTemplate.minimalCornerBar =>
        _buildMinimalCornerBar(palette),
      ActivityStickerTemplate.cleanSixStatStack =>
        _buildCleanSixStatStack(palette),
    };

    return Padding(
      padding: const EdgeInsets.all(outerPadding),
      child: content,
    );
  }

  // #1 Vertical Stack + Route
  Widget _buildVerticalStackRoute(ActivityStickerPalette palette) {
    final primaryStats = _primaryMetrics(data);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < primaryStats.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _StatBlock(
              item: primaryStats[i],
              palette: palette,
              alignment: CrossAxisAlignment.center,
              labelSize: 11.5,
              valueSize: 27,
            ),
          ],
          if (data.normalizedRoute.isNotEmpty) ...[
            const SizedBox(height: 16),
            _StickerRouteGraphic(
              points: data.normalizedRoute,
              aspectRatio: data.routeAspectRatio,
              maxWidth: 150,
              maxHeight: 140,
              strokeWidth: 4.0,
              strokeColor: palette.accentColor,
              shadowColor: palette.routeShadowColor,
            ),
          ],
          if (appearance.showWatermark) ...[
            const SizedBox(height: 16),
            StickerBrandLockup(appearance: appearance),
          ],
        ],
      ),
    );
  }

  // #2 Pace Split Bars (1-column or 2-column for > 12 splits)
  Widget _buildPaceSplitBars(ActivityStickerPalette palette) {
    final header = data.unitSystem == UnitSystem.imperial
        ? 'MI Splits'
        : 'KM Splits';
    final bars = data.splitBars;
    final twoColumns = data.useTwoColumnSplits;
    final barMaxWidth = twoColumns ? 88.0 : 140.0;

    Widget splitBody;
    if (bars.isEmpty) {
      splitBody = Text(
        'No distance splits',
        style: palette.textStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: palette.mutedInk,
        ),
      );
    } else if (twoColumns) {
      final mid = (bars.length / 2).ceil();
      final left = bars.sublist(0, mid);
      final right = bars.sublist(mid);
      splitBody = Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SplitBarColumn(
            bars: left,
            palette: palette,
            barMaxWidth: barMaxWidth,
          ),
          const SizedBox(width: 18),
          _SplitBarColumn(
            bars: right,
            palette: palette,
            barMaxWidth: barMaxWidth,
          ),
        ],
      );
    } else {
      splitBody = _SplitBarColumn(
        bars: bars,
        palette: palette,
        barMaxWidth: barMaxWidth,
      );
    }

    return IntrinsicWidth(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            header,
            style: palette.textStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 12),
          splitBody,
          if (appearance.showWatermark) ...[
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.center,
              child: StickerBrandLockup(appearance: appearance),
            ),
          ],
        ],
      ),
    );
  }

  // #3 Horizontal 3-Stat Strip
  Widget _buildHorizontalThreeStatStrip(ActivityStickerPalette palette) {
    final stats = _primaryMetrics(data);
    return IntrinsicWidth(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                sportTypePhosphorIcon(data.sportType),
                size: 24,
                color: palette.primaryInk,
                shadows: palette.textShadows,
              ),
              if (appearance.showWatermark) ...[
                const SizedBox(width: 10),
                StickerBrandLockup(appearance: appearance),
              ],
            ],
          ),
          if (stats.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < stats.length; i++) ...[
                  if (i > 0) const SizedBox(width: 22),
                  _StatBlock(
                    item: stats[i],
                    palette: palette,
                    alignment: CrossAxisAlignment.start,
                    labelSize: 11,
                    valueSize: 17,
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  // #4 2x3 Telemetry Grid
  Widget _buildTelemetrySixGrid(ActivityStickerPalette palette) {
    final allPresent = _allSixMetrics(
      data,
      preferMockupGridOrderWhenFull: true,
    );
    const columnCount = 3;
    final rows = <List<_StatItem>>[];
    for (var i = 0; i < allPresent.length; i += columnCount) {
      rows.add(
        allPresent.sublist(i, math.min(i + columnCount, allPresent.length)),
      );
    }

    return IntrinsicWidth(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                sportTypePhosphorIcon(data.sportType),
                size: 24,
                color: palette.primaryInk,
                shadows: palette.textShadows,
              ),
              if (appearance.showWatermark) ...[
                const SizedBox(width: 10),
                StickerBrandLockup(appearance: appearance),
              ],
            ],
          ),
          if (rows.isNotEmpty) ...[
            const SizedBox(height: 14),
            Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              children: [
                for (var r = 0; r < rows.length; r++)
                  TableRow(
                    children: [
                      for (var c = 0; c < rows[0].length; c++)
                        Padding(
                          padding: EdgeInsets.only(
                            right: c < rows[0].length - 1 ? 20 : 0,
                            bottom: r < rows.length - 1 ? 14 : 0,
                          ),
                          child: c < rows[r].length
                              ? _StatBlock(
                                  item: rows[r][c],
                                  palette: palette,
                                  alignment: CrossAxisAlignment.start,
                                  labelSize: 11,
                                  valueSize: 17,
                                )
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // #5 Route + 3-Stat Bar
  Widget _buildRouteThreeStatBar(ActivityStickerPalette palette) {
    final stats = _primaryMetrics(data);
    return IntrinsicWidth(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (data.normalizedRoute.isNotEmpty) ...[
            _StickerRouteGraphic(
              points: data.normalizedRoute,
              aspectRatio: data.routeAspectRatio,
              maxWidth: 165,
              maxHeight: 145,
              strokeWidth: 4.0,
              strokeColor: palette.accentColor,
              shadowColor: palette.routeShadowColor,
            ),
            const SizedBox(height: 14),
          ],
          if (appearance.showWatermark) ...[
            StickerBrandLockup(appearance: appearance),
            const SizedBox(height: 12),
          ],
          if (stats.isNotEmpty) ...[
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < stats.length; i++) ...[
                  if (i > 0) const SizedBox(width: 18),
                  _StatBlock(
                    item: stats[i],
                    palette: palette,
                    alignment: CrossAxisAlignment.center,
                    labelSize: 11,
                    valueSize: 17,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
          ],
          Icon(
            sportTypePhosphorIcon(data.sportType),
            size: 24,
            color: palette.primaryInk,
            shadows: palette.textShadows,
          ),
        ],
      ),
    );
  }

  // #6 6-Stat Over Route
  Widget _buildSixStatOverRoute(ActivityStickerPalette palette) {
    final stats = _allSixMetrics(data);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (appearance.showWatermark) ...[
            StickerBrandLockup(appearance: appearance),
            const SizedBox(height: 12),
          ],
          Stack(
            alignment: Alignment.center,
            children: [
              if (data.normalizedRoute.isNotEmpty)
                _StickerRouteGraphic(
                  points: data.normalizedRoute,
                  aspectRatio: data.routeAspectRatio,
                  maxWidth: 205,
                  maxHeight: 225,
                  strokeWidth: 4.0,
                  strokeColor: palette.accentColor.withValues(
                    alpha: appearance.accent == StickerAccentPreset.monochrome
                        ? 0.32
                        : 0.50,
                  ),
                  shadowColor: palette.routeShadowColor,
                ),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  for (var i = 0; i < stats.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    _StatBlock(
                      item: stats[i],
                      palette: palette,
                      alignment: CrossAxisAlignment.center,
                      labelSize: 11,
                      valueSize: 20,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  // #7 Big Hero Metric
  Widget _buildBigHeroMetric(ActivityStickerPalette palette) {
    final heroNumber = _formatDistanceNumberOnly(
      data.distanceMeters,
      data.unitSystem,
    );
    final unitCaption = data.unitSystem == UnitSystem.imperial
        ? 'MILES'
        : 'KILOMETERS';

    final secondaryParts = <String>[];
    final paceOrSpeed = _paceOrSpeedItem(data);
    if (paceOrSpeed != null) secondaryParts.add(paceOrSpeed.value);
    if (data.duration > Duration.zero) {
      secondaryParts.add(_formatStickerDuration(data.duration));
    }
    if (data.effectiveAvgHeartRateBpm != null &&
        data.effectiveAvgHeartRateBpm! > 0) {
      secondaryParts.add('${data.effectiveAvgHeartRateBpm} bpm');
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            sportTypePhosphorIcon(data.sportType),
            size: 24,
            color: palette.accentColor,
            shadows: palette.textShadows,
          ),
          const SizedBox(height: 10),
          Text(
            heroNumber,
            style: palette.textStyle(
              fontSize: 54,
              fontWeight: FontWeight.w800,
              height: 1.0,
              letterSpacing: -1.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            unitCaption,
            style: palette.textStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: palette.accentColor,
              letterSpacing: 1.6,
            ),
          ),
          if (secondaryParts.isNotEmpty) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: 170,
              child: Container(height: 1, color: palette.dividerColor),
            ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                for (var i = 0; i < secondaryParts.length; i++) ...[
                  if (i > 0)
                    Text(
                      '·',
                      style: palette.textStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: palette.mutedInk,
                      ),
                    ),
                  Text(
                    secondaryParts[i],
                    style: palette.textStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ],
          if (appearance.showWatermark) ...[
            const SizedBox(height: 12),
            StickerBrandLockup(appearance: appearance),
          ],
        ],
      ),
    );
  }

  // #8 Split Route + Stats
  Widget _buildSplitRouteStats(ActivityStickerPalette palette) {
    final stats = <_StatItem>[
      ..._primaryMetrics(data),
      if (data.elevationGainMeters != null &&
          data.elevationGainMeters!.isFinite)
        _StatItem(
          label: 'Elev Gain',
          value: formatElevation(
            data.elevationGainMeters!,
            units: data.unitSystem,
          ),
        ),
    ];

    return IntrinsicWidth(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (data.normalizedRoute.isNotEmpty) ...[
                _StickerRouteGraphic(
                  points: data.normalizedRoute,
                  aspectRatio: data.routeAspectRatio,
                  maxWidth: 135,
                  maxHeight: 150,
                  strokeWidth: 4.0,
                  strokeColor: palette.accentColor,
                  shadowColor: palette.routeShadowColor,
                ),
                const SizedBox(width: 14),
                Container(
                  width: 1,
                  height: math.max(96.0, stats.length * 36.0),
                  color: palette.dividerColor,
                ),
                const SizedBox(width: 14),
              ],
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < stats.length; i++) ...[
                    if (i > 0) const SizedBox(height: 9),
                    _StatBlock(
                      item: stats[i],
                      palette: palette,
                      alignment: CrossAxisAlignment.start,
                      labelSize: 11,
                      valueSize: 17,
                    ),
                  ],
                ],
              ),
            ],
          ),
          if (appearance.showWatermark) ...[
            const SizedBox(height: 14),
            StickerBrandLockup(appearance: appearance),
          ],
        ],
      ),
    );
  }

  // #9 Minimal Corner Bar
  Widget _buildMinimalCornerBar(ActivityStickerPalette palette) {
    final stats = _primaryMetrics(data);
    final trimmedTitle = data.title.trim();
    final dateText = _formatShortDate(data.startTime);
    final footerText = trimmedTitle.isEmpty
        ? dateText
        : '${trimmedTitle.toUpperCase()}  |  $dateText';

    return IntrinsicWidth(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 26,
                height: 3,
                decoration: BoxDecoration(
                  color: palette.accentColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              if (appearance.showWatermark) ...[
                const SizedBox(width: 24),
                StickerBrandLockup(
                  appearance: appearance,
                  iconSize: 12,
                  fontSize: 11,
                ),
              ],
            ],
          ),
          if (stats.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (var i = 0; i < stats.length; i++) ...[
                  if (i > 0)
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 10),
                      width: 1,
                      height: 16,
                      color: palette.dividerColor,
                    ),
                  Text(
                    stats[i].value,
                    style: palette.textStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Text(
              footerText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: palette.textStyle(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                color: palette.mutedInk,
                letterSpacing: 0.7,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // #10 Clean 6-Stat Stack
  Widget _buildCleanSixStatStack(ActivityStickerPalette palette) {
    final stats = _allSixMetrics(data);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (appearance.showWatermark) ...[
            StickerBrandLockup(appearance: appearance),
            const SizedBox(height: 14),
          ],
          for (var i = 0; i < stats.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _StatBlock(
              item: stats[i],
              palette: palette,
              alignment: CrossAxisAlignment.center,
              labelSize: 11,
              valueSize: 22,
            ),
          ],
        ],
      ),
    );
  }
}

/// Captures an Activity Sticker [RepaintBoundary] into tightly cropped
/// transparent PNG bytes and builds sanitized export filenames.
class ActivityStickerRasterizer {
  const ActivityStickerRasterizer._();

  static const double targetExportWidthPx = 1080.0;
  static const double maxExportDimensionPx = 2400.0;

  /// Captures [boundaryKey] into transparent PNG bytes targeting
  /// [targetWidthPx] width and clamping any dimension to [maxExportDimensionPx].
  static Future<Uint8List> captureBoundary(
    GlobalKey boundaryKey, {
    double targetWidthPx = targetExportWidthPx,
  }) async {
    final renderObject = boundaryKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) {
      throw StateError(
        'ActivityStickerRasterizer requires a mounted RenderRepaintBoundary.',
      );
    }
    if (!renderObject.hasSize ||
        renderObject.size.width <= 0 ||
        renderObject.size.height <= 0) {
      throw StateError(
        'Cannot capture an Activity Sticker boundary before layout.',
      );
    }

    final logicalWidth = renderObject.size.width;
    final logicalHeight = renderObject.size.height;
    final maxLogicalDim = math.max(logicalWidth, logicalHeight);
    final maxAllowedRatio = math.max(1.0, maxExportDimensionPx / maxLogicalDim);
    final desiredRatio = targetWidthPx / logicalWidth;
    final pixelRatio = desiredRatio.clamp(1.0, maxAllowedRatio).toDouble();

    final image = await renderObject.toImage(pixelRatio: pixelRatio);
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('Failed to encode Activity Sticker image as PNG.');
      }
      return byteData.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  /// Builds `<sanitized_title>_<template_slug>.png` for saving or sharing.
  static String buildStickerFileName(
    ActivityStickerData data,
    ActivityStickerTemplate template,
  ) {
    final titleSlug = data.title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final base = titleSlug.isEmpty ? 'activity' : titleSlug;
    final templateSlug = switch (template) {
      ActivityStickerTemplate.verticalStackRoute => 'vertical_stack_route',
      ActivityStickerTemplate.paceSplitBars => 'pace_split_bars',
      ActivityStickerTemplate.horizontalThreeStatStrip =>
        'horizontal_three_stat_strip',
      ActivityStickerTemplate.telemetrySixGrid => 'telemetry_six_grid',
      ActivityStickerTemplate.routeThreeStatBar => 'route_three_stat_bar',
      ActivityStickerTemplate.sixStatOverRoute => 'six_stat_over_route',
      ActivityStickerTemplate.bigHeroMetric => 'big_hero_metric',
      ActivityStickerTemplate.splitRouteStats => 'split_route_stats',
      ActivityStickerTemplate.minimalCornerBar => 'minimal_corner_bar',
      ActivityStickerTemplate.cleanSixStatStack => 'clean_six_stat_stack',
    };
    return '${base}_$templateSlug.png';
  }
}

class _StatItem {
  const _StatItem({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;
}

class _StatBlock extends StatelessWidget {
  const _StatBlock({
    required this.item,
    required this.palette,
    required this.alignment,
    required this.labelSize,
    required this.valueSize,
  });

  final _StatItem item;
  final ActivityStickerPalette palette;
  final CrossAxisAlignment alignment;
  final double labelSize;
  final double valueSize;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: alignment,
      children: [
        Text(
          item.label,
          style: palette.textStyle(
            fontSize: labelSize,
            fontWeight: FontWeight.w500,
            color: palette.mutedInk,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          item.value,
          style: palette.textStyle(
            fontSize: valueSize,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            height: 1.1,
          ),
        ),
      ],
    );
  }
}

class _SplitBarColumn extends StatelessWidget {
  const _SplitBarColumn({
    required this.bars,
    required this.palette,
    required this.barMaxWidth,
  });

  final List<StickerSplitBar> bars;
  final ActivityStickerPalette palette;
  final double barMaxWidth;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < bars.length; i++) ...[
          if (i > 0) const SizedBox(height: 7),
          _SplitBarRow(
            bar: bars[i],
            palette: palette,
            barMaxWidth: barMaxWidth,
          ),
        ],
      ],
    );
  }
}

class _SplitBarRow extends StatelessWidget {
  const _SplitBarRow({
    required this.bar,
    required this.palette,
    required this.barMaxWidth,
  });

  final StickerSplitBar bar;
  final ActivityStickerPalette palette;
  final double barMaxWidth;

  @override
  Widget build(BuildContext context) {
    final fraction = bar.barFraction.isFinite
        ? bar.barFraction.clamp(0.08, 1.0).toDouble()
        : 0.25;
    final barWidth = math.max(8.0, barMaxWidth * fraction);

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 22,
          child: Text(
            '${bar.splitNumber}',
            style: palette.textStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: palette.mutedInk,
            ),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: barMaxWidth,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              width: barWidth,
              height: 11,
              decoration: BoxDecoration(
                color: palette.accentColor,
                borderRadius: BorderRadius.circular(999),
                boxShadow: palette.inkMode == StickerInkMode.darkBackground
                    ? const <BoxShadow>[
                        BoxShadow(
                          color: Color(0x44000000),
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ]
                    : null,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          _formatSplitPaceOnly(bar.paceSecondsPerUnit),
          style: palette.textStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _StickerRouteGraphic extends StatelessWidget {
  const _StickerRouteGraphic({
    required this.points,
    required this.aspectRatio,
    required this.maxWidth,
    required this.maxHeight,
    required this.strokeColor,
    this.strokeWidth = 3.5,
    this.shadowColor,
  });

  final List<StickerNormalizedPoint> points;
  final double aspectRatio;
  final double maxWidth;
  final double maxHeight;
  final double strokeWidth;
  final Color strokeColor;
  final Color? shadowColor;

  @override
  Widget build(BuildContext context) {
    final safeRatio = (aspectRatio.isFinite && aspectRatio > 0)
        ? aspectRatio
            .clamp(
              ActivityStickerData.minRouteAspectRatio,
              ActivityStickerData.maxRouteAspectRatio,
            )
            .toDouble()
        : 1.0;

    double width = maxWidth;
    double height = width / safeRatio;
    if (height > maxHeight) {
      height = maxHeight;
      width = height * safeRatio;
    }
    width = math.max(24.0, width);
    height = math.max(24.0, height);

    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _StickerRoutePainter(
          points: points,
          strokeWidth: strokeWidth,
          strokeColor: strokeColor,
          shadowColor: shadowColor,
        ),
      ),
    );
  }
}

class _StickerRoutePainter extends CustomPainter {
  const _StickerRoutePainter({
    required this.points,
    required this.strokeWidth,
    required this.strokeColor,
    required this.shadowColor,
  });

  final List<StickerNormalizedPoint> points;
  final double strokeWidth;
  final Color strokeColor;
  final Color? shadowColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (!size.width.isFinite ||
        !size.height.isFinite ||
        size.width <= 0 ||
        size.height <= 0) {
      return;
    }

    final validPoints = <StickerNormalizedPoint>[
      for (final point in points)
        if (point.x.isFinite && point.y.isFinite) point,
    ];
    if (validPoints.length < 2) return;

    final pad = strokeWidth / 2 + 2.0;
    final drawWidth = math.max(0.0, size.width - pad * 2);
    final drawHeight = math.max(0.0, size.height - pad * 2);

    Offset toOffset(StickerNormalizedPoint point) {
      final nx = point.x.clamp(0.0, 1.0).toDouble();
      final ny = point.y.clamp(0.0, 1.0).toDouble();
      return Offset(pad + nx * drawWidth, pad + ny * drawHeight);
    }

    final path = Path();
    final first = toOffset(validPoints.first);
    path.moveTo(first.dx, first.dy);
    for (var i = 1; i < validPoints.length; i++) {
      final pt = toOffset(validPoints[i]);
      path.lineTo(pt.dx, pt.dy);
    }

    if (shadowColor != null) {
      final shadowPaint = Paint()
        ..color = shadowColor!
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth + 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5);
      canvas.drawPath(path, shadowPaint);
    }

    final strokePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _StickerRoutePainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.strokeColor != strokeColor ||
        oldDelegate.shadowColor != shadowColor;
  }
}

List<_StatItem> _primaryMetrics(ActivityStickerData data) {
  final paceOrSpeed = _paceOrSpeedItem(data);
  return <_StatItem>[
    if (data.distanceMeters.isFinite && data.distanceMeters > 0)
      _StatItem(
        label: 'Distance',
        value: formatDistance(data.distanceMeters, units: data.unitSystem),
      ),
    ?paceOrSpeed,
    if (data.duration > Duration.zero)
      _StatItem(
        label: 'Time',
        value: _formatStickerDuration(data.duration),
      ),
  ];
}

List<_StatItem> _allSixMetrics(
  ActivityStickerData data, {
  bool preferMockupGridOrderWhenFull = false,
}) {
  final distanceItem = (data.distanceMeters.isFinite && data.distanceMeters > 0)
      ? _StatItem(
          label: 'Distance',
          value: formatDistance(data.distanceMeters, units: data.unitSystem),
        )
      : null;
  final paceOrSpeedItem = _paceOrSpeedItem(data);
  final timeItem = data.duration > Duration.zero
      ? _StatItem(
          label: 'Time',
          value: _formatStickerDuration(data.duration),
        )
      : null;
  final elevItem =
      (data.elevationGainMeters != null && data.elevationGainMeters!.isFinite)
          ? _StatItem(
              label: 'Elev Gain',
              value: formatElevation(
                data.elevationGainMeters!,
                units: data.unitSystem,
              ),
            )
          : null;
  final calItem = (data.calories != null && data.calories! > 0)
      ? _StatItem(
          label: 'Cal',
          value: '${data.calories} Cal',
        )
      : null;
  final hrItem = (data.effectiveAvgHeartRateBpm != null &&
          data.effectiveAvgHeartRateBpm! > 0)
      ? _StatItem(
          label: 'Avg HR',
          value: '${data.effectiveAvgHeartRateBpm} bpm',
        )
      : null;

  if (preferMockupGridOrderWhenFull &&
      distanceItem != null &&
      paceOrSpeedItem != null &&
      timeItem != null &&
      elevItem != null &&
      calItem != null &&
      hrItem != null) {
    return <_StatItem>[
      distanceItem,
      paceOrSpeedItem,
      calItem,
      timeItem,
      elevItem,
      hrItem,
    ];
  }

  return <_StatItem>[
    ?distanceItem,
    ?paceOrSpeedItem,
    ?timeItem,
    ?elevItem,
    ?calItem,
    ?hrItem,
  ];
}

_StatItem? _paceOrSpeedItem(ActivityStickerData data) {
  if (data.usesSpeedMetric) {
    final speedMps = data.avgSpeedMetersPerSecond;
    if (speedMps == null || !speedMps.isFinite || speedMps <= 0) {
      return null;
    }
    final value = data.unitSystem == UnitSystem.imperial
        ? '${(speedMps * 2.2369362920544).toStringAsFixed(1)} mph'
        : '${(speedMps * 3.6).toStringAsFixed(1)} km/h';
    return _StatItem(label: 'Speed', value: value);
  }

  final paceSecPerKm = data.avgPaceSecondsPerKm;
  if (paceSecPerKm == null || !paceSecPerKm.isFinite || paceSecPerKm <= 0) {
    return null;
  }
  return _StatItem(
    label: 'Pace',
    value: formatPace(paceSecPerKm, units: data.unitSystem),
  );
}

String _formatStickerDuration(Duration duration) {
  final totalSeconds = duration.inSeconds;
  if (totalSeconds <= 0) return '0s';
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  final seconds = totalSeconds.remainder(60);
  if (hours > 0) {
    return '${hours}h ${minutes}m';
  }
  if (minutes > 0) {
    return '${minutes}m ${seconds}s';
  }
  return '${seconds}s';
}

String _formatDistanceNumberOnly(double meters, UnitSystem units) {
  if (!meters.isFinite || meters <= 0) return '0.00';
  final divisor = units == UnitSystem.imperial ? 1609.344 : 1000.0;
  return (meters / divisor).toStringAsFixed(2);
}

String _formatSplitPaceOnly(double secondsPerUnit) {
  if (!secondsPerUnit.isFinite || secondsPerUnit <= 0) return '0:00';
  final totalSeconds = secondsPerUnit.round();
  final mins = totalSeconds ~/ 60;
  final secs = (totalSeconds % 60).toString().padLeft(2, '0');
  return '$mins:$secs';
}

String _formatShortDate(DateTime dateTime) {
  const weekdays = <String>['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
  const months = <String>[
    'JAN',
    'FEB',
    'MAR',
    'APR',
    'MAY',
    'JUN',
    'JUL',
    'AUG',
    'SEP',
    'OCT',
    'NOV',
    'DEC',
  ];
  final local = dateTime.toLocal();
  final weekday = weekdays[local.weekday - 1];
  final month = months[local.month - 1];
  return '$weekday ${local.day} $month';
}
