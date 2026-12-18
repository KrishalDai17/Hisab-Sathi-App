import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app/hisab_sathi_app.dart';
import 'core/database/database_opener.dart';
import 'core/database/seed_data.dart';
import 'core/providers/app_providers.dart';
import 'core/security/encryption_key_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
    ),
  );

  final secretStore = FlutterSecureSecretStore();
  final keyService = EncryptionKeyService(secretStore: secretStore);
  final opened = await DatabaseOpener.openEncryptedAppDatabase(
    keyService: keyService,
  );
  await LocalSeedData.seedIfEmpty(opened.database);

  runApp(
    ProviderScope(
      overrides: [
        secretStoreProvider.overrideWithValue(secretStore),
        appDatabaseProvider.overrideWithValue(opened.database),
      ],
      child: const HisabSathiApp(),
    ),
  );
}
