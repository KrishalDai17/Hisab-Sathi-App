import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/business_models.dart';
import '../domain/business_repositories.dart';
import 'drift_business_settings_repository.dart';

class DriftInventoryRepository implements InventoryRepository {
  DriftInventoryRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<ProductModel>> listProducts(
    String workspaceId, {
    bool includeArchived = false,
    String? searchQuery,
    String? categoryFilter,
  }) async {
    final products = await (_db.select(_db.products)
          ..where((t) {
            var expr = t.workspaceId.equals(workspaceId) & t.deletedAt.isNull();
            if (!includeArchived) {
              expr = expr & t.isArchived.equals(false);
            }
            final q = searchQuery?.trim().toLowerCase();
            if (q != null && q.isNotEmpty) {
              expr = expr &
                  (t.name.lower().contains(q) |
                      t.sku.lower().contains(q) |
                      t.barcode.lower().contains(q));
            }
            if (categoryFilter != null && categoryFilter.isNotEmpty) {
              expr = expr & t.categoryName.equals(categoryFilter);
            }
            return expr;
          })
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .get();

    final invRows = await (_db.select(_db.inventory)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final invByProduct = {for (final r in invRows) r.productId: r};

    return products.map((p) {
      final inv = invByProduct[p.id];
      return _mapProduct(p, inv);
    }).toList();
  }

  @override
  Future<ProductModel?> getProduct(String workspaceId, String productId) async {
    final row = await (_db.select(_db.products)
          ..where(
            (t) =>
                t.id.equals(productId) &
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (row == null) return null;
    final inv = await (_db.select(_db.inventory)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.productId.equals(productId),
          ))
        .getSingleOrNull();
    return _mapProduct(row, inv);
  }

  @override
  Future<ProductModel> saveProduct(SaveProductInput input) async {
    final trimmed = input.name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationException('Product name is required.');
    }
    if (input.costPricePaisa < 0 || input.sellingPricePaisa < 0) {
      throw const ValidationException('Prices cannot be negative.');
    }
    if (input.openingStock < 0) {
      throw const ValidationException('Opening stock cannot be negative.');
    }

    final now = DateTime.now().toUtc();
    late String productId;

    await _db.transaction(() async {
      if (input.id == null) {
        productId = IdGenerator.nextUuid();
        await _db.into(_db.products).insert(
              ProductsCompanion.insert(
                id: productId,
                workspaceId: input.workspaceId,
                name: trimmed,
                sku: Value(input.sku?.trim()),
                barcode: Value(input.barcode?.trim()),
                categoryName: Value(input.categoryName?.trim()),
                unit: Value(input.unit.trim().isEmpty ? 'pcs' : input.unit.trim()),
                costPricePaisa: Value(input.costPricePaisa),
                sellingPricePaisa: Value(input.sellingPricePaisa),
                reorderLevel: Value(input.reorderLevel),
                isTaxable: Value(input.isTaxable),
                description: Value(input.description?.trim()),
                imagePath: Value(input.imagePath),
                createdAt: now,
                updatedAt: now,
              ),
            );

        await _db.into(_db.inventory).insert(
              InventoryCompanion.insert(
                id: IdGenerator.nextUuid(),
                workspaceId: input.workspaceId,
                productId: productId,
                quantityOnHand: Value(input.openingStock),
                weightedAvgCostPaisa: Value(input.costPricePaisa),
                createdAt: now,
                updatedAt: now,
              ),
            );

        if (input.openingStock > 0) {
          await _db.into(_db.stockMovements).insert(
                StockMovementsCompanion.insert(
                  id: IdGenerator.nextUuid(),
                  workspaceId: input.workspaceId,
                  productId: productId,
                  movementType: 'in',
                  quantityDelta: input.openingStock,
                  unitCostPaisa: Value(input.costPricePaisa),
                  referenceType: const Value('opening_stock'),
                  referenceId: Value(productId),
                  notes: const Value('Opening stock balance'),
                  occurredAt: now,
                  createdAt: now,
                  updatedAt: now,
                ),
              );
        }
      } else {
        productId = input.id!;
        final existing = await (_db.select(_db.products)
              ..where(
                (t) =>
                    t.id.equals(productId) &
                    t.workspaceId.equals(input.workspaceId),
              ))
            .getSingleOrNull();
        if (existing == null) {
          throw NotFoundException('Product $productId not found.');
        }

        await (_db.update(_db.products)..where((t) => t.id.equals(productId)))
            .write(
          ProductsCompanion(
            name: Value(trimmed),
            sku: Value(input.sku?.trim()),
            barcode: Value(input.barcode?.trim()),
            categoryName: Value(input.categoryName?.trim()),
            unit: Value(input.unit.trim().isEmpty ? 'pcs' : input.unit.trim()),
            costPricePaisa: Value(input.costPricePaisa),
            sellingPricePaisa: Value(input.sellingPricePaisa),
            reorderLevel: Value(input.reorderLevel),
            isTaxable: Value(input.isTaxable),
            description: Value(input.description?.trim()),
            imagePath: Value(input.imagePath),
            updatedAt: Value(now),
            revision: Value(existing.revision + 1),
            syncStatus: Value(SyncStatus.pending.value),
          ),
        );
      }
    });

    return (await getProduct(input.workspaceId, productId))!;
  }

  @override
  Future<void> setProductArchived({
    required String workspaceId,
    required String productId,
    required bool archived,
  }) async {
    final existing = await getProduct(workspaceId, productId);
    if (existing == null) {
      throw NotFoundException('Product $productId not found.');
    }
    await (_db.update(_db.products)..where((t) => t.id.equals(productId)))
        .write(
      ProductsCompanion(
        isArchived: Value(archived),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  @override
  Future<ProductModel> adjustStock({
    required String workspaceId,
    required String productId,
    required int quantityDelta,
    required String reason,
    int? unitCostPaisa,
  }) async {
    if (quantityDelta == 0) {
      throw const ValidationException('Stock adjustment cannot be zero.');
    }
    if (reason.trim().isEmpty) {
      throw const ValidationException(
        'A reason is required for manual stock adjustments.',
      );
    }

    final settings =
        await DriftBusinessSettingsRepository(_db).getSettings(workspaceId);
    final now = DateTime.now().toUtc();

    await _db.transaction(() async {
      final product = await (_db.select(_db.products)
            ..where(
              (t) =>
                  t.id.equals(productId) &
                  t.workspaceId.equals(workspaceId) &
                  t.deletedAt.isNull(),
            ))
          .getSingleOrNull();
      if (product == null) {
        throw NotFoundException('Product $productId not found.');
      }

      final inv = await (_db.select(_db.inventory)
            ..where(
              (t) =>
                  t.workspaceId.equals(workspaceId) &
                  t.productId.equals(productId),
            ))
          .getSingleOrNull();

      final currentQty = inv?.quantityOnHand ?? 0;
      final currentWac = inv?.weightedAvgCostPaisa ?? product.costPricePaisa;
      final nextQty = currentQty + quantityDelta;

      if (nextQty < 0 && !settings.allowNegativeStock) {
        throw ValidationException(
          'Insufficient stock for "${product.name}". Available: $currentQty ${product.unit}.',
        );
      }

      var nextWac = currentWac;
      final costUsed = unitCostPaisa ?? currentWac;
      if (quantityDelta > 0 && nextQty > 0) {
        nextWac = ((currentQty * currentWac) + (quantityDelta * costUsed)) ~/
            nextQty;
      }

      if (inv == null) {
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
        await (_db.update(_db.inventory)..where((t) => t.id.equals(inv.id)))
            .write(
          InventoryCompanion(
            quantityOnHand: Value(nextQty),
            weightedAvgCostPaisa: Value(nextWac),
            updatedAt: Value(now),
            revision: Value(inv.revision + 1),
            syncStatus: Value(SyncStatus.pending.value),
          ),
        );
      }

      await _db.into(_db.stockMovements).insert(
            StockMovementsCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              productId: productId,
              movementType: 'adjustment',
              quantityDelta: quantityDelta,
              unitCostPaisa: Value(costUsed),
              referenceType: const Value('manual_adjustment'),
              referenceId: Value(productId),
              notes: Value(reason.trim()),
              occurredAt: now,
              createdAt: now,
              updatedAt: now,
            ),
          );

      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'inventory',
              entityId: productId,
              action: 'adjust_stock',
              previousSummary: Value(jsonEncode({'quantity': currentQty})),
              newSummary: jsonEncode({
                'quantity': nextQty,
                'delta': quantityDelta,
                'reason': reason.trim(),
              }),
              createdAt: now,
            ),
          );
    });

    return (await getProduct(workspaceId, productId))!;
  }

  @override
  Future<List<StockMovementModel>> listStockMovements(
    String workspaceId, {
    String? productId,
  }) async {
    final rows = await (_db.select(_db.stockMovements)
          ..where((t) {
            var expr = t.workspaceId.equals(workspaceId) & t.deletedAt.isNull();
            if (productId != null) {
              expr = expr & t.productId.equals(productId);
            }
            return expr;
          })
          ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]))
        .get();

    final products = await (_db.select(_db.products)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final nameById = {for (final p in products) p.id: p.name};

    return rows
        .map(
          (r) => StockMovementModel(
            id: r.id,
            workspaceId: r.workspaceId,
            productId: r.productId,
            productName: nameById[r.productId] ?? 'Product',
            movementType: r.movementType,
            quantityDelta: r.quantityDelta,
            unitCostPaisa: r.unitCostPaisa,
            referenceType: r.referenceType,
            referenceId: r.referenceId,
            notes: r.notes,
            occurredAt: r.occurredAt,
          ),
        )
        .toList();
  }

  ProductModel _mapProduct(ProductRow p, InventoryRow? inv) => ProductModel(
        id: p.id,
        workspaceId: p.workspaceId,
        name: p.name,
        sku: p.sku,
        barcode: p.barcode,
        categoryName: p.categoryName,
        unit: p.unit,
        costPricePaisa: p.costPricePaisa,
        sellingPricePaisa: p.sellingPricePaisa,
        reorderLevel: p.reorderLevel,
        quantityOnHand: inv?.quantityOnHand ?? 0,
        weightedAvgCostPaisa: inv?.weightedAvgCostPaisa ?? p.costPricePaisa,
        isTaxable: p.isTaxable,
        isArchived: p.isArchived,
        description: p.description,
        imagePath: p.imagePath,
        createdAt: p.createdAt,
        updatedAt: p.updatedAt,
      );
}
