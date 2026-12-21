import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../domain/business_models.dart';

class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  final _searchCtrl = TextEditingController();
  bool _showArchived = false;
  bool _onlyWithDues = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openCustomerForm({CustomerModel? existing}) async {
    final ws = await ref.read(activeBusinessWorkspaceProvider.future);
    if (!mounted) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _CustomerFormSheet(
        workspaceId: ws.id,
        existing: existing,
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

    return Scaffold(
      appBar: AppBar(
        title: const Text('Customers'),
        actions: [
          IconButton(
            tooltip: _showArchived ? 'Hide archived' : 'Show archived',
            icon: Icon(
              _showArchived
                  ? Icons.archive_rounded
                  : Icons.archive_outlined,
            ),
            onPressed: () => setState(() => _showArchived = !_showArchived),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.forestGreen,
        foregroundColor: AppColors.surfaceWhite,
        onPressed: () => _openCustomerForm(),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Add Customer'),
      ),
      body: wsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (ws) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
              child: Column(
                children: [
                  TextField(
                    controller: _searchCtrl,
                    decoration: InputDecoration(
                      hintText: 'Search customer by name or phone...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() {});
                              },
                            )
                          : null,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      FilterChip(
                        label: const Text('Has Udhaar Due'),
                        selected: _onlyWithDues,
                        selectedColor: AppColors.expenseIconBg,
                        onSelected: (v) => setState(() => _onlyWithDues = v),
                      ),
                      const SizedBox(width: 8),
                      if (_showArchived)
                        const Chip(label: Text('Showing Archived')),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<CustomerModel>>(
                future: ref.read(customerRepositoryProvider).listCustomers(
                      ws.id,
                      includeArchived: _showArchived,
                      searchQuery: _searchCtrl.text,
                    ),
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snap.hasError) {
                    return Center(child: Text('Failed to load: ${snap.error}'));
                  }
                  var items = snap.data ?? const [];
                  if (_onlyWithDues) {
                    items = items
                        .where((c) => c.receivableBalancePaisa > 0)
                        .toList();
                  }

                  if (items.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.groups_2_outlined,
                              size: 52,
                              color: AppColors.textMuted,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No customers yet',
                              style: AppTypography.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Add cash or credit customers to track sales invoices, payments received, and Udhaar balances.',
                              textAlign: TextAlign.center,
                              style: AppTypography.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 100),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final c = items[index];
                      return InkWell(
                        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => CustomerProfileScreen(
                                workspaceId: ws.id,
                                customerId: c.id,
                              ),
                            ),
                          );
                          if (mounted) setState(() {});
                        },
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceWhite,
                            borderRadius:
                                BorderRadius.circular(AppSpacing.radiusMd),
                            border: Border.all(color: AppColors.borderLight),
                            boxShadow: AppSpacing.cardShadow,
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: AppColors.mintTint,
                                child: Text(
                                  c.name.isNotEmpty
                                      ? c.name[0].toUpperCase()
                                      : 'C',
                                  style: const TextStyle(
                                    color: AppColors.forestGreen,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            c.name,
                                            style: AppTypography.titleSmall,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (c.isArchived) ...[
                                          const SizedBox(width: 6),
                                          const Badge(label: Text('Archived')),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      [
                                        if ((c.phone ?? '').isNotEmpty)
                                          c.phone!,
                                        if ((c.address ?? '').isNotEmpty)
                                          c.address!,
                                      ].join(' • ').isEmpty
                                          ? 'Tap to view ledger'
                                          : [
                                              if ((c.phone ?? '').isNotEmpty)
                                                c.phone!,
                                              if ((c.address ?? '').isNotEmpty)
                                                c.address!,
                                            ].join(' • '),
                                      style: AppTypography.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    NprFormatter.format(c.receivableBalancePaisa),
                                    style: AppTypography.amountMedium.copyWith(
                                      color: c.receivableBalancePaisa > 0
                                          ? AppColors.expenseRed
                                          : AppColors.incomeGreen,
                                    ),
                                  ),
                                  Text(
                                    c.receivableBalancePaisa > 0
                                        ? 'To Receive'
                                        : 'Settled',
                                    style: AppTypography.labelSmall,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomerFormSheet extends ConsumerStatefulWidget {
  const _CustomerFormSheet({required this.workspaceId, this.existing});

  final String workspaceId;
  final CustomerModel? existing;

  @override
  ConsumerState<_CustomerFormSheet> createState() => _CustomerFormSheetState();
}

class _CustomerFormSheetState extends ConsumerState<_CustomerFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _openingCtrl;
  late final TextEditingController _limitCtrl;
  late final TextEditingController _notesCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _phoneCtrl = TextEditingController(text: e?.phone ?? '');
    _addressCtrl = TextEditingController(text: e?.address ?? '');
    _emailCtrl = TextEditingController(text: e?.email ?? '');
    _openingCtrl = TextEditingController(
      text: e != null && e.openingBalancePaisa > 0
          ? (e.openingBalancePaisa / 100).toStringAsFixed(0)
          : '0',
    );
    _limitCtrl = TextEditingController(
      text: e?.creditLimitPaisa != null
          ? (e!.creditLimitPaisa! / 100).toStringAsFixed(0)
          : '',
    );
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _emailCtrl.dispose();
    _openingCtrl.dispose();
    _limitCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final opening = NprFormatter.parsePaisa(
          _openingCtrl.text.trim().isEmpty ? '0' : _openingCtrl.text,
        ) ??
        0;
    final limit = _limitCtrl.text.trim().isEmpty
        ? null
        : NprFormatter.parsePaisa(_limitCtrl.text);

    setState(() => _saving = true);
    try {
      await ref.read(customerRepositoryProvider).saveCustomer(
            SaveCustomerInput(
              id: widget.existing?.id,
              workspaceId: widget.workspaceId,
              name: _nameCtrl.text,
              phone: _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text,
              address:
                  _addressCtrl.text.trim().isEmpty ? null : _addressCtrl.text,
              email: _emailCtrl.text.trim().isEmpty ? null : _emailCtrl.text,
              openingBalancePaisa: opening,
              creditLimitPaisa: limit,
              notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text,
            ),
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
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
              Text(
                widget.existing == null ? 'Add Customer' : 'Edit Customer',
                style: AppTypography.headlineMedium,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Customer Name *'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Phone'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _addressCtrl,
                      decoration: const InputDecoration(labelText: 'Address'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration:
                    const InputDecoration(labelText: 'Email (Optional)'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  if (widget.existing == null)
                    Expanded(
                      child: TextFormField(
                        controller: _openingCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Opening Due (NPR)',
                        ),
                      ),
                    ),
                  if (widget.existing == null) const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _limitCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Credit Limit (Optional)',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _notesCtrl,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _submit,
                child: Text(_saving ? 'Saving...' : 'Save Customer'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CustomerProfileScreen extends ConsumerStatefulWidget {
  const CustomerProfileScreen({
    super.key,
    required this.workspaceId,
    required this.customerId,
  });

  final String workspaceId;
  final String customerId;

  @override
  ConsumerState<CustomerProfileScreen> createState() =>
      _CustomerProfileScreenState();
}

class _CustomerProfileScreenState extends ConsumerState<CustomerProfileScreen> {
  static final _dateFmt = DateFormat('MMM d, yyyy');

  Future<void> _recordReceipt(CustomerModel customer) async {
    final accounts = await ref
        .read(businessSettingsRepositoryProvider)
        .listBusinessPaymentAccounts(widget.workspaceId);
    if (!mounted) return;

    final amountCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    var selectedAcctId = accounts.first.id;
    var method = 'cash';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Receive Payment (${customer.name})'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Amount Received (NPR)',
                  helperText:
                      'Current Due: ${NprFormatter.format(customer.receivableBalancePaisa)}',
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: selectedAcctId,
                decoration: const InputDecoration(labelText: 'Deposit To'),
                items: accounts
                    .map(
                      (a) => DropdownMenuItem(value: a.id, child: Text(a.name)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDlg(() => selectedAcctId = v);
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(labelText: 'Method'),
                items: const [
                  DropdownMenuItem(value: 'cash', child: Text('Cash')),
                  DropdownMenuItem(value: 'bank', child: Text('Bank Transfer')),
                  DropdownMenuItem(
                    value: 'wallet',
                    child: Text('eSewa / Khalti / QR'),
                  ),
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
              child: const Text('Record Receipt'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    final paisa = NprFormatter.parsePaisa(amountCtrl.text);
    if (paisa == null || paisa <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a valid positive amount.')),
        );
      }
      return;
    }

    try {
      await ref.read(invoiceAndPaymentRepositoryProvider).recordPayment(
            RecordBusinessPaymentInput(
              workspaceId: widget.workspaceId,
              customerId: customer.id,
              accountId: selectedAcctId,
              paymentDirection: 'inbound',
              paymentMethod: method,
              paymentCategory: 'customer_receipt',
              amountPaisa: paisa,
              paidAt: DateTime.now(),
              notes: notesCtrl.text.trim().isEmpty
                  ? 'Customer Udhaar receipt'
                  : notesCtrl.text.trim(),
            ),
          );
      if (mounted) {
        refreshBusinessModule(ref);
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Payment recorded & ledger updated.')),
        );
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
    return FutureBuilder<CustomerLedgerSummary>(
      future: ref.read(customerRepositoryProvider).getCustomerLedger(
            workspaceId: widget.workspaceId,
            customerId: widget.customerId,
          ),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snap.hasError || !snap.hasData) {
          return Scaffold(
            appBar: AppBar(title: const Text('Customer Ledger')),
            body: Center(child: Text('Error: ${snap.error}')),
          );
        }

        final ledger = snap.data!;
        final c = ledger.customer;

        return Scaffold(
          appBar: AppBar(
            title: Text(c.name),
            actions: [
              IconButton(
                tooltip: 'Edit',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final ok = await showModalBottomSheet<bool>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: AppColors.surfaceWhite,
                    shape: const RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.vertical(top: Radius.circular(24)),
                    ),
                    builder: (_) => _CustomerFormSheet(
                      workspaceId: widget.workspaceId,
                      existing: c,
                    ),
                  );
                  if (ok == true && mounted) {
                    refreshBusinessModule(ref);
                    setState(() {});
                  }
                },
              ),
              IconButton(
                tooltip: c.isArchived ? 'Restore' : 'Archive',
                icon: Icon(
                  c.isArchived
                      ? Icons.unarchive_outlined
                      : Icons.archive_outlined,
                ),
                onPressed: () async {
                  await ref.read(customerRepositoryProvider).setArchived(
                        workspaceId: widget.workspaceId,
                        customerId: c.id,
                        archived: !c.isArchived,
                      );
                  if (mounted) {
                    refreshBusinessModule(ref);
                    setState(() {});
                  }
                },
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [
                      AppColors.forestGreen,
                      AppColors.forestGreenDark,
                    ],
                  ),
                  borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Remaining Udhaar Due',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.mintText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      NprFormatter.format(ledger.outstandingBalancePaisa),
                      style: AppTypography.displayLarge.copyWith(
                        color: AppColors.surfaceWhite,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _MiniStat(
                          label: 'Total Purchases',
                          value: NprFormatter.format(ledger.totalSalesPaisa),
                        ),
                        _MiniStat(
                          label: 'Received',
                          value: NprFormatter.format(
                            ledger.totalPaymentsReceivedPaisa,
                          ),
                        ),
                        _MiniStat(
                          label: 'Returns',
                          value: NprFormatter.format(ledger.totalReturnsPaisa),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFE6B85C),
                          foregroundColor: const Color(0xFF202923),
                        ),
                        onPressed: () => _recordReceipt(c),
                        icon: const Icon(Icons.payments_outlined),
                        label: const Text('Record Payment Received'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if ((c.phone ?? '').isNotEmpty ||
                  (c.address ?? '').isNotEmpty ||
                  (c.email ?? '').isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceWhite,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    border: Border.all(color: AppColors.borderLight),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if ((c.phone ?? '').isNotEmpty)
                        Text('Phone: ${c.phone}', style: AppTypography.bodySmall),
                      if ((c.address ?? '').isNotEmpty)
                        Text(
                          'Address: ${c.address}',
                          style: AppTypography.bodySmall,
                        ),
                      if ((c.email ?? '').isNotEmpty)
                        Text('Email: ${c.email}', style: AppTypography.bodySmall),
                      if (c.creditLimitPaisa != null)
                        Text(
                          'Credit Limit: ${NprFormatter.format(c.creditLimitPaisa!)}',
                          style: AppTypography.bodySmall,
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 18),
              Text('Customer Ledger History', style: AppTypography.titleMedium),
              const SizedBox(height: 10),
              if (ledger.entries.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text('No ledger transactions recorded yet.'),
                  ),
                )
              else
                ...ledger.entries.map(
                  (e) => Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceWhite,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                      border: Border.all(color: AppColors.borderLight),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(e.title, style: AppTypography.titleSmall),
                              const SizedBox(height: 2),
                              Text(
                                '${_dateFmt.format(e.date.toLocal())} • ${e.entryType.toUpperCase()}',
                                style: AppTypography.labelSmall,
                              ),
                              if ((e.notes ?? '').isNotEmpty)
                                Text(e.notes!, style: AppTypography.bodySmall),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            if (e.debitPaisa > 0)
                              Text(
                                '+ ${NprFormatter.format(e.debitPaisa)}',
                                style: AppTypography.amountMedium.copyWith(
                                  color: AppColors.expenseRed,
                                ),
                              )
                            else
                              Text(
                                '- ${NprFormatter.format(e.creditPaisa)}',
                                style: AppTypography.amountMedium.copyWith(
                                  color: AppColors.incomeGreen,
                                ),
                              ),
                            Text(
                              'Bal: ${NprFormatter.format(e.runningBalancePaisa)}',
                              style: AppTypography.labelSmall,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.labelSmall.copyWith(color: AppColors.mintText),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: AppTypography.titleSmall.copyWith(
            color: AppColors.surfaceWhite,
          ),
        ),
      ],
    );
  }
}
