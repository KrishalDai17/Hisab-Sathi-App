import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/business_models.dart';
import '../domain/business_repositories.dart';

class DriftCustomerRepository implements CustomerRepository {
  DriftCustomerRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<CustomerModel>> listCustomers(
    String workspaceId, {
    bool includeArchived = false,
    String? searchQuery,
  }) async {
    final rows = await (_db.select(_db.customers)
          ..where((t) {
            var expr = t.workspaceId.equals(workspaceId) & t.deletedAt.isNull();
            if (!includeArchived) {
              expr = expr & t.isArchived.equals(false);
            }
            final q = searchQuery?.trim().toLowerCase();
            if (q != null && q.isNotEmpty) {
              expr = expr &
                  (t.name.lower().contains(q) | t.phone.lower().contains(q));
            }
            return expr;
          })
          ..orderBy([
            (t) => OrderingTerm.desc(t.receivableBalancePaisa),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .get();
    return rows.map(_mapCustomer).toList();
  }

  @override
  Future<CustomerModel?> getCustomer(
    String workspaceId,
    String customerId,
  ) async {
    final row = await (_db.select(_db.customers)
          ..where(
            (t) =>
                t.id.equals(customerId) &
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    return row == null ? null : _mapCustomer(row);
  }

  @override
  Future<CustomerModel> saveCustomer(SaveCustomerInput input) async {
    final trimmed = input.name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationException('Customer name is required.');
    }
    if (input.openingBalancePaisa < 0) {
      throw const ValidationException(
        'Opening balance cannot be negative.',
      );
    }
    final now = DateTime.now().toUtc();
    late String customerId;

    await _db.transaction(() async {
      if (input.id == null) {
        customerId = IdGenerator.nextUuid();
        await _db.into(_db.customers).insert(
              CustomersCompanion.insert(
                id: customerId,
                workspaceId: input.workspaceId,
                name: trimmed,
                phone: Value(input.phone?.trim()),
                address: Value(input.address?.trim()),
                email: Value(input.email?.trim()),
                openingBalancePaisa: Value(input.openingBalancePaisa),
                receivableBalancePaisa: Value(input.openingBalancePaisa),
                creditLimitPaisa: Value(input.creditLimitPaisa),
                notes: Value(input.notes?.trim()),
                createdAt: now,
                updatedAt: now,
              ),
            );
        await _db.into(_db.syncQueue).insert(
              SyncQueueCompanion.insert(
                id: IdGenerator.nextUuid(),
                workspaceId: input.workspaceId,
                entityType: 'customer',
                entityId: customerId,
                operation: 'insert',
                payloadJson: jsonEncode({'id': customerId, 'name': trimmed}),
                idempotencyKey: 'cust-create-$customerId',
                createdAt: now,
                updatedAt: now,
              ),
            );
      } else {
        customerId = input.id!;
        final existing = await (_db.select(_db.customers)
              ..where(
                (t) =>
                    t.id.equals(customerId) &
                    t.workspaceId.equals(input.workspaceId),
              ))
            .getSingleOrNull();
        if (existing == null) {
          throw NotFoundException('Customer $customerId not found.');
        }
        final nextRev = existing.revision + 1;
        await (_db.update(_db.customers)..where((t) => t.id.equals(customerId)))
            .write(
          CustomersCompanion(
            name: Value(trimmed),
            phone: Value(input.phone?.trim()),
            address: Value(input.address?.trim()),
            email: Value(input.email?.trim()),
            creditLimitPaisa: Value(input.creditLimitPaisa),
            notes: Value(input.notes?.trim()),
            updatedAt: Value(now),
            revision: Value(nextRev),
            syncStatus: Value(SyncStatus.pending.value),
          ),
        );
      }
    });

    return (await getCustomer(input.workspaceId, customerId))!;
  }

  @override
  Future<void> setArchived({
    required String workspaceId,
    required String customerId,
    required bool archived,
  }) async {
    final existing = await getCustomer(workspaceId, customerId);
    if (existing == null) {
      throw NotFoundException('Customer $customerId not found.');
    }
    await (_db.update(_db.customers)..where((t) => t.id.equals(customerId)))
        .write(
      CustomersCompanion(
        isArchived: Value(archived),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  @override
  Future<CustomerLedgerSummary> getCustomerLedger({
    required String workspaceId,
    required String customerId,
  }) async {
    final customer = await getCustomer(workspaceId, customerId);
    if (customer == null) {
      throw NotFoundException('Customer $customerId not found.');
    }

    final invoices = await (_db.select(_db.invoices)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.customerId.equals(customerId) &
                t.deletedAt.isNull() &
                t.status.isNotIn(['draft', 'cancelled']),
          ))
        .get();

    final payments = await (_db.select(_db.payments)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.customerId.equals(customerId) &
                t.deletedAt.isNull(),
          ))
        .get();

    final rawEntries = <({
      DateTime date,
      String id,
      String type,
      String title,
      String? ref,
      int debit,
      int credit,
      String? notes,
    })>[];

    if (customer.openingBalancePaisa > 0) {
      rawEntries.add((
        date: customer.createdAt,
        id: 'open-${customer.id}',
        type: 'opening',
        title: 'Opening Receivable Balance',
        ref: null,
        debit: customer.openingBalancePaisa,
        credit: 0,
        notes: null,
      ));
    }

    var totalSales = 0;
    var totalReturns = 0;
    for (final inv in invoices) {
      if (inv.invoiceType == InvoiceType.sale.value) {
        totalSales += inv.totalAmountPaisa;
        rawEntries.add((
          date: inv.issuedAt,
          id: inv.id,
          type: 'invoice',
          title: 'Sales Invoice ${inv.invoiceNumber}',
          ref: inv.invoiceNumber,
          debit: inv.totalAmountPaisa,
          credit: 0,
          notes: inv.notes,
        ));
      } else if (inv.invoiceType == InvoiceType.salesReturn.value) {
        totalReturns += inv.totalAmountPaisa;
        rawEntries.add((
          date: inv.issuedAt,
          id: inv.id,
          type: 'return',
          title: 'Sales Return ${inv.invoiceNumber}',
          ref: inv.invoiceNumber,
          debit: 0,
          credit: inv.totalAmountPaisa,
          notes: inv.notes,
        ));
      }
    }

    var totalPayments = 0;
    for (final pmt in payments) {
      totalPayments += pmt.amountPaisa;
      rawEntries.add((
        date: pmt.paidAt,
        id: pmt.id,
        type: 'payment',
        title: 'Payment Received (${pmt.paymentMethod.toUpperCase()})',
        ref: null,
        debit: 0,
        credit: pmt.amountPaisa,
        notes: pmt.notes,
      ));
    }

    rawEntries.sort((a, b) => a.date.compareTo(b.date));
    var running = 0;
    final ledger = <PartyLedgerItem>[];
    for (final item in rawEntries) {
      running += item.debit - item.credit;
      ledger.add(
        PartyLedgerItem(
          id: item.id,
          date: item.date,
          entryType: item.type,
          title: item.title,
          referenceNumber: item.ref,
          debitPaisa: item.debit,
          creditPaisa: item.credit,
          runningBalancePaisa: running,
          notes: item.notes,
        ),
      );
    }

    return CustomerLedgerSummary(
      customer: customer,
      totalSalesPaisa: totalSales,
      totalPaymentsReceivedPaisa: totalPayments,
      totalReturnsPaisa: totalReturns,
      outstandingBalancePaisa: customer.receivableBalancePaisa,
      entries: ledger.reversed.toList(),
    );
  }

  CustomerModel _mapCustomer(CustomerRow r) => CustomerModel(
        id: r.id,
        workspaceId: r.workspaceId,
        name: r.name,
        phone: r.phone,
        address: r.address,
        email: r.email,
        openingBalancePaisa: r.openingBalancePaisa,
        receivableBalancePaisa: r.receivableBalancePaisa,
        creditLimitPaisa: r.creditLimitPaisa,
        isArchived: r.isArchived,
        notes: r.notes,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
      );
}

class DriftSupplierRepository implements SupplierRepository {
  DriftSupplierRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<SupplierModel>> listSuppliers(
    String workspaceId, {
    bool includeArchived = false,
    String? searchQuery,
  }) async {
    final rows = await (_db.select(_db.suppliers)
          ..where((t) {
            var expr = t.workspaceId.equals(workspaceId) & t.deletedAt.isNull();
            if (!includeArchived) {
              expr = expr & t.isArchived.equals(false);
            }
            final q = searchQuery?.trim().toLowerCase();
            if (q != null && q.isNotEmpty) {
              expr = expr &
                  (t.name.lower().contains(q) | t.phone.lower().contains(q));
            }
            return expr;
          })
          ..orderBy([
            (t) => OrderingTerm.desc(t.payableBalancePaisa),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .get();
    return rows.map(_mapSupplier).toList();
  }

  @override
  Future<SupplierModel?> getSupplier(
    String workspaceId,
    String supplierId,
  ) async {
    final row = await (_db.select(_db.suppliers)
          ..where(
            (t) =>
                t.id.equals(supplierId) &
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    return row == null ? null : _mapSupplier(row);
  }

  @override
  Future<SupplierModel> saveSupplier(SaveSupplierInput input) async {
    final trimmed = input.name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationException('Supplier name is required.');
    }
    if (input.openingBalancePaisa < 0) {
      throw const ValidationException(
        'Opening balance cannot be negative.',
      );
    }

    final now = DateTime.now().toUtc();
    late String supplierId;

    await _db.transaction(() async {
      if (input.id == null) {
        supplierId = IdGenerator.nextUuid();
        await _db.into(_db.suppliers).insert(
              SuppliersCompanion.insert(
                id: supplierId,
                workspaceId: input.workspaceId,
                name: trimmed,
                phone: Value(input.phone?.trim()),
                address: Value(input.address?.trim()),
                email: Value(input.email?.trim()),
                openingBalancePaisa: Value(input.openingBalancePaisa),
                payableBalancePaisa: Value(input.openingBalancePaisa),
                notes: Value(input.notes?.trim()),
                createdAt: now,
                updatedAt: now,
              ),
            );
      } else {
        supplierId = input.id!;
        final existing = await (_db.select(_db.suppliers)
              ..where(
                (t) =>
                    t.id.equals(supplierId) &
                    t.workspaceId.equals(input.workspaceId),
              ))
            .getSingleOrNull();
        if (existing == null) {
          throw NotFoundException('Supplier $supplierId not found.');
        }
        await (_db.update(_db.suppliers)..where((t) => t.id.equals(supplierId)))
            .write(
          SuppliersCompanion(
            name: Value(trimmed),
            phone: Value(input.phone?.trim()),
            address: Value(input.address?.trim()),
            email: Value(input.email?.trim()),
            notes: Value(input.notes?.trim()),
            updatedAt: Value(now),
            revision: Value(existing.revision + 1),
            syncStatus: Value(SyncStatus.pending.value),
          ),
        );
      }
    });

    return (await getSupplier(input.workspaceId, supplierId))!;
  }

  @override
  Future<void> setArchived({
    required String workspaceId,
    required String supplierId,
    required bool archived,
  }) async {
    final existing = await getSupplier(workspaceId, supplierId);
    if (existing == null) {
      throw NotFoundException('Supplier $supplierId not found.');
    }
    await (_db.update(_db.suppliers)..where((t) => t.id.equals(supplierId)))
        .write(
      SuppliersCompanion(
        isArchived: Value(archived),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  @override
  Future<SupplierLedgerSummary> getSupplierLedger({
    required String workspaceId,
    required String supplierId,
  }) async {
    final supplier = await getSupplier(workspaceId, supplierId);
    if (supplier == null) {
      throw NotFoundException('Supplier $supplierId not found.');
    }

    final invoices = await (_db.select(_db.invoices)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.supplierId.equals(supplierId) &
                t.deletedAt.isNull() &
                t.status.isNotIn(['draft', 'cancelled']),
          ))
        .get();

    final payments = await (_db.select(_db.payments)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.supplierId.equals(supplierId) &
                t.deletedAt.isNull(),
          ))
        .get();

    final rawEntries = <({
      DateTime date,
      String id,
      String type,
      String title,
      String? ref,
      int debit,
      int credit,
      String? notes,
    })>[];

    if (supplier.openingBalancePaisa > 0) {
      rawEntries.add((
        date: supplier.createdAt,
        id: 'open-${supplier.id}',
        type: 'opening',
        title: 'Opening Payable Balance',
        ref: null,
        debit: 0,
        credit: supplier.openingBalancePaisa,
        notes: null,
      ));
    }

    var totalPurchases = 0;
    var totalReturns = 0;
    for (final inv in invoices) {
      if (inv.invoiceType == InvoiceType.purchase.value) {
        totalPurchases += inv.totalAmountPaisa;
        rawEntries.add((
          date: inv.issuedAt,
          id: inv.id,
          type: 'invoice',
          title: 'Purchase ${inv.invoiceNumber}',
          ref: inv.invoiceNumber,
          debit: 0,
          credit: inv.totalAmountPaisa,
          notes: inv.notes,
        ));
      } else if (inv.invoiceType == InvoiceType.purchaseReturn.value) {
        totalReturns += inv.totalAmountPaisa;
        rawEntries.add((
          date: inv.issuedAt,
          id: inv.id,
          type: 'return',
          title: 'Purchase Return ${inv.invoiceNumber}',
          ref: inv.invoiceNumber,
          debit: inv.totalAmountPaisa,
          credit: 0,
          notes: inv.notes,
        ));
      }
    }

    var totalPayments = 0;
    for (final pmt in payments) {
      totalPayments += pmt.amountPaisa;
      rawEntries.add((
        date: pmt.paidAt,
        id: pmt.id,
        type: 'payment',
        title: 'Payment Made (${pmt.paymentMethod.toUpperCase()})',
        ref: null,
        debit: pmt.amountPaisa,
        credit: 0,
        notes: pmt.notes,
      ));
    }

    rawEntries.sort((a, b) => a.date.compareTo(b.date));
    var running = 0;
    final ledger = <PartyLedgerItem>[];
    for (final item in rawEntries) {
      running += item.credit - item.debit;
      ledger.add(
        PartyLedgerItem(
          id: item.id,
          date: item.date,
          entryType: item.type,
          title: item.title,
          referenceNumber: item.ref,
          debitPaisa: item.debit,
          creditPaisa: item.credit,
          runningBalancePaisa: running,
          notes: item.notes,
        ),
      );
    }

    return SupplierLedgerSummary(
      supplier: supplier,
      totalPurchasesPaisa: totalPurchases,
      totalPaymentsMadePaisa: totalPayments,
      totalReturnsPaisa: totalReturns,
      outstandingBalancePaisa: supplier.payableBalancePaisa,
      entries: ledger.reversed.toList(),
    );
  }

  SupplierModel _mapSupplier(SupplierRow r) => SupplierModel(
        id: r.id,
        workspaceId: r.workspaceId,
        name: r.name,
        phone: r.phone,
        address: r.address,
        email: r.email,
        openingBalancePaisa: r.openingBalancePaisa,
        payableBalancePaisa: r.payableBalancePaisa,
        isArchived: r.isArchived,
        notes: r.notes,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
      );
}
