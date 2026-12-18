import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import '../errors/app_exception.dart';
import 'safe_logger.dart';

class BackupMetadata {
  const BackupMetadata({
    required this.backupFilePath,
    required this.manifestFilePath,
    required this.sha256Checksum,
    required this.createdAt,
    required this.schemaVersion,
    required this.encryptedWithPassphrase,
  });

  final String backupFilePath;
  final String manifestFilePath;
  final String sha256Checksum;
  final DateTime createdAt;
  final int schemaVersion;
  final bool encryptedWithPassphrase;
}

/// Encrypted SQLCipher backup & restore plus private receipt file storage helper.
class BackupRestoreService {
  const BackupRestoreService();

  /// Exports a consistent SQLCipher-encrypted snapshot using `sqlcipher_export`
  /// keyed with [backupPassphrase], along with a SHA-256 manifest file.
  Future<BackupMetadata> createEncryptedBackup({
    required File liveDatabaseFile,
    required String livePragmaKey,
    required Directory backupDirectory,
    required String backupPassphrase,
    required int schemaVersion,
  }) async {
    if (backupPassphrase.trim().length < 8) {
      throw const ValidationException(
        'Backup passphrase must be at least 8 characters.',
      );
    }
    if (!liveDatabaseFile.existsSync()) {
      throw const BackupRestoreException(
        'Live database file does not exist for backup.',
      );
    }

    if (!backupDirectory.existsSync()) {
      backupDirectory.createSync(recursive: true);
    }

    final timestamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-');
    final backupPath = p.join(backupDirectory.path, 'hisab_sathi_backup_$timestamp.db');
    final manifestPath = '$backupPath.manifest.json';

    final backupFile = File(backupPath);
    if (backupFile.existsSync()) {
      backupFile.deleteSync();
    }

    Database? db;
    try {
      db = sqlite3.open(liveDatabaseFile.path);
      db.execute('PRAGMA key = "$livePragmaKey";');
      db.execute('PRAGMA cipher_compatibility = 4;');

      final escapedPath = backupPath.replaceAll("'", "''");
      final escapedPass = backupPassphrase.replaceAll("'", "''");

      db.execute(
        "ATTACH DATABASE '$escapedPath' AS backup KEY '$escapedPass';",
      );
      db.select("SELECT sqlcipher_export('backup');");
      db.execute('PRAGMA backup.user_version = $schemaVersion;');
      db.execute('DETACH DATABASE backup;');
    } catch (e) {
      SafeLogger.error('BackupRestore', 'Encrypted backup failed', e);
      if (backupFile.existsSync()) {
        backupFile.deleteSync();
      }
      throw BackupRestoreException('Failed to create encrypted backup.', cause: e);
    } finally {
      db?.close();
    }

    final checksum = sha256.convert(await backupFile.readAsBytes()).toString();
    final createdAt = DateTime.now().toUtc();

    final manifest = {
      'app': 'hisab_sathi',
      'schema_version': schemaVersion,
      'created_at': createdAt.toIso8601String(),
      'sha256': checksum,
      'encrypted': true,
    };
    await File(manifestPath).writeAsString(jsonEncode(manifest));

    return BackupMetadata(
      backupFilePath: backupPath,
      manifestFilePath: manifestPath,
      sha256Checksum: checksum,
      createdAt: createdAt,
      schemaVersion: schemaVersion,
      encryptedWithPassphrase: true,
    );
  }

  /// Validates checksum + passphrase on [backupFile], then restores it into
  /// [targetDatabaseFile] encrypted with [targetPragmaKey].
  Future<void> restoreEncryptedBackup({
    required File backupFile,
    required File? manifestFile,
    required String backupPassphrase,
    required File targetDatabaseFile,
    required String targetPragmaKey,
  }) async {
    if (!backupFile.existsSync()) {
      throw const BackupRestoreException('Backup file was not found.');
    }

    if (manifestFile != null && manifestFile.existsSync()) {
      final decoded = jsonDecode(await manifestFile.readAsString())
          as Map<String, dynamic>;
      final expectedHash = decoded['sha256'] as String?;
      final actualHash =
          sha256.convert(await backupFile.readAsBytes()).toString();
      if (expectedHash != null && expectedHash != actualHash) {
        throw const BackupRestoreException(
          'Backup integrity check failed (SHA-256 mismatch).',
        );
      }
    }

    final tempRestored = File('${targetDatabaseFile.path}.restore_tmp');
    if (tempRestored.existsSync()) {
      tempRestored.deleteSync();
    }

    Database? backupDb;
    try {
      backupDb = sqlite3.open(backupFile.path);
      final escapedPass = backupPassphrase.replaceAll("'", "''");
      backupDb.execute("PRAGMA key = '$escapedPass';");
      backupDb.execute('PRAGMA cipher_compatibility = 4;');
      // Verify decryption succeeds before exporting
      backupDb.select('SELECT count(*) FROM sqlite_master;');
      final versionRows = backupDb.select('PRAGMA user_version;');
      final userVersion = versionRows.isNotEmpty
          ? (versionRows.first.values.first as int? ?? 1)
          : 1;

      final escapedTarget = tempRestored.path.replaceAll("'", "''");
      backupDb.execute(
        'ATTACH DATABASE \'$escapedTarget\' AS restored KEY "$targetPragmaKey";',
      );
      backupDb.select("SELECT sqlcipher_export('restored');");
      backupDb.execute('PRAGMA restored.user_version = $userVersion;');
      backupDb.execute('DETACH DATABASE restored;');
    } catch (e) {
      if (tempRestored.existsSync()) {
        tempRestored.deleteSync();
      }
      throw BackupRestoreException(
        'Failed to decrypt or restore backup. Verify the backup passphrase.',
        cause: e,
      );
    } finally {
      backupDb?.close();
    }

    if (targetDatabaseFile.existsSync()) {
      targetDatabaseFile.deleteSync();
    }
    tempRestored.renameSync(targetDatabaseFile.path);
  }

  /// Stores a receipt/document inside app-private storage and returns its path + SHA-256.
  Future<({String path, String sha256Hex, int sizeBytes})> savePrivateReceipt({
    required Directory privateReceiptsDir,
    required String workspaceId,
    required String fileName,
    required List<int> bytes,
  }) async {
    final workspaceDir = Directory(p.join(privateReceiptsDir.path, workspaceId));
    if (!workspaceDir.existsSync()) {
      workspaceDir.createSync(recursive: true);
    }
    final sanitizedName = p.basename(fileName).replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final target = File(
      p.join(workspaceDir.path, '${DateTime.now().millisecondsSinceEpoch}_$sanitizedName'),
    );
    await target.writeAsBytes(bytes, flush: true);
    final hash = sha256.convert(bytes).toString();
    return (path: target.path, sha256Hex: hash, sizeBytes: bytes.length);
  }
}
