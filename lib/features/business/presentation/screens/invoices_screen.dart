import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../../personal_finance/domain/finance_models.dart';
import '../../domain/business_models.dart';
import '../../services/invoice_pdf_service.dart';

class InvoicesScreen extends ConsumerStatefulWidget {
  const InvoicesScreen({
    super.key,
    this.initialType = InvoiceType.sale,
  });

  final InvoiceType initialType;

  @override
  ConsumerState<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends ConsumerState<InvoicesScreen> {
  static final _dateFmt = DateFormat('MMM d, yyyy');
  final _searchCtrl = TextEditingController();
  late InvoiceType _selectedType;
  InvoiceStatus? _statusFilter;

  @override
  void initState() {
    super.initState();
    _selectedType = widget.initialType;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wsAsync = ref.watch(activeBusinessWorkspaceProvider);
    ref.watch(businessRefreshTickProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _selectedType == InvoiceType.purchase
              ? 'Purchases & Bills'
              : 'Sales & Invoices',
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.forestGreen,
        foregroundColor: AppColors.surfaceWhite,
        onPressed: () async {
          final created = await Navigator.of(context).push<bool>(
            MaterialPageRoute<bool>(
              builder: (_) => CreateInvoiceScreen(initialType: _selectedType),
            ),
          );
          if (created == true && mounted) {
            refreshBusinessModule(ref);
            setState(() {});
          }
        },
        icon: const Icon(Icons.add_rounded),
        label: Text(
          _selectedType == InvoiceType.purchase
              ? 'New Purchase'
              : 'New Invoice',
        ),
      ),
      body: wsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (ws) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: Column(
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SegmentedButton<InvoiceType>(
                      segments: const [
                        ButtonSegment(
                          value: InvoiceType.sale,
                          label: Text('Sales'),
                        ),
                        ButtonSegment(
                          value: InvoiceType.purchase,
                          label: Text('Purchases'),
                        ),
                        ButtonSegment(
                          value: InvoiceType.salesReturn,
                          label: Text('Sale Ret.'),
                        ),
                        ButtonSegment(
                          value: InvoiceType.purchaseReturn,
                          label: Text('Purch Ret.'),
                        ),
                      ],
                      selected: {_selectedType},
                      onSelectionChanged: (v) =>
                          setState(() => _selectedType = v.first),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _searchCtrl,
                    decoration: InputDecoration(
                      hintText: 'Search invoice #, party, or notes...',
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
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ChoiceChip(
                          label: const Text('All'),
                          selected: _statusFilter == null,
                          onSelected: (_) =>
                              setState(() => _statusFilter = null),
                        ),
                        const SizedBox(width: 6),
                        for (final st in const [
                          InvoiceStatus.unpaid,
                          InvoiceStatus.partiallyPaid,
                          InvoiceStatus.paid,
                          InvoiceStatus.draft,
                        ]) ...[
                          ChoiceChip(
                            label: Text(st.label),
                            selected: _statusFilter == st,
                            onSelected: (_) =>
                                setState(() => _statusFilter = st),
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
              child: FutureBuilder<List<InvoiceModel>>(
                future: ref.read(invoiceAndPaymentRepositoryProvider).listInvoices(
                      workspaceId: ws.id,
                      type: _selectedType,
                      status: _statusFilter,
                      searchQuery: _searchCtrl.text,
                    ),
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snap.hasError) {
                    return Center(child: Text('Error: ${snap.error}'));
                  }
                  final list = snap.data ?? const [];
                  if (list.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.receipt_long_outlined,
                              size: 52,
                              color: AppColors.textMuted,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No ${_selectedType.label.toLowerCase()} records',
                              style: AppTypography.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Tap the button below to record cash or credit transactions with automatic ledger & stock updates.',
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
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final inv = list[index];
                      final party = inv.customerName ??
                          inv.supplierName ??
                          'Walk-in Cash Party';
                      final statusColor = _statusColor(inv);
                      return InkWell(
                        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => InvoiceDetailScreen(
                                workspaceId: ws.id,
                                invoiceId: inv.id,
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
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          inv.invoiceNumber,
                                          style: AppTypography.titleSmall,
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: statusColor.withValues(
                                              alpha: 0.12,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(20),
                                          ),
                                          child: Text(
                                            inv.isOverdue
                                                ? 'Overdue'
                                                : inv.status.label,
                                            style: AppTypography.labelSmall
                                                .copyWith(color: statusColor),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '$party • ${_dateFmt.format(inv.issuedAt.toLocal())}',
                                      style: AppTypography.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    NprFormatter.format(inv.totalAmountPaisa),
                                    style: AppTypography.amountMedium,
                                  ),
                                  if (inv.outstandingAmountPaisa > 0)
                                    Text(
                                      'Due: ${NprFormatter.format(inv.outstandingAmountPaisa)}',
                                      style: AppTypography.labelSmall.copyWith(
                                        color: AppColors.expenseRed,
                                      ),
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

  Color _statusColor(InvoiceModel inv) {
    if (inv.isOverdue) return AppColors.expenseRed;
    return switch (inv.status) {
      InvoiceStatus.paid => AppColors.incomeGreen,
      InvoiceStatus.partiallyPaid => AppColors.warningAmber,
      InvoiceStatus.unpaid || InvoiceStatus.overdue => AppColors.expenseRed,
      InvoiceStatus.draft => AppColors.textSecondary,
      InvoiceStatus.cancelled || InvoiceStatus.reversed => AppColors.textMuted,
    };
  }
}

class _DraftLineItem {
  _DraftLineItem({
    this.productId,
    required this.name,
    required this.quantity,
    required this.unitPricePaisa,
    this.isTaxable = true,
  });

  final String? productId;
  final String name;
  final int quantity;
  final int unitPricePaisa;
  final bool isTaxable;
}

class CreateInvoiceScreen extends ConsumerStatefulWidget {
  const CreateInvoiceScreen({
    super.key,
    this.initialType = InvoiceType.sale,
    this.returnFromInvoice,
  });

  final InvoiceType initialType;
  final InvoiceModel? returnFromInvoice;

  @override
  ConsumerState<CreateInvoiceScreen> createState() =>
      _CreateInvoiceScreenState();
}

class _CreateInvoiceScreenState extends ConsumerState<CreateInvoiceScreen> {
  static final _dateFmt = DateFormat('MMM d, yyyy');
  late InvoiceType _invoiceType;
  String? _customerId;
  String? _supplierId;
  String? _paymentAccountId;
  String _paymentMethod = 'cash';
  String _paymentMode = 'full'; // full | partial | credit
  DateTime _issuedAt = DateTime.now();
  DateTime? _dueAt;
  bool _saveAsDraft = false;
  bool _restockReturned = true;
  bool _isTaxInclusive = false;
  int _taxRateBps = 0;

  final _discountCtrl = TextEditingController(text: '0');
  final _paidCtrl = TextEditingController(text: '0');
  final _notesCtrl = TextEditingController();
  final _termsCtrl = TextEditingController(text: 'Due on receipt');

  List<CustomerModel> _customers = const [];
  List<SupplierModel> _suppliers = const [];
  List<ProductModel> _products = const [];
  List<AccountEntity> _accounts = const [];
  final List<_DraftLineItem> _lines = [];
  bool _loading = true;
  bool _saving = false;
  late String _workspaceId;

  bool get _isCustomerSide =>
      _invoiceType == InvoiceType.sale ||
      _invoiceType == InvoiceType.salesReturn;

  @override
  void initState() {
    super.initState();
    _invoiceType = widget.initialType;
    _initData();
  }

  @override
  void dispose() {
    _discountCtrl.dispose();
    _paidCtrl.dispose();
    _notesCtrl.dispose();
    _termsCtrl.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    final ws = await ref.read(activeBusinessWorkspaceProvider.future);
    _workspaceId = ws.id;
    final settings = await ref.read(businessSettingsRepositoryProvider).getSettings(
          ws.id,
        );
    final customers = await ref.read(customerRepositoryProvider).listCustomers(
          ws.id,
        );
    final suppliers = await ref.read(supplierRepositoryProvider).listSuppliers(
          ws.id,
        );
    final products = await ref.read(inventoryRepositoryProvider).listProducts(
          ws.id,
        );
    final accounts = await ref
        .read(businessSettingsRepositoryProvider)
        .listBusinessPaymentAccounts(ws.id);

    final src = widget.returnFromInvoice;
    if (src != null) {
      _customerId = src.customerId;
      _supplierId = src.supplierId;
      _taxRateBps = src.taxRateBasisPoints;
      _isTaxInclusive = src.isTaxInclusive;
      for (final item in src.items) {
        _lines.add(
          _DraftLineItem(
            productId: item.productId,
            name: item.itemName,
            quantity: item.quantity,
            unitPricePaisa: item.unitPricePaisa,
            isTaxable: item.isTaxable,
          ),
        );
      }
      _paymentMode = src.outstandingAmountPaisa > 0 ? 'credit' : 'full';
    } else {
      _taxRateBps = settings.defaultTaxRateBps;
      _isTaxInclusive = settings.isTaxInclusive;
    }

    if (mounted) {
      setState(() {
        _customers = customers;
        _suppliers = suppliers;
        _products = products;
        _accounts = accounts;
        _paymentAccountId = accounts.isNotEmpty ? accounts.first.id : null;
        _loading = false;
      });
    }
  }

  int get _subtotalPaisa =>
      _lines.fold(0, (s, l) => s + (l.quantity * l.unitPricePaisa));

  int get _discountPaisa =>
      NprFormatter.parsePaisa(_discountCtrl.text.isEmpty ? '0' : _discountCtrl.text) ??
      0;

  int get _taxAmountPaisa {
    if (_taxRateBps <= 0 || _subtotalPaisa <= 0) return 0;
    final taxableSum = _lines
        .where((l) => l.isTaxable)
        .fold(0, (s, l) => s + (l.quantity * l.unitPricePaisa));
    if (taxableSum <= 0) return 0;
    final disc = _discountPaisa.clamp(0, _subtotalPaisa);
    final taxableBase = taxableSum -
        ((disc * taxableSum + (_subtotalPaisa ~/ 2)) ~/ _subtotalPaisa);
    if (_isTaxInclusive) {
      return (taxableBase * _taxRateBps + ((10000 + _taxRateBps) ~/ 2)) ~/
          (10000 + _taxRateBps);
    }
    return (taxableBase * _taxRateBps + 5000) ~/ 10000;
  }

  int get _grandTotalPaisa {
    final disc = _discountPaisa.clamp(0, _subtotalPaisa);
    final base = _subtotalPaisa - disc;
    return _isTaxInclusive ? base : base + _taxAmountPaisa;
  }

  Future<void> _addLineDialog() async {
    ProductModel? pickedProduct;
    final nameCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    final priceCtrl = TextEditingController();
    var isTaxable = true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Add Line Item'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_products.isNotEmpty)
                  DropdownButtonFormField<ProductModel?>(
                    initialValue: pickedProduct,
                    decoration: const InputDecoration(
                      labelText: 'Select Product (Optional)',
                    ),
                    items: [
                      const DropdownMenuItem<ProductModel?>(
                        value: null,
                        child: Text('Custom / Service Item'),
                      ),
                      ..._products.map(
                        (p) => DropdownMenuItem<ProductModel?>(
                          value: p,
                          child: Text(
                            '${p.name} (Stock: ${p.quantityOnHand})',
                          ),
                        ),
                      ),
                    ],
                    onChanged: (p) {
                      setDlg(() {
                        pickedProduct = p;
                        if (p != null) {
                          nameCtrl.text = p.name;
                          final unitP = _invoiceType == InvoiceType.purchase ||
                                  _invoiceType == InvoiceType.purchaseReturn
                              ? p.costPricePaisa
                              : p.sellingPricePaisa;
                          priceCtrl.text = (unitP / 100).toStringAsFixed(
                            unitP % 100 == 0 ? 0 : 2,
                          );
                          isTaxable = p.isTaxable;
                        }
                      });
                    },
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Item Name *'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: qtyCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Qty *'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: priceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration:
                            const InputDecoration(labelText: 'Rate (NPR) *'),
                      ),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Taxable item'),
                  value: isTaxable,
                  onChanged: (v) => setDlg(() => isTaxable = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
    final price = NprFormatter.parsePaisa(priceCtrl.text) ?? -1;
    if (nameCtrl.text.trim().isEmpty || qty <= 0 || price < 0) return;

    setState(() {
      _lines.add(
        _DraftLineItem(
          productId: pickedProduct?.id,
          name: nameCtrl.text.trim(),
          quantity: qty,
          unitPricePaisa: price,
          isTaxable: isTaxable,
        ),
      );
    });
  }

  Future<void> _submit() async {
    if (_lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one line item.')),
      );
      return;
    }

    var paidPaisa = 0;
    if (!_saveAsDraft) {
      if (_paymentMode == 'full') {
        paidPaisa = _grandTotalPaisa;
      } else if (_paymentMode == 'partial') {
        paidPaisa = NprFormatter.parsePaisa(_paidCtrl.text) ?? 0;
      }
    }

    setState(() => _saving = true);
    try {
      await ref.read(invoiceAndPaymentRepositoryProvider).createAndPostInvoice(
            CreateInvoiceInput(
              workspaceId: _workspaceId,
              invoiceType: _invoiceType,
              customerId: _isCustomerSide ? _customerId : null,
              supplierId: !_isCustomerSide ? _supplierId : null,
              items: _lines
                  .map(
                    (l) => InvoiceLineInput(
                      productId: l.productId,
                      itemName: l.name,
                      quantity: l.quantity,
                      unitPricePaisa: l.unitPricePaisa,
                      isTaxable: l.isTaxable,
                    ),
                  )
                  .toList(),
              invoiceDiscountPaisa: _discountPaisa,
              taxRateBasisPoints: _taxRateBps,
              isTaxInclusive: _isTaxInclusive,
              amountPaidPaisa: paidPaisa,
              paymentAccountId: _paymentAccountId,
              paymentMethod: _paymentMethod,
              issuedAt: _issuedAt,
              dueAt: _dueAt,
              notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text,
              paymentTerms:
                  _termsCtrl.text.trim().isEmpty ? null : _termsCtrl.text,
              parentInvoiceId: widget.returnFromInvoice?.id,
              saveAsDraft: _saveAsDraft,
              restockReturnedItems: _restockReturned,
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
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(title: Text('New ${_invoiceType.label}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
        children: [
          if (widget.returnFromInvoice == null)
            SegmentedButton<InvoiceType>(
              segments: const [
                ButtonSegment(value: InvoiceType.sale, label: Text('Sale')),
                ButtonSegment(
                  value: InvoiceType.purchase,
                  label: Text('Purchase'),
                ),
                ButtonSegment(
                  value: InvoiceType.salesReturn,
                  label: Text('S. Return'),
                ),
                ButtonSegment(
                  value: InvoiceType.purchaseReturn,
                  label: Text('P. Return'),
                ),
              ],
              selected: {_invoiceType},
              onSelectionChanged: (v) => setState(() => _invoiceType = v.first),
            ),
          const SizedBox(height: 14),
          if (_isCustomerSide)
            DropdownButtonFormField<String?>(
              initialValue: _customerId,
              decoration: const InputDecoration(
                labelText: 'Customer (Required for Credit)',
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Walk-in Cash Customer'),
                ),
                ..._customers.map(
                  (c) => DropdownMenuItem<String?>(
                    value: c.id,
                    child: Text(c.name),
                  ),
                ),
              ],
              onChanged: (v) => setState(() => _customerId = v),
            )
          else
            DropdownButtonFormField<String?>(
              initialValue: _supplierId,
              decoration: const InputDecoration(
                labelText: 'Supplier (Required for Credit)',
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Cash Supplier'),
                ),
                ..._suppliers.map(
                  (s) => DropdownMenuItem<String?>(
                    value: s.id,
                    child: Text(s.name),
                  ),
                ),
              ],
              onChanged: (v) => setState(() => _supplierId = v),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: _issuedAt,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035),
                    );
                    if (d != null) setState(() => _issuedAt = d);
                  },
                  icon: const Icon(Icons.calendar_today_rounded, size: 16),
                  label: Text('Date: ${_dateFmt.format(_issuedAt)}'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: _dueAt ?? _issuedAt.add(const Duration(days: 15)),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035),
                    );
                    setState(() => _dueAt = d);
                  },
                  icon: const Icon(Icons.event_available_rounded, size: 16),
                  label: Text(
                    _dueAt == null
                        ? 'Due: Optional'
                        : 'Due: ${_dateFmt.format(_dueAt!)}',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Items', style: AppTypography.titleMedium),
              FilledButton.tonalIcon(
                onPressed: _addLineDialog,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Item'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_lines.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surfaceWhite,
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                border: Border.all(color: AppColors.borderLight),
              ),
              child: const Center(
                child: Text('No items added yet. Tap "Add Item" above.'),
              ),
            )
          else
            ..._lines.asMap().entries.map((entry) {
              final idx = entry.key;
              final item = entry.value;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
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
                          Text(item.name, style: AppTypography.titleSmall),
                          Text(
                            '${item.quantity} x ${NprFormatter.format(item.unitPricePaisa)}',
                            style: AppTypography.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Text(
                      NprFormatter.format(item.quantity * item.unitPricePaisa),
                      style: AppTypography.amountMedium,
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline,
                        color: AppColors.expenseRed,
                      ),
                      onPressed: () => setState(() => _lines.removeAt(idx)),
                    ),
                  ],
                ),
              );
            }),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _discountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Discount (NPR)'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: _taxRateBps,
                  decoration: const InputDecoration(labelText: 'Tax Rate'),
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('No Tax (0%)')),
                    DropdownMenuItem(value: 1300, child: Text('VAT 13%')),
                    DropdownMenuItem(value: 500, child: Text('Tax 5%')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _taxRateBps = v);
                  },
                ),
              ),
            ],
          ),
          if (_taxRateBps > 0)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Tax-inclusive pricing'),
              value: _isTaxInclusive,
              onChanged: (v) => setState(() => _isTaxInclusive = v),
            ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.mintTint,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              border: Border.all(color: AppColors.mintBorder),
            ),
            child: Column(
              children: [
                _TotalLine('Subtotal', _subtotalPaisa),
                if (_discountPaisa > 0)
                  _TotalLine('Discount', -_discountPaisa),
                if (_taxAmountPaisa > 0)
                  _TotalLine(
                    'Tax (${(_taxRateBps / 100).toStringAsFixed(0)}%)',
                    _taxAmountPaisa,
                  ),
                const Divider(),
                _TotalLine('Grand Total', _grandTotalPaisa, isBold: true),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (_invoiceType == InvoiceType.salesReturn)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Restock returned goods to inventory'),
              value: _restockReturned,
              onChanged: (v) => setState(() => _restockReturned = v),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Save as Draft (do not post to ledger yet)'),
            value: _saveAsDraft,
            onChanged: (v) => setState(() => _saveAsDraft = v),
          ),
          if (!_saveAsDraft) ...[
            const SizedBox(height: 8),
            Text('Payment Mode', style: AppTypography.titleSmall),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'full', label: Text('Full Cash/Bank')),
                ButtonSegment(value: 'partial', label: Text('Partial')),
                ButtonSegment(value: 'credit', label: Text('Full Credit')),
              ],
              selected: {_paymentMode},
              onSelectionChanged: (v) =>
                  setState(() => _paymentMode = v.first),
            ),
            if (_paymentMode == 'partial') ...[
              const SizedBox(height: 10),
              TextField(
                controller: _paidCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Amount Received / Paid Now (NPR)',
                ),
              ),
            ],
            if (_paymentMode != 'credit' && _accounts.isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _paymentAccountId,
                      decoration: const InputDecoration(labelText: 'Account'),
                      items: _accounts
                          .map(
                            (a) => DropdownMenuItem(
                              value: a.id,
                              child: Text(a.name),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => _paymentAccountId = v),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _paymentMethod,
                      decoration: const InputDecoration(labelText: 'Method'),
                      items: const [
                        DropdownMenuItem(value: 'cash', child: Text('Cash')),
                        DropdownMenuItem(value: 'bank', child: Text('Bank')),
                        DropdownMenuItem(value: 'wallet', child: Text('Wallet')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _paymentMethod = v);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ],
          const SizedBox(height: 10),
          TextField(
            controller: _termsCtrl,
            decoration: const InputDecoration(labelText: 'Payment Terms'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _notesCtrl,
            decoration: const InputDecoration(labelText: 'Notes'),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _saving ? null : _submit,
            child: Text(
              _saving
                  ? 'Saving...'
                  : (_saveAsDraft
                      ? 'Save Draft Invoice'
                      : 'Confirm & Post ${_invoiceType.label}'),
            ),
          ),
        ],
      ),
    );
  }
}

class _TotalLine extends StatelessWidget {
  const _TotalLine(this.label, this.paisa, {this.isBold = false});
  final String label;
  final int paisa;
  final bool isBold;

  @override
  Widget build(BuildContext context) {
    final style = isBold ? AppTypography.titleMedium : AppTypography.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text(NprFormatter.format(paisa), style: style),
        ],
      ),
    );
  }
}

class InvoiceDetailScreen extends ConsumerStatefulWidget {
  const InvoiceDetailScreen({
    super.key,
    required this.workspaceId,
    required this.invoiceId,
  });

  final String workspaceId;
  final String invoiceId;

  @override
  ConsumerState<InvoiceDetailScreen> createState() =>
      _InvoiceDetailScreenState();
}

class _InvoiceDetailScreenState extends ConsumerState<InvoiceDetailScreen> {
  static final _dateFmt = DateFormat('MMM d, yyyy');

  Future<void> _recordPayment(InvoiceModel inv) async {
    final accounts = await ref
        .read(businessSettingsRepositoryProvider)
        .listBusinessPaymentAccounts(widget.workspaceId);
    if (!mounted) return;

    final amountCtrl = TextEditingController(
      text: (inv.outstandingAmountPaisa / 100).toStringAsFixed(
        inv.outstandingAmountPaisa % 100 == 0 ? 0 : 2,
      ),
    );
    var selectedAcctId = accounts.first.id;
    var method = 'cash';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Settle ${inv.invoiceNumber}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Amount (NPR)',
                  helperText:
                      'Due: ${NprFormatter.format(inv.outstandingAmountPaisa)}',
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: selectedAcctId,
                decoration: const InputDecoration(labelText: 'Account'),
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
                  DropdownMenuItem(value: 'bank', child: Text('Bank')),
                  DropdownMenuItem(value: 'wallet', child: Text('Wallet')),
                ],
                onChanged: (v) {
                  if (v != null) setDlg(() => method = v);
                },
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
              child: const Text('Confirm'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final paisa = NprFormatter.parsePaisa(amountCtrl.text);
    if (paisa == null || paisa <= 0) return;

    final isInbound = inv.invoiceType == InvoiceType.sale;
    try {
      await ref.read(invoiceAndPaymentRepositoryProvider).recordPayment(
            RecordBusinessPaymentInput(
              workspaceId: widget.workspaceId,
              invoiceId: inv.id,
              customerId: inv.customerId,
              supplierId: inv.supplierId,
              accountId: selectedAcctId,
              paymentDirection: isInbound ? 'inbound' : 'outbound',
              paymentMethod: method,
              paymentCategory:
                  isInbound ? 'customer_receipt' : 'supplier_payment',
              amountPaisa: paisa,
              paidAt: DateTime.now(),
              notes: 'Payment against ${inv.invoiceNumber}',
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
    return FutureBuilder<(InvoiceModel?, BusinessSettingsModel)>(
      future: () async {
        final inv = await ref
            .read(invoiceAndPaymentRepositoryProvider)
            .getInvoice(widget.workspaceId, widget.invoiceId);
        final settings = await ref
            .read(businessSettingsRepositoryProvider)
            .getSettings(widget.workspaceId);
        return (inv, settings);
      }(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final inv = snap.data?.$1;
        final settings = snap.data?.$2;
        if (inv == null || settings == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Invoice')),
            body: const Center(child: Text('Invoice not found.')),
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: Text(inv.invoiceNumber),
            actions: [
              IconButton(
                tooltip: 'Print / Preview PDF',
                icon: const Icon(Icons.print_outlined),
                onPressed: () => InvoicePdfService.printInvoice(
                  invoice: inv,
                  settings: settings,
                ),
              ),
              IconButton(
                tooltip: 'Share PDF',
                icon: const Icon(Icons.share_outlined),
                onPressed: () => InvoicePdfService.shareInvoice(
                  invoice: inv,
                  settings: settings,
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              // Nepali Business Invoice Preview Card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.surfaceWhite,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                  border: Border.all(color: AppColors.borderLight),
                  boxShadow: AppSpacing.cardShadow,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                settings.businessName,
                                style: AppTypography.headlineMedium,
                              ),
                              if ((settings.businessAddress ?? '').isNotEmpty)
                                Text(
                                  settings.businessAddress!,
                                  style: AppTypography.bodySmall,
                                ),
                              if ((settings.panNumber ?? '').isNotEmpty)
                                Text(
                                  'PAN: ${settings.panNumber}',
                                  style: AppTypography.labelSmall,
                                ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              inv.invoiceType.label.toUpperCase(),
                              style: AppTypography.labelSmall.copyWith(
                                color: AppColors.forestGreen,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(inv.invoiceNumber, style: AppTypography.titleMedium),
                            Text(
                              inv.status.label,
                              style: AppTypography.labelSmall,
                            ),
                          ],
                        ),
                      ],
                    ),
                    const Divider(height: 24),
                    Text(
                      'Party: ${inv.customerName ?? inv.supplierName ?? 'Walk-in Cash Party'}',
                      style: AppTypography.titleSmall,
                    ),
                    Text(
                      'Issued: ${_dateFmt.format(inv.issuedAt.toLocal())}'
                      '${inv.dueAt != null ? ' • Due: ${_dateFmt.format(inv.dueAt!.toLocal())}' : ''}',
                      style: AppTypography.bodySmall,
                    ),
                    const Divider(height: 24),
                    ...inv.items.map(
                      (item) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.itemName,
                                    style: AppTypography.titleSmall,
                                  ),
                                  Text(
                                    '${item.quantity} x ${NprFormatter.format(item.unitPricePaisa)}',
                                    style: AppTypography.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              NprFormatter.format(item.lineTotalPaisa),
                              style: AppTypography.amountMedium,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Divider(height: 24),
                    _TotalLine('Subtotal', inv.subtotalPaisa),
                    if (inv.discountPaisa > 0)
                      _TotalLine('Discount', -inv.discountPaisa),
                    if (inv.taxAmountPaisa > 0)
                      _TotalLine('Tax', inv.taxAmountPaisa),
                    _TotalLine('Grand Total', inv.totalAmountPaisa, isBold: true),
                    _TotalLine('Paid', inv.paidAmountPaisa),
                    _TotalLine(
                      'Remaining Due',
                      inv.outstandingAmountPaisa,
                      isBold: true,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (inv.status == InvoiceStatus.draft) ...[
                FilledButton(
                  onPressed: () async {
                    await ref
                        .read(invoiceAndPaymentRepositoryProvider)
                        .confirmDraftInvoice(
                          workspaceId: widget.workspaceId,
                          invoiceId: inv.id,
                          amountPaidPaisa: 0,
                        );
                    if (mounted) {
                      refreshBusinessModule(ref);
                      setState(() {});
                    }
                  },
                  child: const Text('Confirm & Post as Unpaid'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () async {
                    await ref
                        .read(invoiceAndPaymentRepositoryProvider)
                        .cancelDraftInvoice(
                          workspaceId: widget.workspaceId,
                          invoiceId: inv.id,
                        );
                    if (mounted) {
                      refreshBusinessModule(ref);
                      setState(() {});
                    }
                  },
                  child: const Text('Cancel Draft'),
                ),
              ],
              if (inv.outstandingAmountPaisa > 0 &&
                  inv.status != InvoiceStatus.draft) ...[
                FilledButton.icon(
                  onPressed: () => _recordPayment(inv),
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('Record Payment / Settlement'),
                ),
                const SizedBox(height: 8),
              ],
              if ((inv.invoiceType == InvoiceType.sale ||
                      inv.invoiceType == InvoiceType.purchase) &&
                  inv.status != InvoiceStatus.draft &&
                  inv.status != InvoiceStatus.cancelled)
                OutlinedButton.icon(
                  onPressed: () async {
                    final created = await Navigator.of(context).push<bool>(
                      MaterialPageRoute<bool>(
                        builder: (_) => CreateInvoiceScreen(
                          initialType: inv.invoiceType == InvoiceType.sale
                              ? InvoiceType.salesReturn
                              : InvoiceType.purchaseReturn,
                          returnFromInvoice: inv,
                        ),
                      ),
                    );
                    if (created == true && mounted) {
                      refreshBusinessModule(ref);
                      setState(() {});
                    }
                  },
                  icon: const Icon(Icons.assignment_return_outlined),
                  label: Text(
                    inv.invoiceType == InvoiceType.sale
                        ? 'Create Sales Return'
                        : 'Create Purchase Return',
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
