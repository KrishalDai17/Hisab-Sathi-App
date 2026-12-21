# Inventory Management & Costing Method

## 1. Inventory Costing Method: Weighted Average Cost (WAC)
Hisab Sathi uses **Weighted Average Cost (WAC)** stored in exact integer paisa (`Inventory.weightedAvgCostPaisa`) per `{workspaceId, productId}`:

- **Opening Stock:** Initializes `weightedAvgCostPaisa = product.costPricePaisa`.
- **Confirmed Purchase (`InvoiceType.purchase`):**
  - Effective pre-tax unit cost `unitCost = netLineCost ~/ quantity`.
  - If `oldQty <= 0`, `newWac = unitCost`.
  - Otherwise, `newWac = ((oldQty * oldWac) + netLineCost) ~/ (oldQty + newQty)`.
  - Updates `Inventory.quantityOnHand`, `Inventory.weightedAvgCostPaisa`, and `Products.costPricePaisa`.
- **Confirmed Sale (`InvoiceType.sale`):**
  - Issues inventory at current `weightedAvgCostPaisa`.
  - Records `costPriceAtSalePaisa` on each `InvoiceItem` and posts COGS (`Debit 5001 Cost of Goods Sold`, `Credit 1300 Inventory Asset`).
- **Sales Return (`InvoiceType.sales_return`):**
  - When `restockReturnedItems == true`, increases `quantityOnHand` and reverses COGS (`Debit 1300`, `Credit 5001`).
- **Purchase Return (`InvoiceType.purchase_return`):**
  - Decreases `quantityOnHand` and reduces `Inventory Asset (1300)` / `Purchases (5100)`.

## 2. Negative Stock Protection
- By default, `WorkspaceSettings.allowNegativeStock == false`.
- Any sale, purchase return, or manual stock-out that would reduce `quantityOnHand < 0` throws `ValidationException` and rolls back the transaction.
- Enabling `allowNegativeStock` in **Business Settings** displays an explicit confirmation warning dialog and logs the setting change to `AuditLogs`.

## 3. Manual Stock Adjustments & Alerts
- `DriftInventoryRepository.adjustStock` requires a non-empty `reason` (`ValidationException` otherwise), records a `StockMovements` (`adjustment`) row, and writes an `AuditLogs` entry with previous and new stock counts.
- `ProductModel.isOutOfStock` triggers when `quantityOnHand <= 0`.
- `ProductModel.isLowStock` triggers when `0 < quantityOnHand <= reorderLevel`.
- Inventory valuation sums `quantityOnHand * weightedAvgCostPaisa` across active positive-stock products.
