import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../constants/app_translations.dart';
import '../../models/financial_year.dart';
import '../../models/financial_year_summary.dart';
import '../../models/invoice_model.dart';
import '../../services/pdf_service.dart';
import '../../viewmodels/financial_years_viewmodel.dart';
import '../invoice/invoice_details_view.dart';
import '../purchase/purchase_detail_view.dart';

/// One financial year in full: its snapshot, then every record that falls
/// inside it.
///
/// Read-only. Records are shown under the year they belong to, but they
/// are the same records the Sell, Purchase and Roj mel tabs hold — there
/// is no second copy anywhere.
class FinancialYearDetailView extends StatelessWidget {
  final FinancialYear year;
  final FinancialYearsViewModel viewModel;

  const FinancialYearDetailView({
    super.key,
    required this.year,
    required this.viewModel,
  });

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<FinancialYearsViewModel>.value(
      value: viewModel,
      child: _DetailContent(year: year),
    );
  }
}

class _DetailContent extends StatelessWidget {
  final FinancialYear year;
  const _DetailContent({required this.year});

  static const _accent = Color(0xFF4F8AF4);

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<FinancialYearsViewModel>();
    final currencyFmt = NumberFormat.currency(symbol: '₹', decimalDigits: 0);
    final dateFmt = DateFormat('dd MMM yyyy'.tr);
    final caratFmt = NumberFormat('#,##0.##');

    final summary = vm.years.firstWhere(
      (s) => s.year == year,
      orElse: () => vm.years.first,
    );

    // Matching, not all: the search narrows what is listed. The delete
    // flow deliberately reads the unfiltered getters instead.
    final invoices = vm.matchingInvoicesIn(year);
    final purchases = vm.matchingPurchasesIn(year);
    final expenses = vm.matchingExpensesIn(year);
    final withdrawals = vm.matchingWithdrawalsIn(year);
    final hasRecords = vm.recordCountIn(year) > 0;
    final noMatches = hasRecords && vm.matchCountIn(year) == 0;

    return Scaffold(
      backgroundColor: const Color(0xFFF9FBFF),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.black87,
        title: Text(year.label),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded),
            tooltip: 'Delete this year'.tr,
            onPressed: () => _confirmDelete(context, vm),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _buildSnapshot(summary, currencyFmt, caratFmt, dateFmt),
          const SizedBox(height: 16),
          if (hasRecords) _SearchField(vm: vm),
          const SizedBox(height: 12),
          if (!hasRecords)
            _buildEmpty()
          else if (noMatches)
            _buildNoMatches(vm)
          else ...[
            _Section(
              title: 'Sells'.tr,
              count: invoices.length,
              icon: Icons.receipt_long_rounded,
              children: [
                for (final inv in invoices)
                  _Row(
                    title: inv.buyerName.isNotEmpty
                        ? inv.buyerName
                        : (inv.invoiceNo.isNotEmpty
                            ? inv.invoiceNo
                            : 'Sell'.tr),
                    subtitle: dateFmt.format(inv.invoiceDate),
                    trailing: currencyFmt.format(inv.grandTotal),
                    note: '${caratFmt.format(inv.totalCarat)} ct',
                    // Tap opens the full bill; the button hands over the
                    // PDF directly, which is usually what someone digging
                    // through an old year actually wants.
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => InvoiceDetailsView(invoice: inv),
                      ),
                    ),
                    action: _InvoiceAction(invoice: inv),
                  ),
              ],
            ),
            _Section(
              title: 'Purchases'.tr,
              count: purchases.length,
              icon: Icons.diamond_outlined,
              children: [
                for (final p in purchases)
                  _Row(
                    title: p.sellerName.isNotEmpty
                        ? p.sellerName
                        : 'Purchase'.tr,
                    subtitle: dateFmt.format(p.buyDate),
                    trailing: currencyFmt.format(p.netAmount),
                    note: '${caratFmt.format(p.totalCarat)} ct',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PurchaseDetailView(purchase: p),
                      ),
                    ),
                  ),
              ],
            ),
            _Section(
              title: 'Roj mel'.tr,
              count: expenses.length,
              icon: Icons.account_balance_wallet_outlined,
              children: [
                for (final e in expenses)
                  _Row(
                    title:
                        e.personName.isNotEmpty ? e.personName : 'Entry'.tr,
                    subtitle: dateFmt.format(e.expenseDate),
                    trailing:
                        '${e.isCredit ? '+' : '−'} ${currencyFmt.format(e.amount)}',
                    tone: e.isCredit ? Colors.green.shade700 : Colors.red,
                    note: e.isBusinessExpense ? 'Business expense'.tr : null,
                  ),
              ],
            ),
            _Section(
              title: 'Withdrawals'.tr,
              count: withdrawals.length,
              icon: Icons.account_balance_outlined,
              children: [
                for (final w in withdrawals)
                  _Row(
                    title: w.personName.isNotEmpty
                        ? w.personName
                        : 'Withdrawal'.tr,
                    subtitle: dateFmt.format(w.takenDate),
                    trailing: currencyFmt.format(w.amount),
                    note: w.isReturned ? 'Returned'.tr : 'Outstanding'.tr,
                    tone: w.isReturned ? null : Colors.orange.shade800,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Deleting a year destroys real financial records and cannot be undone,
  /// so the flow states exactly what will go, then asks the user to type
  /// the year to confirm. A plain "Are you sure?" is too easy to tap past.
  Future<void> _confirmDelete(
      BuildContext context, FinancialYearsViewModel vm) async {
    final blocked = vm.blockedReasonFor(year);
    if (blocked != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(blocked)));
      return;
    }

    final counts = <String>[
      if (vm.invoicesIn(year).isNotEmpty)
        '${vm.invoicesIn(year).length} ${'Sells'.tr}',
      if (vm.purchasesIn(year).isNotEmpty)
        '${vm.purchasesIn(year).length} ${'Purchases'.tr}',
      if (vm.expensesIn(year).isNotEmpty)
        '${vm.expensesIn(year).length} ${'Roj mel'.tr}',
      if (vm.withdrawalsIn(year).isNotEmpty)
        '${vm.withdrawalsIn(year).length} ${'Withdrawals'.tr}',
    ];

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => _DeleteYearDialog(
        yearLabel: year.label,
        counts: counts,
        total: vm.recordCountIn(year),
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      final removed = await vm.deleteYear(year);
      if (!context.mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('$removed ${'records deleted'.tr} · ${year.label}')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red,
          content: Text('${'Could not delete'.tr}: $e'),
        ),
      );
    }
  }

  Widget _buildSnapshot(
    FinancialYearSummary s,
    NumberFormat currencyFmt,
    NumberFormat caratFmt,
    DateFormat dateFmt,
  ) {
    final profit = s.netProfit;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _accent.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.year.isOpen ? 'Still open'.tr : 'Closed'.tr,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: _accent.withValues(alpha: 0.9),
            ),
          ),
          const SizedBox(height: 10),
          _line('Opening stock'.tr, '${caratFmt.format(s.openingCarat)} ct'),
          _line('Bought'.tr,
              '${caratFmt.format(s.boughtCarat)} ct  ·  ${currencyFmt.format(s.buyAmount)}'),
          _line('Sold'.tr,
              '${caratFmt.format(s.soldCarat)} ct  ·  ${currencyFmt.format(s.sellAmount)}'),
          _line('Closing stock'.tr, '${caratFmt.format(s.closingCarat)} ct'),
          if (s.openingStock != null)
            _line('Opening stock value'.tr,
                currencyFmt.format(s.openingStock!.value)),
          _line(
            s.year.isOpen
                ? 'Stock valuation (today)'.tr
                : 'Closing stock value'.tr,
            // Null means the year was closed before stock was snapshotted,
            // which is not the same as being worth nothing.
            s.closingStock == null
                ? 'Not recorded'.tr
                : currencyFmt.format(s.closingStock!.value),
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: Colors.black.withValues(alpha: 0.06)),
          const SizedBox(height: 8),
          _line('Sales profit'.tr, currencyFmt.format(s.salesProfit)),
          _line('Business expenses'.tr,
              currencyFmt.format(s.businessExpenses)),
          _line('Withdrawals outstanding'.tr,
              currencyFmt.format(s.withdrawalsOutstanding)),
          const SizedBox(height: 8),
          _line(
            profit >= 0 ? 'Net Profit'.tr : 'Office Expenses'.tr,
            currencyFmt.format(profit.abs()),
            tone: profit >= 0 ? Colors.green.shade700 : Colors.red,
            bold: true,
          ),
          if (s.closingPosition != null) ...[
            const SizedBox(height: 8),
            Divider(height: 1, color: Colors.black.withValues(alpha: 0.06)),
            const SizedBox(height: 8),
            // The position this year ended on. Net Position is a running
            // balance that keeps counting on the Dashboard — this records
            // where it stood on the closing day.
            _line('Pending from buyers'.tr,
                currencyFmt.format(s.closingPosition!.receivable)),
            _line('Pending to sellers'.tr,
                currencyFmt.format(s.closingPosition!.payable)),
            _line('Roj mel available'.tr,
                currencyFmt.format(s.closingPosition!.cash)),
            _line('Net Position at close'.tr,
                currencyFmt.format(s.closingPosition!.netPosition),
                bold: true),
          ],
        ],
      ),
    );
  }

  Widget _line(String label, String value, {Color? tone, bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                color: Colors.black.withValues(alpha: 0.6),
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 13,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: tone ?? Colors.black.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoMatches(FinancialYearsViewModel vm) {
    return Container(
      padding: const EdgeInsets.all(24),
      alignment: Alignment.center,
      child: Column(
        children: [
          Icon(Icons.search_off_rounded,
              size: 40, color: Colors.black.withValues(alpha: 0.2)),
          const SizedBox(height: 10),
          Text(
            '${'Nothing in'.tr} ${year.label} ${'matches'.tr} "${vm.query}"',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.black.withValues(alpha: 0.55)),
          ),
          const SizedBox(height: 6),
          Text(
            '${vm.recordCountIn(year)} ${'records in this year'.tr}',
            style: TextStyle(
                fontSize: 11.5,
                color: Colors.black.withValues(alpha: 0.4)),
          ),
          TextButton(
            onPressed: vm.clearQuery,
            child: Text('Clear search'.tr),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    return Container(
      padding: const EdgeInsets.all(24),
      alignment: Alignment.center,
      child: Column(
        children: [
          Icon(Icons.inbox_rounded,
              size: 40, color: Colors.black.withValues(alpha: 0.2)),
          const SizedBox(height: 10),
          Text(
            'Nothing was recorded in this year.'.tr,
            style: TextStyle(color: Colors.black.withValues(alpha: 0.5)),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final int count;
  final IconData icon;
  final List<Widget> children;

  const _Section({
    required this.title,
    required this.count,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon,
                  size: 16, color: Colors.black.withValues(alpha: 0.45)),
              const SizedBox(width: 8),
              Text(
                '$title  ($count)',
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border:
                  Border.all(color: Colors.black.withValues(alpha: 0.05)),
            ),
            child: Column(children: children),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String title;
  final String subtitle;
  final String trailing;
  final String? note;
  final Color? tone;
  final VoidCallback? onTap;
  final Widget? action;

  const _Row({
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.note,
    this.tone,
    this.onTap,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: EdgeInsets.fromLTRB(14, 11, action == null ? 14 : 4, 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  note == null ? subtitle : '$subtitle  ·  $note',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11.5,
                      color: Colors.black.withValues(alpha: 0.5)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            trailing,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: tone ?? Colors.black.withValues(alpha: 0.85),
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );

    if (onTap == null) return row;
    return Material(
      color: Colors.transparent,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}

/// Search box for a year's records.
///
/// Stateful only to own its controller; the query itself lives on the view
/// model so it survives navigating into a record and back, and so the
/// years list and this screen stay in step.
class _SearchField extends StatefulWidget {
  final FinancialYearsViewModel vm;
  const _SearchField({required this.vm});

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.vm.query);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keep the box in step when the query is cleared from elsewhere, such
    // as the "Clear search" button on the empty state.
    if (_controller.text != widget.vm.query && !widget.vm.hasQuery) {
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
        hintText: 'Search name, bill no, amount or date'.tr,
        hintStyle: TextStyle(
            fontSize: 12.5, color: Colors.black.withValues(alpha: 0.4)),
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

/// Hands the invoice PDF straight over — print on web, share sheet
/// elsewhere, exactly as the Sell tab does.
class _InvoiceAction extends StatefulWidget {
  final InvoiceModel invoice;
  const _InvoiceAction({required this.invoice});

  @override
  State<_InvoiceAction> createState() => _InvoiceActionState();
}

class _InvoiceActionState extends State<_InvoiceAction> {
  bool _busy = false;

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await PdfService.generateInvoice(widget.invoice);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red,
          content: Text('${'Could not open the invoice'.tr}: $e'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Invoice PDF'.tr,
      visualDensity: VisualDensity.compact,
      icon: _busy
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.picture_as_pdf_outlined, size: 20),
      onPressed: _busy ? null : _share,
    );
  }
}

/// Confirmation for deleting a financial year.
///
/// The Delete button stays disabled until the year is typed in exactly.
/// The friction is the point: this removes real bills and payments from
/// the device and from Firebase, and there is no undo.
class _DeleteYearDialog extends StatefulWidget {
  final String yearLabel;
  final List<String> counts;
  final int total;

  const _DeleteYearDialog({
    required this.yearLabel,
    required this.counts,
    required this.total,
  });

  @override
  State<_DeleteYearDialog> createState() => _DeleteYearDialogState();
}

class _DeleteYearDialogState extends State<_DeleteYearDialog> {
  final _controller = TextEditingController();
  bool _matches = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final typed = _controller.text.trim();
      final next = typed == widget.yearLabel;
      if (next != _matches) setState(() => _matches = next);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${'Delete'.tr} ${widget.yearLabel}?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.total} ${'records will be permanently deleted from this device and from the cloud. This cannot be undone.'.tr}',
              style: const TextStyle(fontSize: 13.5, height: 1.4),
            ),
            if (widget.counts.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  widget.counts.join('\n'),
                  style: const TextStyle(
                      fontSize: 12.5, height: 1.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Text(
              '${'Type'.tr} "${widget.yearLabel}" ${'to confirm'.tr}',
              style: TextStyle(
                  fontSize: 12, color: Colors.black.withValues(alpha: 0.6)),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _controller,
              autocorrect: false,
              decoration: InputDecoration(
                isDense: true,
                hintText: widget.yearLabel,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text('Cancel'.tr),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: _matches ? () => Navigator.pop(context, true) : null,
          child: Text('Delete Permanently'.tr),
        ),
      ],
    );
  }
}
