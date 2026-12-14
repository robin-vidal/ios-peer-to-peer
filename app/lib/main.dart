import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/data/sqlite_database.dart';
import 'package:p2pchat/pages/chat/chat.dart';
import 'package:p2pchat/pages/my_card/my_card.dart';
import 'package:p2pchat/pages/settings.dart';
import 'package:p2pchat/secure_enclave_signing.dart';
import 'package:p2pchat/theme/ios27/ios27_theme.dart';
import 'package:p2pchat/utils.dart';
import 'package:p2pchat/widgets/bottom_nav_bar.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:registry_client/registry_client.dart';
import 'package:p2pchat/pages/splash_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key, this.identityLoader});

  final Future<String> Function()? identityLoader;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'p2pchat',
      theme: IOS27Theme.light(),
      darkTheme: IOS27Theme.dark(),
      themeMode: ThemeMode.dark,
      home: SplashScreen(identityLoader: widget.identityLoader),
    );
  }
}

class Home extends StatelessWidget {
  const Home({super.key, required this.identity});

  final Identity identity;

  Future<void> _handleDeleteAll(BuildContext buildContext) async {
    final dir = await getApplicationSupportDirectory();
    await SqliteDatabase.deleteDatabaseFile();

    final outbox = File(join(dir.path, 'outbox.json'));
    if (await outbox.exists()) {
      await outbox.delete();
    }

    final ledger = Directory(join(dir.path, 'ledger'));
    if (await ledger.exists()) {
      await ledger.delete(recursive: true);
    }

    final shared = await SharedPreferences.getInstance();
    await shared.clear();

    await SecureEnclaveSigning().deleteIdentity();

    if (!buildContext.mounted) {
      return;
    }
    Navigator.of(buildContext).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => SplashScreen()),
      (_) => true,
    );
  }

  @override
  Widget build(BuildContext context) {
    const registryHost = String.fromEnvironment("REGISTRY_HOST");
    const registryPort = String.fromEnvironment("REGISTRY_PORT");
    const registryPineedCertificat = String.fromEnvironment(
      "REGISTRY_PINNED_CERIFICAT",
    );

    return BottomNavBar(
      homeWidget: Chat(),
      codeWidget: MyCard(188),
      settingsWidget: Settings(
        shortFingerprint: groupCharacters(
          identity.id.substring(0, 8),
          4,
        ).toUpperCase(),
        registry: "$registryHost:$registryPort",
        pinnedCertificat: registryPineedCertificat,
        onDeleteClick: () async {
          await _handleDeleteAll(context);
        },
      ),
    );
  }
}
