import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../domain/business_models.dart';

class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({super.key});

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen> {
  final _searchCtrl = TextEditingController();
  bool _lowStockOnly = false;
  bool _showArchived = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openProductForm({ProductModel? existing}) async {
    final ws = await ref.read(activeBusinessWorkspaceProvider.future);
    if (!mounted) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _ProductFormSheet(
        workspaceId: ws.id,
        existing: existing,
      ),
    );
    if (saved == true && mounted) {
      refreshBusinessModule(ref);
      setState(() {});
    }
  }

  Future<void> _adjustStockDialog(String workspaceId, ProductModel p) async {
    final deltaCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    final costCtrl = TextEditingController(
      text: (p.weightedAvgCostPaisa / 100).toStringAsFixed(0),
    );
    var isAdd = true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Adjust Stock: ${p.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Stock In (+)')),
                  ButtonSegment(value: false, label: Text('Stock Out (-)')),
                ],
                selected: {isAdd},
                onSelectionChanged: (v) => setDlg(() => isAdd = v.first),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: deltaCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Quantity (${p.unit})',
                  helperText: 'Current: ${p.quantityOnHand} ${p.unit}',
                ),
              ),
              if (isAdd) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: costCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Unit Cost (NPR)'),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Adjustment Reason *',
                ),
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
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final qty = int.tryParse(deltaCtrl.text.trim()) ?? 0;
    if (qty <= 0) return;

    try {
      await ref.read(inventoryRepositoryProvider).adjustStock(
            workspaceId: workspaceId,
            productId: p.id,
            quantityDelta: isAdd ? qty : -qty,
            reason: reasonCtrl.text,
            unitCostPaisa: isAdd ? NprFormatter.parsePaisa(costCtrl.text) : null,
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
      appBar: AppBar(
        title: const Text('Inventory & Stock'),
        actions: [
          IconButton(
            tooltip: 'Stock Movement History',
            icon: const Icon(Icons.history_rounded),
            onPressed: () {
              final wsId = wsAsync.valueOrNull?.id;
              if (wsId == null) return;
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => StockMovementHistoryScreen(workspaceId: wsId),
                ),
              );
            },
          ),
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
        onPressed: () => _openProductForm(),
        icon: const Icon(Icons.add_box_outlined),
        label: const Text('Add Product'),
      ),
      body: wsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (ws) => FutureBuilder<List<ProductModel>>(
          future: ref.read(inventoryRepositoryProvider).listProducts(
                ws.id,
                includeArchived: _showArchived,
                searchQuery: _searchCtrl.text,
              ),
          builder: (context, snap) {
            final allProducts = snap.data ?? const [];
            final totalValue = allProducts.fold<int>(
              0,
              (s, p) => s + p.inventoryValuationPaisa,
            );
            final lowCount = allProducts.where((p) => p.isLowStock).length;
            final outCount = allProducts.where((p) => p.isOutOfStock).length;

            final visible = _lowStockOnly
                ? allProducts
                    .where((p) => p.isLowStock || p.isOutOfStock)
                    .toList()
                : allProducts;

            return Column(
              children: [
                // Inventory Dashboard Summary Banner
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.mintTint,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                          border: Border.all(color: AppColors.mintBorder),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Inventory Valuation (WAC)',
                                  style: AppTypography.labelSmall,
                                ),
                                Text(
                                  NprFormatter.format(totalValue),
                                  style: AppTypography.titleMedium.copyWith(
                                    color: AppColors.forestGreen,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                _AlertPill(
                                  label: '$lowCount Low',
                                  color: AppColors.warningAmber,
                                ),
                                const SizedBox(width: 6),
                                _AlertPill(
                                  label: '$outCount Out',
                                  color: AppColors.expenseRed,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _searchCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Search product name, SKU, or barcode...',
                          prefixIcon: Icon(Icons.search_rounded),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          FilterChip(
                            label: const Text('Low / Out of Stock'),
                            selected: _lowStockOnly,
                            selectedColor: AppColors.warningBg,
                            onSelected: (v) =>
                                setState(() => _lowStockOnly = v),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: snap.connectionState == ConnectionState.waiting
                      ? const Center(child: CircularProgressIndicator())
                      : visible.isEmpty
                          ? const Center(
                              child: Text('No products found in inventory.'),
                            )
                          : ListView.separated(
                              padding:
                                  const EdgeInsets.fromLTRB(20, 6, 20, 100),
                              itemCount: visible.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (context, index) {
                                final p = visible[index];
                                final stockColor = p.isOutOfStock
                                    ? AppColors.expenseRed
                                    : (p.isLowStock
                                        ? AppColors.warningAmber
                                        : AppColors.incomeGreen);
                                return Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceWhite,
                                    borderRadius: BorderRadius.circular(
                                      AppSpacing.radiusMd,
                                    ),
                                    border:
                                        Border.all(color: AppColors.borderLight),
                                    boxShadow: AppSpacing.cardShadow,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              p.name,
                                              style: AppTypography.titleSmall,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              'Sell: ${NprFormatter.format(p.sellingPricePaisa)} • WAC: ${NprFormatter.format(p.weightedAvgCostPaisa)}',
                                              style: AppTypography.bodySmall,
                                            ),
                                            Text(
                                              'Stock: ${p.quantityOnHand} ${p.unit}'
                                              '${p.isOutOfStock ? ' (OUT OF STOCK)' : (p.isLowStock ? ' (LOW STOCK)' : '')}',
                                              style: AppTypography.labelSmall
                                                  .copyWith(color: stockColor),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Adjust Stock',
                                        icon: const Icon(
                                          Icons.tune_rounded,
                                          color: AppColors.forestGreen,
                                        ),
                                        onPressed: () =>
                                            _adjustStockDialog(ws.id, p),
                                      ),
                                      IconButton(
                                        tooltip: 'Edit Product',
                                        icon: const Icon(Icons.edit_outlined),
                                        onPressed: () =>
                                            _openProductForm(existing: p),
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

class _AlertPill extends StatelessWidget {
  const _AlertPill({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: AppTypography.labelSmall.copyWith(color: color),
      ),
    );
  }
}

class _ProductFormSheet extends ConsumerStatefulWidget {
  const _ProductFormSheet({required this.workspaceId, this.existing});
  final String workspaceId;
  final ProductModel? existing;

  @override
  ConsumerState<_ProductFormSheet> createState() => _ProductFormSheetState();
}

class _ProductFormSheetState extends ConsumerState<_ProductFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _skuCtrl;
  late final TextEditingController _categoryCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _costCtrl;
  late final TextEditingController _sellCtrl;
  late final TextEditingController _stockCtrl;
  late final TextEditingController _alertCtrl;
  late bool _isTaxable;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _skuCtrl = TextEditingController(text: e?.sku ?? '');
    _categoryCtrl = TextEditingController(text: e?.categoryName ?? '');
    _unitCtrl = TextEditingController(text: e?.unit ?? 'pcs');
    _costCtrl = TextEditingController(
      text: e != null ? (e.costPricePaisa / 100).toStringAsFixed(0) : '',
    );
    _sellCtrl = TextEditingController(
      text: e != null ? (e.sellingPricePaisa / 100).toStringAsFixed(0) : '',
    );
    _stockCtrl = TextEditingController(text: '${e?.quantityOnHand ?? 0}');
    _alertCtrl = TextEditingController(text: '${e?.reorderLevel ?? 5}');
    _isTaxable = e?.isTaxable ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _skuCtrl.dispose();
    _categoryCtrl.dispose();
    _unitCtrl.dispose();
    _costCtrl.dispose();
    _sellCtrl.dispose();
    _stockCtrl.dispose();
    _alertCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final cost = NprFormatter.parsePaisa(_costCtrl.text) ?? 0;
    final sell = NprFormatter.parsePaisa(_sellCtrl.text) ?? 0;
    final opening = int.tryParse(_stockCtrl.text.trim()) ?? 0;
    final alert = int.tryParse(_alertCtrl.text.trim()) ?? 5;

    setState(() => _saving = true);
    try {
      await ref.read(inventoryRepositoryProvider).saveProduct(
            SaveProductInput(
              id: widget.existing?.id,
              workspaceId: widget.workspaceId,
              name: _nameCtrl.text,
              sku: _skuCtrl.text.trim().isEmpty ? null : _skuCtrl.text,
              categoryName: _categoryCtrl.text.trim().isEmpty
                  ? null
                  : _categoryCtrl.text,
              unit: _unitCtrl.text,
              costPricePaisa: cost,
              sellingPricePaisa: sell,
              openingStock: opening,
              reorderLevel: alert,
              isTaxable: _isTaxable,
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
                widget.existing == null ? 'Add Product' : 'Edit Product',
                style: AppTypography.headlineMedium,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Product Name *'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _skuCtrl,
                      decoration: const InputDecoration(labelText: 'SKU / Code'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _categoryCtrl,
                      decoration: const InputDecoration(labelText: 'Category'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _unitCtrl,
                      decoration: const InputDecoration(labelText: 'Unit'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _costCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Purchase Price (NPR)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _sellCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Selling Price (NPR)',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  if (widget.existing == null)
                    Expanded(
                      child: TextFormField(
                        controller: _stockCtrl,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Opening Stock'),
                      ),
                    ),
                  if (widget.existing == null) const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _alertCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Low Stock Alert',
                      ),
                    ),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Taxable Product'),
                value: _isTaxable,
                onChanged: (v) => setState(() => _isTaxable = v),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _saving ? null : _submit,
                child: Text(_saving ? 'Saving...' : 'Save Product'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class StockMovementHistoryScreen extends ConsumerWidget {
  const StockMovementHistoryScreen({super.key, required this.workspaceId});
  final String workspaceId;

  static final _dateFmt = DateFormat('MMM d, yyyy');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Stock Movement History')),
      body: FutureBuilder<List<StockMovementModel>>(
        future:
            ref.read(inventoryRepositoryProvider).listStockMovements(workspaceId),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final items = snap.data ?? const [];
          if (items.isEmpty) {
            return const Center(child: Text('No stock movements recorded.'));
          }
          return ListView.separated(
            padding: const EdgeInsets.all(20),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final m = items[index];
              final isIn = m.quantityDelta >= 0;
              return Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: AppColors.surfaceWhite,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                  border: Border.all(color: AppColors.borderLight),
                ),
                child: Row(
                  children: [
                    Icon(
                      isIn
                          ? Icons.arrow_downward_rounded
                          : Icons.arrow_upward_rounded,
                      color:
                          isIn ? AppColors.incomeGreen : AppColors.expenseRed,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m.productName, style: AppTypography.titleSmall),
                          Text(
                            '${_dateFmt.format(m.occurredAt.toLocal())} • ${m.movementType.toUpperCase()}'
                            '${m.notes != null ? ' • ${m.notes}' : ''}',
                            style: AppTypography.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${isIn ? '+' : ''}${m.quantityDelta}',
                      style: AppTypography.amountMedium.copyWith(
                        color: isIn
                            ? AppColors.incomeGreen
                            : AppColors.expenseRed,
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
