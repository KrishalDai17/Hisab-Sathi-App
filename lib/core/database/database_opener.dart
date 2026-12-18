import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import '../constants/app_constants.dart';
import '../errors/app_exception.dart';
import '../security/encryption_key_service.dart';
import '../security/safe_logger.dart';
import 'app_database.dart';

/// Opens the local-first Drift database with SQLCipher encryption verified.
abstract final class DatabaseOpener {
  /// Opens the app-private encrypted SQLite database using the key managed
  /// by [EncryptionKeyService].
  static Future<({AppDatabase database, File file, String rawPragmaKey})>
      openEncryptedAppDatabase({
    required EncryptionKeyService keyService,
    Directory? overrideDirectory,
  }) async {
    final keyHex = await keyService.getOrCreateDatabaseKeyHex();
    final pragmaKey = EncryptionKeyService.formatRawPragmaKey(keyHex);

    final docsDir =
        overrideDirectory ?? await getApplicationDocumentsDirectory();
    if (!docsDir.existsSync()) {
      docsDir.createSync(recursive: true);
    }

    final dbFile = File(p.join(docsDir.path, AppConstants.databaseFileName));
    final database = openEncryptedFileDatabase(
      file: dbFile,
      rawPragmaKey: pragmaKey,
    );
    return (database: database, file: dbFile, rawPragmaKey: pragmaKey);
  }

  /// Opens a file-backed encrypted SQLCipher database for production or tests.
  static AppDatabase openEncryptedFileDatabase({
    required File file,
    required String rawPragmaKey,
    bool logStatements = false,
  }) {
    final executor = NativeDatabase(
      file,
      logStatements: logStatements,
      setup: (Database db) {
        _configureSqlCipher(db, rawPragmaKey);
      },
    );
    return AppDatabase(executor);
  }

  /// Opens an in-memory SQLCipher-enabled database for fast isolated tests.
  static AppDatabase openInMemoryDatabase({String? rawPragmaKey}) {
    final executor = NativeDatabase.memory(
      setup: (Database db) {
        if (rawPragmaKey != null) {
          _configureSqlCipher(db, rawPragmaKey);
        } else {
          db.execute('PRAGMA foreign_keys = ON;');
        }
      },
    );
    return AppDatabase(executor);
  }

  static void _configureSqlCipher(Database db, String rawPragmaKey) {
    final cipherVersion = db.select('PRAGMA cipher_version;');
    if (cipherVersion.isEmpty) {
      throw const DatabaseSecurityException(
        'SQLCipher is not active in the loaded SQLite runtime.',
      );
    }
    db.execute('PRAGMA key = "$rawPragmaKey";');
    db.execute('PRAGMA cipher_compatibility = 4;');
    db.execute('PRAGMA foreign_keys = ON;');
    // Touch sqlite_master so an invalid key fails immediately at open time.
    db.select('SELECT count(*) FROM sqlite_master;');
    SafeLogger.info(
      'DatabaseOpener',
      'Opened encrypted SQLCipher database (cipher_version=${cipherVersion.first.values.first})',
    );
  }

  static Future<Directory> resolvePrivateReceiptsDirectory({
    Directory? overrideDirectory,
  }) async {
    final docsDir =
        overrideDirectory ?? await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docsDir.path, AppConstants.receiptsDirectoryName));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  static Future<Directory> resolvePrivateBackupsDirectory({
    Directory? overrideDirectory,
  }) async {
    final docsDir =
        overrideDirectory ?? await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docsDir.path, AppConstants.backupsDirectoryName));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }
}

/// Convenience helper for converting Drift [QueryExecutor] wrappers if needed.
QueryExecutor createInMemoryExecutor() => NativeDatabase.memory();
