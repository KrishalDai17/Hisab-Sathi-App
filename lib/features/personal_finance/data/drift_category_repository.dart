import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/finance_models.dart';
import '../domain/finance_repositories.dart';

class DriftCategoryRepository implements CategoryRepository {
  DriftCategoryRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<CategoryEntity>> listCategories(String workspaceId) async {
    final rows = await (_db.select(_db.categories)
          ..where(
            (t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .get();
    return rows.map(_mapCategory).toList();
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
