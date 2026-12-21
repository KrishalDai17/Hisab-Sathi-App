import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../../personal_finance/domain/finance_models.dart';
import '../../domain/business_models.dart';

class BusinessExpensesScreen extends ConsumerStatefulWidget {
  const BusinessExpensesScreen({super.key});

  @override
  ConsumerState<BusinessExpensesScreen> createState() =>
      _BusinessExpensesScreenState();
}

class _BusinessExpensesScreenState
    extends ConsumerState<BusinessExpensesScreen> {
  static final _dateFmt = DateFormat('MMM d, yyyy');
  final _searchCtrl = TextEditingController();
  DatePeriodPreset _preset = DatePeriodPreset.thisMonth;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openAddExpense(String workspaceId) async {
    await ref
        .read(businessSettingsRepositoryProvider)
        .ensureBusinessWorkspaceProvisioned(workspaceId);
    final accounts = await ref
        .read(businessSettingsRepositoryProvider)
        .listBusinessPaymentAccounts(workspaceId);
    final allCats =
        await ref.read(categoryRepositoryProvider).listCategories(workspaceId);
    final cats = allCats.where((c) => c.categoryType == 'expense').toList();
    if (!mounted) return;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _AddBusinessExpenseSheet(
        workspaceId: workspaceId,
        accounts: accounts,
        categories: cats,
      ),
    );
    if (saved == true && mounted) {
      refreshBusinessModule(ref);
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final wsAsync = ref.watch(activeBusinessWorkspaceProvider);
    ref.watch(businessRefreshTickProvider);
    final range = DateRangeFilter.fromPreset(_preset);

    return Scaffold(
      appBar: AppBar(title: const Text('Business Expenses')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.expenseRed,
        foregroundColor: AppColors.surfaceWhite,
        onPressed: () {
          final wsId = wsAsync.valueOrNull?.id;
          if (wsId != null) _openAddExpense(wsId);
        },
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add Expense'),
      ),
      body: wsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (ws) => FutureBuilder<List<TransactionEntity>>(
          future: ref.read(invoiceAndPaymentRepositoryProvider).listBusinessExpenses(
                workspaceId: ws.id,
                dateRange: range,
                searchQuery: _searchCtrl.text,
              ),
          builder: (context, snap) {
            final items = snap.data ?? const [];
            final total = items.fold<int>(0, (s, e) => s + e.amountPaisa);

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: Column(
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.alertBackground,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                          border: Border.all(color: AppColors.alertBorder),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Total Operating Expenses',
                              style: AppTypography.titleSmall.copyWith(
                                color: AppColors.alertText,
                              ),
                            ),
                            Text(
                              NprFormatter.format(total),
                              style: AppTypography.titleMedium.copyWith(
                                color: AppColors.expenseRed,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _searchCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Search expense description or notes...',
                          prefixIcon: Icon(Icons.search_rounded),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final p in const [
                              DatePeriodPreset.today,
                              DatePeriodPreset.thisWeek,
                              DatePeriodPreset.thisMonth,
                              DatePeriodPreset.thisYear,
                            ]) ...[
                              ChoiceChip(
                                label: Text(p.label),
                                selected: _preset == p,
                                onSelected: (_) => setState(() => _preset = p),
                              ),
                              const SizedBox(width: 6),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: snap.connectionState == ConnectionState.waiting
                      ? const Center(child: CircularProgressIndicator())
                      : items.isEmpty
                          ? const Center(
                              child: Text('No business expenses in this period.'),
                            )
                          : ListView.separated(
                              padding:
                                  const EdgeInsets.fromLTRB(20, 6, 20, 100),
                              itemCount: items.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (context, index) {
                                final e = items[index];
                                return Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceWhite,
                                    borderRadius: BorderRadius.circular(
                                      AppSpacing.radiusMd,
                                    ),
                                    border:
                                        Border.all(color: AppColors.borderLight),
                                  ),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor:
                                            AppColors.expenseIconBg,
                                        child: const Icon(
                                          Icons.receipt_outlined,
                                          color: AppColors.expenseRed,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              e.description,
                                              style: AppTypography.titleSmall,
                                            ),
                                            Text(
                                              '${e.categoryName ?? 'Expense'} • ${e.accountName ?? 'Cash'} • ${_dateFmt.format(e.transactionDate.toLocal())}',
                                              style: AppTypography.bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      Text(
                                        NprFormatter.format(
                                          -e.amountPaisa,
                                          showSign: true,
                                        ),
                                        style: AppTypography.amountMedium
                                            .copyWith(
                                          color: AppColors.expenseRed,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AddBusinessExpenseSheet extends ConsumerStatefulWidget {
  const _AddBusinessExpenseSheet({
    required this.workspaceId,
    required this.accounts,
    required this.categories,
  });

  final String workspaceId;
  final List<AccountEntity> accounts;
  final List<CategoryEntity> categories;

  @override
  ConsumerState<_AddBusinessExpenseSheet> createState() =>
      _AddBusinessExpenseSheetState();
}

class _AddBusinessExpenseSheetState
    extends ConsumerState<_AddBusinessExpenseSheet> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  late String _accountId;
  late String _categoryId;
  String _method = 'cash';
  DateTime _date = DateTime.now();
  XFile? _receipt;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _accountId = widget.accounts.first.id;
    _categoryId = widget.categories.first.id;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _descCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickReceipt() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked != null && mounted) {
      setState(() => _receipt = picked);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final paisa = NprFormatter.parsePaisa(_amountCtrl.text);
    if (paisa == null || paisa <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid amount.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final tx = await ref
          .read(invoiceAndPaymentRepositoryProvider)
          .recordBusinessExpense(
            RecordBusinessExpenseInput(
              workspaceId: widget.workspaceId,
              accountId: _accountId,
              categoryId: _categoryId,
              amountPaisa: paisa,
              description: _descCtrl.text,
              date: _date,
              notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text,
              paymentMethod: _method,
            ),
          );

      if (_receipt != null) {
        final bytes = await _receipt!.readAsBytes();
        final ext = _receipt!.name.split('.').last.toLowerCase();
        await ref.read(documentRepositoryProvider).attachReceiptToTransaction(
              workspaceId: widget.workspaceId,
              transactionId: tx.id,
              fileName: _receipt!.name,
              mimeType: ext == 'png' ? 'image/png' : 'image/jpeg',
              bytes: bytes,
            );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Add Business Expense', style: AppTypography.headlineMedium),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Amount (NPR) *'),
                validator: (v) =>
                    (NprFormatter.parsePaisa(v ?? '') ?? 0) <= 0
                        ? 'Enter amount > 0'
                        : null,
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _categoryId,
                decoration: const InputDecoration(labelText: 'Expense Category'),
                items: widget.categories
                    .map(
                      (c) => DropdownMenuItem(value: c.id, child: Text(c.name)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _categoryId = v);
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _accountId,
                      decoration: const InputDecoration(labelText: 'Paid From'),
                      items: widget.accounts
                          .map(
                            (a) => DropdownMenuItem(
                              value: a.id,
                              child: Text(a.name),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _accountId = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _method,
                      decoration: const InputDecoration(labelText: 'Method'),
                      items: const [
                        DropdownMenuItem(value: 'cash', child: Text('Cash')),
                        DropdownMenuItem(value: 'bank', child: Text('Bank')),
                        DropdownMenuItem(
                          value: 'wallet',
                          child: Text('Wallet'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _method = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _descCtrl,
                decoration: const InputDecoration(labelText: 'Description *'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _notesCtrl,
                decoration: const InputDecoration(labelText: 'Notes (Optional)'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _date,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2035),
                        );
                        if (d != null) setState(() => _date = d);
                      },
                      icon: const Icon(Icons.calendar_today_rounded, size: 16),
                      label: Text(DateFormat('MMM d, yyyy').format(_date)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickReceipt,
                      icon: const Icon(Icons.attach_file_rounded, size: 16),
                      label: Text(
                        _receipt?.name ?? 'Attach Receipt',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.expenseRed,
                ),
                onPressed: _saving ? null : _submit,
                child: Text(_saving ? 'Saving...' : 'Save Business Expense'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PaymentsScreen extends ConsumerStatefulWidget {
  const PaymentsScreen({super.key});

  @override
  ConsumerState<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends ConsumerState<PaymentsScreen> {
  static final _dateFmt = DateFormat('MMM d, yyyy');
  String _filter = 'all'; // all | inbound | outbound

  Future<void> _recordOtherPayment(String workspaceId) async {
    final accounts = await ref
        .read(businessSettingsRepositoryProvider)
        .listBusinessPaymentAccounts(workspaceId);
    if (!mounted) return;

    final amountCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    var direction = 'inbound';
    var method = 'cash';
    var acctId = accounts.first.id;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Record Business Payment'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'inbound', label: Text('Receipt In')),
                  ButtonSegment(value: 'outbound', label: Text('Payment Out')),
                ],
                selected: {direction},
                onSelectionChanged: (v) => setDlg(() => direction = v.first),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Amount (NPR)'),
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
                  DropdownMenuItem(value: 'wallet', child: Text('Wallet')),
                  DropdownMenuItem(value: 'other', child: Text('Other')),
                ],
                onChanged: (v) {
                  if (v != null) setDlg(() => method = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(labelText: 'Notes *'),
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
              child: const Text('Save'),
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
              accountId: acctId,
              paymentDirection: direction,
              paymentMethod: method,
              paymentCategory: 'other',
              amountPaisa: paisa,
              paidAt: DateTime.now(),
              notes: notesCtrl.text.trim().isEmpty
                  ? 'Business payment'
                  : notesCtrl.text.trim(),
            ),
          );
      if (mounted) {
        refreshBusinessModule(ref);
        setState(() {});
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final wsAsync = ref.watch(activeBusinessWorkspaceProvider);
    ref.watch(businessRefreshTickProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Payment Management')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.forestGreen,
        foregroundColor: AppColors.surfaceWhite,
        onPressed: () {
          final wsId = wsAsync.valueOrNull?.id;
          if (wsId != null) _recordOtherPayment(wsId);
        },
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Payment'),
      ),
      body: wsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (ws) => FutureBuilder<List<BusinessPaymentModel>>(
          future: ref.read(invoiceAndPaymentRepositoryProvider).listPayments(
                ws.id,
              ),
          builder: (context, snap) {
            final all = snap.data ?? const [];
            final list = _filter == 'all'
                ? all
                : all.where((p) => p.paymentDirection == _filter).toList();

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'all', label: Text('All')),
                      ButtonSegment(
                        value: 'inbound',
                        label: Text('Received In'),
                      ),
                      ButtonSegment(value: 'outbound', label: Text('Paid Out')),
                    ],
                    selected: {_filter},
                    onSelectionChanged: (v) =>
                        setState(() => _filter = v.first),
                  ),
                ),
                Expanded(
                  child: snap.connectionState == ConnectionState.waiting
                      ? const Center(child: CircularProgressIndicator())
                      : list.isEmpty
                          ? const Center(
                              child: Text('No business payments recorded yet.'),
                            )
                          : ListView.separated(
                              padding:
                                  const EdgeInsets.fromLTRB(20, 6, 20, 100),
                              itemCount: list.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (context, index) {
                                final p = list[index];
                                final isInbound = p.paymentDirection == 'inbound';
                                final party = p.customerName ??
                                    p.supplierName ??
                                    p.notes ??
                                    p.paymentCategory;
                                return Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceWhite,
                                    borderRadius: BorderRadius.circular(
                                      AppSpacing.radiusMd,
                                    ),
                                    border:
                                        Border.all(color: AppColors.borderLight),
                                  ),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: isInbound
                                            ? AppColors.incomeIconBg
                                            : AppColors.expenseIconBg,
                                        child: Icon(
                                          isInbound
                                              ? Icons.south_west_rounded
                                              : Icons.north_east_rounded,
                                          color: isInbound
                                              ? AppColors.incomeGreen
                                              : AppColors.expenseRed,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              party,
                                              style: AppTypography.titleSmall,
                                            ),
                                            Text(
                                              '${p.paymentMethod.toUpperCase()} • ${p.accountName ?? ''} • ${_dateFmt.format(p.paidAt.toLocal())}'
                                              '${p.invoiceNumber != null ? ' • ${p.invoiceNumber}' : ''}',
                                              style: AppTypography.bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      Text(
                                        NprFormatter.format(
                                          isInbound
                                              ? p.amountPaisa
                                              : -p.amountPaisa,
                                          showSign: true,
                                        ),
                                        style: AppTypography.amountMedium
                                            .copyWith(
                                          color: isInbound
                                              ? AppColors.incomeGreen
                                              : AppColors.expenseRed,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
