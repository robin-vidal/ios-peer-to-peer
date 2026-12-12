import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/pages/your_data.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';
import 'package:p2pchat/widgets/buttons/primary_button.dart';

const Color _secondaryLabel = IOS27Colors.darkLabelSecondary;

class _InfoRow extends StatelessWidget {
  const _InfoRow({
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
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: IOS27Colors.blue, size: 30),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: IOS27Typography.bodyEmphasized.copyWith(
                  color: IOS27Colors.darkLabelPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: IOS27Typography.body.copyWith(color: _secondaryLabel),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class Welcome extends StatelessWidget {
  const Welcome({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: IOS27Colors.darkBackgroundPrimary,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Container(
            height: MediaQuery.of(context).size.height,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 68),
                Center(
                  child: Image.asset(
                    'assets/icons/logo.png',
                    width: 88,
                    height: 88,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  "Welcome to\np2pchat",
                  textAlign: TextAlign.center,
                  style: IOS27Typography.largeTitleEmphasized.copyWith(
                    color: IOS27Colors.darkLabelPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  "Private chat between two phones. No account, and no server that can read you.",
                  textAlign: TextAlign.center,
                  style: IOS27Typography.body.copyWith(color: _secondaryLabel),
                ),
                const SizedBox(height: 40),
                const _InfoRow(
                  icon: Icons.vpn_key_outlined,
                  title: "Your key stays on this iPhone",
                  description: "It is created inside the Secure Enclave and never leaves it.",
                ),
                const SizedBox(height: 28),
                const _InfoRow(
                  icon: Icons.qr_code_scanner,
                  title: "Contacts are added in person",
                  description:
                      "Scanning a QR code face to face is the only way in.",
                ),
                const SizedBox(height: 28),
                const _InfoRow(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: "Messages go straight to your contact",
                  description: "The registry only hands out addresses. It never sees a message.",
                ),
                const Spacer(),
                PrimaryButton(
                  onPressed: () {
                    final navigator = Navigator.of(context);
                    navigator.push(
                      MaterialPageRoute(builder: (context) => const YourData()),
                    );
                  },
                  child: const Text('Create Identity'),
                ),
                const SizedBox(height: 12),
                Text(
                  "Takes a few seconds. Nothing is uploaded.",
                  textAlign: TextAlign.center,
                  style: IOS27Typography.footnote.copyWith(
                    color: _secondaryLabel,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
