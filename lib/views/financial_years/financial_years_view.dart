import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../constants/app_translations.dart';
import '../../models/financial_year_summary.dart';
import '../../viewmodels/financial_years_viewmodel.dart';
import 'financial_year_detail_view.dart';

/// Every financial year the business has traded, newest first.
///
/// This is the counterpart to the Dashboard reset: the Dashboard shows
/// only the open year, and nothing is lost because every year stays
/// readable here. No year is ever removed automatically — see
/// [FinancialYearDetailView] for the explicit delete.
class FinancialYearsView extends StatelessWidget {
  const FinancialYearsView({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<FinancialYearsViewModel>(
      create: (_) => FinancialYearsViewModel()..load(),
      child: const _FinancialYearsContent(),
    );
  }
}

class _FinancialYearsContent extends StatelessWidget {
  const _FinancialYearsContent();

  static const _accent = Color(0xFF4F8AF4);
  static const _deepAccent = Color(0xFF1E3C72);

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<FinancialYearsViewModel>();

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.transparent,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.8),
              ),
              child: const Icon(Icons.history_rounded,
                  color: _accent, size: 20),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text('Financial Years'.tr,
                  overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
      body: Stack(
        children: [
          const _Backdrop(),
          SafeArea(
            child: vm.isLoading && !vm.hasLoadedOnce
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: vm.load,
                    child: _buildBody(context, vm),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, FinancialYearsViewModel vm) {
    final currencyFmt = NumberFormat.currency(symbol: '₹', decimalDigits: 0);

    // While searching, years with no matches drop out so the one holding
    // the entry is obvious rather than buried among empty cards.
    final years = vm.hasQuery
        ? vm.years.where((s) => vm.matchCountIn(s.year) > 0).toList()
        : vm.years;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _YearsSearchField(vm: vm),
        const SizedBox(height: 14),
        if (vm.hasQuery && years.isEmpty)
          _buildNoMatches(vm)
        else ...[
          if (!vm.hasClosedAYear && !vm.hasQuery) _buildNoClosesYet(context),
          for (final summary in years) ...[
            _YearCard(
              summary: summary,
              currencyFmt: currencyFmt,
              matchCount: vm.hasQuery ? vm.matchCountIn(summary.year) : null,
            ),
            const SizedBox(height: 12),
          ],
        ],
        const SizedBox(height: 8),
        if (!vm.hasQuery) _buildFootnote(),
      ],
    );
  }

  Widget _buildNoMatches(FinancialYearsViewModel vm) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      alignment: Alignment.center,
      child: Column(
        children: [
          Icon(Icons.search_off_rounded,
              size: 44, color: Colors.black.withValues(alpha: 0.2)),
          const SizedBox(height: 12),
          Text(
            '${'No record matches'.tr} "${vm.query}"',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.black.withValues(alpha: 0.55)),
          ),
          const SizedBox(height: 4),
          Text(
            'Searched every year by name, bill number, amount and date.'.tr,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 11.5,
                color: Colors.black.withValues(alpha: 0.4)),
          ),
        ],
      ),
    );
  }

  /// Until the books are closed once, there is genuinely no history to
  /// show — one open year holds everything. Say so plainly rather than
  /// presenting a single row as though it were a year-by-year record.
  Widget _buildNoClosesYet(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _accent.withValues(alpha: 0.2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, color: _accent, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'No year closed yet'.tr,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 14),
                ),
                const SizedBox(height: 4),
                Text(
                  'Everything you have recorded sits in one open year. Close the books on Diwali from the Purchase or Sell tab, and that year will be sealed here while a fresh one begins.'
                      .tr,
                  style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: Colors.black.withValues(alpha: 0.65)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFootnote() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        'Years are worked out from the date on each record, so nothing is copied or moved when a year is closed. Correcting a year end re-sorts the history straight away.'
            .tr,
        style: TextStyle(
          fontSize: 11.5,
          height: 1.45,
          color: Colors.black.withValues(alpha: 0.45),
        ),
      ),
    );
  }
}

class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFE7EEFF), Color(0xFFF9FBFF)],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -100,
            right: -80,
            child: _circle(
                220, _FinancialYearsContent._accent.withValues(alpha: 0.22)),
          ),
          Positioned(
            top: 140,
            left: -90,
            child: _circle(200,
                _FinancialYearsContent._deepAccent.withValues(alpha: 0.12)),
          ),
        ],
      ),
    );
  }

  Widget _circle(double size, Color color) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      );
}

/// One year's snapshot.
class _YearCard extends StatelessWidget {
  final FinancialYearSummary summary;
  final NumberFormat currencyFmt;

  /// Matches in this year, or null when no search is active.
  final int? matchCount;

  const _YearCard({
    required this.summary,
    required this.currencyFmt,
    this.matchCount,
  });

  @override
  Widget build(BuildContext context) {
    final year = summary.year;
    final isOpen = year.isOpen;
    final profit = summary.netProfit;
    final profitTone = profit >= 0 ? Colors.green.shade700 : Colors.red;
    final dateFmt = DateFormat('dd MMM yyyy'.tr);
    final caratFmt = NumberFormat('#,##0.##');

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _openDetail(context),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 16,
                offset: const Offset(0, 8),
              ),
            ],
            border: Border.all(
              color: isOpen
                  ? _FinancialYearsContent._accent.withValues(alpha: 0.35)
                  : Colors.white.withValues(alpha: 0.8),
              width: isOpen ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            year.label,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (isOpen) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: _FinancialYearsContent._accent
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              'Open'.tr,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: _FinancialYearsContent._accent,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded,
                      color: Colors.black.withValues(alpha: 0.35)),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                _rangeLabel(dateFmt),
                style: TextStyle(
                    fontSize: 11.5,
                    color: Colors.black.withValues(alpha: 0.5)),
              ),
              if (matchCount != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.teal.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$matchCount ${matchCount == 1 ? 'match'.tr : 'matches'.tr}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Colors.teal.shade800,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  _Stat(
                      label: 'Sells'.tr,
                      value: '${summary.sellCount}',
                      icon: Icons.receipt_long_rounded),
                  _Stat(
                      label: 'Purchases'.tr,
                      value: '${summary.purchaseCount}',
                      icon: Icons.diamond_outlined),
                  _Stat(
                    label: 'Closing'.tr,
                    value: '${caratFmt.format(summary.closingCarat)} ct',
                    icon: Icons.inventory_2_outlined,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Divider(
                  height: 1, color: Colors.black.withValues(alpha: 0.06)),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _Money(
                        label: 'Buy'.tr,
                        value: currencyFmt.format(summary.buyAmount)),
                  ),
                  Expanded(
                    child: _Money(
                        label: 'Sell'.tr,
                        value: currencyFmt.format(summary.sellAmount)),
                  ),
                  Expanded(
                    child: _Money(
                      label: profit >= 0 ? 'Net Profit'.tr : 'Office Expenses'.tr,
                      value: currencyFmt.format(profit.abs()),
                      tone: profitTone,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _rangeLabel(DateFormat fmt) {
    final start = summary.year.start;
    final end = summary.year.end;
    if (start != null && end != null) {
      return '${fmt.format(start)}  –  ${fmt.format(end)}';
    }
    if (end != null) return '${'Up to'.tr} ${fmt.format(end)}';
    if (start != null) return '${'From'.tr} ${fmt.format(start)}';
    return 'All records'.tr;
  }

  void _openDetail(BuildContext context) {
    final vm = context.read<FinancialYearsViewModel>();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FinancialYearDetailView(
          year: summary.year,
          viewModel: vm,
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;

  const _Stat({required this.label, required this.value, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Row(
        children: [
          Icon(icon, size: 16, color: Colors.black.withValues(alpha: 0.4)),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700),
                ),
                Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 10.5,
                      color: Colors.black.withValues(alpha: 0.5)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Money extends StatelessWidget {
  final String label;
  final String value;
  final Color? tone;

  const _Money({required this.label, required this.value, this.tone});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: 10.5, color: Colors.black.withValues(alpha: 0.5)),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: tone ?? Colors.black.withValues(alpha: 0.85),
          ),
        ),
      ],
    );
  }
}

/// Search across every financial year.
///
/// Shares the view model's query with the detail screen, so typing here
/// and tapping into a year keeps the same filter rather than resetting it.
class _YearsSearchField extends StatefulWidget {
  final FinancialYearsViewModel vm;
  const _YearsSearchField({required this.vm});

  @override
  State<_YearsSearchField> createState() => _YearsSearchFieldState();
}

class _YearsSearchFieldState extends State<_YearsSearchField> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.vm.query);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The query can be cleared from the detail screen, so re-sync when the
    // model no longer holds one.
    if (_controller.text.isNotEmpty && !widget.vm.hasQuery) {
      _controller.clear();
    }
    return TextField(
      controller: _controller,
      onChanged: widget.vm.setQuery,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        hintText: 'Search all years'.tr,
        hintStyle: TextStyle(
            fontSize: 13, color: Colors.black.withValues(alpha: 0.4)),
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        suffixIcon: widget.vm.hasQuery
            ? IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () {
                  _controller.clear();
                  widget.vm.clearQuery();
                },
              )
            : null,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.black.withValues(alpha: 0.08)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.black.withValues(alpha: 0.08)),
        ),
      ),
    );
  }
}
