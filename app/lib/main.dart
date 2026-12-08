import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/app_identity.dart';
import 'package:p2pchat/pages/chat/chat.dart';
import 'package:p2pchat/pages/my_card/my_card.dart';
import 'package:p2pchat/pages/settings.dart';
import 'package:p2pchat/theme/ios27/ios27_theme.dart';
import 'package:p2pchat/widgets/bottom_nav_bar.dart';
import 'package:registry_client/registry_client.dart';
import 'package:p2pchat/pages/splash_screen.dart';

const String registryHost = "";
const int registryPort = 0;
const String pinnedSha256 = "";

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
  String? _identityId;
  bool keyChanged = false;

  @override
  void initState() {
    super.initState();
    _setupApp();
  }

  Future<void> _loadEnv() async {
    await dotenv.load();
    setState(() {
      /* Apply env value to children, especially Settings page */
    });
  }

  Future<void> _setupApp() async {
    _loadEnv();
    final identity = await getAppIdentity();
    setState(() {
      // _identityId = identity.id;
    });
  }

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

  @override
  Widget build(BuildContext context) {
    return BottomNavBar(
      homeWidget: Chat(
        registryHost: registryHost,
        registryPort: registryPort,
        pinnedSha256: pinnedSha256,
        appIdentity: identity,
      ),
      codeWidget: MyCard(188),
      settingsWidget: Settings(
        shortFingerprint: identity.id,
        registry: dotenv.env['REGISTRY'] ?? 'Loading...',
        pinnedCertificat:
            dotenv.env['REGISTRY_PINNED_CERIFICAT'] ?? 'Loading...',
        onDeleteClick: () {},
      ),
    );
  }
}
