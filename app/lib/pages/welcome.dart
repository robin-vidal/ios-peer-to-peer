import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/pages/your_data.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';

const Color _buttonFill = Color(0xFF0071E3);
final TextStyle _secondaryFootnote = IOS27Typography.footnote.copyWith(
  color: IOS27Colors.darkLabelSecondary,
);

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon),
        Column(
          children: [
            Text(
              title,
              style: IOS27Typography.title2Emphasized.copyWith(
                color: IOS27Colors.darkLabelPrimary,
              ),
            ),
            Text(title, style: _secondaryFootnote),
          ],
        ),
      ],
    );
  }
}

class Welcome extends StatelessWidget {
  const Welcome({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentGeometry.center,
            child: Image.asset('assets/icons/logo.png', width: 64, height: 64),
          ),
          Text(
            "Welcome to\np2pchat",
            textAlign: TextAlign.center,
            style: IOS27Typography.largeTitleEmphasized.copyWith(
              color: IOS27Colors.darkLabelPrimary,
            ),
          ),
          Text(
            "Private chat between two phones. No account, and no server that can read you.",
            textAlign: TextAlign.center,
            style: _secondaryFootnote,
          ),

          _InfoCard(
            icon: Icons.key_outlined,
            title: "Your key stays on this iPhone",
            description:
                "It is created inside the Secure Enclave and nerver leaves it.",
          ),

          _InfoCard(
            icon: Icons.qr_code,
            title: "Contacts are added in person",
            description: "Scanning a QR code face to face is the only way in.",
          ),

          _InfoCard(
            icon: Icons.chat_bubble_outline_rounded,
            title: "Messaging go straight to your contact",
            description: "The registry only hands out addresses. It never sees a message.",
          ),

          SizedBox(
            height: 50,
            child: ElevatedButton(
              onPressed: () {
                final navigator = Navigator.of(context);
                navigator.push(
                  MaterialPageRoute(builder: (context) => const YourData()),
                );
              },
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

          Text(
            "Takes a few seconds. Nothing is uploaded.",
            style: _secondaryFootnote,
          ),
        ],
      ),
    );
  }
}
