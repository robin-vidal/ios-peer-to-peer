import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/custom_icons.dart';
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
          ),

          Align(
            alignment: AlignmentGeometry.bottomCenter,
            child: SizedBox(
              height: 50,
              child: ElevatedButton(
                onPressed: () {},
                style: ElevatedButton.styleFrom(
                  backgroundColor: _buttonFill,
                  foregroundColor: IOS27Colors.grayWhite,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  'Create Identity',
                  style: IOS27Typography.bodyEmphasized,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
