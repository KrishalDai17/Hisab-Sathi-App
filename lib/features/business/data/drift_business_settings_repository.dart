import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../../personal_finance/domain/finance_models.dart';
import '../domain/business_models.dart';
import '../domain/business_repositories.dart';

class ChartAccountTemplate {
  const ChartAccountTemplate({
    required this.code,
    required this.name,
    required this.kind,
    required this.isSystem,
  });

  final String code;
  final String name;
  final String kind;
  final bool isSystem;
}

class BizExpenseCategoryTemplate {
  const BizExpenseCategoryTemplate({
    required this.key,
    required this.name,
    required this.nameNe,
    required this.iconName,
    required this.colorHex,
  });

  final String key;
  final String name;
  final String nameNe;
  final String iconName;
  final String colorHex;
}

class DriftBusinessSettingsRepository implements BusinessSettingsRepository {
  DriftBusinessSettingsRepository(this._db);

  final AppDatabase _db;

  static const List<ChartAccountTemplate> chartTemplates = [
    ChartAccountTemplate(
      code: BusinessAccountCodes.cashDrawer,
      name: 'Shop Cash Drawer',
      kind: 'cash',
      isSystem: false,
    ),
    ChartAccountTemplate(
      code: BusinessAccountCodes.bankAccount,
      name: 'Business Bank Account',
      kind: 'bank',
      isSystem: false,
    ),
    ChartAccountTemplate(
      code: BusinessAccountCodes.digitalWallet,
      name: 'Digital Wallet (eSewa/Khalti)',
      kind: 'wallet',
      isSystem: false,
    ),
    ChartAccountTemplate(
      code: BusinessAccountCodes.accountsReceivable,
      name: 'Accounts Receivable (Udhaar)',
      kind: 'asset',
      isSystem: true,
    ),
    ChartAccountTemplate(
      code: BusinessAccountCodes.inventoryAsset,
      name: 'Inventory Asset',
      kind: 'asset',
      isSystem: true,
    ),
    ChartAccountTemplate(
      code: BusinessAccountCodes.accountsPayable,
      name: 'Accounts Payable',
      kind: 'liability',
      isSystem: true,
    ),
    ChartAccountTemplate(
      code: BusinessAccountCodes.taxPayable,
      name: 'Tax Payable (VAT/Tax)',
      kind: 'liability',
      isSystem: true,
    ),
    ChartAccountTemplate(
      code: BusinessAccountCodes.ownerEquity,
      name: 'Owner Equity / Opening Capital',
      kind: 'equity',
      isSystem: true,
    ),
    ChartAccountTemplate(
      code: BusinessAccountCodes.salesRevenue,
      name: 'Sales Revenue',
      kind: 'revenue',
      isSystem: true,
    ),
    ChartAccountTemplate(
      code: BusinessAccountCodes.salesReturns,
      name: 'Sales Returns & Allowances',
      kind: 'revenue',
      isSystem: true,
    ),
    ChartAccountTemplate(
      code: BusinessAccountCodes.costOfGoodsSold,
      name: 'Cost of Goods Sold (COGS)',
      kind: 'expense',
      isSystem: true,
    ),
    ChartAccountTemplate(
      code: BusinessAccountCodes.purchases,
      name: 'Purchases / Stock Expense',
      kind: 'expense',
      isSystem: true,
    ),
    ChartAccountTemplate(
      code: BusinessAccountCodes.operatingExpenses,
      name: 'Business Operating Expenses',
      kind: 'expense',
      isSystem: true,
    ),
  ];

  static const List<BizExpenseCategoryTemplate> defaultBusinessExpenseCategories = [
    BizExpenseCategoryTemplate(
      key: 'rent',
      name: 'Rent',
      nameNe: 'पसल भाडा',
      iconName: 'home',
      colorHex: '#CF3131',
    ),
    BizExpenseCategoryTemplate(
      key: 'electricity',
      name: 'Electricity',
      nameNe: 'बिजुली',
      iconName: 'bolt',
      colorHex: '#E09112',
    ),
    BizExpenseCategoryTemplate(
      key: 'internet',
      name: 'Internet',
      nameNe: 'इन्टरनेट',
      iconName: 'wifi',
      colorHex: '#2563EB',
    ),
    BizExpenseCategoryTemplate(
      key: 'employee_salary',
      name: 'Employee salary',
      nameNe: 'कर्मचारी तलब',
      iconName: 'wallet',
      colorHex: '#174F3D',
    ),
    BizExpenseCategoryTemplate(
      key: 'transportation',
      name: 'Transportation',
      nameNe: 'ढुवानी / यातायात',
      iconName: 'directions_bus',
      colorHex: '#2563EB',
    ),
    BizExpenseCategoryTemplate(
      key: 'maintenance',
      name: 'Maintenance',
      nameNe: 'मर्मत सम्भार',
      iconName: 'category',
      colorHex: '#E09112',
    ),
    BizExpenseCategoryTemplate(
      key: 'marketing',
      name: 'Marketing',
      nameNe: 'प्रचारप्रसार',
      iconName: 'trending_up',
      colorHex: '#247B5A',
    ),
    BizExpenseCategoryTemplate(
      key: 'office_supplies',
      name: 'Office supplies',
      nameNe: 'कार्यालय सामग्री',
      iconName: 'shopping_bag',
      colorHex: '#2563EB',
    ),
    BizExpenseCategoryTemplate(
      key: 'food_refreshments',
      name: 'Food and refreshments',
      nameNe: 'चिया / खाजा',
      iconName: 'restaurant',
      colorHex: '#E09112',
    ),
    BizExpenseCategoryTemplate(
      key: 'other_expenses',
      name: 'Other expenses',
      nameNe: 'अन्य खर्च',
      iconName: 'payments',
      colorHex: '#636E69',
    ),
  ];

  @override
  Future<void> ensureBusinessWorkspaceProvisioned(
    String workspaceId, {
    int openingCashPaisa = 0,
  }) async {
    final now = DateTime.now().toUtc();

    await _db.transaction(() async {
      final ws = await (_db.select(_db.workspaces)
            ..where((t) => t.id.equals(workspaceId)))
          .getSingleOrNull();
      if (ws == null) {
        throw NotFoundException('Workspace $workspaceId not found.');
      }

      // Ensure WorkspaceSettings exists
      final settings = await (_db.select(_db.workspaceSettings)
            ..where((t) => t.workspaceId.equals(workspaceId)))
          .getSingleOrNull();
      if (settings == null) {
        await _db.into(_db.workspaceSettings).insert(
              WorkspaceSettingsCompanion.insert(
                id: 'settings-$workspaceId',
                workspaceId: workspaceId,
                createdAt: now,
                updatedAt: now,
              ),
            );
      }

      // Provision Chart of Accounts idempotently by code
      final existingAccounts = await (_db.select(_db.accounts)
            ..where((t) => t.workspaceId.equals(workspaceId)))
          .get();
      final byCode = {
        for (final a in existingAccounts)
          if (a.code != null) a.code!: a,
      };

      String? cashAccountId = byCode[BusinessAccountCodes.cashDrawer]?.id;
      String? equityAccountId = byCode[BusinessAccountCodes.ownerEquity]?.id;

      for (final tpl in chartTemplates) {
        if (byCode.containsKey(tpl.code)) continue;
        final acctId = IdGenerator.nextUuid();
        if (tpl.code == BusinessAccountCodes.cashDrawer) {
          cashAccountId = acctId;
        } else if (tpl.code == BusinessAccountCodes.ownerEquity) {
          equityAccountId = acctId;
        }

        await _db.into(_db.accounts).insert(
              AccountsCompanion.insert(
                id: acctId,
                workspaceId: workspaceId,
                name: tpl.name,
                accountKind: tpl.kind,
                code: Value(tpl.code),
                openingBalancePaisa: const Value(0),
                currentBalancePaisa: const Value(0),
                isSystemAccount: Value(tpl.isSystem),
                createdAt: now,
                updatedAt: now,
              ),
            );
      }

      // If opening cash specified for a brand new business workspace, post opening entry
      if (openingCashPaisa > 0 &&
          cashAccountId != null &&
          equityAccountId != null) {
        final cashRow = await (_db.select(_db.accounts)
              ..where((t) => t.id.equals(cashAccountId!)))
            .getSingle();
        await (_db.update(_db.accounts)
              ..where((t) => t.id.equals(cashAccountId!)))
            .write(
          AccountsCompanion(
            openingBalancePaisa:
                Value(cashRow.openingBalancePaisa + openingCashPaisa),
            currentBalancePaisa:
                Value(cashRow.currentBalancePaisa + openingCashPaisa),
            updatedAt: Value(now),
          ),
        );

        final jeId = IdGenerator.nextUuid();
        await _db.into(_db.journalEntries).insert(
              JournalEntriesCompanion.insert(
                id: jeId,
                workspaceId: workspaceId,
                description: 'Opening business cash capital',
                transactionDate: now,
                status: const Value('posted'),
                idempotencyKey: 'open-cap-$workspaceId-$jeId',
                sourceEntityType: const Value('opening_balance'),
                sourceEntityId: Value(cashAccountId),
                createdAt: now,
                updatedAt: now,
              ),
            );
        await _db.into(_db.journalLines).insert(
              JournalLinesCompanion.insert(
                id: IdGenerator.nextUuid(),
                journalEntryId: jeId,
                workspaceId: workspaceId,
                accountId: cashAccountId,
                debitAmountPaisa: Value(openingCashPaisa),
                creditAmountPaisa: const Value(0),
                lineMemo: const Value('Opening cash drawer'),
                createdAt: now,
                updatedAt: now,
              ),
            );
        await _db.into(_db.journalLines).insert(
              JournalLinesCompanion.insert(
                id: IdGenerator.nextUuid(),
                journalEntryId: jeId,
                workspaceId: workspaceId,
                accountId: equityAccountId,
                debitAmountPaisa: const Value(0),
                creditAmountPaisa: Value(openingCashPaisa),
                lineMemo: const Value('Owner capital'),
                createdAt: now,
                updatedAt: now,
              ),
            );
      }

      // Provision all 10 Business Expense Categories
      final existingCats = await (_db.select(_db.categories)
            ..where((t) => t.workspaceId.equals(workspaceId)))
          .get();
      final catNames = existingCats.map((c) => c.name.toLowerCase()).toSet();

      for (final tpl in defaultBusinessExpenseCategories) {
        if (catNames.contains(tpl.name.toLowerCase())) continue;
        await _db.into(_db.categories).insert(
              CategoriesCompanion.insert(
                id: 'cat-$workspaceId-biz-${tpl.key}',
                workspaceId: workspaceId,
                name: tpl.name,
                nameNe: Value(tpl.nameNe),
                categoryType: 'expense',
                iconName: Value(tpl.iconName),
                colorHex: Value(tpl.colorHex),
                isSystem: const Value(true),
                createdAt: now,
                updatedAt: now,
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
    });
  }

  @override
  Future<BusinessSettingsModel> getSettings(String workspaceId) async {
    await ensureBusinessWorkspaceProvisioned(workspaceId);
    final ws = await (_db.select(_db.workspaces)
          ..where((t) => t.id.equals(workspaceId)))
        .getSingle();
    final row = await (_db.select(_db.workspaceSettings)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .getSingle();
    return BusinessSettingsModel(
      workspaceId: workspaceId,
      businessName: ws.name,
      businessCategory: ws.businessCategory,
      businessAddress: row.businessAddress,
      businessPhone: row.businessPhone,
      businessEmail: row.businessEmail,
      panNumber: row.panNumber,
      vatNumber: row.vatNumber,
      defaultTaxRateBps: row.defaultTaxRateBps,
      isTaxInclusive: row.isTaxInclusive,
      allowNegativeStock: row.allowNegativeStock,
      businessLogoPath: row.businessLogoPath,
    );
  }

  @override
  Future<BusinessSettingsModel> updateSettings(
    UpdateBusinessSettingsInput input,
  ) async {
    await ensureBusinessWorkspaceProvisioned(input.workspaceId);
    final now = DateTime.now().toUtc();

    await _db.transaction(() async {
      final ws = await (_db.select(_db.workspaces)
            ..where((t) => t.id.equals(input.workspaceId)))
          .getSingle();
      if (input.businessName != null && input.businessName!.trim().isNotEmpty) {
        await (_db.update(_db.workspaces)
              ..where((t) => t.id.equals(input.workspaceId)))
            .write(
          WorkspacesCompanion(
            name: Value(input.businessName!.trim()),
            businessCategory: Value(input.businessCategory ?? ws.businessCategory),
            updatedAt: Value(now),
            revision: Value(ws.revision + 1),
            syncStatus: Value(SyncStatus.pending.value),
          ),
        );
      }

      final existing = await (_db.select(_db.workspaceSettings)
            ..where((t) => t.workspaceId.equals(input.workspaceId)))
          .getSingle();
      final nextRev = existing.revision + 1;
      await (_db.update(_db.workspaceSettings)
            ..where((t) => t.workspaceId.equals(input.workspaceId)))
          .write(
        WorkspaceSettingsCompanion(
          businessAddress: Value(input.businessAddress ?? existing.businessAddress),
          businessPhone: Value(input.businessPhone ?? existing.businessPhone),
          businessEmail: Value(input.businessEmail ?? existing.businessEmail),
          panNumber: Value(input.panNumber ?? existing.panNumber),
          vatNumber: Value(input.vatNumber ?? existing.vatNumber),
          defaultTaxRateBps:
              Value(input.defaultTaxRateBps ?? existing.defaultTaxRateBps),
          isTaxInclusive: Value(input.isTaxInclusive ?? existing.isTaxInclusive),
          allowNegativeStock:
              Value(input.allowNegativeStock ?? existing.allowNegativeStock),
          businessLogoPath:
              Value(input.businessLogoPath ?? existing.businessLogoPath),
          updatedAt: Value(now),
          revision: Value(nextRev),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );

      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: input.workspaceId,
              entityType: 'workspace_settings',
              entityId: existing.id,
              action: 'update',
              newSummary: jsonEncode({
                'pan': input.panNumber ?? existing.panNumber,
                'vat': input.vatNumber ?? existing.vatNumber,
                'tax_bps':
                    input.defaultTaxRateBps ?? existing.defaultTaxRateBps,
                'allow_negative_stock':
                    input.allowNegativeStock ?? existing.allowNegativeStock,
              }),
              createdAt: now,
            ),
          );
    });

    return getSettings(input.workspaceId);
  }

  @override
  Future<List<AccountEntity>> listBusinessPaymentAccounts(
    String workspaceId,
  ) async {
    await ensureBusinessWorkspaceProvisioned(workspaceId);
    final rows = await (_db.select(_db.accounts)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.isArchived.equals(false) &
                t.isSystemAccount.equals(false),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.code)]))
        .get();
    return rows
        .map(
          (r) => AccountEntity(
            id: r.id,
            workspaceId: r.workspaceId,
            name: r.name,
            accountKind: r.accountKind,
            code: r.code,
            openingBalancePaisa: r.openingBalancePaisa,
            currentBalancePaisa: r.currentBalancePaisa,
            currencyCode: r.currencyCode,
            isSystemAccount: r.isSystemAccount,
            isArchived: r.isArchived,
            createdAt: r.createdAt,
            updatedAt: r.updatedAt,
            revision: r.revision,
            syncStatus: SyncStatus.fromValue(r.syncStatus),
            deletedAt: r.deletedAt,
          ),
        )
        .toList();
  }
}
