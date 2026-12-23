import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Shared virtualized list widget for bounded popovers.
///
/// Avoids `ListView.builder(shrinkWrap: true)` eager full-list layout on large
/// catalogs while preserving compact height for short lists:
/// - When [itemExtent] is provided, computes exact content height
///   `itemCount * itemExtent + padding.vertical`, clamps it to available
///   `LayoutBuilder` `maxHeight`, and always renders `shrinkWrap: false`.
/// - When [itemExtent] is null (variable-height rows), uses compact
///   `shrinkWrap: true` only when `itemCount <= shrinkWrapThreshold`, and
///   switches to a bounded non-shrink-wrapping `ListView.builder` above it.
class AppPopoverListView extends StatelessWidget {
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final ScrollController? controller;
  final EdgeInsetsGeometry padding;
  final double? itemExtent;
  final int shrinkWrapThreshold;

  const AppPopoverListView({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.controller,
    this.padding = EdgeInsets.zero,
    this.itemExtent,
    this.shrinkWrapThreshold = 12,
  });

  @override
  Widget build(BuildContext context) {
    final extent = itemExtent;
    if (extent != null) {
      final resolvedPadding = padding.resolve(Directionality.of(context));
      final contentHeight = itemCount * extent + resolvedPadding.vertical;
      return LayoutBuilder(
        builder: (context, constraints) {
          final targetHeight = constraints.hasBoundedHeight
              ? math.min(contentHeight, constraints.maxHeight)
              : contentHeight;
          return SizedBox(
            height: targetHeight,
            child: ListView.builder(
              controller: controller,
              padding: padding,
              shrinkWrap: false,
              itemExtent: extent,
              itemCount: itemCount,
              itemBuilder: itemBuilder,
            ),
          );
        },
      );
    }

    if (itemCount <= shrinkWrapThreshold) {
      return ListView.builder(
        controller: controller,
        padding: padding,
        shrinkWrap: true,
        itemCount: itemCount,
        itemBuilder: itemBuilder,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final list = ListView.builder(
          controller: controller,
          padding: padding,
          shrinkWrap: false,
          itemCount: itemCount,
          itemBuilder: itemBuilder,
        );
        if (constraints.hasBoundedHeight) {
          return SizedBox(height: constraints.maxHeight, child: list);
        }
        return list;
      },
    );
  }
}
