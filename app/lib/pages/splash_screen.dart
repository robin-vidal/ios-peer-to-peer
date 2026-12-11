import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/app_identity.dart';
import 'package:p2pchat/main.dart';
import 'package:p2pchat/pages/key_creation.dart';
import 'package:p2pchat/pages/welcome.dart';
import 'package:p2pchat/pages/your_data.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, this.identityLoader});

  final Future<String> Function()? identityLoader;

  @override
  State<StatefulWidget> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _route());
  }

  Future<void> _route() async {
    final sharedPref = await SharedPreferences.getInstance();
    final hasIdentity = await getAppIdentity() != null;
    if (!mounted) {
      return;
    }

    // The navigator outlives this splash route, so the consent screen can
    // replace itself with the home once the splash is gone.
    final navigator = Navigator.of(context);
    if (sharedPref.getBool(consentSharedKey) ?? false) {
      navigator.pushReplacement(_homeRoute());
    } else if (!hasIdentity) {
      navigator.pushReplacement(
        MaterialPageRoute(builder: (context) => const KeyCreation()),
      );
    } else {
      navigator.pushReplacement(
        MaterialPageRoute(builder: (context) => const Welcome()),
      );
    }
  }

  MaterialPageRoute<void> _homeRoute() {
    return MaterialPageRoute(
      builder: (context) => Home(identityLoader: widget.identityLoader),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: IOS27Colors.darkBackgroundPrimary,
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            Align(child: Image.asset('assets/icons/logo.png')),
            const Align(
              alignment: Alignment.bottomCenter,
              child: CircularProgressIndicator(),
            ),
          ],
        ),
      ),
    );
  }
}
