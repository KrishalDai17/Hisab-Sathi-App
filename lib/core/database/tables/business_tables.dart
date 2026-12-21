import 'package:drift/drift.dart';
import 'identity_tables.dart';
import 'personal_finance_tables.dart';

@TableIndex(name: 'idx_customers_ws', columns: {#workspaceId})
@DataClassName('CustomerRow')
class Customers extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get email => text().nullable()();
  IntColumn get openingBalancePaisa =>
      integer().withDefault(const Constant(0))();
  IntColumn get receivableBalancePaisa =>
      integer().withDefault(const Constant(0))();
  IntColumn get creditLimitPaisa => integer().nullable()();
  BoolColumn get isArchived =>
      boolean().withDefault(const Constant(false))();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_suppliers_ws', columns: {#workspaceId})
@DataClassName('SupplierRow')
class Suppliers extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get email => text().nullable()();
  IntColumn get openingBalancePaisa =>
      integer().withDefault(const Constant(0))();
  IntColumn get payableBalancePaisa =>
      integer().withDefault(const Constant(0))();
  BoolColumn get isArchived =>
      boolean().withDefault(const Constant(false))();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_products_ws', columns: {#workspaceId})
@DataClassName('ProductRow')
class Products extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get sku => text().nullable()();
  TextColumn get barcode => text().nullable()();
  TextColumn get categoryName => text().nullable()();
  TextColumn get name => text()();
  TextColumn get unit => text().withDefault(const Constant('pcs'))();
  IntColumn get costPricePaisa => integer().withDefault(const Constant(0))();
  IntColumn get sellingPricePaisa =>
      integer().withDefault(const Constant(0))();
  IntColumn get reorderLevel => integer().withDefault(const Constant(5))();
  TextColumn get description => text().nullable()();
  TextColumn get imagePath => text().nullable()();
  BoolColumn get isTaxable => boolean().withDefault(const Constant(true))();
  BoolColumn get isArchived =>
      boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_inventory_ws', columns: {#workspaceId})
@DataClassName('InventoryRow')
class Inventory extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get productId => text().references(Products, #id)();
  IntColumn get quantityOnHand => integer().withDefault(const Constant(0))();
  IntColumn get weightedAvgCostPaisa =>
      integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {workspaceId, productId},
      ];
}

@TableIndex(name: 'idx_stock_movements_ws', columns: {#workspaceId})
@DataClassName('StockMovementRow')
class StockMovements extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get movementType => text()(); // in | out | adjustment
  IntColumn get quantityDelta => integer()();
  IntColumn get unitCostPaisa => integer().withDefault(const Constant(0))();
  TextColumn get referenceType => text().nullable()();
  TextColumn get referenceId => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_invoices_ws', columns: {#workspaceId})
@DataClassName('InvoiceRow')
class Invoices extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get customerId =>
      text().nullable().references(Customers, #id)();
  TextColumn get supplierId =>
      text().nullable().references(Suppliers, #id)();
  TextColumn get invoiceNumber => text()();
  TextColumn get invoiceType => text()(); // sale | purchase | sales_return | purchase_return
  IntColumn get subtotalPaisa => integer().withDefault(const Constant(0))();
  IntColumn get discountPaisa => integer().withDefault(const Constant(0))();
  IntColumn get taxAmountPaisa => integer().withDefault(const Constant(0))();
  IntColumn get taxRateBasisPoints => integer().withDefault(const Constant(0))();
  BoolColumn get isTaxInclusive =>
      boolean().withDefault(const Constant(false))();
  IntColumn get totalAmountPaisa => integer()();
  IntColumn get paidAmountPaisa => integer().withDefault(const Constant(0))();
  IntColumn get outstandingAmountPaisa =>
      integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  TextColumn get notes => text().nullable()();
  TextColumn get paymentTerms => text().nullable()();
  TextColumn get parentInvoiceId => text().nullable()();
  DateTimeColumn get issuedAt => dateTime()();
  DateTimeColumn get dueAt => dateTime().nullable()();
  TextColumn get idempotencyKey => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {workspaceId, invoiceNumber},
        {workspaceId, idempotencyKey},
      ];
}

@TableIndex(name: 'idx_invoice_items_invoice', columns: {#invoiceId})
@DataClassName('InvoiceItemRow')
class InvoiceItems extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get invoiceId => text().references(Invoices, #id)();
  TextColumn get productId =>
      text().nullable().references(Products, #id)();
  TextColumn get itemName => text()();
  IntColumn get quantity => integer()();
  IntColumn get unitPricePaisa => integer()();
  IntColumn get discountPaisa => integer().withDefault(const Constant(0))();
  IntColumn get taxAmountPaisa => integer().withDefault(const Constant(0))();
  BoolColumn get isTaxable => boolean().withDefault(const Constant(true))();
  IntColumn get costPriceAtSalePaisa =>
      integer().withDefault(const Constant(0))();
  IntColumn get lineTotalPaisa => integer()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_payments_ws', columns: {#workspaceId})
@DataClassName('PaymentRow')
class Payments extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get invoiceId => text().nullable().references(Invoices, #id)();
  TextColumn get customerId =>
      text().nullable().references(Customers, #id)();
  TextColumn get supplierId =>
      text().nullable().references(Suppliers, #id)();
  TextColumn get accountId => text().references(Accounts, #id)();
  TextColumn get paymentDirection => text()(); // inbound | outbound
  TextColumn get paymentMethod =>
      text().withDefault(const Constant('cash'))(); // cash | bank | wallet | other
  TextColumn get paymentCategory =>
      text().withDefault(const Constant('customer_receipt'))();
  TextColumn get transactionId => text().nullable()();
  IntColumn get amountPaisa => integer()();
  DateTimeColumn get paidAt => dateTime()();
  TextColumn get notes => text().nullable()();
  TextColumn get idempotencyKey => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {workspaceId, idempotencyKey},
      ];

  @override
  List<String> get customConstraints => [
        'CHECK (amount_paisa > 0)',
      ];
}
