import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/app_identity.dart';
import 'package:p2pchat/custom_icons.dart';
import 'package:p2pchat/pages/splash_screen.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';

const Color _buttonFill = Color(0xFF0071E3);
final TextStyle _secondaryFootnote = IOS27Typography.footnote.copyWith(
  color: IOS27Colors.darkLabelSecondary,
);

class KeyCreation extends StatefulWidget {
  const KeyCreation({super.key});

  @override
  State<StatefulWidget> createState() => _KeyCreationState();
}

class _KeyCreationState extends State<KeyCreation> {
  bool _keyCreated = false;

  Future<void> _createidentityHandler() async {
    try {
      createAppIdentity();
      setState(() {
        _keyCreated = true;
      });
    } catch (e) {
      const snackBar = SnackBar(
        content: Text(
          'An error occured when creating your identity. Please try again.',
        ),
      );
      ScaffoldMessenger.of(context).showSnackBar(snackBar);
    }
  }

  void _onBottomButtonClick() {
    if (_keyCreated) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (context) => const SplashScreen()),
        (_) => false,
      );
    } else {
      _createidentityHandler();
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentGeometry.centerLeft,
            child: TextButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
              },
              icon: Icon(Icons.arrow_back_ios_outlined),
              label: Text("Back"),
            ),
          ),

          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: IOS27Colors.darkBackgroundTertiary,
            ),
            padding: EdgeInsets.all(8.0),
            child: Icon(CustomIcons.face_id_logo),
          ),

          Text("Protect Your Key", textAlign: TextAlign.center),
          Text(
            "Your signing key is created inside the Secure Enclave and never leaves it. Face ID is required every time time it signs.",
            textAlign: TextAlign.center,
            style: _secondaryFootnote,
          ),

          Align(
            alignment: AlignmentGeometry.bottomCenter,
            child: Column(
              children: [
                _keyCreated
                    ? Container(
                        height: 50,
                        width: double.infinity,
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: IOS27Colors.darkBackgroundTertiary,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.check_outlined, color: Colors.green),
                            Text("Key pair created"),
                          ],
                        ),
                      )
                    : SizedBox.shrink(),
                SizedBox(
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _onBottomButtonClick,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _buttonFill,
                      foregroundColor: IOS27Colors.grayWhite,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      _keyCreated ? 'Continue' : 'Create Identity',
                      style: IOS27Typography.bodyEmphasized,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
