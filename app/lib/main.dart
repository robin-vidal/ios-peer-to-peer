import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/data/model/chat_message_model.dart';
import 'package:p2pchat/data/model/contact.dart';
import 'package:p2pchat/data/sqlite_database.dart';
import 'package:p2pchat/pages/chat/chat.dart';
import 'package:p2pchat/pages/my_card/my_card.dart';
import 'package:p2pchat/pages/settings.dart';
import 'package:p2pchat/secure_enclave_signing.dart';
import 'package:p2pchat/theme/ios27/ios27_theme.dart';
import 'package:p2pchat/widgets/bottom_nav_bar.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:registry_client/registry_client.dart';
import 'package:p2pchat/pages/splash_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  dotenv.load(fileName: "assets/.env");
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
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
    SqliteDatabase.deleteDatabaseFile();
    File(join(dir.path, 'outbook.json')).delete();
    Directory(join(dir.path, 'ledger')).delete();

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
    final registryHost = dotenv.env['REGISTRY_HOST'] ?? '0.0.0.0';
    final registryPort = dotenv.env['REGISTRY_PORT'] ?? '9000';
    final registryPineedCertificat =
        dotenv.env['REGISTRY_PINNED_CERIFICAT'] ?? '';

    return BottomNavBar(
      homeWidget: Chat(
        registryHost: registryHost,
        registryPort: int.parse(registryPort),
        pinnedSha256: registryPineedCertificat,
        appIdentity: identity,
      ),
      codeWidget: MyCard(188),
      settingsWidget: Settings(
        shortFingerprint: identity.id,
        registry: "$registryHost:$registryPort",
        pinnedCertificat: registryPineedCertificat,
        onDeleteClick: () {
          _handleDeleteAll(context);
        },
      ),
    );
  }
}
