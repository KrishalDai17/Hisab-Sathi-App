import 'package:drift/drift.dart';
import 'identity_tables.dart';

@TableIndex(name: 'idx_accounts_workspace', columns: {#workspaceId})
@TableIndex(name: 'idx_accounts_sync', columns: {#syncStatus})
@DataClassName('AccountRow')
class Accounts extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get name => text()();
  TextColumn get accountKind => text()(); // cash | bank | wallet | asset | liability | equity | revenue | expense
  TextColumn get code => text().nullable()();
  IntColumn get openingBalancePaisa =>
      integer().withDefault(const Constant(0))();
  IntColumn get currentBalancePaisa =>
      integer().withDefault(const Constant(0))();
  TextColumn get currencyCode =>
      text().withDefault(const Constant('NPR'))();
  BoolColumn get isSystemAccount =>
      boolean().withDefault(const Constant(false))();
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

@TableIndex(name: 'idx_categories_workspace', columns: {#workspaceId})
@DataClassName('CategoryRow')
class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get name => text()();
  TextColumn get nameNe => text().nullable()();
  TextColumn get categoryType => text()(); // income | expense | both
  TextColumn get iconName => text().withDefault(const Constant('category'))();
  TextColumn get colorHex => text().withDefault(const Constant('#14593E'))();
  BoolColumn get isSystem => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(
  name: 'idx_transactions_ws_date',
  columns: {#workspaceId, #transactionDate},
)
@TableIndex(name: 'idx_transactions_account', columns: {#accountId})
@TableIndex(name: 'idx_transactions_sync', columns: {#syncStatus})
@DataClassName('TransactionRow')
class Transactions extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get accountId => text().references(Accounts, #id)();
  TextColumn get categoryId =>
      text().nullable().references(Categories, #id)();
  TextColumn get transactionType => text()(); // income | expense | transfer
  IntColumn get amountPaisa => integer()();
  TextColumn get description => text()();
  TextColumn get notes => text().nullable()();
  TextColumn get destinationAccountId =>
      text().nullable().references(Accounts, #id)();
  TextColumn get transferGroupId => text().nullable()();
  DateTimeColumn get transactionDate => dateTime()();
  TextColumn get status => text().withDefault(const Constant('posted'))(); // draft | posted | reversed
  TextColumn get reversedTransactionId => text().nullable()();
  TextColumn get idempotencyKey => text()();
  TextColumn get currencyCode =>
      text().withDefault(const Constant('NPR'))();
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

@TableIndex(name: 'idx_budgets_workspace', columns: {#workspaceId})
@DataClassName('BudgetRow')
class Budgets extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get categoryId =>
      text().nullable().references(Categories, #id)();
  TextColumn get name => text()();
  IntColumn get limitPaisa => integer()();
  TextColumn get periodType =>
      text().withDefault(const Constant('monthly'))();
  IntColumn get year => integer()();
  IntColumn get month => integer()();
  IntColumn get alertThresholdPercent =>
      integer().withDefault(const Constant(80))();
  IntColumn get dangerThresholdPercent =>
      integer().withDefault(const Constant(100))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
        'CHECK (limit_paisa >= 0)',
      ];
}

@TableIndex(name: 'idx_savings_goals_ws', columns: {#workspaceId})
@DataClassName('SavingsGoalRow')
class SavingsGoals extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get name => text()();
  IntColumn get targetAmountPaisa => integer()();
  IntColumn get savedAmountPaisa =>
      integer().withDefault(const Constant(0))();
  DateTimeColumn get targetDate => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_recurring_tx_ws', columns: {#workspaceId})
@DataClassName('RecurringTransactionRow')
class RecurringTransactions extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get accountId => text().references(Accounts, #id)();
  TextColumn get categoryId =>
      text().nullable().references(Categories, #id)();
  TextColumn get transactionType => text()();
  IntColumn get amountPaisa => integer()();
  TextColumn get description => text()();
  TextColumn get frequency => text()(); // daily | weekly | monthly | yearly
  DateTimeColumn get nextDueDate => dateTime()();
  DateTimeColumn get lastGeneratedDueDate => dateTime().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
