import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../shared/widgets/hisab_buttons.dart';
import '../../domain/finance_models.dart';
import '../widgets/category_icon_helper.dart';

class _PendingReceiptAttachment {
  const _PendingReceiptAttachment({
    required this.fileName,
    required this.mimeType,
    required this.bytes,
  });

  final String fileName;
  final String mimeType;
  final List<int> bytes;
}

/// Add / Edit Income or Expense screen matching the reference Add Expense layout:
/// soft colored hero amount card, category selector + custom category creation,
/// account selector, date picker, description/notes, receipt attachment, and Draft/Post.
class TransactionFormScreen extends ConsumerStatefulWidget {
  const TransactionFormScreen({
    super.key,
    required this.transactionType,
    this.existingDraft,
  });

  final TransactionType transactionType;
  final TransactionEntity? existingDraft;

  @override
  ConsumerState<TransactionFormScreen> createState() =>
      _TransactionFormScreenState();
}

class _TransactionFormScreenState extends ConsumerState<TransactionFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _notesController = TextEditingController();

  late DateTime _selectedDate;
  String? _selectedAccountId;
  String? _selectedCategoryId;
  final List<_PendingReceiptAttachment> _pendingReceipts = [];
  bool _isSaving = false;

  bool get _isExpense => widget.transactionType == TransactionType.expense;
  bool get _isEditingDraft => widget.existingDraft != null;

  @override
  void initState() {
    super.initState();
    final draft = widget.existingDraft;
    if (draft != null) {
      _amountController.text =
          CategoryVisualHelper.formatPaisaInput(draft.amountPaisa);
      _descriptionController.text = draft.description;
      _notesController.text = draft.notes ?? '';
      _selectedDate = draft.transactionDate.toLocal();
      _selectedAccountId = draft.accountId;
      _selectedCategoryId = draft.categoryId;
    } else {
      _selectedDate = DateTime.now();
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _descriptionController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() {
        _selectedDate = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _selectedDate.hour,
          _selectedDate.minute,
        );
      });
    }
  }

  Future<void> _pickImageReceipt(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(
        source: source,
        imageQuality: 85,
      );
      if (xfile == null) return;
      final bytes = await xfile.readAsBytes();
      setState(() {
        _pendingReceipts.add(
          _PendingReceiptAttachment(
            fileName: xfile.name,
            mimeType: 'image/${xfile.name.split('.').last.toLowerCase()}',
            bytes: bytes,
          ),
        );
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not access photo picker: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _attachReceiptByPathDialog() async {
    final pathController = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceWhite,
        title: const Text('Attach Receipt File (PDF / Image)'),
        content: TextField(
          controller: pathController,
          decoration: const InputDecoration(
            labelText: 'Local File Path',
            hintText: '/storage/.../bill.pdf',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Attach'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final pathText = pathController.text.trim();
    if (pathText.isEmpty) return;

    try {
      final file = File(pathText);
      if (!file.existsSync()) {
        throw const FileSystemException('Selected file does not exist.');
      }
      final bytes = await file.readAsBytes();
      final name = pathText.split(Platform.pathSeparator).last;
      final isPdf = name.toLowerCase().endsWith('.pdf');
      setState(() {
        _pendingReceipts.add(
          _PendingReceiptAttachment(
            fileName: name,
            mimeType: isPdf ? 'application/pdf' : 'image/jpeg',
            bytes: bytes,
          ),
        );
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to read receipt file: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _showCreateCustomCategoryDialog(String workspaceId) async {
    final nameController = TextEditingController();
    final created = await showDialog<CategoryEntity>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceWhite,
        title: Text(
          _isExpense ? 'New Expense Category' : 'New Income Category',
        ),
        content: TextField(
          controller: nameController,
          decoration: const InputDecoration(
            labelText: 'Category Name',
            hintText: 'e.g. Puja / Festival',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final name = nameController.text.trim();
              if (name.isEmpty) return;
              try {
                final cat = await ref
                    .read(categoryRepositoryProvider)
                    .createCategory(
                      workspaceId: workspaceId,
                      name: name,
                      categoryType: widget.transactionType.value,
                      iconName: _isExpense ? 'receipt_long' : 'payments',
                      colorHex: _isExpense ? '#CF3131' : '#187A4E',
                    );
                if (ctx.mounted) Navigator.of(ctx).pop(cat);
              } catch (e) {
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(content: Text(e.toString())),
                );
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (created != null) {
      setState(() => _selectedCategoryId = created.id);
    }
  }

  Future<void> _save({required bool asDraft}) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final workspace = await ref.read(activeWorkspaceProvider.future);
    final amountPaisa =
        CategoryVisualHelper.parseRupeesToPaisa(_amountController.text)!;
    if (_selectedAccountId == null) return;

    setState(() => _isSaving = true);
    try {
      final txRepo = ref.read(transactionRepositoryProvider);
      final docRepo = ref.read(documentRepositoryProvider);
      late TransactionEntity savedTx;

      if (_isEditingDraft) {
        savedTx = await txRepo.updateDraftTransaction(
          UpdateDraftTransactionInput(
            workspaceId: workspace.id,
            transactionId: widget.existingDraft!.id,
            accountId: _selectedAccountId,
            categoryId: _selectedCategoryId,
            transactionType: widget.transactionType,
            amountPaisa: amountPaisa,
            description: _descriptionController.text.trim(),
            notes: _notesController.text.trim().isEmpty
                ? null
                : _notesController.text.trim(),
            transactionDate: _selectedDate,
            postImmediately: !asDraft,
          ),
        );
      } else {
        savedTx = await txRepo.createTransaction(
          CreateTransactionInput(
            workspaceId: workspace.id,
            accountId: _selectedAccountId!,
            categoryId: _selectedCategoryId,
            transactionType: widget.transactionType,
            amountPaisa: amountPaisa,
            description: _descriptionController.text.trim(),
            notes: _notesController.text.trim().isEmpty
                ? null
                : _notesController.text.trim(),
            transactionDate: _selectedDate,
            status: asDraft
                ? FinancialRecordStatus.draft
                : FinancialRecordStatus.posted,
          ),
        );
      }

      for (final attachment in _pendingReceipts) {
        await docRepo.attachReceiptToTransaction(
          workspaceId: workspace.id,
          transactionId: savedTx.id,
          fileName: attachment.fileName,
          mimeType: attachment.mimeType,
          bytes: attachment.bytes,
        );
      }

      ref.read(dashboardRefreshTickProvider.notifier).state++;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            asDraft
                ? 'Saved draft: ${savedTx.description}'
                : _isExpense
                    ? 'Expense recorded: रू ${CategoryVisualHelper.formatPaisaInput(amountPaisa)}'
                    : 'Income recorded: रू ${CategoryVisualHelper.formatPaisaInput(amountPaisa)}',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _deleteDraft() async {
    final draft = widget.existingDraft;
    if (draft == null) return;
    await ref.read(transactionRepositoryProvider).deleteDraftTransaction(
          workspaceId: draft.workspaceId,
          transactionId: draft.id,
        );
    ref.read(dashboardRefreshTickProvider.notifier).state++;
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final workspaceAsync = ref.watch(activeWorkspaceProvider);
    final accent = _isExpense ? AppColors.expenseRed : AppColors.forestGreen;
    final heroGradient = _isExpense
        ? const [Color(0xFFF7BDBD), Color(0xFFFDE6E6)]
        : const [Color(0xFFCAE8D7), Color(0xFFEAF6EF)];

    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      appBar: AppBar(
        title: Text(
          _isEditingDraft
              ? 'Edit Draft'
              : (_isExpense ? 'Add Expense' : 'Add Income'),
        ),
        actions: [
          if (_isEditingDraft)
            IconButton(
              tooltip: 'Delete Draft',
              icon: const Icon(Icons.delete_outline_rounded,
                  color: AppColors.expenseRed),
              onPressed: _deleteDraft,
            ),
        ],
      ),
      body: workspaceAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (workspace) {
          final accountsStream =
              ref.watch(workspaceAccountsStreamProvider(workspace.id));
          final categoriesFuture =
              ref.watch(categoryRepositoryProvider).listCategories(workspace.id);

          return FutureBuilder<List<CategoryEntity>>(
            future: categoriesFuture,
            builder: (context, catSnap) {
              final accounts = accountsStream.valueOrNull ?? const [];
              final allCategories = catSnap.data ?? const [];
              final categories = allCategories
                  .where(
                    (c) =>
                        c.categoryType == widget.transactionType.value ||
                        c.categoryType == 'both',
                  )
                  .toList();

              if (_selectedAccountId == null && accounts.isNotEmpty) {
                _selectedAccountId = accounts.first.id;
              }
              if (_selectedCategoryId == null && categories.isNotEmpty) {
                _selectedCategoryId = categories.first.id;
              }

              final selectedCategory = categories
                  .where((c) => c.id == _selectedCategoryId)
                  .firstOrNull;

              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.pagePadding,
                  8,
                  AppSpacing.pagePadding,
                  28,
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Hero Amount Card matching the reference Add Expense screen
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 20,
                        ),
                        decoration: BoxDecoration(
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusLg),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: heroGradient,
                          ),
                        ),
                        child: Column(
                          children: [
                            CircleAvatar(
                              radius: 22,
                              backgroundColor:
                                  AppColors.surfaceWhite.withValues(alpha: 0.75),
                              child: Icon(
                                CategoryVisualHelper.iconFor(
                                  selectedCategory?.iconName,
                                ),
                                color: accent,
                                size: 24,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(
                                  'रू',
                                  style: AppTypography.displayLarge.copyWith(
                                    color: AppColors.textPrimary,
                                    fontSize: 28,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                IntrinsicWidth(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minWidth: 90,
                                      maxWidth: 220,
                                    ),
                                    child: TextFormField(
                                      key: const ValueKey('tx_form_amount'),
                                      controller: _amountController,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                      textAlign: TextAlign.center,
                                      style: AppTypography.displayLarge.copyWith(
                                        fontSize: 32,
                                        color: AppColors.textPrimary,
                                      ),
                                      decoration: const InputDecoration(
                                        hintText: '0',
                                        filled: false,
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        contentPadding: EdgeInsets.zero,
                                      ),
                                      validator: (val) {
                                        final paisa =
                                            CategoryVisualHelper
                                                .parseRupeesToPaisa(
                                          val ?? '',
                                        );
                                        if (paisa == null || paisa <= 0) {
                                          return 'Enter valid amount > 0';
                                        }
                                        return null;
                                      },
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),

                      // Category Selector Strip
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Category', style: AppTypography.titleSmall),
                          TextButton.icon(
                            onPressed: () =>
                                _showCreateCustomCategoryDialog(workspace.id),
                            icon: const Icon(Icons.add_rounded, size: 17),
                            label: const Text('Custom'),
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.forestGreen,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 88,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: categories.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(width: 12),
                          itemBuilder: (_, idx) {
                            final cat = categories[idx];
                            final selected = cat.id == _selectedCategoryId;
                            return GestureDetector(
                              onTap: () =>
                                  setState(() => _selectedCategoryId = cat.id),
                              child: SizedBox(
                                width: 68,
                                child: Column(
                                  children: [
                                    AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 180),
                                      width: 48,
                                      height: 48,
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? accent
                                            : AppColors.surfaceWhite,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: selected
                                              ? accent
                                              : AppColors.borderLight,
                                        ),
                                      ),
                                      child: Icon(
                                        CategoryVisualHelper.iconFor(
                                            cat.iconName),
                                        color: selected
                                            ? AppColors.surfaceWhite
                                            : CategoryVisualHelper.colorFromHex(
                                                cat.colorHex,
                                              ),
                                        size: 22,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      cat.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: AppTypography.labelSmall.copyWith(
                                        color: selected
                                            ? AppColors.textPrimary
                                            : AppColors.textSecondary,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Account Selector
                      Text(
                        _isExpense ? 'Payment Account' : 'Receiving Account',
                        style: AppTypography.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        initialValue: _selectedAccountId,
                        decoration: const InputDecoration(
                          prefixIcon:
                              Icon(Icons.account_balance_wallet_outlined),
                        ),
                        items: accounts
                            .map(
                              (a) => DropdownMenuItem(
                                value: a.id,
                                child: Text(a.name),
                              ),
                            )
                            .toList(),
                        onChanged: (val) =>
                            setState(() => _selectedAccountId = val),
                        validator: (val) =>
                            val == null ? 'Select an account' : null,
                      ),
                      const SizedBox(height: 14),

                      // Description
                      Text('Description', style: AppTypography.titleSmall),
                      const SizedBox(height: 6),
                      TextFormField(
                        key: const ValueKey('tx_form_description'),
                        controller: _descriptionController,
                        decoration: InputDecoration(
                          hintText: _isExpense
                              ? 'e.g. Grocery Shopping'
                              : 'e.g. Monthly Salary',
                        ),
                        validator: (val) => (val == null || val.trim().isEmpty)
                            ? 'Description is required'
                            : null,
                      ),
                      const SizedBox(height: 14),

                      // Date Selector
                      Text('Date', style: AppTypography.titleSmall),
                      const SizedBox(height: 6),
                      InkWell(
                        onTap: _pickDate,
                        borderRadius: BorderRadius.circular(14),
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.calendar_today_outlined),
                            suffixIcon: Icon(Icons.chevron_right_rounded),
                          ),
                          child: Text(
                            _formatDate(_selectedDate),
                            style: AppTypography.bodyMedium.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Notes
                      Text('Notes (Optional)', style: AppTypography.titleSmall),
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: _notesController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          hintText: 'Add memo or bill details...',
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Receipt Attachments (Stored Locally in Private Storage)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Receipts (Private Storage)',
                            style: AppTypography.titleSmall,
                          ),
                          Wrap(
                            spacing: 6,
                            children: [
                              IconButton(
                                tooltip: 'Pick Image',
                                icon: const Icon(Icons.photo_library_outlined),
                                color: AppColors.forestGreen,
                                onPressed: () =>
                                    _pickImageReceipt(ImageSource.gallery),
                              ),
                              IconButton(
                                tooltip: 'Attach PDF/File',
                                icon: const Icon(Icons.attach_file_rounded),
                                color: AppColors.forestGreen,
                                onPressed: _attachReceiptByPathDialog,
                              ),
                            ],
                          ),
                        ],
                      ),
                      if (_pendingReceipts.isNotEmpty)
                        ..._pendingReceipts.asMap().entries.map(
                              (entry) => Card(
                                color: AppColors.surfaceWhite,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: const BorderSide(
                                    color: AppColors.borderLight,
                                  ),
                                ),
                                child: ListTile(
                                  leading: Icon(
                                    entry.value.mimeType.contains('pdf')
                                        ? Icons.picture_as_pdf_outlined
                                        : Icons.image_outlined,
                                    color: AppColors.forestGreen,
                                  ),
                                  title: Text(entry.value.fileName),
                                  subtitle: Text(
                                    '${(entry.value.bytes.length / 1024).ceil()} KB',
                                  ),
                                  trailing: IconButton(
                                    icon: const Icon(Icons.close_rounded),
                                    onPressed: () => setState(
                                      () => _pendingReceipts.removeAt(entry.key),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                      const SizedBox(height: 22),

                      HisabPrimaryButton(
                        label: _isExpense ? 'Save Expense' : 'Save Income',
                        backgroundColor: accent,
                        isLoading: _isSaving,
                        onPressed: () => _save(asDraft: false),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: OutlinedButton(
                          onPressed: _isSaving
                              ? null
                              : () => _save(asDraft: true),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.textPrimary,
                            side: const BorderSide(color: AppColors.borderLight),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppSpacing.radiusPill,
                              ),
                            ),
                          ),
                          child: const Text('Save as Draft'),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Center(
                        child: TextButton(
                          onPressed: () => Navigator.of(context).pop(false),
                          child: Text(
                            'Cancel',
                            style: AppTypography.titleSmall.copyWith(
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  static String _formatDate(DateTime d) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[d.month - 1]} ${d.day}, ${d.year}';
  }
}
