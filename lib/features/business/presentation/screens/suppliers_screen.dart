import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../domain/business_models.dart';

class SuppliersScreen extends ConsumerStatefulWidget {
  const SuppliersScreen({super.key});

  @override
  ConsumerState<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends ConsumerState<SuppliersScreen> {
  final _searchCtrl = TextEditingController();
  bool _showArchived = false;
  bool _onlyPayable = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openForm({SupplierModel? existing}) async {
    final ws = await ref.read(activeBusinessWorkspaceProvider.future);
    if (!mounted) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _SupplierFormSheet(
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
        title: const Text('Suppliers'),
        actions: [
          IconButton(
            tooltip: _showArchived ? 'Hide archived' : 'Show archived',
            icon: Icon(
              _showArchived ? Icons.archive_rounded : Icons.archive_outlined,
            ),
            onPressed: () => setState(() => _showArchived = !_showArchived),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.forestGreen,
        foregroundColor: AppColors.surfaceWhite,
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add_business_rounded),
        label: const Text('Add Supplier'),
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
                      hintText: 'Search supplier by name or phone...',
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
                        label: const Text('Payable Dues Only'),
                        selected: _onlyPayable,
                        selectedColor: AppColors.warningBg,
                        onSelected: (v) => setState(() => _onlyPayable = v),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<SupplierModel>>(
                future: ref.read(supplierRepositoryProvider).listSuppliers(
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
                  if (_onlyPayable) {
                    items = items
                        .where((s) => s.payableBalancePaisa > 0)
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
                              Icons.local_shipping_outlined,
                              size: 52,
                              color: AppColors.textMuted,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No suppliers yet',
                              style: AppTypography.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Add wholesale vendors and suppliers to record credit purchases, returns, and supplier payments.',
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
                      final s = items[index];
                      return InkWell(
                        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => SupplierProfileScreen(
                                workspaceId: ws.id,
                                supplierId: s.id,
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
                                backgroundColor: AppColors.warningBg,
                                child: Text(
                                  s.name.isNotEmpty
                                      ? s.name[0].toUpperCase()
                                      : 'S',
                                  style: const TextStyle(
                                    color: AppColors.warningAmber,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(s.name, style: AppTypography.titleSmall),
                                    const SizedBox(height: 3),
                                    Text(
                                      [
                                        if ((s.phone ?? '').isNotEmpty)
                                          s.phone!,
                                        if ((s.address ?? '').isNotEmpty)
                                          s.address!,
                                      ].join(' • ').isEmpty
                                          ? 'Tap to view supplier ledger'
                                          : [
                                              if ((s.phone ?? '').isNotEmpty)
                                                s.phone!,
                                              if ((s.address ?? '').isNotEmpty)
                                                s.address!,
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
                                    NprFormatter.format(s.payableBalancePaisa),
                                    style: AppTypography.amountMedium.copyWith(
                                      color: s.payableBalancePaisa > 0
                                          ? AppColors.warningAmber
                                          : AppColors.incomeGreen,
                                    ),
                                  ),
                                  Text(
                                    s.payableBalancePaisa > 0
                                        ? 'To Pay'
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

class _SupplierFormSheet extends ConsumerStatefulWidget {
  const _SupplierFormSheet({required this.workspaceId, this.existing});
  final String workspaceId;
  final SupplierModel? existing;

  @override
  ConsumerState<_SupplierFormSheet> createState() => _SupplierFormSheetState();
}

class _SupplierFormSheetState extends ConsumerState<_SupplierFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _openingCtrl;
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
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _emailCtrl.dispose();
    _openingCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final opening = NprFormatter.parsePaisa(
          _openingCtrl.text.trim().isEmpty ? '0' : _openingCtrl.text,
        ) ??
        0;
    setState(() => _saving = true);
    try {
      await ref.read(supplierRepositoryProvider).saveSupplier(
            SaveSupplierInput(
              id: widget.existing?.id,
              workspaceId: widget.workspaceId,
              name: _nameCtrl.text,
              phone: _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text,
              address:
                  _addressCtrl.text.trim().isEmpty ? null : _addressCtrl.text,
              email: _emailCtrl.text.trim().isEmpty ? null : _emailCtrl.text,
              openingBalancePaisa: opening,
              notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text,
            ),
          );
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
              Text(
                widget.existing == null ? 'Add Supplier' : 'Edit Supplier',
                style: AppTypography.headlineMedium,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Supplier Name *'),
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
                decoration:
                    const InputDecoration(labelText: 'Email (Optional)'),
              ),
              if (widget.existing == null) ...[
                const SizedBox(height: 10),
                TextFormField(
                  controller: _openingCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Opening Payable (NPR)',
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextFormField(
                controller: _notesCtrl,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _submit,
                child: Text(_saving ? 'Saving...' : 'Save Supplier'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SupplierProfileScreen extends ConsumerStatefulWidget {
  const SupplierProfileScreen({
    super.key,
    required this.workspaceId,
    required this.supplierId,
  });

  final String workspaceId;
  final String supplierId;

  @override
  ConsumerState<SupplierProfileScreen> createState() =>
      _SupplierProfileScreenState();
}

class _SupplierProfileScreenState extends ConsumerState<SupplierProfileScreen> {
  static final _dateFmt = DateFormat('MMM d, yyyy');

  Future<void> _recordSupplierPayment(SupplierModel supplier) async {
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
          title: Text('Pay Supplier (${supplier.name})'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Amount Paid (NPR)',
                  helperText:
                      'Current Payable: ${NprFormatter.format(supplier.payableBalancePaisa)}',
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: selectedAcctId,
                decoration: const InputDecoration(labelText: 'Pay From'),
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
                    child: Text('eSewa / Khalti'),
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
              child: const Text('Record Payment'),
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
              workspaceId: widget.workspaceId,
              supplierId: supplier.id,
              accountId: selectedAcctId,
              paymentDirection: 'outbound',
              paymentMethod: method,
              paymentCategory: 'supplier_payment',
              amountPaisa: paisa,
              paidAt: DateTime.now(),
              notes: notesCtrl.text.trim().isEmpty
                  ? 'Supplier payment'
                  : notesCtrl.text.trim(),
            ),
          );
      if (mounted) {
        refreshBusinessModule(ref);
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Supplier payment recorded.')),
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
    return FutureBuilder<SupplierLedgerSummary>(
      future: ref.read(supplierRepositoryProvider).getSupplierLedger(
            workspaceId: widget.workspaceId,
            supplierId: widget.supplierId,
          ),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snap.hasError || !snap.hasData) {
          return Scaffold(
            appBar: AppBar(title: const Text('Supplier Ledger')),
            body: Center(child: Text('Error: ${snap.error}')),
          );
        }

        final ledger = snap.data!;
        final s = ledger.supplier;

        return Scaffold(
          appBar: AppBar(
            title: Text(s.name),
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
                    builder: (_) => _SupplierFormSheet(
                      workspaceId: widget.workspaceId,
                      existing: s,
                    ),
                  );
                  if (ok == true && mounted) {
                    refreshBusinessModule(ref);
                    setState(() {});
                  }
                },
              ),
              IconButton(
                tooltip: s.isArchived ? 'Restore' : 'Archive',
                icon: Icon(
                  s.isArchived
                      ? Icons.unarchive_outlined
                      : Icons.archive_outlined,
                ),
                onPressed: () async {
                  await ref.read(supplierRepositoryProvider).setArchived(
                        workspaceId: widget.workspaceId,
                        supplierId: s.id,
                        archived: !s.isArchived,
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
                      'Outstanding Supplier Payable',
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
                        _SupStat(
                          label: 'Total Purchases',
                          value: NprFormatter.format(ledger.totalPurchasesPaisa),
                        ),
                        _SupStat(
                          label: 'Paid',
                          value: NprFormatter.format(
                            ledger.totalPaymentsMadePaisa,
                          ),
                        ),
                        _SupStat(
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
                        onPressed: () => _recordSupplierPayment(s),
                        icon: const Icon(Icons.send_rounded),
                        label: const Text('Record Payment to Supplier'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Text('Supplier Ledger History', style: AppTypography.titleMedium),
              const SizedBox(height: 10),
              if (ledger.entries.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text('No purchase or payment entries recorded yet.'),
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
                                  color: AppColors.warningAmber,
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

class _SupStat extends StatelessWidget {
  const _SupStat({required this.label, required this.value});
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
