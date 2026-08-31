import 'dart:math' as math;

import 'package:flutter/material.dart';

typedef ChartValueFormatter = String Function(double value);

class DataBarSeries {
  const DataBarSeries({
    required this.label,
    required this.values,
    required this.color,
    this.negativeColor,
  });

  final String label;
  final List<double> values;
  final Color color;
  final Color? negativeColor;
}

class DataBarChart extends StatelessWidget {
  const DataBarChart({
    super.key,
    required this.labels,
    required this.series,
    required this.valueFormatter,
    this.height = 200,
    this.emptyText = 'Sem dados no período',
  });

  final List<String> labels;
  final List<DataBarSeries> series;
  final ChartValueFormatter valueFormatter;
  final double height;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final pointCount = labels.length;
    final values = series.expand((item) => item.values.take(pointCount));
    final maxValue = values.fold<double>(0, (max, value) {
      final absolute = value.abs();
      return absolute > max ? absolute : max;
    });
    if (pointCount == 0 || series.isEmpty || maxValue == 0) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            emptyText,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (series.length > 1) ...[
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: series
                .map(
                  (item) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: item.color,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        item.label,
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 10),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final groupWidth = math.max(56.0, 28 + series.length * 18.0);
            final chartWidth = math.max(
              constraints.maxWidth,
              pointCount * groupWidth,
            );
            return SizedBox(
              height: height,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: chartWidth,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: List.generate(pointCount, (index) {
                      return SizedBox(
                        width: chartWidth / pointCount,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            children: [
                              Expanded(
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: series.map((item) {
                                    final value = index < item.values.length
                                        ? item.values[index]
                                        : 0.0;
                                    final color = value < 0
                                        ? item.negativeColor ??
                                              Theme.of(
                                                context,
                                              ).colorScheme.error
                                        : item.color;
                                    return Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 2,
                                        ),
                                        child: LayoutBuilder(
                                          builder: (context, barConstraints) {
                                            final showValue =
                                                series.length == 1 &&
                                                pointCount <= 12;
                                            final available =
                                                barConstraints.maxHeight -
                                                (showValue ? 18 : 2);
                                            final barHeight = math.max(
                                              value == 0 ? 2.0 : 4.0,
                                              available *
                                                  value.abs() /
                                                  maxValue,
                                            );
                                            final formatted = valueFormatter(
                                              value,
                                            );
                                            return Tooltip(
                                              message:
                                                  '${item.label} · ${labels[index]}: $formatted',
                                              child: Semantics(
                                                label:
                                                    '${item.label}, ${labels[index]}, $formatted',
                                                child: Column(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.end,
                                                  children: [
                                                    if (showValue)
                                                      Text(
                                                        formatted,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 8,
                                                          color:
                                                              Theme.of(context)
                                                                  .colorScheme
                                                                  .onSurface,
                                                        ),
                                                      ),
                                                    const SizedBox(height: 2),
                                                    Container(
                                                      height: barHeight,
                                                      decoration: BoxDecoration(
                                                        color: color.withValues(
                                                          alpha: .82,
                                                        ),
                                                        borderRadius:
                                                            const BorderRadius.vertical(
                                                              top:
                                                                  Radius.circular(
                                                                    4,
                                                                  ),
                                                            ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                labels[index],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
