import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../dashboard/presentation/widgets/transaction_tile.dart';
import '../../domain/finance_models.dart';
import 'transaction_detail_screen.dart';

/// Unified Transaction History screen matching the reference Transactions layout:
/// search bar, All/Income/Expense/Transfer pills, date/category/account filters,
/// sorting, and paginated loading from SQLite.
class TransactionHistoryScreen extends ConsumerStatefulWidget {
  const TransactionHistoryScreen({
    super.key,
    this.initialAccountId,
    this.initialAccountName,
  });

  final String? initialAccountId;
  final String? initialAccountName;

  @override
  ConsumerState<TransactionHistoryScreen> createState() =>
      _TransactionHistoryScreenState();
}

class _TransactionHistoryScreenState
    extends ConsumerState<TransactionHistoryScreen> {
  final _searchController = TextEditingController();
  TransactionType? _selectedType; // null = All
  DatePeriodPreset? _selectedPreset; // null = All Time
  String? _selectedCategoryId;
  String? _selectedAccountId;
  TransactionSortOrder _sortOrder = TransactionSortOrder.dateDesc;
  int _limit = 25;

  @override
  void initState() {
    super.initState();
    _selectedAccountId = widget.initialAccountId;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final workspaceAsync = ref.watch(activeWorkspaceProvider);
    ref.watch(dashboardRefreshTickProvider);

    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      appBar: AppBar(
        title: Text(
          widget.initialAccountName != null
              ? '${widget.initialAccountName} History'
              : 'Transactions',
        ),
        actions: [
          PopupMenuButton<TransactionSortOrder>(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort_rounded),
            initialValue: _sortOrder,
            onSelected: (v) => setState(() => _sortOrder = v),
            itemBuilder: (_) => TransactionSortOrder.values
                .map(
                  (o) => PopupMenuItem(value: o, child: Text(o.label)),
                )
                .toList(),
          ),
        ],
      ),
      body: workspaceAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (workspace) {
          final dateRange = _selectedPreset == null
              ? null
              : DateRangeFilter.fromPreset(_selectedPreset!);

          final filter = TransactionFilter(
            workspaceId: workspace.id,
            type: _selectedType,
            dateRange: dateRange,
            categoryId: _selectedCategoryId,
            accountId: _selectedAccountId,
            searchQuery: _searchController.text,
            sortOrder: _sortOrder,
            limit: _limit,
          );

          final txsFuture = ref
              .watch(transactionRepositoryProvider)
              .listTransactionsFiltered(filter);
          final catsFuture =
              ref.watch(categoryRepositoryProvider).listCategories(workspace.id);
          final acctsFuture =
              ref.watch(accountRepositoryProvider).listAccounts(workspace.id);

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.pagePadding,
                  4,
                  AppSpacing.pagePadding,
                  8,
                ),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchController,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Search transactions...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _searchController.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.clear_rounded),
                                onPressed: () => setState(() {
                                  _searchController.clear();
                                }),
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _FilterChipPill(
                            label: 'All',
                            selected: _selectedType == null,
                            onTap: () => setState(() => _selectedType = null),
                          ),
                          const SizedBox(width: 8),
                          _FilterChipPill(
                            label: 'Income',
                            selected: _selectedType == TransactionType.income,
                            onTap: () => setState(
                              () => _selectedType = TransactionType.income,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _FilterChipPill(
                            label: 'Expense',
                            selected: _selectedType == TransactionType.expense,
                            onTap: () => setState(
                              () => _selectedType = TransactionType.expense,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _FilterChipPill(
                            label: 'Transfer',
                            selected: _selectedType == TransactionType.transfer,
                            onTap: () => setState(
                              () => _selectedType = TransactionType.transfer,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    FutureBuilder<
                        ({
                          List<CategoryEntity> categories,
                          List<AccountEntity> accounts,
                        })>(
                      future: Future.wait<Object>([catsFuture, acctsFuture]).then(
                        (r) => (
                          categories: r[0] as List<CategoryEntity>,
                          accounts: r[1] as List<AccountEntity>,
                        ),
                      ),
                      builder: (context, metaSnap) {
                        final cats = metaSnap.data?.categories ?? const [];
                        final accts = metaSnap.data?.accounts ?? const [];
                        return SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              _DropdownPill<DatePeriodPreset?>(
                                label: _selectedPreset?.label ?? 'All Dates',
                                value: _selectedPreset,
                                items: [
                                  const DropdownMenuItem(
                                    value: null,
                                    child: Text('All Dates'),
                                  ),
                                  ...DatePeriodPreset.values
                                      .where((p) => p != DatePeriodPreset.custom)
                                      .map(
                                        (p) => DropdownMenuItem(
                                          value: p,
                                          child: Text(p.label),
                                        ),
                                      ),
                                ],
                                onChanged: (v) =>
                                    setState(() => _selectedPreset = v),
                              ),
                              const SizedBox(width: 8),
                              _DropdownPill<String?>(
                                label: cats
                                        .where(
                                          (c) => c.id == _selectedCategoryId,
                                        )
                                        .firstOrNull
                                        ?.name ??
                                    'All Categories',
                                value: _selectedCategoryId,
                                items: [
                                  const DropdownMenuItem(
                                    value: null,
                                    child: Text('All Categories'),
                                  ),
                                  ...cats.map(
                                    (c) => DropdownMenuItem(
                                      value: c.id,
                                      child: Text(c.name),
                                    ),
                                  ),
                                ],
                                onChanged: (v) =>
                                    setState(() => _selectedCategoryId = v),
                              ),
                              const SizedBox(width: 8),
                              _DropdownPill<String?>(
                                label: accts
                                        .where(
                                          (a) => a.id == _selectedAccountId,
                                        )
                                        .firstOrNull
                                        ?.name ??
                                    'All Accounts',
                                value: _selectedAccountId,
                                items: [
                                  const DropdownMenuItem(
                                    value: null,
                                    child: Text('All Accounts'),
                                  ),
                                  ...accts.map(
                                    (a) => DropdownMenuItem(
                                      value: a.id,
                                      child: Text(a.name),
                                    ),
                                  ),
                                ],
                                onChanged: (v) =>
                                    setState(() => _selectedAccountId = v),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              Expanded(
                child: FutureBuilder<List<TransactionEntity>>(
                  future: txsFuture,
                  builder: (context, snap) {
                    if (!snap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final items = snap.data!;
                    if (items.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'No matching transactions found.',
                            style: AppTypography.bodyMedium,
                          ),
                        ),
                      );
                    }
                    final hasMore = items.length >= _limit;
                    return ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.pagePadding,
                        6,
                        AppSpacing.pagePadding,
                        24,
                      ),
                      itemCount: items.length + (hasMore ? 1 : 0),
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        if (index == items.length) {
                          return TextButton(
                            onPressed: () => setState(() => _limit += 25),
                            child: const Text('Load More Transactions'),
                          );
                        }
                        final tx = items[index];
                        return TransactionTile(
                          transaction: tx,
                          onTap: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => TransactionDetailScreen(
                                  workspaceId: workspace.id,
                                  transactionId: tx.id,
                                ),
                              ),
                            );
                            if (mounted) setState(() {});
                          },
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.forestGreen : AppColors.surfaceWhite,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: selected ? AppColors.forestGreen : AppColors.borderLight,
          ),
        ),
        child: Text(
          label,
          style: AppTypography.labelSmall.copyWith(
            color: selected ? AppColors.surfaceWhite : AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _DropdownPill<T> extends StatelessWidget {
  const _DropdownPill({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isDense: true,
          style: AppTypography.labelSmall.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}
