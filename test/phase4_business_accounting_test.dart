import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisab_sathi/core/constants/app_constants.dart';
import 'package:hisab_sathi/core/database/app_database.dart';
import 'package:hisab_sathi/core/database/database_opener.dart';
import 'package:hisab_sathi/core/database/seed_data.dart';
import 'package:hisab_sathi/core/errors/app_exception.dart';
import 'package:hisab_sathi/core/providers/app_providers.dart';
import 'package:hisab_sathi/core/security/encryption_key_service.dart';
import 'package:hisab_sathi/core/theme/app_theme.dart';
import 'package:hisab_sathi/features/accounting/data/drift_accounting_repository.dart';
import 'package:hisab_sathi/features/business/data/drift_business_report_repository.dart';
import 'package:hisab_sathi/features/business/data/drift_business_settings_repository.dart';
import 'package:hisab_sathi/features/business/data/drift_customer_and_supplier_repositories.dart';
import 'package:hisab_sathi/features/business/data/drift_inventory_repository.dart';
import 'package:hisab_sathi/features/business/data/drift_invoice_and_payment_repository.dart';
import 'package:hisab_sathi/features/business/domain/business_models.dart';
import 'package:hisab_sathi/features/business/presentation/screens/business_dashboard_screen.dart';
import 'package:hisab_sathi/features/business/services/invoice_pdf_service.dart';
import 'package:hisab_sathi/features/personal_finance/domain/finance_models.dart';
import 'package:hisab_sathi/features/workspace/data/drift_workspace_repository.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as raw_sqlite;

class _TestMemorySecretStore implements KeyValueSecretStore {
  final Map<String, String> _data = {};

  @override
  Future<void> delete(String key) async => _data.remove(key);

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async => _data[key] = value;
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('hisab_sathi_p4_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<(AppDatabase, String, DriftWorkspaceRepository)> createBusinessWorkspace({
    required String name,
    int openingCashPaisa = 0,
  }) async {
    final db = DatabaseOpener.openInMemoryDatabase();
    final store = _TestMemorySecretStore();
    await LocalSeedData.seedIfEmpty(db);
    final wsRepo = DriftWorkspaceRepository(database: db, secretStore: store);
    final ws = await wsRepo.createWorkspace(
      ownerUserId: LocalSeedData.localUserId,
      name: name,
      type: WorkspaceType.business,
    );
    if (openingCashPaisa > 0) {
      await DriftBusinessSettingsRepository(db)
          .ensureBusinessWorkspaceProvisioned(
        ws.id,
        openingCashPaisa: openingCashPaisa,
      );
    }
    return (db, ws.id, wsRepo);
  }

  group('Phase 4: Mandatory Financial Scenario & Double-Entry Accounting', () {
    test(
        'executes mandatory financial scenario (50k open, 20k inv cash purchase, 10k Ram credit sale, 4k Ram receipt, 2k cash expense, 5k supplier payment)',
        () async {
      // Assumptions documented for verification:
      // 1. Product stock item is 100 units @ NPR 200 (NPR 20,000 inventory).
      // 2. Credit sale to Ram is 25 units @ NPR 400 (NPR 10,000 revenue, NPR 5,000 COGS).
      // 3. Supplier Sita carries an existing NPR 5,000 opening payable so step 6 pays an existing payable cleanly.
      final (db, wsId, _) = await createBusinessWorkspace(
        name: 'Kathmandu Kirana',
        openingCashPaisa: 5000000, // NPR 50,000
      );
      addTearDown(db.close);

      final settingsRepo = DriftBusinessSettingsRepository(db);
      final custRepo = DriftCustomerRepository(db);
      final supRepo = DriftSupplierRepository(db);
      final invRepo = DriftInventoryRepository(db);
      final invPayRepo = DriftInvoiceAndPaymentRepository(db);
      final reportRepo = DriftBusinessReportRepository(db);
      final acctRepo = DriftAccountingRepository(db);

      final paymentAccts =
          await settingsRepo.listBusinessPaymentAccounts(wsId);
      final cashAcct = paymentAccts
          .firstWhere((a) => a.code == BusinessAccountCodes.cashDrawer);
      expect(cashAcct.currentBalancePaisa, 5000000);

      // Setup existing payable supplier Sita (NPR 5,000), customer Ram, and Sugar SKU
      final sita = await supRepo.saveSupplier(
        SaveSupplierInput(
          workspaceId: wsId,
          name: 'Sita Traders',
          openingBalancePaisa: 500000,
        ),
      );
      final ram = await custRepo.saveCustomer(
        SaveCustomerInput(workspaceId: wsId, name: 'Ram'),
      );
      final sugar = await invRepo.saveProduct(
        SaveProductInput(
          workspaceId: wsId,
          name: 'Sugar 1kg',
          costPricePaisa: 20000,
          sellingPricePaisa: 40000,
          openingStock: 0,
        ),
      );

      // 2. Purchase inventory worth NPR 20,000 in cash (100 units @ NPR 200)
      await invPayRepo.createAndPostInvoice(
        CreateInvoiceInput(
          workspaceId: wsId,
          invoiceType: InvoiceType.purchase,
          supplierId: sita.id,
          items: [
            InvoiceLineInput(
              productId: sugar.id,
              itemName: sugar.name,
              quantity: 100,
              unitPricePaisa: 20000,
            ),
          ],
          amountPaidPaisa: 2000000,
          paymentAccountId: cashAcct.id,
          issuedAt: DateTime.now(),
        ),
      );

      // 3. Sell products worth NPR 10,000 on credit to Ram (25 units @ NPR 400)
      final ramInvoice = await invPayRepo.createAndPostInvoice(
        CreateInvoiceInput(
          workspaceId: wsId,
          invoiceType: InvoiceType.sale,
          customerId: ram.id,
          items: [
            InvoiceLineInput(
              productId: sugar.id,
              itemName: sugar.name,
              quantity: 25,
              unitPricePaisa: 40000,
            ),
          ],
          amountPaidPaisa: 0,
          issuedAt: DateTime.now(),
        ),
      );

      // 4. Ram pays NPR 4,000
      await invPayRepo.recordPayment(
        RecordBusinessPaymentInput(
          workspaceId: wsId,
          invoiceId: ramInvoice.id,
          customerId: ram.id,
          accountId: cashAcct.id,
          paymentDirection: 'inbound',
          paymentMethod: 'cash',
          paymentCategory: 'customer_receipt',
          amountPaisa: 400000,
          paidAt: DateTime.now(),
          notes: 'Partial settlement from Ram',
        ),
      );

      // 5. Record business expense of NPR 2,000 in cash
      final rentCat = (await (db.select(db.categories)
                ..where((t) => t.workspaceId.equals(wsId)))
              .get())
          .first;
      await invPayRepo.recordBusinessExpense(
        RecordBusinessExpenseInput(
          workspaceId: wsId,
          accountId: cashAcct.id,
          categoryId: rentCat.id,
          amountPaisa: 200000,
          description: 'Shop utility bill',
          date: DateTime.now(),
        ),
      );

      // 6. Supplier payment of NPR 5,000 against Sita's existing payable
      await invPayRepo.recordPayment(
        RecordBusinessPaymentInput(
          workspaceId: wsId,
          supplierId: sita.id,
          accountId: cashAcct.id,
          paymentDirection: 'outbound',
          paymentMethod: 'cash',
          paymentCategory: 'supplier_payment',
          amountPaisa: 500000,
          paidAt: DateTime.now(),
          notes: 'Settled opening payable to Sita',
        ),
      );

      // Verify Inventory movements & stock (100 in - 25 out = 75 units @ NPR 200 = NPR 15,000)
      final updatedSugar = await invRepo.getProduct(wsId, sugar.id);
      expect(updatedSugar!.quantityOnHand, 75);
      expect(updatedSugar.weightedAvgCostPaisa, 20000);
      expect(updatedSugar.inventoryValuationPaisa, 1500000);

      final movements = await invRepo.listStockMovements(wsId);
      expect(movements.length, 2);

      // Verify Ram outstanding balance = NPR 6,000
      final ramAfter = await custRepo.getCustomer(wsId, ram.id);
      expect(ramAfter!.receivableBalancePaisa, 600000);

      // Verify Sita payable settled to 0
      final sitaAfter = await supRepo.getSupplier(wsId, sita.id);
      expect(sitaAfter!.payableBalancePaisa, 0);

      // Verify Cash Balance = 50,000 - 20,000 + 4,000 - 2,000 - 5,000 = NPR 27,000
      final acctsAfter =
          await settingsRepo.listBusinessPaymentAccounts(wsId);
      final cashAfter = acctsAfter
          .firstWhere((a) => a.code == BusinessAccountCodes.cashDrawer);
      expect(cashAfter.currentBalancePaisa, 2700000);

      // Verify Reports & Accrual P&L vs Cash Flow
      final range = DateRangeFilter.fromPreset(DatePeriodPreset.thisMonth);
      final bundle = await reportRepo.buildBusinessReports(
        workspaceId: wsId,
        dateRange: range,
      );

      // Sales Revenue = NPR 10,000 (not 4,000 cash received)
      expect(bundle.profitAndLoss.salesRevenuePaisa, 1000000);
      expect(bundle.profitAndLoss.costOfGoodsSoldPaisa, 500000);
      expect(bundle.profitAndLoss.grossProfitPaisa, 500000);
      expect(bundle.profitAndLoss.operatingExpensesPaisa, 200000);
      // Net Profit = 10,000 - 5,000 COGS - 2,000 Expense = NPR 3,000
      expect(bundle.profitAndLoss.netProfitPaisa, 300000);

      // Cash Flow: In = 4,000; Out = 20,000 + 2,000 + 5,000 = 27,000
      expect(bundle.totalCashInPaisa, 400000);
      expect(bundle.totalCashOutPaisa, 2700000);

      // Verify EVERY journal entry and Trial Balance balance identically
      final entries = await acctRepo.listJournalEntries(wsId);
      expect(entries.length, greaterThanOrEqualTo(5));
      for (final je in entries) {
        expect(je.isBalanced, isTrue);
        expect(je.totalDebitsPaisa, equals(je.totalCreditsPaisa));
      }
      expect(
        bundle.trialBalanceTotalDebitsPaisa,
        equals(bundle.trialBalanceTotalCreditsPaisa),
      );
      expect(bundle.trialBalanceTotalDebitsPaisa, greaterThan(0));
    });
  });

  group('Phase 4: Customers, Suppliers, Returns, Tax, Inventory & Security', () {
    test('customer & supplier ledgers track opening, invoices, returns, and payments',
        () async {
      final (db, wsId, _) = await createBusinessWorkspace(
        name: 'Pokhara Wholesale',
        openingCashPaisa: 1000000,
      );
      addTearDown(db.close);

      final settingsRepo = DriftBusinessSettingsRepository(db);
      final custRepo = DriftCustomerRepository(db);
      final supRepo = DriftSupplierRepository(db);
      final invRepo = DriftInventoryRepository(db);
      final invPayRepo = DriftInvoiceAndPaymentRepository(db);

      final cashAcct = (await settingsRepo.listBusinessPaymentAccounts(wsId))
          .firstWhere((a) => a.code == BusinessAccountCodes.cashDrawer);

      final cust = await custRepo.saveCustomer(
        SaveCustomerInput(
          workspaceId: wsId,
          name: 'Gita Mart',
          openingBalancePaisa: 100000,
          creditLimitPaisa: 2000000,
        ),
      );
      final sup = await supRepo.saveSupplier(
        SaveSupplierInput(
          workspaceId: wsId,
          name: 'Himalayan Distributors',
          openingBalancePaisa: 50000,
        ),
      );
      final rice = await invRepo.saveProduct(
        SaveProductInput(
          workspaceId: wsId,
          name: 'Basmati Rice 25kg',
          costPricePaisa: 250000,
          sellingPricePaisa: 300000,
          openingStock: 10,
          reorderLevel: 3,
        ),
      );

      // Cash + Credit sale with sales return restocking 1 unit
      final sale = await invPayRepo.createAndPostInvoice(
        CreateInvoiceInput(
          workspaceId: wsId,
          invoiceType: InvoiceType.sale,
          customerId: cust.id,
          items: [
            InvoiceLineInput(
              productId: rice.id,
              itemName: rice.name,
              quantity: 4,
              unitPricePaisa: 300000,
            ),
          ],
          amountPaidPaisa: 200000,
          paymentAccountId: cashAcct.id,
          issuedAt: DateTime.now(),
        ),
      );

      await invPayRepo.createAndPostInvoice(
        CreateInvoiceInput(
          workspaceId: wsId,
          invoiceType: InvoiceType.salesReturn,
          customerId: cust.id,
          parentInvoiceId: sale.id,
          items: [
            InvoiceLineInput(
              productId: rice.id,
              itemName: rice.name,
              quantity: 1,
              unitPricePaisa: 300000,
            ),
          ],
          amountPaidPaisa: 0,
          issuedAt: DateTime.now(),
          restockReturnedItems: true,
        ),
      );

      // Stock: 10 - 4 + 1 = 7
      final riceAfter = await invRepo.getProduct(wsId, rice.id);
      expect(riceAfter!.quantityOnHand, 7);

      // Customer balance: 1,000 opening + 12,000 sale - 2,000 paid - 3,000 return = 8,000
      final custLedger = await custRepo.getCustomerLedger(
        workspaceId: wsId,
        customerId: cust.id,
      );
      expect(custLedger.outstandingBalancePaisa, 800000);
      expect(custLedger.entries.length, 4);

      // Credit purchase + Purchase return
      final purch = await invPayRepo.createAndPostInvoice(
        CreateInvoiceInput(
          workspaceId: wsId,
          invoiceType: InvoiceType.purchase,
          supplierId: sup.id,
          items: [
            InvoiceLineInput(
              productId: rice.id,
              itemName: rice.name,
              quantity: 3,
              unitPricePaisa: 250000,
            ),
          ],
          amountPaidPaisa: 0,
          issuedAt: DateTime.now(),
        ),
      );
      await invPayRepo.createAndPostInvoice(
        CreateInvoiceInput(
          workspaceId: wsId,
          invoiceType: InvoiceType.purchaseReturn,
          supplierId: sup.id,
          parentInvoiceId: purch.id,
          items: [
            InvoiceLineInput(
              productId: rice.id,
              itemName: rice.name,
              quantity: 1,
              unitPricePaisa: 250000,
            ),
          ],
          amountPaidPaisa: 0,
          issuedAt: DateTime.now(),
        ),
      );

      final supLedger = await supRepo.getSupplierLedger(
        workspaceId: wsId,
        supplierId: sup.id,
      );
      // 500 opening + 7,500 purchase - 2,500 return = 5,500
      expect(supLedger.outstandingBalancePaisa, 550000);
    });

    test('weighted average cost (WAC), low stock alerts & negative stock protection',
        () async {
      final (db, wsId, _) = await createBusinessWorkspace(
        name: 'Lalitpur Electronics',
        openingCashPaisa: 2000000,
      );
      addTearDown(db.close);

      final settingsRepo = DriftBusinessSettingsRepository(db);
      final invRepo = DriftInventoryRepository(db);
      final supRepo = DriftSupplierRepository(db);
      final invPayRepo = DriftInvoiceAndPaymentRepository(db);

      final cashAcct = (await settingsRepo.listBusinessPaymentAccounts(wsId))
          .firstWhere((a) => a.code == BusinessAccountCodes.cashDrawer);
      final sup = await supRepo.saveSupplier(
        SaveSupplierInput(workspaceId: wsId, name: 'Tech Supplier'),
      );

      // 10 units @ 100 NPR = 1,000 NPR
      final cable = await invRepo.saveProduct(
        SaveProductInput(
          workspaceId: wsId,
          name: 'USB-C Cable',
          costPricePaisa: 10000,
          sellingPricePaisa: 25000,
          openingStock: 10,
          reorderLevel: 5,
        ),
      );

      // Buy 10 more units @ 200 NPR -> WAC should become (10*100 + 10*200) / 20 = 150 NPR
      await invPayRepo.createAndPostInvoice(
        CreateInvoiceInput(
          workspaceId: wsId,
          invoiceType: InvoiceType.purchase,
          supplierId: sup.id,
          items: [
            InvoiceLineInput(
              productId: cable.id,
              itemName: cable.name,
              quantity: 10,
              unitPricePaisa: 20000,
            ),
          ],
          amountPaidPaisa: 200000,
          paymentAccountId: cashAcct.id,
          issuedAt: DateTime.now(),
        ),
      );

      var current = await invRepo.getProduct(wsId, cable.id);
      expect(current!.quantityOnHand, 20);
      expect(current.weightedAvgCostPaisa, 15000);

      // Negative stock prevented by default
      await expectLater(
        () => invPayRepo.createAndPostInvoice(
          CreateInvoiceInput(
            workspaceId: wsId,
            invoiceType: InvoiceType.sale,
            items: [
              InvoiceLineInput(
                productId: cable.id,
                itemName: cable.name,
                quantity: 25,
                unitPricePaisa: 25000,
              ),
            ],
            amountPaidPaisa: 625000,
            paymentAccountId: cashAcct.id,
            issuedAt: DateTime.now(),
          ),
        ),
        throwsA(isA<ValidationException>()),
      );

      // Low-stock alert trigger when qty drops to <= 5
      await invPayRepo.createAndPostInvoice(
        CreateInvoiceInput(
          workspaceId: wsId,
          invoiceType: InvoiceType.sale,
          items: [
            InvoiceLineInput(
              productId: cable.id,
              itemName: cable.name,
              quantity: 16,
              unitPricePaisa: 25000,
            ),
          ],
          amountPaidPaisa: 400000,
          paymentAccountId: cashAcct.id,
          issuedAt: DateTime.now(),
        ),
      );
      current = await invRepo.getProduct(wsId, cable.id);
      expect(current!.quantityOnHand, 4);
      expect(current.isLowStock, isTrue);
    });

    test('prevents duplicate payments via idempotency keys & enforces workspace isolation',
        () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      final store = _TestMemorySecretStore();
      await LocalSeedData.seedIfEmpty(db);

      final wsRepo = DriftWorkspaceRepository(database: db, secretStore: store);
      final biz1 = await wsRepo.createWorkspace(
        ownerUserId: LocalSeedData.localUserId,
        name: 'Biz Alpha',
        type: WorkspaceType.business,
      );
      final biz2 = await wsRepo.createWorkspace(
        ownerUserId: LocalSeedData.localUserId,
        name: 'Biz Beta',
        type: WorkspaceType.business,
      );

      final custRepo = DriftCustomerRepository(db);
      final settingsRepo = DriftBusinessSettingsRepository(db);
      final invPayRepo = DriftInvoiceAndPaymentRepository(db);

      final custBiz1 = await custRepo.saveCustomer(
        SaveCustomerInput(
          workspaceId: biz1.id,
          name: 'Alpha Customer',
          openingBalancePaisa: 500000,
        ),
      );
      final cashBiz1 = (await settingsRepo.listBusinessPaymentAccounts(biz1.id))
          .firstWhere((a) => a.code == BusinessAccountCodes.cashDrawer);
      final cashBiz2 = (await settingsRepo.listBusinessPaymentAccounts(biz2.id))
          .firstWhere((a) => a.code == BusinessAccountCodes.cashDrawer);

      // Duplicate payment prevented
      await invPayRepo.recordPayment(
        RecordBusinessPaymentInput(
          workspaceId: biz1.id,
          customerId: custBiz1.id,
          accountId: cashBiz1.id,
          paymentDirection: 'inbound',
          paymentMethod: 'cash',
          paymentCategory: 'customer_receipt',
          amountPaisa: 100000,
          paidAt: DateTime.now(),
          idempotencyKey: 'unique-pay-1',
        ),
      );
      await expectLater(
        () => invPayRepo.recordPayment(
          RecordBusinessPaymentInput(
            workspaceId: biz1.id,
            customerId: custBiz1.id,
            accountId: cashBiz1.id,
            paymentDirection: 'inbound',
            paymentMethod: 'cash',
            paymentCategory: 'customer_receipt',
            amountPaisa: 100000,
            paidAt: DateTime.now(),
            idempotencyKey: 'unique-pay-1',
          ),
        ),
        throwsA(isA<DuplicateOperationException>()),
      );

      // Cross-workspace customer & account isolation rejected
      await expectLater(
        () => invPayRepo.createAndPostInvoice(
          CreateInvoiceInput(
            workspaceId: biz2.id,
            invoiceType: InvoiceType.sale,
            customerId: custBiz1.id,
            items: const [
              InvoiceLineInput(
                itemName: 'Test Item',
                quantity: 1,
                unitPricePaisa: 10000,
              ),
            ],
            amountPaidPaisa: 0,
            issuedAt: DateTime.now(),
          ),
        ),
        throwsA(isA<WorkspaceIsolationException>()),
      );
      expect(cashBiz2.currentBalancePaisa, 0);
      expect(
        await custRepo.listCustomers(LocalSeedData.personalWorkspaceId),
        isEmpty,
      );
    });

    test('Nepal tax config (PAN/VAT + 13% VAT invoice) & PDF generation succeed',
        () async {
      final (db, wsId, _) = await createBusinessWorkspace(
        name: 'Himalayan Coffee House',
        openingCashPaisa: 500000,
      );
      addTearDown(db.close);

      final settingsRepo = DriftBusinessSettingsRepository(db);
      final updatedSettings = await settingsRepo.updateSettings(
        UpdateBusinessSettingsInput(
          workspaceId: wsId,
          businessAddress: 'Thamel, Kathmandu',
          businessPhone: '9800000000',
          panNumber: '601234567',
          vatNumber: '301234567',
          defaultTaxRateBps: 1300, // 13%
          isTaxInclusive: false,
        ),
      );
      expect(updatedSettings.panNumber, '601234567');
      expect(updatedSettings.defaultTaxRateBps, 1300);

      final cashAcct = (await settingsRepo.listBusinessPaymentAccounts(wsId))
          .firstWhere((a) => a.code == BusinessAccountCodes.cashDrawer);

      final invPayRepo = DriftInvoiceAndPaymentRepository(db);
      final inv = await invPayRepo.createAndPostInvoice(
        CreateInvoiceInput(
          workspaceId: wsId,
          invoiceType: InvoiceType.sale,
          items: const [
            InvoiceLineInput(
              itemName: 'Espresso Beans 1kg',
              quantity: 2,
              unitPricePaisa: 100000, // 2 x 1,000 = 2,000
              isTaxable: true,
            ),
          ],
          taxRateBasisPoints: 1300,
          isTaxInclusive: false,
          amountPaidPaisa: 226000,
          paymentAccountId: cashAcct.id,
          issuedAt: DateTime.now(),
        ),
      );
      expect(inv.taxAmountPaisa, 26000); // 13% of 2,000 = 260
      expect(inv.totalAmountPaisa, 226000);

      final pdfBytes = await InvoicePdfService.buildInvoicePdfBytes(
        invoice: inv,
        settings: updatedSettings,
      );
      expect(pdfBytes.length, greaterThan(500));
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');

      final reportRepo = DriftBusinessReportRepository(db);
      final bundle = await reportRepo.buildBusinessReports(
        workspaceId: wsId,
        dateRange: DateRangeFilter.fromPreset(DatePeriodPreset.thisMonth),
      );
      expect(bundle.taxSummary.outputTaxCollectedPaisa, 26000);

      final reportPdf = await InvoicePdfService.buildBusinessReportPdfBytes(
        bundle: bundle,
        settings: updatedSettings,
      );
      expect(String.fromCharCodes(reportPdf.take(5)), '%PDF-');
    });

    test('persists offline business records across DB close and reopen (app restart)',
        () async {
      final dbFile = File(p.join(tempDir.path, 'offline_restart_p4.db'));
      const keyHex =
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
      final pragmaKey = EncryptionKeyService.formatRawPragmaKey(keyHex);

      // Session 1: Create workspace, customer, invoice
      final db1 = DatabaseOpener.openEncryptedFileDatabase(
        file: dbFile,
        rawPragmaKey: pragmaKey,
      );
      await LocalSeedData.seedIfEmpty(db1);
      final ws1 = await DriftWorkspaceRepository(
        database: db1,
        secretStore: _TestMemorySecretStore(),
      ).createWorkspace(
        ownerUserId: LocalSeedData.localUserId,
        name: 'Offline Hardware',
        type: WorkspaceType.business,
      );
      final cust = await DriftCustomerRepository(db1).saveCustomer(
        SaveCustomerInput(workspaceId: ws1.id, name: 'Hari Bahadur'),
      );
      await DriftInvoiceAndPaymentRepository(db1).createAndPostInvoice(
        CreateInvoiceInput(
          workspaceId: ws1.id,
          invoiceType: InvoiceType.sale,
          customerId: cust.id,
          items: const [
            InvoiceLineInput(
              itemName: 'Cement Bag',
              quantity: 5,
              unitPricePaisa: 80000,
            ),
          ],
          amountPaidPaisa: 0,
          issuedAt: DateTime.now(),
        ),
      );
      await db1.close();

      // Session 2: Reopen encrypted DB and verify persistence
      final db2 = DatabaseOpener.openEncryptedFileDatabase(
        file: dbFile,
        rawPragmaKey: pragmaKey,
      );
      addTearDown(db2.close);

      final loadedCust =
          await DriftCustomerRepository(db2).getCustomer(ws1.id, cust.id);
      expect(loadedCust, isNotNull);
      expect(loadedCust!.receivableBalancePaisa, 400000);
      final invoices = await DriftInvoiceAndPaymentRepository(db2)
          .listInvoices(workspaceId: ws1.id);
      expect(invoices.length, 1);
      expect(invoices.first.totalAmountPaisa, 400000);
    });

    test('non-destructively migrates schema v2 SQLite database to v3 preserving existing rows',
        () async {
      final migFile = File(p.join(tempDir.path, 'mig_v2_to_v3.db'));
      final raw = raw_sqlite.sqlite3.open(migFile.path);
      final nowEpoch = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;

      // Build minimal schema v2 tables matching Phase 2/3 structure before v3 columns
      raw.execute('''
        CREATE TABLE user_profiles (
          id TEXT PRIMARY KEY NOT NULL,
          full_name TEXT NOT NULL,
          email TEXT,
          phone TEXT,
          preferred_language TEXT NOT NULL DEFAULT 'en',
          is_local_only INTEGER NOT NULL DEFAULT 1,
          auth_subject_id TEXT,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          revision INTEGER NOT NULL DEFAULT 1,
          sync_status TEXT NOT NULL DEFAULT 'pending',
          deleted_at INTEGER
        );
        CREATE TABLE workspaces (
          id TEXT PRIMARY KEY NOT NULL,
          owner_user_id TEXT NOT NULL,
          name TEXT NOT NULL,
          workspace_type TEXT NOT NULL,
          business_category TEXT,
          currency_code TEXT NOT NULL DEFAULT 'NPR',
          is_default INTEGER NOT NULL DEFAULT 0,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          revision INTEGER NOT NULL DEFAULT 1,
          sync_status TEXT NOT NULL DEFAULT 'pending',
          deleted_at INTEGER
        );
        CREATE TABLE workspace_settings (
          id TEXT PRIMARY KEY NOT NULL,
          workspace_id TEXT NOT NULL,
          default_language TEXT NOT NULL DEFAULT 'en',
          currency_code TEXT NOT NULL DEFAULT 'NPR',
          app_lock_enabled INTEGER NOT NULL DEFAULT 0,
          voice_confirm_required INTEGER NOT NULL DEFAULT 1,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          revision INTEGER NOT NULL DEFAULT 1,
          sync_status TEXT NOT NULL DEFAULT 'pending'
        );
        CREATE TABLE customers (
          id TEXT PRIMARY KEY NOT NULL,
          workspace_id TEXT NOT NULL,
          name TEXT NOT NULL,
          phone TEXT,
          address TEXT,
          opening_balance_paisa INTEGER NOT NULL DEFAULT 0,
          receivable_balance_paisa INTEGER NOT NULL DEFAULT 0,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          revision INTEGER NOT NULL DEFAULT 1,
          sync_status TEXT NOT NULL DEFAULT 'pending',
          deleted_at INTEGER
        );
        CREATE TABLE suppliers (
          id TEXT PRIMARY KEY NOT NULL,
          workspace_id TEXT NOT NULL,
          name TEXT NOT NULL,
          phone TEXT,
          address TEXT,
          opening_balance_paisa INTEGER NOT NULL DEFAULT 0,
          payable_balance_paisa INTEGER NOT NULL DEFAULT 0,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          revision INTEGER NOT NULL DEFAULT 1,
          sync_status TEXT NOT NULL DEFAULT 'pending',
          deleted_at INTEGER
        );
        CREATE TABLE products (
          id TEXT PRIMARY KEY NOT NULL,
          workspace_id TEXT NOT NULL,
          sku TEXT,
          name TEXT NOT NULL,
          unit TEXT NOT NULL DEFAULT 'pcs',
          cost_price_paisa INTEGER NOT NULL DEFAULT 0,
          selling_price_paisa INTEGER NOT NULL DEFAULT 0,
          reorder_level INTEGER NOT NULL DEFAULT 5,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          revision INTEGER NOT NULL DEFAULT 1,
          sync_status TEXT NOT NULL DEFAULT 'pending',
          deleted_at INTEGER
        );
        CREATE TABLE inventory (
          id TEXT PRIMARY KEY NOT NULL,
          workspace_id TEXT NOT NULL,
          product_id TEXT NOT NULL,
          quantity_on_hand INTEGER NOT NULL DEFAULT 0,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          revision INTEGER NOT NULL DEFAULT 1,
          sync_status TEXT NOT NULL DEFAULT 'pending',
          deleted_at INTEGER
        );
        CREATE TABLE stock_movements (
          id TEXT PRIMARY KEY NOT NULL,
          workspace_id TEXT NOT NULL,
          product_id TEXT NOT NULL,
          movement_type TEXT NOT NULL,
          quantity_delta INTEGER NOT NULL,
          reference_type TEXT,
          reference_id TEXT,
          occurred_at INTEGER NOT NULL,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          revision INTEGER NOT NULL DEFAULT 1,
          sync_status TEXT NOT NULL DEFAULT 'pending',
          deleted_at INTEGER
        );
        CREATE TABLE invoices (
          id TEXT PRIMARY KEY NOT NULL,
          workspace_id TEXT NOT NULL,
          customer_id TEXT,
          supplier_id TEXT,
          invoice_number TEXT NOT NULL,
          invoice_type TEXT NOT NULL,
          total_amount_paisa INTEGER NOT NULL,
          paid_amount_paisa INTEGER NOT NULL DEFAULT 0,
          outstanding_amount_paisa INTEGER NOT NULL DEFAULT 0,
          status TEXT NOT NULL DEFAULT 'posted',
          issued_at INTEGER NOT NULL,
          due_at INTEGER,
          idempotency_key TEXT NOT NULL,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          revision INTEGER NOT NULL DEFAULT 1,
          sync_status TEXT NOT NULL DEFAULT 'pending',
          deleted_at INTEGER
        );
        CREATE TABLE invoice_items (
          id TEXT PRIMARY KEY NOT NULL,
          workspace_id TEXT NOT NULL,
          invoice_id TEXT NOT NULL,
          product_id TEXT,
          item_name TEXT NOT NULL,
          quantity INTEGER NOT NULL,
          unit_price_paisa INTEGER NOT NULL,
          line_total_paisa INTEGER NOT NULL,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          revision INTEGER NOT NULL DEFAULT 1,
          sync_status TEXT NOT NULL DEFAULT 'pending',
          deleted_at INTEGER
        );
        CREATE TABLE payments (
          id TEXT PRIMARY KEY NOT NULL,
          workspace_id TEXT NOT NULL,
          invoice_id TEXT,
          customer_id TEXT,
          supplier_id TEXT,
          account_id TEXT NOT NULL,
          payment_direction TEXT NOT NULL,
          amount_paisa INTEGER NOT NULL,
          paid_at INTEGER NOT NULL,
          notes TEXT,
          idempotency_key TEXT NOT NULL,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          revision INTEGER NOT NULL DEFAULT 1,
          sync_status TEXT NOT NULL DEFAULT 'pending',
          deleted_at INTEGER
        );
        CREATE TABLE transactions (
          id TEXT PRIMARY KEY NOT NULL,
          workspace_id TEXT NOT NULL,
          account_id TEXT NOT NULL,
          transaction_type TEXT NOT NULL,
          amount_paisa INTEGER NOT NULL,
          status TEXT NOT NULL DEFAULT 'posted'
        );
        CREATE TABLE journal_entries (
          id TEXT PRIMARY KEY NOT NULL,
          workspace_id TEXT NOT NULL,
          description TEXT NOT NULL,
          status TEXT NOT NULL DEFAULT 'posted'
        );
        CREATE TABLE journal_lines (
          id TEXT PRIMARY KEY NOT NULL,
          journal_entry_id TEXT NOT NULL,
          account_id TEXT NOT NULL,
          debit_amount_paisa INTEGER NOT NULL DEFAULT 0,
          credit_amount_paisa INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE device_registry (
          id TEXT PRIMARY KEY NOT NULL,
          user_id TEXT NOT NULL,
          device_name TEXT NOT NULL,
          platform TEXT NOT NULL,
          last_seen_at INTEGER NOT NULL,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          sync_status TEXT NOT NULL DEFAULT 'pending'
        );
        CREATE TABLE documents (
          id TEXT PRIMARY KEY NOT NULL,
          workspace_id TEXT NOT NULL,
          linked_entity_type TEXT NOT NULL,
          linked_entity_id TEXT NOT NULL,
          file_name TEXT NOT NULL,
          mime_type TEXT NOT NULL,
          local_private_path TEXT NOT NULL,
          sha256_checksum TEXT NOT NULL,
          size_bytes INTEGER NOT NULL,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          revision INTEGER NOT NULL DEFAULT 1,
          sync_status TEXT NOT NULL DEFAULT 'pending',
          deleted_at INTEGER
        );
      ''');

      raw.execute(
        "INSERT INTO workspaces (id, owner_user_id, name, workspace_type, created_at, updated_at) VALUES ('ws-v2', 'u1', 'Legacy Shop', 'business', $nowEpoch, $nowEpoch)",
      );
      raw.execute(
        "INSERT INTO workspace_settings (id, workspace_id, created_at, updated_at) VALUES ('set-v2', 'ws-v2', $nowEpoch, $nowEpoch)",
      );
      raw.execute(
        "INSERT INTO customers (id, workspace_id, name, receivable_balance_paisa, created_at, updated_at) VALUES ('cust-v2', 'ws-v2', 'Legacy Customer', 125000, $nowEpoch, $nowEpoch)",
      );
      raw.execute('PRAGMA user_version = 2;');
      raw.close();

      // Reopen via Drift AppDatabase (v3) -> triggers onUpgrade(from: 2, to: 3)
      final upgradedDb = AppDatabase(NativeDatabase(migFile));
      addTearDown(upgradedDb.close);

      final migratedCust = await DriftCustomerRepository(upgradedDb)
          .getCustomer('ws-v2', 'cust-v2');
      expect(migratedCust, isNotNull);
      expect(migratedCust!.name, 'Legacy Customer');
      expect(migratedCust.receivableBalancePaisa, 125000);
      expect(migratedCust.isArchived, isFalse);

      final versionCheck =
          await upgradedDb.customSelect('PRAGMA user_version').getSingle();
      expect(
        versionCheck.data.values.first,
        AppConstants.databaseSchemaVersion,
      );
    });
  });

  group('Phase 4: Business UI Integration', () {
    testWidgets('BusinessDashboardScreen renders live SQLite Small Shop balance',
        (tester) async {
      final db = DatabaseOpener.openInMemoryDatabase();
      await LocalSeedData.seedIfEmpty(db);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            secretStoreProvider.overrideWithValue(_TestMemorySecretStore()),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const BusinessDashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Small Shop'), findsOneWidget);
      expect(find.text('Business Overview'), findsOneWidget);
      expect(find.text('रू 2,45,000'), findsOneWidget);
      expect(find.text('Customers'), findsOneWidget);
      expect(find.text('Suppliers'), findsOneWidget);
      expect(find.text('Udhaar Due'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
      await db.close();
    });
  });
}
