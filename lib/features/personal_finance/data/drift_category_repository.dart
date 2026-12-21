import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/finance_models.dart';
import '../domain/finance_repositories.dart';

class DefaultCategoryTemplate {
  const DefaultCategoryTemplate({
    required this.key,
    required this.name,
    required this.nameNe,
    required this.categoryType,
    required this.iconName,
    required this.colorHex,
  });

  final String key;
  final String name;
  final String nameNe;
  final String categoryType;
  final String iconName;
  final String colorHex;
}

class DriftCategoryRepository implements CategoryRepository {
  DriftCategoryRepository(this._db);

  final AppDatabase _db;

  static const List<DefaultCategoryTemplate> defaultPersonalCategories = [
    // 7 Default Income Categories
    DefaultCategoryTemplate(
      key: 'salary',
      name: 'Salary',
      nameNe: 'तलब',
      categoryType: 'income',
      iconName: 'wallet',
      colorHex: '#187A4E',
    ),
    DefaultCategoryTemplate(
      key: 'business_income',
      name: 'Business income',
      nameNe: 'व्यवसाय आम्दानी',
      categoryType: 'income',
      iconName: 'storefront',
      colorHex: '#14593E',
    ),
    DefaultCategoryTemplate(
      key: 'freelancing',
      name: 'Freelancing',
      nameNe: 'फ्रिल्यान्स',
      categoryType: 'income',
      iconName: 'laptop',
      colorHex: '#E09112',
    ),
    DefaultCategoryTemplate(
      key: 'investment_income',
      name: 'Investment income',
      nameNe: 'लगानी आम्दानी',
      categoryType: 'income',
      iconName: 'trending_up',
      colorHex: '#187A4E',
    ),
    DefaultCategoryTemplate(
      key: 'rental_income',
      name: 'Rental income',
      nameNe: 'भाडा आम्दानी',
      categoryType: 'income',
      iconName: 'home',
      colorHex: '#2563EB',
    ),
    DefaultCategoryTemplate(
      key: 'gift',
      name: 'Gift',
      nameNe: 'उपहार',
      categoryType: 'income',
      iconName: 'card_giftcard',
      colorHex: '#339652',
    ),
    DefaultCategoryTemplate(
      key: 'other_income',
      name: 'Other income',
      nameNe: 'अन्य आम्दानी',
      categoryType: 'income',
      iconName: 'payments',
      colorHex: '#14593E',
    ),
    // 14 Default Expense Categories
    DefaultCategoryTemplate(
      key: 'food',
      name: 'Food',
      nameNe: 'खाना',
      categoryType: 'expense',
      iconName: 'restaurant',
      colorHex: '#E09112',
    ),
    DefaultCategoryTemplate(
      key: 'groceries',
      name: 'Groceries',
      nameNe: 'किराना',
      categoryType: 'expense',
      iconName: 'shopping_cart',
      colorHex: '#14593E',
    ),
    DefaultCategoryTemplate(
      key: 'transportation',
      name: 'Transportation',
      nameNe: 'यातायात',
      categoryType: 'expense',
      iconName: 'directions_bus',
      colorHex: '#2563EB',
    ),
    DefaultCategoryTemplate(
      key: 'shopping',
      name: 'Shopping',
      nameNe: 'किनमेल',
      categoryType: 'expense',
      iconName: 'shopping_bag',
      colorHex: '#2563EB',
    ),
    DefaultCategoryTemplate(
      key: 'rent',
      name: 'Rent',
      nameNe: 'घरभाडा',
      categoryType: 'expense',
      iconName: 'home',
      colorHex: '#CF3131',
    ),
    DefaultCategoryTemplate(
      key: 'education',
      name: 'Education',
      nameNe: 'शिक्षा',
      categoryType: 'expense',
      iconName: 'school',
      colorHex: '#2563EB',
    ),
    DefaultCategoryTemplate(
      key: 'healthcare',
      name: 'Healthcare',
      nameNe: 'स्वास्थ्य',
      categoryType: 'expense',
      iconName: 'local_hospital',
      colorHex: '#CF3131',
    ),
    DefaultCategoryTemplate(
      key: 'entertainment',
      name: 'Entertainment',
      nameNe: 'मनोरञ्जन',
      categoryType: 'expense',
      iconName: 'movie',
      colorHex: '#E09112',
    ),
    DefaultCategoryTemplate(
      key: 'utilities',
      name: 'Utilities',
      nameNe: 'बिजुली / पानी',
      categoryType: 'expense',
      iconName: 'bolt',
      colorHex: '#CF3131',
    ),
    DefaultCategoryTemplate(
      key: 'internet',
      name: 'Internet',
      nameNe: 'इन्टरनेट',
      categoryType: 'expense',
      iconName: 'wifi',
      colorHex: '#2563EB',
    ),
    DefaultCategoryTemplate(
      key: 'mobile_recharge',
      name: 'Mobile recharge',
      nameNe: 'मोबाइल रिचार्ज',
      categoryType: 'expense',
      iconName: 'smartphone',
      colorHex: '#14593E',
    ),
    DefaultCategoryTemplate(
      key: 'travel',
      name: 'Travel',
      nameNe: 'यात्रा',
      categoryType: 'expense',
      iconName: 'flight',
      colorHex: '#2563EB',
    ),
    DefaultCategoryTemplate(
      key: 'personal_care',
      name: 'Personal care',
      nameNe: 'व्यक्तिगत हेरचाह',
      categoryType: 'expense',
      iconName: 'spa',
      colorHex: '#E09112',
    ),
    DefaultCategoryTemplate(
      key: 'other_expense',
      name: 'Other',
      nameNe: 'अन्य',
      categoryType: 'expense',
      iconName: 'category',
      colorHex: '#636E69',
    ),
  ];

  @override
  Future<List<CategoryEntity>> listCategories(String workspaceId) async {
    final rows = await (_db.select(_db.categories)
          ..where(
            (t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull(),
          )
          ..orderBy([
            (t) => OrderingTerm.desc(t.isSystem),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .get();
    return rows.map(_mapCategory).toList();
  }

  @override
  Stream<List<CategoryEntity>> watchCategories(String workspaceId) {
    return (_db.select(_db.categories)
          ..where(
            (t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull(),
          )
          ..orderBy([
            (t) => OrderingTerm.desc(t.isSystem),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .watch()
        .map((rows) => rows.map(_mapCategory).toList());
  }

  @override
  Future<CategoryEntity> createCategory({
    required String workspaceId,
    required String name,
    String? nameNe,
    required String categoryType,
    String iconName = 'category',
    String colorHex = '#14593E',
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationException('Category name cannot be empty.');
    }

    final existing = await (_db.select(_db.categories)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.categoryType.equals(categoryType) &
                t.deletedAt.isNull(),
          ))
        .get();
    if (existing.any(
      (c) => c.name.trim().toLowerCase() == trimmed.toLowerCase(),
    )) {
      throw DuplicateOperationException(
        'Category "$trimmed" already exists in this workspace.',
      );
    }

    final now = DateTime.now().toUtc();
    final id = IdGenerator.nextUuid();

    await _db.transaction(() async {
      await _db.into(_db.categories).insert(
            CategoriesCompanion.insert(
              id: id,
              workspaceId: workspaceId,
              name: trimmed,
              nameNe: Value(nameNe),
              categoryType: categoryType,
              iconName: Value(iconName),
              colorHex: Value(colorHex),
              createdAt: now,
              updatedAt: now,
            ),
          );

      await _db.into(_db.syncQueue).insert(
            SyncQueueCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'category',
              entityId: id,
              operation: 'insert',
              payloadJson: '{"id":"$id","name":"$trimmed","type":"$categoryType"}',
              idempotencyKey: 'cat-create-$id',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    final row = await (_db.select(_db.categories)
          ..where((t) => t.id.equals(id)))
        .getSingle();
    return _mapCategory(row);
  }

  @override
  Future<void> ensureDefaultPersonalCategories(String workspaceId) async {
    final existing = await listCategories(workspaceId);
    final existingKeys = existing
        .map((c) => '${c.categoryType}:${c.name.toLowerCase()}')
        .toSet();
    final now = DateTime.now().toUtc();

    await _db.transaction(() async {
      for (final template in defaultPersonalCategories) {
        final lookup =
            '${template.categoryType}:${template.name.toLowerCase()}';
        if (existingKeys.contains(lookup)) continue;

        await _db.into(_db.categories).insert(
              CategoriesCompanion.insert(
                id: 'cat-$workspaceId-${template.key}',
                workspaceId: workspaceId,
                name: template.name,
                nameNe: Value(template.nameNe),
                categoryType: template.categoryType,
                iconName: Value(template.iconName),
                colorHex: Value(template.colorHex),
                isSystem: const Value(true),
                createdAt: now,
                updatedAt: now,
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
    });
  }

  CategoryEntity _mapCategory(CategoryRow r) => CategoryEntity(
        id: r.id,
        workspaceId: r.workspaceId,
        name: r.name,
        nameNe: r.nameNe,
        categoryType: r.categoryType,
        iconName: r.iconName,
        colorHex: r.colorHex,
        isSystem: r.isSystem,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
        revision: r.revision,
        syncStatus: SyncStatus.fromValue(r.syncStatus),
      );
}
