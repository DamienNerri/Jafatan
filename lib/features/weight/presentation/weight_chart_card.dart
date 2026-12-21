import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/format/french_format.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/profile/data/profile_repository.dart';
import 'package:flutter_app/features/profile/domain/user_profile.dart';
import 'package:flutter_app/features/weight/domain/weight_entry.dart';
import 'package:flutter_app/features/weight/presentation/weight_entry_sheet.dart';
import 'package:flutter_app/features/weight/presentation/weight_providers.dart';
import 'package:flutter_app/shared/widgets/app_error_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

enum WeightPeriod {
  twoWeeks('2 sem.', 'sur 2 semaines', 14),
  month('1 mois', 'sur 1 mois', 30),
  quarter('3 mois', 'sur 3 mois', 90),
  half('6 mois', 'sur 6 mois', 180),
  year('1 an', 'sur 1 an', weightHistoryDays);

  new(this.label, this.sinceLabel, this.days);

  final String label;
  final String sinceLabel;
  final int days;
}

/// Carte « Suivi du poids » : dernière pesée, évolution, courbe avec objectif et progression.
class WeightChartCard extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<WeightChartCard> createState() => _WeightChartCardState();
}

class _WeightChartCardState extends ConsumerState<WeightChartCard> {
  WeightPeriod _period = WeightPeriod.month;

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(weightHistoryProvider);
    final profile = ref.watch(profileProvider).value;
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.background,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Suivi du poids', style: text.titleLarge)),
              Material(
                color: c.primary,
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => showWeightEntrySheet(context),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add, size: 14, color: c.onPrimary),
                        const SizedBox(width: 4),
                        Text(
                          'Pesée',
                          style: text.labelMedium?.copyWith(
                            color: c.onPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          switch (history) {
            AsyncData(:final value) => _content(context, value, profile),
            AsyncError(:final error) => AppErrorView(message: '$error'),
            _ => const SizedBox(height: 300, child: Center(child: CircularProgressIndicator())),
          },
        ],
      ),
    );
  }

  List<WeightEntry> _filter(List<WeightEntry> all) {
    if (all.isEmpty) return all;
    final from = Dates.addDays(all.last.date, -_period.days);
    return all.where((e) => !e.date.isBefore(from)).toList();
  }

  Widget _content(BuildContext context, List<WeightEntry> all, UserProfile? profile) {
    final entries = _filter(all);
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    if (entries.isEmpty) {
      return SizedBox(
        height: 120,
        child: Center(child: Text('Aucune pesée enregistrée', style: text.bodySmall)),
      );
    }
    final latest = entries.last;
    final delta = latest.weightKg - entries.first.weightKg;
    final losing = delta <= 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            Text(
              '${_kg(latest.weightKg)} kg',
              key: const Key('latest_weight'),
              style: text.displaySmall,
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: losing ? c.primarySoft : c.surface,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${delta > 0
                      ? '+'
                      : delta < 0
                      ? '−'
                      : ''}${_kg(delta.abs())} kg '
                  '${_period.sinceLabel}',
                  style: text.labelMedium?.copyWith(
                    color: losing ? c.onPrimarySoft : c.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _PeriodSelector(selected: _period, onChanged: (p) => setState(() => _period = p)),
        const SizedBox(height: 16),
        Semantics(
          label:
              'Courbe du poids ${_period.sinceLabel} : de ${_kg(entries.first.weightKg)} kg à '
              '${_kg(latest.weightKg)} kg',
          child: SizedBox(
            height: 170,
            child: _WeightLineChart(entries: entries, goalKg: profile?.targetWeightKg),
          ),
        ),
        // Départ = première pesée connue (celle de l'inscription).
        if (profile?.targetWeightKg case final goal?) ...[
          const SizedBox(height: 16),
          _GoalProgress(
            startKg: all.first.weightKg,
            goalKg: goal,
            progress: profile!.progress(startKg: all.first.weightKg, currentKg: latest.weightKg)!,
          ),
        ],
      ],
    );
  }
}

/// Segmenté « Plage de temps » : fond gris, option active blanche avec ombre légère.
class _PeriodSelector extends StatelessWidget {
  const new({required this.selected, required this.onChanged});

  final WeightPeriod selected;
  final ValueChanged<WeightPeriod> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          for (final p in WeightPeriod.values)
            Expanded(
              child: Semantics(
                selected: p == selected,
                button: true,
                child: GestureDetector(
                  onTap: () => onChanged(p),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    decoration: BoxDecoration(
                      color: p == selected ? c.background : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                      boxShadow: p == selected
                          ? const [
                              BoxShadow(
                                color: Color(0x140F1729),
                                blurRadius: 3,
                                offset: Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(
                      p.label,
                      textAlign: TextAlign.center,
                      style: p == selected
                          ? text.labelMedium?.copyWith(color: c.text, fontWeight: FontWeight.w600)
                          : text.labelMedium,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _GoalProgress extends StatelessWidget {
  const new({required this.startKg, required this.goalKg, required this.progress});

  final double startKg;
  final double goalKg;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Départ ${FrenchFormat.number(startKg)} kg', style: text.labelMedium),
            ),
            Text(
              '${(progress * 100).round()} % · Objectif ${FrenchFormat.number(goalKg)} kg',
              style: text.labelMedium?.copyWith(color: c.primary, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 8,
            backgroundColor: c.surface,
            color: c.accent,
          ),
        ),
      ],
    );
  }
}

class _WeightLineChart extends StatelessWidget {
  const new({required this.entries, this.goalKg});

  final List<WeightEntry> entries;
  final double? goalKg;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final axisStyle = text.labelSmall?.copyWith(fontSize: 10, fontWeight: FontWeight.w400);
    final first = entries.first.date;
    final spots = [
      for (final e in entries) FlSpot(Dates.daysBetween(first, e.date).toDouble(), e.weightKg),
    ];
    final goal = goalKg;
    final values = [...entries.map((e) => e.weightKg), ?goal];
    final low = values.reduce((a, b) => a < b ? a : b) - 1;
    final high = values.reduce((a, b) => a > b ? a : b) + 0.5;
    // Graduations rondes (2, 4 ou 5 kg) et bornes alignées dessus.
    final yInterval = [2.0, 4.0, 5.0].firstWhere((i) => (high - low) / i <= 3, orElse: () => 10);
    final minY = (low / yInterval).floorToDouble() * yInterval;
    final maxY = (high / yInterval).ceilToDouble() * yInterval;
    final maxX = spots.last.x == 0 ? 1.0 : spots.last.x;

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: maxX,
        minY: minY,
        maxY: maxY,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: yInterval,
          getDrawingHorizontalLine: (_) => FlLine(color: c.border, strokeWidth: 1),
        ),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            if (goal != null)
              HorizontalLine(
                y: goal,
                color: c.primary,
                strokeWidth: 1.5,
                dashArray: [5, 4],
                label: HorizontalLineLabel(
                  show: true,
                  alignment: Alignment.topRight,
                  padding: const EdgeInsets.only(bottom: 4),
                  style: text.labelSmall?.copyWith(color: c.primary, fontWeight: FontWeight.w600),
                  labelResolver: (_) => 'Objectif ${FrenchFormat.number(goal)} kg',
                ),
              ),
          ],
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              interval: yInterval,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                space: 4,
                child: Text(value.toStringAsFixed(0), style: axisStyle),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26,
              interval: (maxX / 4).ceilToDouble().clamp(1, double.infinity).toDouble(),
              getTitlesWidget: (value, meta) {
                // La dernière date est toujours affichée : on masque la graduation
                // précédente si elle est trop proche pour ne pas les superposer.
                if (value != meta.max && meta.max - value < meta.appliedInterval * 0.6) {
                  return const SizedBox.shrink();
                }
                return SideTitleWidget(
                  meta: meta,
                  fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                  child: Text(
                    FrenchDates.axisDate(Dates.addDays(first, value.round())),
                    style: axisStyle?.copyWith(fontSize: 11),
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => c.text,
            getTooltipItems: (touched) => [
              for (final s in touched)
                LineTooltipItem(
                  '${_kg(s.y)} kg\n',
                  TextStyle(color: c.background, fontWeight: FontWeight.w600),
                  children: [
                    TextSpan(
                      text: FrenchDates.axisDate(Dates.addDays(first, s.x.round())),
                      style: TextStyle(color: c.background, fontSize: 12),
                    ),
                  ],
                ),
            ],
          ),
          getTouchedSpotIndicator: (bar, indexes) => [
            for (final _ in indexes)
              TouchedSpotIndicatorData(
                FlLine(color: c.textMuted, strokeWidth: 1),
                FlDotData(getDotPainter: (spot, percent, bar, index) => _ring(c)),
              ),
          ],
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            color: c.primary,
            barWidth: 2.5,
            isStrokeCapRound: true,
            isStrokeJoinRound: true,
            // Seule la dernière pesée est marquée (anneau), comme sur la maquette.
            dotData: FlDotData(
              checkToShowDot: (spot, bar) => spot == bar.spots.last,
              getDotPainter: (spot, percent, bar, index) => _ring(c),
            ),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [c.primary.withValues(alpha: 0.22), c.primary.withValues(alpha: 0)],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static FlDotCirclePainter _ring(AppColors c) =>
      FlDotCirclePainter(radius: 5, color: c.background, strokeWidth: 2.5, strokeColor: c.primary);
}

String _kg(double v) => v.toStringAsFixed(1).replaceAll('.', ',');
