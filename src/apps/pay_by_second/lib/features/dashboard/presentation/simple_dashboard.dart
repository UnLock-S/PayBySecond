import 'package:earnings_core/earnings_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../../application/income_session.dart';
import '../../../application/settings.dart';
import '../../../shared/presentation/design.dart';

/// One function per page. Uses the same snapshot and controller as the full
/// dashboard; paging or hiding amounts never changes the calculation rules.
class SimpleDashboard extends StatefulWidget {
  const SimpleDashboard({
    super.key,
    required this.snapshot,
    required this.settings,
    required this.period,
    required this.periodLabel,
    required this.onPeriodChanged,
    required this.hidden,
    required this.onTrace,
    this.overtimeBuilder,
  });

  final ValueNotifier<EarningsSnapshot> snapshot;
  final Settings settings;
  final Period period;
  final String Function(Period, AppLocalizations) periodLabel;
  final ValueChanged<Period> onPeriodChanged;
  final bool hidden;
  final VoidCallback onTrace;
  final Widget Function(DateTime, bool)? overtimeBuilder;

  @override
  State<SimpleDashboard> createState() => _SimpleDashboardState();
}

class _SimpleDashboardState extends State<SimpleDashboard> {
  final PageController _pages = PageController();
  int _page = 0;
  bool _minute = false, _paging = false;
  int get _count => widget.overtimeBuilder == null ? 2 : 3;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _go(int page) async {
    if (_paging ||
        !_pages.hasClients ||
        page < 0 ||
        page >= _count ||
        page == _page) {
      return;
    }
    _paging = true;
    try {
      await _pages.animateToPage(
        page,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    } finally {
      _paging = false;
    }
  }

  // Register inside the page, before the outer scrollable handles the wheel.
  // This makes desktop wheel movement snap one panel at a time too.
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _go(_page + (event.scrollDelta.dy > 0 ? 1 : -1));
    });
  }

  Widget _wrap(Widget child) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerSignal: _onPointerSignal,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SizedBox.expand(child: child),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final names = [l.home, l.perSecond, if (_count == 3) l.otTitle];
    return Column(
      children: [
        Expanded(
          child: PageView(
            key: const Key('simple-dashboard-pages'),
            controller: _pages,
            scrollDirection: Axis.vertical,
            scrollBehavior: ScrollConfiguration.of(context).copyWith(
              dragDevices: {
                PointerDeviceKind.touch,
                PointerDeviceKind.mouse,
                PointerDeviceKind.stylus,
                PointerDeviceKind.invertedStylus,
              },
            ),
            onPageChanged: (page) => setState(() => _page = page),
            children: [
              _wrap(
                ValueListenableBuilder<EarningsSnapshot>(
                  valueListenable: widget.snapshot,
                  builder: (context, snap, _) => _MetricPanel(
                    key: const Key('simple-income-panel'),
                    header: LayoutBuilder(
                      builder: (context, constraints) {
                        final period = DropdownButtonHideUnderline(
                          child: DropdownButton<Period>(
                            key: const Key('simple-period-selector'),
                            value: widget.period,
                            isExpanded: true,
                            dropdownColor: const Color(0xFF203F45),
                            iconEnabledColor: Colors.white70,
                            style: Theme.of(context).textTheme.bodyLarge!
                                .copyWith(color: Colors.white),
                            items: [
                              for (final period in Period.values)
                                DropdownMenuItem(
                                  value: period,
                                  child: Text(
                                    widget.periodLabel(period, l),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (value) {
                              if (value != null) widget.onPeriodChanged(value);
                            },
                          ),
                        );
                        final label = Text(l.earned, maxLines: 2);
                        if (constraints.maxWidth < 320 &&
                            MediaQuery.textScalerOf(context).scale(16) > 24) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [label, period],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: label),
                            Expanded(child: period),
                          ],
                        );
                      },
                    ),
                    amountKey: const Key('main-amount'),
                    amount: widget.hidden
                        ? '••••••'
                        : 'CN¥ ${grouped(snap.amounts[widget.period]!.format(widget.settings.digits))}',
                    footer: Row(
                      children: [
                        Expanded(
                          child: Text(
                            snap.now.isBefore(widget.settings.start)
                                ? l.notStarted
                                : snap.monthlyMinor == BigInt.zero
                                ? l.zeroSalary
                                : !snap.hasEligibleTime
                                ? l.noEligibleTime
                                : snap.rate.numerator > BigInt.zero
                                ? l.accruing
                                : l.resting,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFF9CE6C5)),
                          ),
                        ),
                        IconButton(
                          key: const Key('simple-calculation-details'),
                          tooltip: l.traceTitle,
                          onPressed: widget.onTrace,
                          icon: const Icon(
                            Icons.receipt_long_outlined,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              _wrap(
                ValueListenableBuilder<EarningsSnapshot>(
                  valueListenable: widget.snapshot,
                  builder: (context, snap, _) => _MetricPanel(
                    key: const Key('simple-rate-panel'),
                    header: Align(
                      alignment: Alignment.centerLeft,
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<bool>(
                          key: const Key('simple-rate-unit'),
                          value: _minute,
                          isExpanded: true,
                          dropdownColor: const Color(0xFF203F45),
                          iconEnabledColor: Colors.white70,
                          style: Theme.of(
                            context,
                          ).textTheme.bodyLarge!.copyWith(color: Colors.white),
                          items: [
                            DropdownMenuItem(
                              value: false,
                              child: Text(
                                l.perSecond,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            DropdownMenuItem(
                              value: true,
                              child: Text(
                                l.perMinute,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                          onChanged: (value) {
                            if (value != null) setState(() => _minute = value);
                          },
                        ),
                      ),
                    ),
                    amountKey: const Key('simple-rate-amount'),
                    amount: widget.hidden
                        ? '••••••'
                        : 'CN¥ ${grouped((_minute ? snap.rate.scale(60) : snap.rate).format(_minute ? 4 : 6))}',
                  ),
                ),
              ),
              if (widget.overtimeBuilder != null)
                _wrap(
                  KeyedSubtree(
                    key: const Key('simple-overtime-panel'),
                    child: ValueListenableBuilder<EarningsSnapshot>(
                      valueListenable: widget.snapshot,
                      builder: (_, snap, _) => widget.overtimeBuilder!(
                        snap.now.subtract(const Duration(hours: 8)),
                        widget.hidden,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < _count; i++)
              Semantics(
                selected: i == _page,
                child: IconButton(
                  key: ValueKey('simple-page-$i'),
                  tooltip: names[i],
                  onPressed: () => _go(i),
                  icon: Icon(
                    i == _page ? Icons.circle : Icons.circle_outlined,
                    size: 12,
                    color: i == _page
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _MetricPanel extends StatelessWidget {
  const _MetricPanel({
    super.key,
    required this.header,
    required this.amountKey,
    required this.amount,
    this.footer,
  });
  final Widget header;
  final Key amountKey;
  final String amount;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: const Color(0xFF162F36),
      borderRadius: BorderRadius.circular(28),
    ),
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white70, fontSize: 16),
          child: header,
        ),
        Expanded(
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                amount,
                key: amountKey,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 76,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                  height: 1.15,
                ),
              ),
            ),
          ),
        ),
        ?footer,
      ],
    ),
  );
}
