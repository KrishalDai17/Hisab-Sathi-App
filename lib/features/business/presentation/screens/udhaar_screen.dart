import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../domain/business_models.dart';
import 'customers_screen.dart';
import 'invoices_screen.dart';
import 'suppliers_screen.dart';

class UdhaarScreen extends ConsumerStatefulWidget {
  const UdhaarScreen({super.key});

  @override
  ConsumerState<UdhaarScreen> createState() => _UdhaarScreenState();
}

class _UdhaarScreenState extends ConsumerState<UdhaarScreen> {
  static final _dateFmt = DateFormat('MMM d, yyyy');
  String _segment = 'receivables'; // receivables | payables | invoices
  bool _overdueOnly = false;

  Future<void> _quickSettle({
    required String workspaceId,
    required bool isCustomer,
    required String partyId,
    required String partyName,
    required int currentDuePaisa,
    String? invoiceId,
  }) async {
    final accounts = await ref
        .read(businessSettingsRepositoryProvider)
        .listBusinessPaymentAccounts(workspaceId);
    if (!mounted) return;

    final amountCtrl = TextEditingController(
      text: (currentDuePaisa / 100).toStringAsFixed(
        currentDuePaisa % 100 == 0 ? 0 : 2,
      ),
    );
    final notesCtrl = TextEditingController();
    var acctId = accounts.first.id;
    var method = 'cash';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(
            isCustomer ? 'Receive from $partyName' : 'Pay to $partyName',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Amount (NPR)',
                  helperText: 'Remaining: ${NprFormatter.format(currentDuePaisa)}',
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: acctId,
                decoration: const InputDecoration(labelText: 'Account'),
                items: accounts
                    .map(
                      (a) => DropdownMenuItem(value: a.id, child: Text(a.name)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDlg(() => acctId = v);
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(labelText: 'Method'),
                items: const [
                  DropdownMenuItem(value: 'cash', child: Text('Cash')),
                  DropdownMenuItem(value: 'bank', child: Text('Bank')),
                  DropdownMenuItem(value: 'wallet', child: Text('eSewa/Khalti')),
                ],
                onChanged: (v) {
                  if (v != null) setDlg(() => method = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save Payment'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final paisa = NprFormatter.parsePaisa(amountCtrl.text);
    if (paisa == null || paisa <= 0) return;

    try {
      await ref.read(invoiceAndPaymentRepositoryProvider).recordPayment(
            RecordBusinessPaymentInput(
              workspaceId: workspaceId,
              invoiceId: invoiceId,
              customerId: isCustomer ? partyId : null,
              supplierId: !isCustomer ? partyId : null,
              accountId: acctId,
              paymentDirection: isCustomer ? 'inbound' : 'outbound',
              paymentMethod: method,
              paymentCategory:
                  isCustomer ? 'customer_receipt' : 'supplier_payment',
              amountPaisa: paisa,
              paidAt: DateTime.now(),
              notes: notesCtrl.text.trim().isEmpty
                  ? (isCustomer ? 'Udhaar received' : 'Supplier Udhaar paid')
                  : notesCtrl.text.trim(),
            ),
          );
      if (mounted) refreshBusinessModule(ref);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final udhaarAsync = ref.watch(udhaarSummaryProvider);
    final wsAsync = ref.watch(activeBusinessWorkspaceProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Udhaar & Credit')),
      body: udhaarAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (summary) {
          final wsId = wsAsync.valueOrNull?.id ?? '';
          final creditInvs = _overdueOnly
              ? summary.creditInvoices.where((i) => i.isOverdue).toList()
              : summary.creditInvoices;

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 40),
            children: [
              Row(
                children: [
                  Expanded(
                    child: _UdhaarCard(
                      label: 'To Receive (Lena)',
                      amount: NprFormatter.format(summary.totalReceivablesPaisa),
                      sub:
                          'Overdue: ${NprFormatter.format(summary.overdueReceivablesPaisa)}',
                      accent: AppColors.incomeGreen,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _UdhaarCard(
                      label: 'To Pay (Dena)',
                      amount: NprFormatter.format(summary.totalPayablesPaisa),
                      sub:
                          'Overdue: ${NprFormatter.format(summary.overduePayablesPaisa)}',
                      accent: AppColors.expenseRed,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'receivables',
                    label: Text('Customers'),
                  ),
                  ButtonSegment(
                    value: 'payables',
                    label: Text('Suppliers'),
                  ),
                  ButtonSegment(
                    value: 'invoices',
                    label: Text('Credit Bills'),
                  ),
                ],
                selected: {_segment},
                onSelectionChanged: (v) => setState(() => _segment = v.first),
              ),
              if (_segment == 'invoices') ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilterChip(
                    label: const Text('Overdue Only'),
                    selected: _overdueOnly,
                    selectedColor: AppColors.expenseIconBg,
                    onSelected: (v) => setState(() => _overdueOnly = v),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (_segment == 'receivables') ...[
                if (summary.customersWithDues.isEmpty)
                  const _EmptyNote('No pending customer Udhaar.')
                else
                  ...summary.customersWithDues.map(
                    (c) => Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceWhite,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.radiusMd),
                        border: Border.all(color: AppColors.borderLight),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => CustomerProfileScreen(
                                    workspaceId: wsId,
                                    customerId: c.id,
                                  ),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(c.name, style: AppTypography.titleSmall),
                                  Text(
                                    'Due: ${NprFormatter.format(c.receivableBalancePaisa)}',
                                    style: AppTypography.amountMedium.copyWith(
                                      color: AppColors.expenseRed,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          FilledButton.tonal(
                            onPressed: () => _quickSettle(
                              workspaceId: wsId,
                              isCustomer: true,
                              partyId: c.id,
                              partyName: c.name,
                              currentDuePaisa: c.receivableBalancePaisa,
                            ),
                            child: const Text('Receive'),
                          ),
                        ],
                      ),
                    ),
                  ),
              ] else if (_segment == 'payables') ...[
                if (summary.suppliersWithDues.isEmpty)
                  const _EmptyNote('No pending supplier payables.')
                else
                  ...summary.suppliersWithDues.map(
                    (s) => Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceWhite,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.radiusMd),
                        border: Border.all(color: AppColors.borderLight),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => SupplierProfileScreen(
                                    workspaceId: wsId,
                                    supplierId: s.id,
                                  ),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(s.name, style: AppTypography.titleSmall),
                                  Text(
                                    'Payable: ${NprFormatter.format(s.payableBalancePaisa)}',
                                    style: AppTypography.amountMedium.copyWith(
                                      color: AppColors.warningAmber,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          FilledButton.tonal(
                            onPressed: () => _quickSettle(
                              workspaceId: wsId,
                              isCustomer: false,
                              partyId: s.id,
                              partyName: s.name,
                              currentDuePaisa: s.payableBalancePaisa,
                            ),
                            child: const Text('Pay'),
                          ),
                        ],
                      ),
                    ),
                  ),
              ] else ...[
                if (creditInvs.isEmpty)
                  const _EmptyNote('No unpaid credit invoices.')
                else
                  ...creditInvs.map(
                    (inv) => Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceWhite,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.radiusMd),
                        border: Border.all(
                          color: inv.isOverdue
                              ? AppColors.alertBorder
                              : AppColors.borderLight,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => InvoiceDetailScreen(
                                    workspaceId: wsId,
                                    invoiceId: inv.id,
                                  ),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${inv.invoiceNumber} • ${inv.customerName ?? inv.supplierName ?? 'Party'}',
                                    style: AppTypography.titleSmall,
                                  ),
                                  Text(
                                    'Due: ${NprFormatter.format(inv.outstandingAmountPaisa)}'
                                    '${inv.dueAt != null ? ' • Due ${_dateFmt.format(inv.dueAt!.toLocal())}' : ''}',
                                    style: AppTypography.bodySmall.copyWith(
                                      color: inv.isOverdue
                                          ? AppColors.expenseRed
                                          : null,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (inv.customerId != null || inv.supplierId != null)
                            FilledButton.tonal(
                              onPressed: () => _quickSettle(
                                workspaceId: wsId,
                                isCustomer: inv.customerId != null,
                                partyId: inv.customerId ?? inv.supplierId!,
                                partyName:
                                    inv.customerName ?? inv.supplierName ?? '',
                                currentDuePaisa: inv.outstandingAmountPaisa,
                                invoiceId: inv.id,
                              ),
                              child: Text(
                                inv.customerId != null ? 'Collect' : 'Pay',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _UdhaarCard extends StatelessWidget {
  const _UdhaarCard({
    required this.label,
    required this.amount,
    required this.sub,
    required this.accent,
  });

  final String label;
  final String amount;
  final String sub;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.borderLight),
        boxShadow: AppSpacing.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTypography.labelSmall),
          const SizedBox(height: 4),
          Text(
            amount,
            style: AppTypography.titleMedium.copyWith(color: accent),
          ),
          const SizedBox(height: 2),
          Text(sub, style: AppTypography.bodySmall),
        ],
      ),
    );
  }
}

class _EmptyNote extends StatelessWidget {
  const _EmptyNote(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Center(child: Text(text, style: AppTypography.bodyMedium)),
    );
  }
}
