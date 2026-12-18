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
  IntColumn get openingBalancePaisa =>
      integer().withDefault(const Constant(0))();
  IntColumn get receivableBalancePaisa =>
      integer().withDefault(const Constant(0))();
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
  IntColumn get openingBalancePaisa =>
      integer().withDefault(const Constant(0))();
  IntColumn get payableBalancePaisa =>
      integer().withDefault(const Constant(0))();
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
  TextColumn get name => text()();
  TextColumn get unit => text().withDefault(const Constant('pcs'))();
  IntColumn get costPricePaisa => integer().withDefault(const Constant(0))();
  IntColumn get sellingPricePaisa =>
      integer().withDefault(const Constant(0))();
  IntColumn get reorderLevel => integer().withDefault(const Constant(5))();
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
  TextColumn get referenceType => text().nullable()();
  TextColumn get referenceId => text().nullable()();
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
  TextColumn get invoiceType => text()(); // sale | purchase
  IntColumn get totalAmountPaisa => integer()();
  IntColumn get paidAmountPaisa => integer().withDefault(const Constant(0))();
  IntColumn get outstandingAmountPaisa =>
      integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('posted'))();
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
