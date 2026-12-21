import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../../personal_finance/domain/finance_models.dart';
import '../domain/business_models.dart';
import '../domain/business_repositories.dart';
import 'drift_business_settings_repository.dart';

class _ComputedInvoiceLine {
  const _ComputedInvoiceLine({
    required this.input,
    required this.netBasePaisa,
    required this.taxAmountPaisa,
    required this.lineTotalPaisa,
    required this.unitCostPaisa,
    required this.cogsTotalPaisa,
  });

  final InvoiceLineInput input;
  final int netBasePaisa;
  final int taxAmountPaisa;
  final int lineTotalPaisa;
  final int unitCostPaisa;
  final int cogsTotalPaisa;
}

class _JournalDraftLine {
  const _JournalDraftLine({
    required this.accountId,
    this.debitPaisa = 0,
    this.creditPaisa = 0,
    this.memo,
  });

  final String accountId;
  final int debitPaisa;
  final int creditPaisa;
  final String? memo;
}

class DriftInvoiceAndPaymentRepository implements InvoiceAndPaymentRepository {
  DriftInvoiceAndPaymentRepository(this._db);

  final AppDatabase _db;

  @override
  Future<InvoiceModel> createAndPostInvoice(CreateInvoiceInput input) async {
    if (input.items.isEmpty) {
      throw const ValidationException('Add at least one line item.');
    }
    if (input.invoiceDiscountPaisa < 0) {
      throw const ValidationException('Discount cannot be negative.');
    }
    if (input.taxRateBasisPoints < 0) {
      throw const ValidationException('Tax rate cannot be negative.');
    }
    if (input.amountPaidPaisa < 0) {
      throw const ValidationException('Paid amount cannot be negative.');
    }

    final settingsRepo = DriftBusinessSettingsRepository(_db);
    await settingsRepo.ensureBusinessWorkspaceProvisioned(input.workspaceId);
    final settings = await settingsRepo.getSettings(input.workspaceId);

    final idempotencyKey =
        input.idempotencyKey ?? IdGenerator.idempotencyKey('inv');

    late String createdInvoiceId;

    await _db.transaction(() async {
      final dup = await (_db.select(_db.invoices)
            ..where(
              (t) =>
                  t.workspaceId.equals(input.workspaceId) &
                  t.idempotencyKey.equals(idempotencyKey),
            ))
          .getSingleOrNull();
      if (dup != null) {
        throw const DuplicateOperationException(
          'Duplicate invoice detected. This document was already saved.',
        );
      }

      final now = DateTime.now().toUtc();
      final invoiceId = IdGenerator.nextUuid();
      createdInvoiceId = invoiceId;

      if (input.customerId != null) {
        final cust = await (_db.select(_db.customers)
              ..where(
                (t) =>
                    t.id.equals(input.customerId!) &
                    t.workspaceId.equals(input.workspaceId) &
                    t.deletedAt.isNull(),
              ))
            .getSingleOrNull();
        if (cust == null) {
          throw const WorkspaceIsolationException(
            'Selected customer does not belong to this business workspace.',
          );
        }
      }

      if (input.supplierId != null) {
        final sup = await (_db.select(_db.suppliers)
              ..where(
                (t) =>
                    t.id.equals(input.supplierId!) &
                    t.workspaceId.equals(input.workspaceId) &
                    t.deletedAt.isNull(),
              ))
            .getSingleOrNull();
        if (sup == null) {
          throw const WorkspaceIsolationException(
            'Selected supplier does not belong to this business workspace.',
          );
        }
      }

      // Compute exact integer paisa totals.
      var linesSubtotal = 0;
      var taxableLinesSubtotal = 0;
      for (final line in input.items) {
        if (line.quantity <= 0) {
          throw ValidationException(
            'Quantity for "${line.itemName}" must be positive.',
          );
        }
        if (line.unitPricePaisa < 0 || line.discountPaisa < 0) {
          throw ValidationException(
            'Amounts for "${line.itemName}" cannot be negative.',
          );
        }
        final gross = line.quantity * line.unitPricePaisa;
        final net = gross - line.discountPaisa;
        if (net < 0) {
          throw ValidationException(
            'Line discount exceeds item total for "${line.itemName}".',
          );
        }
        linesSubtotal += net;
        if (line.isTaxable) {
          taxableLinesSubtotal += net;
        }
      }

      if (input.invoiceDiscountPaisa > linesSubtotal) {
        throw const ValidationException(
          'Invoice discount cannot exceed subtotal.',
        );
      }

      final afterDiscountBase = linesSubtotal - input.invoiceDiscountPaisa;
      final taxableBase = linesSubtotal == 0
          ? 0
          : taxableLinesSubtotal -
              ((input.invoiceDiscountPaisa * taxableLinesSubtotal +
                      (linesSubtotal ~/ 2)) ~/
                  linesSubtotal);

      int taxAmountPaisa = 0;
      if (input.taxRateBasisPoints > 0 && taxableBase > 0) {
        if (input.isTaxInclusive) {
          taxAmountPaisa = (taxableBase * input.taxRateBasisPoints +
                  ((10000 + input.taxRateBasisPoints) ~/ 2)) ~/
              (10000 + input.taxRateBasisPoints);
        } else {
          taxAmountPaisa =
              (taxableBase * input.taxRateBasisPoints + 5000) ~/ 10000;
        }
      }

      final totalAmountPaisa = input.isTaxInclusive
          ? afterDiscountBase
          : afterDiscountBase + taxAmountPaisa;

      if (totalAmountPaisa <= 0) {
        throw const ValidationException(
          'Invoice total must be greater than NPR 0.',
        );
      }

      final paidNow = input.saveAsDraft ? 0 : input.amountPaidPaisa;
      if (paidNow > totalAmountPaisa) {
        throw const ValidationException(
          'Paid amount cannot exceed invoice total.',
        );
      }
      final outstanding = totalAmountPaisa - paidNow;

      if (!input.saveAsDraft && outstanding > 0) {
        if ((input.invoiceType == InvoiceType.sale ||
                input.invoiceType == InvoiceType.salesReturn) &&
            input.customerId == null) {
          throw const ValidationException(
            'Please select a customer for credit or partial-payment sales.',
          );
        }
        if ((input.invoiceType == InvoiceType.purchase ||
                input.invoiceType == InvoiceType.purchaseReturn) &&
            input.supplierId == null) {
          throw const ValidationException(
            'Please select a supplier for credit or partial-payment purchases.',
          );
        }
      }

      final invoiceNumber = await _nextInvoiceNumber(
        workspaceId: input.workspaceId,
        type: input.invoiceType,
      );

      final InvoiceStatus status;
      if (input.saveAsDraft) {
        status = InvoiceStatus.draft;
      } else if (outstanding == 0) {
        status = InvoiceStatus.paid;
      } else if (paidNow > 0) {
        status = InvoiceStatus.partiallyPaid;
      } else {
        status = InvoiceStatus.unpaid;
      }

      await _db.into(_db.invoices).insert(
            InvoicesCompanion.insert(
              id: invoiceId,
              workspaceId: input.workspaceId,
              customerId: Value(input.customerId),
              supplierId: Value(input.supplierId),
              invoiceNumber: invoiceNumber,
              invoiceType: input.invoiceType.value,
              subtotalPaisa: Value(linesSubtotal),
              discountPaisa: Value(input.invoiceDiscountPaisa),
              taxAmountPaisa: Value(taxAmountPaisa),
              taxRateBasisPoints: Value(input.taxRateBasisPoints),
              isTaxInclusive: Value(input.isTaxInclusive),
              totalAmountPaisa: totalAmountPaisa,
              paidAmountPaisa: Value(paidNow),
              outstandingAmountPaisa: Value(outstanding),
              status: Value(status.value),
              notes: Value(input.notes?.trim()),
              paymentTerms: Value(input.paymentTerms?.trim()),
              parentInvoiceId: Value(input.parentInvoiceId),
              issuedAt: input.issuedAt.toUtc(),
              dueAt: Value(input.dueAt?.toUtc()),
              idempotencyKey: idempotencyKey,
              createdAt: now,
              updatedAt: now,
            ),
          );

      final computedLines = <_ComputedInvoiceLine>[];
      for (final line in input.items) {
        final netBase = line.quantity * line.unitPricePaisa - line.discountPaisa;
        int lineTax = 0;
        if (input.taxRateBasisPoints > 0 && line.isTaxable && netBase > 0) {
          if (input.isTaxInclusive) {
            lineTax = (netBase * input.taxRateBasisPoints +
                    ((10000 + input.taxRateBasisPoints) ~/ 2)) ~/
                (10000 + input.taxRateBasisPoints);
          } else {
            lineTax = (netBase * input.taxRateBasisPoints + 5000) ~/ 10000;
          }
        }
        final lineTotal =
            input.isTaxInclusive ? netBase : netBase + lineTax;

        var unitCostPaisa = 0;
        if (line.productId != null) {
          final product = await (_db.select(_db.products)
                ..where(
                  (t) =>
                      t.id.equals(line.productId!) &
                      t.workspaceId.equals(input.workspaceId) &
                      t.deletedAt.isNull(),
                ))
              .getSingleOrNull();
          if (product == null) {
            throw const WorkspaceIsolationException(
              'Selected product does not belong to this workspace.',
            );
          }
          final inv = await (_db.select(_db.inventory)
                ..where(
                  (t) =>
                      t.workspaceId.equals(input.workspaceId) &
                      t.productId.equals(product.id),
                ))
              .getSingleOrNull();
          unitCostPaisa = inv?.weightedAvgCostPaisa ?? product.costPricePaisa;
        }

        computedLines.add(
          _ComputedInvoiceLine(
            input: line,
            netBasePaisa: netBase,
            taxAmountPaisa: lineTax,
            lineTotalPaisa: lineTotal,
            unitCostPaisa: unitCostPaisa,
            cogsTotalPaisa: unitCostPaisa * line.quantity,
          ),
        );
      }

      for (final cl in computedLines) {
        await _db.into(_db.invoiceItems).insert(
              InvoiceItemsCompanion.insert(
                id: IdGenerator.nextUuid(),
                workspaceId: input.workspaceId,
                invoiceId: invoiceId,
                productId: Value(cl.input.productId),
                itemName: cl.input.itemName.trim(),
                quantity: cl.input.quantity,
                unitPricePaisa: cl.input.unitPricePaisa,
                discountPaisa: Value(cl.input.discountPaisa),
                taxAmountPaisa: Value(cl.taxAmountPaisa),
                isTaxable: Value(cl.input.isTaxable),
                costPriceAtSalePaisa: Value(cl.unitCostPaisa),
                lineTotalPaisa: cl.lineTotalPaisa,
                createdAt: now,
                updatedAt: now,
              ),
            );
      }

      if (!input.saveAsDraft) {
        await _applyInvoiceInventoryAndAccounting(
          workspaceId: input.workspaceId,
          invoiceId: invoiceId,
          invoiceNumber: invoiceNumber,
          invoiceType: input.invoiceType,
          customerId: input.customerId,
          supplierId: input.supplierId,
          parentInvoiceId: input.parentInvoiceId,
          totalAmountPaisa: totalAmountPaisa,
          taxAmountPaisa: taxAmountPaisa,
          isTaxInclusive: input.isTaxInclusive,
          paidNowPaisa: paidNow,
          outstandingPaisa: outstanding,
          paymentAccountId: input.paymentAccountId,
          paymentMethod: input.paymentMethod,
          issuedAt: input.issuedAt.toUtc(),
          lines: computedLines,
          allowNegativeStock: settings.allowNegativeStock,
          restockReturnedItems: input.restockReturnedItems,
          idempotencyKey: idempotencyKey,
          now: now,
        );
      } else {
        await _db.into(_db.auditLogs).insert(
              AuditLogsCompanion.insert(
                id: IdGenerator.nextUuid(),
                workspaceId: input.workspaceId,
                entityType: 'invoice',
                entityId: invoiceId,
                action: 'draft',
                newSummary: jsonEncode({
                  'invoice_number': invoiceNumber,
                  'type': input.invoiceType.value,
                  'total_paisa': totalAmountPaisa,
                }),
                createdAt: now,
              ),
            );
      }
    });

    return (await getInvoice(input.workspaceId, createdInvoiceId))!;
  }

  @override
  Future<InvoiceModel> confirmDraftInvoice({
    required String workspaceId,
    required String invoiceId,
    int amountPaidPaisa = 0,
    String? paymentAccountId,
    String paymentMethod = 'cash',
  }) async {
    if (amountPaidPaisa < 0) {
      throw const ValidationException('Paid amount cannot be negative.');
    }

    final settingsRepo = DriftBusinessSettingsRepository(_db);
    await settingsRepo.ensureBusinessWorkspaceProvisioned(workspaceId);
    final settings = await settingsRepo.getSettings(workspaceId);

    await _db.transaction(() async {
      final inv = await (_db.select(_db.invoices)
            ..where(
              (t) =>
                  t.id.equals(invoiceId) &
                  t.workspaceId.equals(workspaceId) &
                  t.deletedAt.isNull(),
            ))
          .getSingleOrNull();
      if (inv == null) {
        throw NotFoundException('Invoice $invoiceId not found.');
      }
      if (inv.status != InvoiceStatus.draft.value) {
        throw const ImmutableRecordException(
          'Only draft invoices can be confirmed.',
        );
      }
      if (amountPaidPaisa > inv.totalAmountPaisa) {
        throw const ValidationException(
          'Paid amount cannot exceed invoice total.',
        );
      }

      final type = InvoiceType.fromValue(inv.invoiceType);
      final outstanding = inv.totalAmountPaisa - amountPaidPaisa;
      if (outstanding > 0) {
        if ((type == InvoiceType.sale || type == InvoiceType.salesReturn) &&
            inv.customerId == null) {
          throw const ValidationException(
            'Customer is required for credit or partial-payment sales.',
          );
        }
        if ((type == InvoiceType.purchase ||
                type == InvoiceType.purchaseReturn) &&
            inv.supplierId == null) {
          throw const ValidationException(
            'Supplier is required for credit or partial-payment purchases.',
          );
        }
      }

      final itemRows = await (_db.select(_db.invoiceItems)
            ..where(
              (t) => t.invoiceId.equals(invoiceId) & t.deletedAt.isNull(),
            ))
          .get();

      final computedLines = <_ComputedInvoiceLine>[];
      for (final item in itemRows) {
        var unitCost = item.costPriceAtSalePaisa;
        if (item.productId != null) {
          final invStock = await (_db.select(_db.inventory)
                ..where(
                  (t) =>
                      t.workspaceId.equals(workspaceId) &
                      t.productId.equals(item.productId!),
                ))
              .getSingleOrNull();
          if (invStock != null) {
            unitCost = invStock.weightedAvgCostPaisa;
          }
        }
        final netBase = item.quantity * item.unitPricePaisa - item.discountPaisa;
        computedLines.add(
          _ComputedInvoiceLine(
            input: InvoiceLineInput(
              productId: item.productId,
              itemName: item.itemName,
              quantity: item.quantity,
              unitPricePaisa: item.unitPricePaisa,
              discountPaisa: item.discountPaisa,
              isTaxable: item.isTaxable,
            ),
            netBasePaisa: netBase,
            taxAmountPaisa: item.taxAmountPaisa,
            lineTotalPaisa: item.lineTotalPaisa,
            unitCostPaisa: unitCost,
            cogsTotalPaisa: unitCost * item.quantity,
          ),
        );
      }

      final nextStatus = outstanding == 0
          ? InvoiceStatus.paid
          : (amountPaidPaisa > 0
              ? InvoiceStatus.partiallyPaid
              : InvoiceStatus.unpaid);
      final now = DateTime.now().toUtc();

      await (_db.update(_db.invoices)..where((t) => t.id.equals(invoiceId)))
          .write(
        InvoicesCompanion(
          paidAmountPaisa: Value(amountPaidPaisa),
          outstandingAmountPaisa: Value(outstanding),
          status: Value(nextStatus.value),
          updatedAt: Value(now),
          revision: Value(inv.revision + 1),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );

      await _applyInvoiceInventoryAndAccounting(
        workspaceId: workspaceId,
        invoiceId: invoiceId,
        invoiceNumber: inv.invoiceNumber,
        invoiceType: type,
        customerId: inv.customerId,
        supplierId: inv.supplierId,
        parentInvoiceId: inv.parentInvoiceId,
        totalAmountPaisa: inv.totalAmountPaisa,
        taxAmountPaisa: inv.taxAmountPaisa,
        isTaxInclusive: inv.isTaxInclusive,
        paidNowPaisa: amountPaidPaisa,
        outstandingPaisa: outstanding,
        paymentAccountId: paymentAccountId,
        paymentMethod: paymentMethod,
        issuedAt: inv.issuedAt,
        lines: computedLines,
        allowNegativeStock: settings.allowNegativeStock,
        restockReturnedItems: true,
        idempotencyKey: 'confirm-${inv.idempotencyKey}',
        now: now,
      );
    });

    return (await getInvoice(workspaceId, invoiceId))!;
  }

  @override
  Future<void> cancelDraftInvoice({
    required String workspaceId,
    required String invoiceId,
  }) async {
    await _db.transaction(() async {
      final inv = await (_db.select(_db.invoices)
            ..where(
              (t) =>
                  t.id.equals(invoiceId) &
                  t.workspaceId.equals(workspaceId) &
                  t.deletedAt.isNull(),
            ))
          .getSingleOrNull();
      if (inv == null) {
        throw NotFoundException('Invoice $invoiceId not found.');
      }
      if (inv.status != InvoiceStatus.draft.value) {
        throw const ImmutableRecordException(
          'Posted invoices cannot be cancelled silently. Record a return instead.',
        );
      }
      final now = DateTime.now().toUtc();
      await (_db.update(_db.invoices)..where((t) => t.id.equals(invoiceId)))
          .write(
        InvoicesCompanion(
          status: Value(InvoiceStatus.cancelled.value),
          updatedAt: Value(now),
          revision: Value(inv.revision + 1),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );
    });
  }

  Future<void> _applyInvoiceInventoryAndAccounting({
    required String workspaceId,
    required String invoiceId,
    required String invoiceNumber,
    required InvoiceType invoiceType,
    required String? customerId,
    required String? supplierId,
    required String? parentInvoiceId,
    required int totalAmountPaisa,
    required int taxAmountPaisa,
    required bool isTaxInclusive,
    required int paidNowPaisa,
    required int outstandingPaisa,
    required String? paymentAccountId,
    required String paymentMethod,
    required DateTime issuedAt,
    required List<_ComputedInvoiceLine> lines,
    required bool allowNegativeStock,
    required bool restockReturnedItems,
    required String idempotencyKey,
    required DateTime now,
  }) async {
    final accts = await (_db.select(_db.accounts)
          ..where((t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull()))
        .get();
    final byCode = {
      for (final a in accts)
        if (a.code != null) a.code!: a,
    };
    final byId = {for (final a in accts) a.id: a};

    final AccountRow payAccount;
    if (paymentAccountId != null) {
      final candidate = byId[paymentAccountId];
      if (candidate == null) {
        throw const WorkspaceIsolationException(
          'Payment account does not belong to this workspace.',
        );
      }
      payAccount = candidate;
    } else {
      payAccount = byCode[BusinessAccountCodes.cashDrawer] ??
          accts.firstWhere((a) => !a.isSystemAccount);
    }

    // 1. Update Inventory & StockMovements, and accumulate exact COGS / inventory cost.
    var totalCogsPaisa = 0;
    var inventoryPurchasePaisa = 0;

    for (final cl in lines) {
      final pid = cl.input.productId;
      if (pid == null) continue;

      final prod = await (_db.select(_db.products)
            ..where(
              (t) => t.id.equals(pid) & t.workspaceId.equals(workspaceId),
            ))
          .getSingle();
      final invRow = await (_db.select(_db.inventory)
            ..where(
              (t) => t.workspaceId.equals(workspaceId) & t.productId.equals(pid),
            ))
          .getSingleOrNull();
      final currentQty = invRow?.quantityOnHand ?? 0;
      final currentWac = invRow?.weightedAvgCostPaisa ?? prod.costPricePaisa;

      if (invoiceType == InvoiceType.sale) {
        final nextQty = currentQty - cl.input.quantity;
        if (nextQty < 0 && !allowNegativeStock) {
          throw ValidationException(
            'Insufficient stock for "${prod.name}" (available: $currentQty, requested: ${cl.input.quantity}).',
          );
        }
        await _upsertInventoryQty(
          workspaceId: workspaceId,
          productId: pid,
          invRow: invRow,
          nextQty: nextQty,
          nextWac: currentWac,
          now: now,
        );
        await _db.into(_db.stockMovements).insert(
              StockMovementsCompanion.insert(
                id: IdGenerator.nextUuid(),
                workspaceId: workspaceId,
                productId: pid,
                movementType: 'out',
                quantityDelta: -cl.input.quantity,
                unitCostPaisa: Value(currentWac),
                referenceType: const Value('sale_invoice'),
                referenceId: Value(invoiceId),
                notes: Value('Sale $invoiceNumber'),
                occurredAt: issuedAt,
                createdAt: now,
                updatedAt: now,
              ),
            );
        totalCogsPaisa += currentWac * cl.input.quantity;
      } else if (invoiceType == InvoiceType.purchase) {
        final lineNetCost = isTaxInclusive
            ? (cl.netBasePaisa - cl.taxAmountPaisa)
            : cl.netBasePaisa;
        final unitCost = cl.input.quantity > 0
            ? lineNetCost ~/ cl.input.quantity
            : cl.input.unitPricePaisa;
        final nextQty = currentQty + cl.input.quantity;
        final nextWac = currentQty <= 0
            ? unitCost
            : ((currentQty * currentWac) + lineNetCost) ~/ nextQty;

        await _upsertInventoryQty(
          workspaceId: workspaceId,
          productId: pid,
          invRow: invRow,
          nextQty: nextQty,
          nextWac: nextWac,
          now: now,
        );
        await (_db.update(_db.products)..where((t) => t.id.equals(pid))).write(
          ProductsCompanion(
            costPricePaisa: Value(unitCost),
            updatedAt: Value(now),
            revision: Value(prod.revision + 1),
          ),
        );
        await _db.into(_db.stockMovements).insert(
              StockMovementsCompanion.insert(
                id: IdGenerator.nextUuid(),
                workspaceId: workspaceId,
                productId: pid,
                movementType: 'in',
                quantityDelta: cl.input.quantity,
                unitCostPaisa: Value(unitCost),
                referenceType: const Value('purchase_invoice'),
                referenceId: Value(invoiceId),
                notes: Value('Purchase $invoiceNumber'),
                occurredAt: issuedAt,
                createdAt: now,
                updatedAt: now,
              ),
            );
        inventoryPurchasePaisa += lineNetCost;
      } else if (invoiceType == InvoiceType.salesReturn &&
          restockReturnedItems) {
        final nextQty = currentQty + cl.input.quantity;
        await _upsertInventoryQty(
          workspaceId: workspaceId,
          productId: pid,
          invRow: invRow,
          nextQty: nextQty,
          nextWac: currentWac,
          now: now,
        );
        await _db.into(_db.stockMovements).insert(
              StockMovementsCompanion.insert(
                id: IdGenerator.nextUuid(),
                workspaceId: workspaceId,
                productId: pid,
                movementType: 'in',
                quantityDelta: cl.input.quantity,
                unitCostPaisa: Value(currentWac),
                referenceType: const Value('sales_return'),
                referenceId: Value(invoiceId),
                notes: Value('Sales Return $invoiceNumber'),
                occurredAt: issuedAt,
                createdAt: now,
                updatedAt: now,
              ),
            );
        totalCogsPaisa += currentWac * cl.input.quantity;
      } else if (invoiceType == InvoiceType.purchaseReturn) {
        final nextQty = currentQty - cl.input.quantity;
        if (nextQty < 0 && !allowNegativeStock) {
          throw ValidationException(
            'Insufficient stock for purchase return of "${prod.name}".',
          );
        }
        await _upsertInventoryQty(
          workspaceId: workspaceId,
          productId: pid,
          invRow: invRow,
          nextQty: nextQty,
          nextWac: currentWac,
          now: now,
        );
        await _db.into(_db.stockMovements).insert(
              StockMovementsCompanion.insert(
                id: IdGenerator.nextUuid(),
                workspaceId: workspaceId,
                productId: pid,
                movementType: 'out',
                quantityDelta: -cl.input.quantity,
                unitCostPaisa: Value(currentWac),
                referenceType: const Value('purchase_return'),
                referenceId: Value(invoiceId),
                notes: Value('Purchase Return $invoiceNumber'),
                occurredAt: issuedAt,
                createdAt: now,
                updatedAt: now,
              ),
            );
        totalCogsPaisa += currentWac * cl.input.quantity;
      }
    }

    // 2. Build balanced Double-Entry Journal lines & update Account/Party balances.
    final arAcct = byCode[BusinessAccountCodes.accountsReceivable]!;
    final invAcct = byCode[BusinessAccountCodes.inventoryAsset]!;
    final apAcct = byCode[BusinessAccountCodes.accountsPayable]!;
    final taxAcct = byCode[BusinessAccountCodes.taxPayable]!;
    final salesAcct = byCode[BusinessAccountCodes.salesRevenue]!;
    final salesRetAcct = byCode[BusinessAccountCodes.salesReturns]!;
    final cogsAcct = byCode[BusinessAccountCodes.costOfGoodsSold]!;
    final purchAcct = byCode[BusinessAccountCodes.purchases]!;

    final netPreTaxPaisa = totalAmountPaisa - taxAmountPaisa;
    final journalLines = <_JournalDraftLine>[];

    switch (invoiceType) {
      case InvoiceType.sale:
        if (paidNowPaisa > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: payAccount.id,
              debitPaisa: paidNowPaisa,
              memo: 'Cash/Bank received on $invoiceNumber',
            ),
          );
          await _adjustAccountBalance(payAccount.id, paidNowPaisa, now);
          await _insertPaymentRow(
            workspaceId: workspaceId,
            invoiceId: invoiceId,
            customerId: customerId,
            accountId: payAccount.id,
            direction: 'inbound',
            method: paymentMethod,
            category: 'customer_receipt',
            amountPaisa: paidNowPaisa,
            paidAt: issuedAt,
            notes: 'Initial receipt for $invoiceNumber',
            idempotencyKey: 'inv-pay-$idempotencyKey',
            now: now,
          );
        }
        if (outstandingPaisa > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: arAcct.id,
              debitPaisa: outstandingPaisa,
              memo: 'Receivable for $invoiceNumber',
            ),
          );
          await _adjustAccountBalance(arAcct.id, outstandingPaisa, now);
          await _adjustCustomerReceivable(customerId!, outstandingPaisa, now);
        }
        journalLines.add(
          _JournalDraftLine(
            accountId: salesAcct.id,
            creditPaisa: netPreTaxPaisa,
            memo: 'Sales revenue $invoiceNumber',
          ),
        );
        await _adjustAccountBalance(salesAcct.id, netPreTaxPaisa, now);
        if (taxAmountPaisa > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: taxAcct.id,
              creditPaisa: taxAmountPaisa,
              memo: 'Output tax on $invoiceNumber',
            ),
          );
          await _adjustAccountBalance(taxAcct.id, taxAmountPaisa, now);
        }
        if (totalCogsPaisa > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: cogsAcct.id,
              debitPaisa: totalCogsPaisa,
              memo: 'COGS for $invoiceNumber',
            ),
          );
          journalLines.add(
            _JournalDraftLine(
              accountId: invAcct.id,
              creditPaisa: totalCogsPaisa,
              memo: 'Inventory issued for $invoiceNumber',
            ),
          );
          await _adjustAccountBalance(cogsAcct.id, totalCogsPaisa, now);
          await _adjustAccountBalance(invAcct.id, -totalCogsPaisa, now);
        }

      case InvoiceType.purchase:
        final cappedInvCost = inventoryPurchasePaisa > netPreTaxPaisa
            ? netPreTaxPaisa
            : inventoryPurchasePaisa;
        final nonProductCost = netPreTaxPaisa - cappedInvCost;

        if (cappedInvCost > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: invAcct.id,
              debitPaisa: cappedInvCost,
              memo: 'Inventory purchased $invoiceNumber',
            ),
          );
          await _adjustAccountBalance(invAcct.id, cappedInvCost, now);
        }
        if (nonProductCost > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: purchAcct.id,
              debitPaisa: nonProductCost,
              memo: 'Purchases $invoiceNumber',
            ),
          );
          await _adjustAccountBalance(purchAcct.id, nonProductCost, now);
        }
        if (taxAmountPaisa > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: taxAcct.id,
              debitPaisa: taxAmountPaisa,
              memo: 'Input tax on $invoiceNumber',
            ),
          );
          await _adjustAccountBalance(taxAcct.id, -taxAmountPaisa, now);
        }
        if (paidNowPaisa > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: payAccount.id,
              creditPaisa: paidNowPaisa,
              memo: 'Paid for $invoiceNumber',
            ),
          );
          await _adjustAccountBalance(payAccount.id, -paidNowPaisa, now);
          await _insertPaymentRow(
            workspaceId: workspaceId,
            invoiceId: invoiceId,
            supplierId: supplierId,
            accountId: payAccount.id,
            direction: 'outbound',
            method: paymentMethod,
            category: 'supplier_payment',
            amountPaisa: paidNowPaisa,
            paidAt: issuedAt,
            notes: 'Payment for $invoiceNumber',
            idempotencyKey: 'inv-pay-$idempotencyKey',
            now: now,
          );
        }
        if (outstandingPaisa > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: apAcct.id,
              creditPaisa: outstandingPaisa,
              memo: 'Payable for $invoiceNumber',
            ),
          );
          await _adjustAccountBalance(apAcct.id, outstandingPaisa, now);
          await _adjustSupplierPayable(supplierId!, outstandingPaisa, now);
        }

      case InvoiceType.salesReturn:
        journalLines.add(
          _JournalDraftLine(
            accountId: salesRetAcct.id,
            debitPaisa: netPreTaxPaisa,
            memo: 'Sales return $invoiceNumber',
          ),
        );
        await _adjustAccountBalance(salesRetAcct.id, netPreTaxPaisa, now);
        if (taxAmountPaisa > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: taxAcct.id,
              debitPaisa: taxAmountPaisa,
              memo: 'Tax reversed on $invoiceNumber',
            ),
          );
          await _adjustAccountBalance(taxAcct.id, -taxAmountPaisa, now);
        }
        if (paidNowPaisa > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: payAccount.id,
              creditPaisa: paidNowPaisa,
              memo: 'Refund paid for $invoiceNumber',
            ),
          );
          await _adjustAccountBalance(payAccount.id, -paidNowPaisa, now);
          await _insertPaymentRow(
            workspaceId: workspaceId,
            invoiceId: invoiceId,
            customerId: customerId,
            accountId: payAccount.id,
            direction: 'outbound',
            method: paymentMethod,
            category: 'other',
            amountPaisa: paidNowPaisa,
            paidAt: issuedAt,
            notes: 'Refund for $invoiceNumber',
            idempotencyKey: 'inv-pay-$idempotencyKey',
            now: now,
          );
        }
        if (outstandingPaisa > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: arAcct.id,
              creditPaisa: outstandingPaisa,
              memo: 'Customer receivable credited ($invoiceNumber)',
            ),
          );
          await _adjustAccountBalance(arAcct.id, -outstandingPaisa, now);
          await _adjustCustomerReceivable(customerId!, -outstandingPaisa, now);
          if (parentInvoiceId != null) {
            await _applyCreditNoteToParentInvoice(
              workspaceId: workspaceId,
              parentInvoiceId: parentInvoiceId,
              creditPaisa: outstandingPaisa,
              now: now,
            );
          }
        }
        if (totalCogsPaisa > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: invAcct.id,
              debitPaisa: totalCogsPaisa,
              memo: 'Restocked goods ($invoiceNumber)',
            ),
          );
          journalLines.add(
            _JournalDraftLine(
              accountId: cogsAcct.id,
              creditPaisa: totalCogsPaisa,
              memo: 'COGS reversed ($invoiceNumber)',
            ),
          );
          await _adjustAccountBalance(invAcct.id, totalCogsPaisa, now);
          await _adjustAccountBalance(cogsAcct.id, -totalCogsPaisa, now);
        }

      case InvoiceType.purchaseReturn:
        if (paidNowPaisa > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: payAccount.id,
              debitPaisa: paidNowPaisa,
              memo: 'Refund received on $invoiceNumber',
            ),
          );
          await _adjustAccountBalance(payAccount.id, paidNowPaisa, now);
          await _insertPaymentRow(
            workspaceId: workspaceId,
            invoiceId: invoiceId,
            supplierId: supplierId,
            accountId: payAccount.id,
            direction: 'inbound',
            method: paymentMethod,
            category: 'other',
            amountPaisa: paidNowPaisa,
            paidAt: issuedAt,
            notes: 'Supplier refund for $invoiceNumber',
            idempotencyKey: 'inv-pay-$idempotencyKey',
            now: now,
          );
        }
        if (outstandingPaisa > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: apAcct.id,
              debitPaisa: outstandingPaisa,
              memo: 'Supplier payable reduced ($invoiceNumber)',
            ),
          );
          await _adjustAccountBalance(apAcct.id, -outstandingPaisa, now);
          await _adjustSupplierPayable(supplierId!, -outstandingPaisa, now);
          if (parentInvoiceId != null) {
            await _applyCreditNoteToParentInvoice(
              workspaceId: workspaceId,
              parentInvoiceId: parentInvoiceId,
              creditPaisa: outstandingPaisa,
              now: now,
            );
          }
        }
        final invCredit =
            totalCogsPaisa > netPreTaxPaisa ? netPreTaxPaisa : totalCogsPaisa;
        final purchCredit = netPreTaxPaisa - invCredit;
        if (invCredit > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: invAcct.id,
              creditPaisa: invCredit,
              memo: 'Inventory returned ($invoiceNumber)',
            ),
          );
          await _adjustAccountBalance(invAcct.id, -invCredit, now);
        }
        if (purchCredit > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: purchAcct.id,
              creditPaisa: purchCredit,
              memo: 'Purchase return ($invoiceNumber)',
            ),
          );
          await _adjustAccountBalance(purchAcct.id, -purchCredit, now);
        }
        if (taxAmountPaisa > 0) {
          journalLines.add(
            _JournalDraftLine(
              accountId: taxAcct.id,
              creditPaisa: taxAmountPaisa,
              memo: 'Input tax reversed ($invoiceNumber)',
            ),
          );
          await _adjustAccountBalance(taxAcct.id, taxAmountPaisa, now);
        }
    }

    await _postBalancedJournalEntry(
      workspaceId: workspaceId,
      description: '${invoiceType.label}: $invoiceNumber',
      transactionDate: issuedAt,
      sourceEntityType: 'invoice',
      sourceEntityId: invoiceId,
      idempotencyKey: 'je-$idempotencyKey',
      lines: journalLines,
      now: now,
    );

    await _db.into(_db.auditLogs).insert(
          AuditLogsCompanion.insert(
            id: IdGenerator.nextUuid(),
            workspaceId: workspaceId,
            entityType: 'invoice',
            entityId: invoiceId,
            action: 'post',
            newSummary: jsonEncode({
              'invoice_number': invoiceNumber,
              'type': invoiceType.value,
              'total_paisa': totalAmountPaisa,
              'paid_paisa': paidNowPaisa,
              'outstanding_paisa': outstandingPaisa,
            }),
            createdAt: now,
          ),
        );

    await _enqueueSync(
      workspaceId: workspaceId,
      entityType: 'invoice',
      entityId: invoiceId,
      operation: 'insert',
      payload: {
        'id': invoiceId,
        'invoice_number': invoiceNumber,
        'type': invoiceType.value,
        'total_paisa': totalAmountPaisa,
      },
      idempotencyKey: 'outbox-$idempotencyKey',
      now: now,
    );
  }

  @override
  Future<BusinessPaymentModel> recordPayment(
    RecordBusinessPaymentInput input,
  ) async {
    if (input.amountPaisa <= 0) {
      throw const ValidationException(
        'Payment amount must be greater than NPR 0.',
      );
    }

    final settingsRepo = DriftBusinessSettingsRepository(_db);
    await settingsRepo.ensureBusinessWorkspaceProvisioned(input.workspaceId);

    final idempotencyKey =
        input.idempotencyKey ?? IdGenerator.idempotencyKey('pay');
    late String createdPaymentId;

    await _db.transaction(() async {
      final dup = await (_db.select(_db.payments)
            ..where(
              (t) =>
                  t.workspaceId.equals(input.workspaceId) &
                  t.idempotencyKey.equals(idempotencyKey),
            ))
          .getSingleOrNull();
      if (dup != null) {
        throw const DuplicateOperationException(
          'Duplicate payment prevented.',
        );
      }

      final now = DateTime.now().toUtc();
      final account = await (_db.select(_db.accounts)
            ..where(
              (t) =>
                  t.id.equals(input.accountId) &
                  t.workspaceId.equals(input.workspaceId) &
                  t.deletedAt.isNull() &
                  t.isArchived.equals(false) &
                  t.isSystemAccount.equals(false),
            ))
          .getSingleOrNull();
      if (account == null) {
        throw const WorkspaceIsolationException(
          'Selected payment account is invalid for this business workspace.',
        );
      }

      final accts = await (_db.select(_db.accounts)
            ..where((t) => t.workspaceId.equals(input.workspaceId) & t.deletedAt.isNull()))
          .get();
      final byCode = {
        for (final a in accts)
          if (a.code != null) a.code!: a,
      };
      final arAcct = byCode[BusinessAccountCodes.accountsReceivable]!;
      final apAcct = byCode[BusinessAccountCodes.accountsPayable]!;
      final equityAcct = byCode[BusinessAccountCodes.ownerEquity]!;
      final expAcct = byCode[BusinessAccountCodes.operatingExpenses]!;

      String? resolvedCustomerId = input.customerId;
      String? resolvedSupplierId = input.supplierId;

      if (input.invoiceId != null) {
        final inv = await (_db.select(_db.invoices)
              ..where(
                (t) =>
                    t.id.equals(input.invoiceId!) &
                    t.workspaceId.equals(input.workspaceId) &
                    t.deletedAt.isNull(),
              ))
            .getSingleOrNull();
        if (inv == null) {
          throw NotFoundException('Invoice ${input.invoiceId} not found.');
        }
        if (inv.outstandingAmountPaisa <= 0) {
          throw const ValidationException('This invoice is already settled.');
        }
        if (input.amountPaisa > inv.outstandingAmountPaisa) {
          throw const ValidationException(
            'Payment exceeds remaining invoice due.',
          );
        }
        resolvedCustomerId ??= inv.customerId;
        resolvedSupplierId ??= inv.supplierId;

        final nextPaid = inv.paidAmountPaisa + input.amountPaisa;
        final nextOut = inv.outstandingAmountPaisa - input.amountPaisa;
        final nextStatus =
            nextOut == 0 ? InvoiceStatus.paid : InvoiceStatus.partiallyPaid;
        await (_db.update(_db.invoices)..where((t) => t.id.equals(inv.id)))
            .write(
          InvoicesCompanion(
            paidAmountPaisa: Value(nextPaid),
            outstandingAmountPaisa: Value(nextOut),
            status: Value(nextStatus.value),
            updatedAt: Value(now),
            revision: Value(inv.revision + 1),
            syncStatus: Value(SyncStatus.pending.value),
          ),
        );
      }

      createdPaymentId = await _insertPaymentRow(
        workspaceId: input.workspaceId,
        invoiceId: input.invoiceId,
        customerId: resolvedCustomerId,
        supplierId: resolvedSupplierId,
        accountId: account.id,
        direction: input.paymentDirection,
        method: input.paymentMethod,
        category: input.paymentCategory,
        amountPaisa: input.amountPaisa,
        paidAt: input.paidAt.toUtc(),
        notes: input.notes?.trim(),
        idempotencyKey: idempotencyKey,
        now: now,
      );

      final journalLines = <_JournalDraftLine>[];
      if (input.paymentCategory == 'customer_receipt' ||
          (input.paymentDirection == 'inbound' && resolvedCustomerId != null)) {
        if (resolvedCustomerId == null) {
          throw const ValidationException(
            'Customer is required for customer payment receipt.',
          );
        }
        await _adjustCustomerReceivable(
          resolvedCustomerId,
          -input.amountPaisa,
          now,
        );
        await _adjustAccountBalance(account.id, input.amountPaisa, now);
        await _adjustAccountBalance(arAcct.id, -input.amountPaisa, now);
        journalLines.addAll([
          _JournalDraftLine(
            accountId: account.id,
            debitPaisa: input.amountPaisa,
            memo: 'Customer payment received',
          ),
          _JournalDraftLine(
            accountId: arAcct.id,
            creditPaisa: input.amountPaisa,
            memo: 'Accounts Receivable settled',
          ),
        ]);
      } else if (input.paymentCategory == 'supplier_payment' ||
          (input.paymentDirection == 'outbound' && resolvedSupplierId != null)) {
        if (resolvedSupplierId == null) {
          throw const ValidationException(
            'Supplier is required for supplier payment.',
          );
        }
        await _adjustSupplierPayable(
          resolvedSupplierId,
          -input.amountPaisa,
          now,
        );
        await _adjustAccountBalance(apAcct.id, -input.amountPaisa, now);
        await _adjustAccountBalance(account.id, -input.amountPaisa, now);
        journalLines.addAll([
          _JournalDraftLine(
            accountId: apAcct.id,
            debitPaisa: input.amountPaisa,
            memo: 'Accounts Payable settled',
          ),
          _JournalDraftLine(
            accountId: account.id,
            creditPaisa: input.amountPaisa,
            memo: 'Supplier payment made',
          ),
        ]);
      } else if (input.paymentDirection == 'inbound') {
        await _adjustAccountBalance(account.id, input.amountPaisa, now);
        await _adjustAccountBalance(equityAcct.id, input.amountPaisa, now);
        journalLines.addAll([
          _JournalDraftLine(
            accountId: account.id,
            debitPaisa: input.amountPaisa,
            memo: 'Other business receipt',
          ),
          _JournalDraftLine(
            accountId: equityAcct.id,
            creditPaisa: input.amountPaisa,
            memo: 'Owner capital / other inflow',
          ),
        ]);
      } else {
        await _adjustAccountBalance(expAcct.id, input.amountPaisa, now);
        await _adjustAccountBalance(account.id, -input.amountPaisa, now);
        journalLines.addAll([
          _JournalDraftLine(
            accountId: expAcct.id,
            debitPaisa: input.amountPaisa,
            memo: 'Other business payment',
          ),
          _JournalDraftLine(
            accountId: account.id,
            creditPaisa: input.amountPaisa,
            memo: 'Cash/Bank outflow',
          ),
        ]);
      }

      await _postBalancedJournalEntry(
        workspaceId: input.workspaceId,
        description: input.notes?.trim().isNotEmpty == true
            ? input.notes!.trim()
            : 'Business Payment (${input.paymentCategory})',
        transactionDate: input.paidAt.toUtc(),
        sourceEntityType: 'payment',
        sourceEntityId: createdPaymentId,
        idempotencyKey: 'je-pay-$idempotencyKey',
        lines: journalLines,
        now: now,
      );

      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: input.workspaceId,
              entityType: 'payment',
              entityId: createdPaymentId,
              action: 'post',
              newSummary: jsonEncode({
                'direction': input.paymentDirection,
                'category': input.paymentCategory,
                'amount_paisa': input.amountPaisa,
              }),
              createdAt: now,
            ),
          );

      await _enqueueSync(
        workspaceId: input.workspaceId,
        entityType: 'payment',
        entityId: createdPaymentId,
        operation: 'insert',
        payload: {
          'id': createdPaymentId,
          'amount_paisa': input.amountPaisa,
          'direction': input.paymentDirection,
        },
        idempotencyKey: 'outbox-pay-$idempotencyKey',
        now: now,
      );
    });

    final all = await listPayments(input.workspaceId);
    return all.firstWhere((p) => p.id == createdPaymentId);
  }

  @override
  Future<TransactionEntity> recordBusinessExpense(
    RecordBusinessExpenseInput input,
  ) async {
    if (input.amountPaisa <= 0) {
      throw const ValidationException(
        'Expense amount must be greater than NPR 0.',
      );
    }
    final desc = input.description.trim();
    if (desc.isEmpty) {
      throw const ValidationException('Expense description is required.');
    }

    final settingsRepo = DriftBusinessSettingsRepository(_db);
    await settingsRepo.ensureBusinessWorkspaceProvisioned(input.workspaceId);

    final idempotencyKey =
        input.idempotencyKey ?? IdGenerator.idempotencyKey('bexp');
    late String createdTxId;

    await _db.transaction(() async {
      final dup = await (_db.select(_db.transactions)
            ..where(
              (t) =>
                  t.workspaceId.equals(input.workspaceId) &
                  t.idempotencyKey.equals(idempotencyKey),
            ))
          .getSingleOrNull();
      if (dup != null) {
        throw const DuplicateOperationException(
          'Duplicate business expense prevented.',
        );
      }

      final account = await (_db.select(_db.accounts)
            ..where(
              (t) =>
                  t.id.equals(input.accountId) &
                  t.workspaceId.equals(input.workspaceId) &
                  t.deletedAt.isNull() &
                  t.isArchived.equals(false) &
                  t.isSystemAccount.equals(false),
            ))
          .getSingleOrNull();
      if (account == null) {
        throw const WorkspaceIsolationException(
          'Selected payment account does not belong to this business workspace.',
        );
      }

      final category = await (_db.select(_db.categories)
            ..where(
              (t) =>
                  t.id.equals(input.categoryId) &
                  t.workspaceId.equals(input.workspaceId) &
                  t.deletedAt.isNull(),
            ))
          .getSingleOrNull();
      if (category == null) {
        throw const WorkspaceIsolationException(
          'Selected expense category does not belong to this business workspace.',
        );
      }

      final expAcct = await (_db.select(_db.accounts)
            ..where(
              (t) =>
                  t.workspaceId.equals(input.workspaceId) &
                  t.code.equals(BusinessAccountCodes.operatingExpenses),
            ))
          .getSingle();

      final now = DateTime.now().toUtc();
      createdTxId = IdGenerator.nextUuid();

      await _db.into(_db.transactions).insert(
            TransactionsCompanion.insert(
              id: createdTxId,
              workspaceId: input.workspaceId,
              accountId: account.id,
              categoryId: Value(category.id),
              transactionType: TransactionType.expense.value,
              amountPaisa: input.amountPaisa,
              description: desc,
              notes: Value(input.notes?.trim()),
              transactionDate: input.date.toUtc(),
              status: Value(FinancialRecordStatus.posted.value),
              idempotencyKey: idempotencyKey,
              currencyCode: const Value(AppConstants.defaultCurrency),
              createdAt: now,
              updatedAt: now,
            ),
          );

      await _insertPaymentRow(
        workspaceId: input.workspaceId,
        accountId: account.id,
        transactionId: createdTxId,
        direction: 'outbound',
        method: input.paymentMethod,
        category: 'expense',
        amountPaisa: input.amountPaisa,
        paidAt: input.date.toUtc(),
        notes: '${category.name}: $desc',
        idempotencyKey: 'pay-$idempotencyKey',
        now: now,
      );

      await _adjustAccountBalance(account.id, -input.amountPaisa, now);
      await _adjustAccountBalance(expAcct.id, input.amountPaisa, now);

      await _postBalancedJournalEntry(
        workspaceId: input.workspaceId,
        description: 'Business Expense (${category.name}): $desc',
        transactionDate: input.date.toUtc(),
        sourceEntityType: 'business_expense',
        sourceEntityId: createdTxId,
        idempotencyKey: 'je-bexp-$idempotencyKey',
        lines: [
          _JournalDraftLine(
            accountId: expAcct.id,
            debitPaisa: input.amountPaisa,
            memo: category.name,
          ),
          _JournalDraftLine(
            accountId: account.id,
            creditPaisa: input.amountPaisa,
            memo: desc,
          ),
        ],
        now: now,
      );

      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: input.workspaceId,
              entityType: 'business_expense',
              entityId: createdTxId,
              action: 'post',
              newSummary: jsonEncode({
                'category': category.name,
                'amount_paisa': input.amountPaisa,
                'description': desc,
              }),
              createdAt: now,
            ),
          );

      await _enqueueSync(
        workspaceId: input.workspaceId,
        entityType: 'transaction',
        entityId: createdTxId,
        operation: 'insert',
        payload: {
          'id': createdTxId,
          'amount_paisa': input.amountPaisa,
          'type': 'expense',
        },
        idempotencyKey: 'outbox-$idempotencyKey',
        now: now,
      );
    });

    final list = await listBusinessExpenses(workspaceId: input.workspaceId);
    return list.firstWhere((e) => e.id == createdTxId);
  }

  @override
  Future<List<TransactionEntity>> listBusinessExpenses({
    required String workspaceId,
    DateRangeFilter? dateRange,
    String? searchQuery,
  }) async {
    final rows = await (_db.select(_db.transactions)
          ..where((t) {
            var expr = t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.transactionType.equals(TransactionType.expense.value) &
                t.status.equals(FinancialRecordStatus.posted.value);
            if (dateRange != null) {
              expr = expr &
                  t.transactionDate
                      .isBiggerOrEqualValue(dateRange.startInclusive) &
                  t.transactionDate.isSmallerThanValue(dateRange.endExclusive);
            }
            final q = searchQuery?.trim().toLowerCase();
            if (q != null && q.isNotEmpty) {
              expr = expr &
                  (t.description.lower().contains(q) |
                      t.notes.lower().contains(q));
            }
            return expr;
          })
          ..orderBy([(t) => OrderingTerm.desc(t.transactionDate)]))
        .get();

    final cats = await (_db.select(_db.categories)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final accts = await (_db.select(_db.accounts)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final catMap = {for (final c in cats) c.id: c};
    final acctMap = {for (final a in accts) a.id: a};

    return rows.map((r) {
      final cat = r.categoryId != null ? catMap[r.categoryId!] : null;
      final acct = acctMap[r.accountId];
      return TransactionEntity(
        id: r.id,
        workspaceId: r.workspaceId,
        accountId: r.accountId,
        accountName: acct?.name,
        destinationAccountId: r.destinationAccountId,
        transferGroupId: r.transferGroupId,
        categoryId: r.categoryId,
        categoryName: cat?.name,
        categoryIconName: cat?.iconName,
        categoryColorHex: cat?.colorHex,
        transactionType: TransactionType.fromValue(r.transactionType),
        amountPaisa: r.amountPaisa,
        description: r.description,
        notes: r.notes,
        transactionDate: r.transactionDate,
        status: FinancialRecordStatus.fromValue(r.status),
        reversedTransactionId: r.reversedTransactionId,
        idempotencyKey: r.idempotencyKey,
        currencyCode: r.currencyCode,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
        revision: r.revision,
        syncStatus: SyncStatus.fromValue(r.syncStatus),
        deletedAt: r.deletedAt,
      );
    }).toList();
  }

  @override
  Future<List<InvoiceModel>> listInvoices({
    required String workspaceId,
    InvoiceType? type,
    InvoiceStatus? status,
    String? searchQuery,
    DateRangeFilter? dateRange,
  }) async {
    final invRows = await (_db.select(_db.invoices)
          ..where((t) {
            var expr = t.workspaceId.equals(workspaceId) & t.deletedAt.isNull();
            if (type != null) {
              expr = expr & t.invoiceType.equals(type.value);
            }
            if (status != null) {
              expr = expr & t.status.equals(status.value);
            }
            if (dateRange != null) {
              expr = expr &
                  t.issuedAt.isBiggerOrEqualValue(dateRange.startInclusive) &
                  t.issuedAt.isSmallerThanValue(dateRange.endExclusive);
            }
            return expr;
          })
          ..orderBy([(t) => OrderingTerm.desc(t.issuedAt)]))
        .get();

    if (invRows.isEmpty) return const [];

    final custs = await (_db.select(_db.customers)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final sups = await (_db.select(_db.suppliers)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final custNames = {for (final c in custs) c.id: c.name};
    final supNames = {for (final s in sups) s.id: s.name};

    final ids = invRows.map((i) => i.id).toList();
    final allItems = await (_db.select(_db.invoiceItems)
          ..where((t) => t.invoiceId.isIn(ids) & t.deletedAt.isNull()))
        .get();
    final itemsByInvoice = <String, List<InvoiceLineModel>>{};
    for (final it in allItems) {
      itemsByInvoice.putIfAbsent(it.invoiceId, () => []).add(
            InvoiceLineModel(
              id: it.id,
              productId: it.productId,
              itemName: it.itemName,
              quantity: it.quantity,
              unitPricePaisa: it.unitPricePaisa,
              discountPaisa: it.discountPaisa,
              taxAmountPaisa: it.taxAmountPaisa,
              isTaxable: it.isTaxable,
              costPriceAtSalePaisa: it.costPriceAtSalePaisa,
              lineTotalPaisa: it.lineTotalPaisa,
            ),
          );
    }

    final mapped = invRows.map((r) {
      final custName = r.customerId != null ? custNames[r.customerId!] : null;
      final supName = r.supplierId != null ? supNames[r.supplierId!] : null;
      return InvoiceModel(
        id: r.id,
        workspaceId: r.workspaceId,
        customerId: r.customerId,
        customerName: custName,
        supplierId: r.supplierId,
        supplierName: supName,
        invoiceNumber: r.invoiceNumber,
        invoiceType: InvoiceType.fromValue(r.invoiceType),
        subtotalPaisa: r.subtotalPaisa,
        discountPaisa: r.discountPaisa,
        taxAmountPaisa: r.taxAmountPaisa,
        taxRateBasisPoints: r.taxRateBasisPoints,
        isTaxInclusive: r.isTaxInclusive,
        totalAmountPaisa: r.totalAmountPaisa,
        paidAmountPaisa: r.paidAmountPaisa,
        outstandingAmountPaisa: r.outstandingAmountPaisa,
        status: InvoiceStatus.fromValue(r.status),
        notes: r.notes,
        paymentTerms: r.paymentTerms,
        parentInvoiceId: r.parentInvoiceId,
        issuedAt: r.issuedAt,
        dueAt: r.dueAt,
        items: itemsByInvoice[r.id] ?? const [],
        createdAt: r.createdAt,
      );
    }).toList();

    final q = searchQuery?.trim().toLowerCase();
    if (q == null || q.isEmpty) return mapped;
    return mapped.where((inv) {
      return inv.invoiceNumber.toLowerCase().contains(q) ||
          (inv.customerName?.toLowerCase().contains(q) ?? false) ||
          (inv.supplierName?.toLowerCase().contains(q) ?? false) ||
          (inv.notes?.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  @override
  Future<InvoiceModel?> getInvoice(String workspaceId, String invoiceId) async {
    final all = await listInvoices(workspaceId: workspaceId);
    for (final inv in all) {
      if (inv.id == invoiceId) return inv;
    }
    return null;
  }

  @override
  Future<List<BusinessPaymentModel>> listPayments(String workspaceId) async {
    final rows = await (_db.select(_db.payments)
          ..where((t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.paidAt)]))
        .get();

    final custs = await (_db.select(_db.customers)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final sups = await (_db.select(_db.suppliers)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final accts = await (_db.select(_db.accounts)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final invs = await (_db.select(_db.invoices)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();

    final custMap = {for (final c in custs) c.id: c.name};
    final supMap = {for (final s in sups) s.id: s.name};
    final acctMap = {for (final a in accts) a.id: a.name};
    final invMap = {for (final i in invs) i.id: i.invoiceNumber};

    return rows
        .map(
          (r) => BusinessPaymentModel(
            id: r.id,
            workspaceId: r.workspaceId,
            invoiceId: r.invoiceId,
            invoiceNumber: r.invoiceId != null ? invMap[r.invoiceId!] : null,
            customerId: r.customerId,
            customerName: r.customerId != null ? custMap[r.customerId!] : null,
            supplierId: r.supplierId,
            supplierName: r.supplierId != null ? supMap[r.supplierId!] : null,
            accountId: r.accountId,
            accountName: acctMap[r.accountId],
            paymentDirection: r.paymentDirection,
            paymentMethod: r.paymentMethod,
            paymentCategory: r.paymentCategory,
            amountPaisa: r.amountPaisa,
            paidAt: r.paidAt,
            notes: r.notes,
          ),
        )
        .toList();
  }

  @override
  Future<UdhaarSummaryModel> getUdhaarSummary(String workspaceId) async {
    final custRows = await (_db.select(_db.customers)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.isArchived.equals(false),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.receivableBalancePaisa)]))
        .get();

    final supRows = await (_db.select(_db.suppliers)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.isArchived.equals(false),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.payableBalancePaisa)]))
        .get();

    final invoices = await listInvoices(workspaceId: workspaceId);
    final payments = await listPayments(workspaceId);

    final customersWithDues = custRows
        .where((c) => c.receivableBalancePaisa > 0)
        .map(
          (c) => CustomerModel(
            id: c.id,
            workspaceId: c.workspaceId,
            name: c.name,
            phone: c.phone,
            address: c.address,
            email: c.email,
            openingBalancePaisa: c.openingBalancePaisa,
            receivableBalancePaisa: c.receivableBalancePaisa,
            creditLimitPaisa: c.creditLimitPaisa,
            isArchived: c.isArchived,
            notes: c.notes,
            createdAt: c.createdAt,
            updatedAt: c.updatedAt,
          ),
        )
        .toList();

    final suppliersWithDues = supRows
        .where((s) => s.payableBalancePaisa > 0)
        .map(
          (s) => SupplierModel(
            id: s.id,
            workspaceId: s.workspaceId,
            name: s.name,
            phone: s.phone,
            address: s.address,
            email: s.email,
            openingBalancePaisa: s.openingBalancePaisa,
            payableBalancePaisa: s.payableBalancePaisa,
            isArchived: s.isArchived,
            notes: s.notes,
            createdAt: s.createdAt,
            updatedAt: s.updatedAt,
          ),
        )
        .toList();

    final totalReceivables = customersWithDues.fold<int>(
      0,
      (s, c) => s + c.receivableBalancePaisa,
    );
    final totalPayables = suppliersWithDues.fold<int>(
      0,
      (s, p) => s + p.payableBalancePaisa,
    );

    final overdueReceivables = invoices
        .where((i) => i.invoiceType == InvoiceType.sale && i.isOverdue)
        .fold<int>(0, (s, i) => s + i.outstandingAmountPaisa);
    final overduePayables = invoices
        .where((i) => i.invoiceType == InvoiceType.purchase && i.isOverdue)
        .fold<int>(0, (s, i) => s + i.outstandingAmountPaisa);

    final creditInvoices = invoices
        .where(
          (i) =>
              i.outstandingAmountPaisa > 0 &&
              i.status != InvoiceStatus.draft &&
              i.status != InvoiceStatus.cancelled,
        )
        .toList();

    return UdhaarSummaryModel(
      totalReceivablesPaisa: totalReceivables,
      totalPayablesPaisa: totalPayables,
      overdueReceivablesPaisa: overdueReceivables,
      overduePayablesPaisa: overduePayables,
      customersWithDues: customersWithDues,
      suppliersWithDues: suppliersWithDues,
      creditInvoices: creditInvoices,
      recentPayments: payments.take(20).toList(),
    );
  }

  Future<String> _nextInvoiceNumber({
    required String workspaceId,
    required InvoiceType type,
  }) async {
    final prefix = switch (type) {
      InvoiceType.sale => 'INV',
      InvoiceType.purchase => 'PUR',
      InvoiceType.salesReturn => 'SRN',
      InvoiceType.purchaseReturn => 'PRN',
    };
    final existing = await (_db.select(_db.invoices)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.invoiceType.equals(type.value),
          ))
        .get();
    var seq = existing.length + 1;
    while (true) {
      final candidate = '$prefix-${seq.toString().padLeft(4, '0')}';
      final clash = existing.any((i) => i.invoiceNumber == candidate);
      if (!clash) return candidate;
      seq++;
    }
  }

  Future<void> _upsertInventoryQty({
    required String workspaceId,
    required String productId,
    required InventoryRow? invRow,
    required int nextQty,
    required int nextWac,
    required DateTime now,
  }) async {
    if (invRow == null) {
      await _db.into(_db.inventory).insert(
            InventoryCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              productId: productId,
              quantityOnHand: Value(nextQty),
              weightedAvgCostPaisa: Value(nextWac),
              createdAt: now,
              updatedAt: now,
            ),
          );
    } else {
      await (_db.update(_db.inventory)..where((t) => t.id.equals(invRow.id)))
          .write(
        InventoryCompanion(
          quantityOnHand: Value(nextQty),
          weightedAvgCostPaisa: Value(nextWac),
          updatedAt: Value(now),
          revision: Value(invRow.revision + 1),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );
    }
  }

  Future<void> _adjustAccountBalance(
    String accountId,
    int deltaPaisa,
    DateTime now,
  ) async {
    if (deltaPaisa == 0) return;
    final acct = await (_db.select(_db.accounts)
          ..where((t) => t.id.equals(accountId)))
        .getSingle();
    await (_db.update(_db.accounts)..where((t) => t.id.equals(accountId))).write(
      AccountsCompanion(
        currentBalancePaisa: Value(acct.currentBalancePaisa + deltaPaisa),
        updatedAt: Value(now),
        revision: Value(acct.revision + 1),
        syncStatus: Value(SyncStatus.pending.value),
      ),
    );
  }

  Future<void> _adjustCustomerReceivable(
    String customerId,
    int deltaPaisa,
    DateTime now,
  ) async {
    if (deltaPaisa == 0) return;
    final cust = await (_db.select(_db.customers)
          ..where((t) => t.id.equals(customerId)))
        .getSingle();
    await (_db.update(_db.customers)..where((t) => t.id.equals(customerId)))
        .write(
      CustomersCompanion(
        receivableBalancePaisa: Value(cust.receivableBalancePaisa + deltaPaisa),
        updatedAt: Value(now),
        revision: Value(cust.revision + 1),
        syncStatus: Value(SyncStatus.pending.value),
      ),
    );
  }

  Future<void> _adjustSupplierPayable(
    String supplierId,
    int deltaPaisa,
    DateTime now,
  ) async {
    if (deltaPaisa == 0) return;
    final sup = await (_db.select(_db.suppliers)
          ..where((t) => t.id.equals(supplierId)))
        .getSingle();
    await (_db.update(_db.suppliers)..where((t) => t.id.equals(supplierId)))
        .write(
      SuppliersCompanion(
        payableBalancePaisa: Value(sup.payableBalancePaisa + deltaPaisa),
        updatedAt: Value(now),
        revision: Value(sup.revision + 1),
        syncStatus: Value(SyncStatus.pending.value),
      ),
    );
  }

  Future<void> _applyCreditNoteToParentInvoice({
    required String workspaceId,
    required String parentInvoiceId,
    required int creditPaisa,
    required DateTime now,
  }) async {
    final parent = await (_db.select(_db.invoices)
          ..where(
            (t) =>
                t.id.equals(parentInvoiceId) &
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (parent == null || parent.outstandingAmountPaisa <= 0) return;
    final applied = creditPaisa > parent.outstandingAmountPaisa
        ? parent.outstandingAmountPaisa
        : creditPaisa;
    final nextOut = parent.outstandingAmountPaisa - applied;
    final nextStatus =
        nextOut == 0 ? InvoiceStatus.paid : InvoiceStatus.partiallyPaid;
    await (_db.update(_db.invoices)..where((t) => t.id.equals(parent.id))).write(
      InvoicesCompanion(
        outstandingAmountPaisa: Value(nextOut),
        status: Value(nextStatus.value),
        updatedAt: Value(now),
        revision: Value(parent.revision + 1),
        syncStatus: Value(SyncStatus.pending.value),
      ),
    );
  }

  Future<String> _insertPaymentRow({
    required String workspaceId,
    String? invoiceId,
    String? customerId,
    String? supplierId,
    required String accountId,
    String? transactionId,
    required String direction,
    required String method,
    required String category,
    required int amountPaisa,
    required DateTime paidAt,
    String? notes,
    required String idempotencyKey,
    required DateTime now,
  }) async {
    final payId = IdGenerator.nextUuid();
    await _db.into(_db.payments).insert(
          PaymentsCompanion.insert(
            id: payId,
            workspaceId: workspaceId,
            invoiceId: Value(invoiceId),
            customerId: Value(customerId),
            supplierId: Value(supplierId),
            accountId: accountId,
            transactionId: Value(transactionId),
            paymentDirection: direction,
            paymentMethod: Value(method),
            paymentCategory: Value(category),
            amountPaisa: amountPaisa,
            paidAt: paidAt,
            notes: Value(notes),
            idempotencyKey: idempotencyKey,
            createdAt: now,
            updatedAt: now,
          ),
        );
    return payId;
  }

  Future<void> _postBalancedJournalEntry({
    required String workspaceId,
    required String description,
    required DateTime transactionDate,
    required String sourceEntityType,
    required String sourceEntityId,
    required String idempotencyKey,
    required List<_JournalDraftLine> lines,
    required DateTime now,
  }) async {
    // Filter out zero-amount lines so SQLite CHECK constraint is never violated.
    final nonZero = lines
        .where((l) => l.debitPaisa > 0 || l.creditPaisa > 0)
        .toList();

    var totalDebits = 0;
    var totalCredits = 0;
    for (final l in nonZero) {
      if (l.debitPaisa > 0 && l.creditPaisa > 0) {
        throw const AccountingInvariantException(
          'A single journal line cannot have both debit and credit > 0.',
        );
      }
      totalDebits += l.debitPaisa;
      totalCredits += l.creditPaisa;
    }

    if (nonZero.length < 2 || totalDebits <= 0 || totalDebits != totalCredits) {
      throw AccountingInvariantException(
        'Unbalanced journal entry ($description): debit=$totalDebits, credit=$totalCredits.',
      );
    }

    final jeId = IdGenerator.nextUuid();
    await _db.into(_db.journalEntries).insert(
          JournalEntriesCompanion.insert(
            id: jeId,
            workspaceId: workspaceId,
            description: description,
            transactionDate: transactionDate,
            status: const Value('posted'),
            idempotencyKey: idempotencyKey,
            sourceEntityType: Value(sourceEntityType),
            sourceEntityId: Value(sourceEntityId),
            createdAt: now,
            updatedAt: now,
          ),
        );

    for (final l in nonZero) {
      await _db.into(_db.journalLines).insert(
            JournalLinesCompanion.insert(
              id: IdGenerator.nextUuid(),
              journalEntryId: jeId,
              workspaceId: workspaceId,
              accountId: l.accountId,
              debitAmountPaisa: Value(l.debitPaisa),
              creditAmountPaisa: Value(l.creditPaisa),
              lineMemo: Value(l.memo),
              createdAt: now,
              updatedAt: now,
            ),
          );
    }
  }

  Future<void> _enqueueSync({
    required String workspaceId,
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, Object?> payload,
    required String idempotencyKey,
    required DateTime now,
  }) async {
    await _db.into(_db.syncQueue).insert(
          SyncQueueCompanion.insert(
            id: IdGenerator.nextUuid(),
            workspaceId: workspaceId,
            entityType: entityType,
            entityId: entityId,
            operation: operation,
            payloadJson: jsonEncode(payload),
            idempotencyKey: idempotencyKey,
            createdAt: now,
            updatedAt: now,
          ),
        );
  }
}
