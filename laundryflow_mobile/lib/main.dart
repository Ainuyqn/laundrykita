import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/platform/platform_bridge.dart';
import 'providers/session_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PlatformBridge.initializeDatabasePlatform();
  await initializeDateFormatting('id_ID');
  runApp(
    ProviderScope(
      overrides: [
        requireLoginGateProvider.overrideWithValue(true),
      ],
      child: const LaundryKitaApp(),
    ),
  );
}
