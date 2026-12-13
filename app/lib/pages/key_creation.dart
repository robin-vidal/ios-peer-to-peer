import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/app_identity.dart';
import 'package:p2pchat/custom_icons.dart';
import 'package:p2pchat/pages/splash_screen.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';
import 'package:p2pchat/widgets/buttons/primary_button.dart';

const Color _secondaryLabel = IOS27Colors.darkLabelSecondary;

class KeyCreation extends StatefulWidget {
  const KeyCreation({super.key});

  @override
  State<StatefulWidget> createState() => _KeyCreationState();
}

class _KeyCreationState extends State<KeyCreation> {
  bool _keyCreated = false;

  Future<void> _createidentityHandler() async {
    try {
      await createAppIdentity();
      if (!mounted) {
        return;
      }
      setState(() {
        _keyCreated = true;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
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
      unawaited(_createidentityHandler());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: IOS27Colors.darkBackgroundPrimary,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 18),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).maybePop(),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.chevron_left,
                      color: IOS27Colors.blue,
                      size: 28,
                    ),
                    Text(
                      'Back',
                      style: IOS27Typography.body.copyWith(
                        color: IOS27Colors.blue,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 40),
              Center(
                child: Container(
                  width: 96,
                  height: 96,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    color: IOS27Colors.darkBackgroundTertiary,
                  ),
                  child: const Icon(
                    CustomIcons.faceIdLogo,
                    color: IOS27Colors.blue,
                    size: 44,
                  ),
                ),
              ),
              const SizedBox(height: 23),
              Text(
                "Protect Your Key",
                textAlign: TextAlign.center,
                style: IOS27Typography.largeTitleEmphasized.copyWith(
                  color: IOS27Colors.darkLabelPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                "Your signing key is created inside the Secure Enclave and never leaves it. Face ID is required every time it signs.",
                textAlign: TextAlign.center,
                style: IOS27Typography.body.copyWith(color: _secondaryLabel),
              ),
              const Spacer(),
              if (_keyCreated) ...[
                Container(
                  height: 50,
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: IOS27Colors.darkBackgroundTertiary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.check, color: IOS27Colors.green),
                      const SizedBox(width: 12),
                      Text(
                        "Key pair created",
                        style: IOS27Typography.body.copyWith(
                          color: IOS27Colors.darkLabelPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  "On devices without a Secure Enclave, debug builds fall back to a software key.",
                  style: IOS27Typography.footnote.copyWith(
                    color: _secondaryLabel,
                  ),
                ),
                const SizedBox(height: 24),
              ],
              PrimaryButton(
                onPressed: _onBottomButtonClick,
                child: Text(_keyCreated ? 'Continue' : 'Create Identity'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
