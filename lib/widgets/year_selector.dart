import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../constants/app_translations.dart';
import '../models/financial_year.dart';

/// A chip that shows which financial year a list is displaying, and opens
/// a sheet to switch to any other.
///
/// Shared by the Sell, Purchase and Roj mel tabs so the three behave
/// identically. Switching years never hides a record permanently — it only
/// changes which year is on screen, and the open year is always the
/// default.
class YearSelector extends StatelessWidget {
  final FinancialYear selected;
  final List<FinancialYear> available;
  final ValueChanged<FinancialYear> onSelected;

  const YearSelector({
    super.key,
    required this.selected,
    required this.available,
    required this.onSelected,
  });

  static const _accent = Color(0xFF4F8AF4);

  @override
  Widget build(BuildContext context) {
    // With a single year there is nothing to switch between, and a chip
    // offering one choice is just noise.
    if (available.length < 2) return const SizedBox.shrink();

    final isOpen = selected.isOpen;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _showPicker(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: isOpen
                ? _accent.withValues(alpha: 0.12)
                : Colors.orange.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isOpen
                  ? _accent.withValues(alpha: 0.3)
                  : Colors.orange.withValues(alpha: 0.45),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isOpen ? Icons.event_available_rounded : Icons.history_rounded,
                size: 14,
                color: isOpen ? _accent : Colors.orange.shade800,
              ),
              const SizedBox(width: 6),
              Text(
                selected.label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: isOpen ? _accent : Colors.orange.shade900,
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.keyboard_arrow_down_rounded,
                  size: 16,
                  color: isOpen ? _accent : Colors.orange.shade800),
            ],
          ),
        ),
      ),
    );
  }

  void _showPicker(BuildContext context) {
    final dateFmt = DateFormat('dd MMM yyyy'.tr);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Show Financial Year'.tr,
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: available.length,
                  itemBuilder: (context, index) {
                    final year = available[index];
                    final isSelected = year == selected;
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        year.isOpen
                            ? Icons.event_available_rounded
                            : Icons.lock_outline_rounded,
                        size: 20,
                        color: year.isOpen
                            ? _accent
                            : Colors.black.withValues(alpha: 0.4),
                      ),
                      title: Row(
                        children: [
                          Text(
                            year.label,
                            style: TextStyle(
                              fontWeight: isSelected
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          if (year.isOpen) ...[
                            const SizedBox(width: 8),
                            Text(
                              'Open'.tr,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: _accent,
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text(
                        _range(year, dateFmt),
                        style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.black.withValues(alpha: 0.5)),
                      ),
                      trailing: isSelected
                          ? const Icon(Icons.check_rounded,
                              color: _accent, size: 20)
                          : null,
                      onTap: () {
                        Navigator.pop(ctx);
                        if (!isSelected) onSelected(year);
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  String _range(FinancialYear year, DateFormat fmt) {
    final start = year.start;
    final end = year.end;
    if (start != null && end != null) {
      return '${fmt.format(start)} – ${fmt.format(end)}';
    }
    if (end != null) return '${'Up to'.tr} ${fmt.format(end)}';
    if (start != null) return '${'From'.tr} ${fmt.format(start)}';
    return 'All records'.tr;
  }
}
