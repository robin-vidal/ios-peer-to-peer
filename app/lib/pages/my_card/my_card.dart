import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/app_identity.dart';
import 'package:p2pchat/pages/scan/scan.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';
import 'package:p2pchat/widgets/fingerprint_box.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:registry_client/registry_client.dart';
import 'package:share_plus/share_plus.dart';

const Color _accent = Color(0xFF409CFF);
const Color _buttonFill = Color(0xFF0071E3);

class MyCard extends StatefulWidget {
  const MyCard(this.qrSize, {super.key});

  final double qrSize;

  @override
  State<MyCard> createState() => _MyCardState();
}

class _MyCardState extends State<MyCard> {
  late final Future<Identity?> _identity = getAppIdentity();

  static final TextStyle _secondaryFootnote = IOS27Typography.footnote.copyWith(
    color: IOS27Colors.darkLabelSecondary,
  );

  Widget _buildQrCard(Identity? identity) {
    return Container(
      width: widget.qrSize + 32,
      height: widget.qrSize + 32,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: IOS27Colors.grayWhite,
        borderRadius: BorderRadius.circular(28),
      ),
      child: identity == null
          ? const SizedBox.shrink()
          : QrImageView(
              data: identity.card.encode(),
              size: widget.qrSize,
              version: QrVersions.auto,
              backgroundColor: IOS27Colors.grayWhite,
              padding: EdgeInsets.zero,
            ),
    );
  }

  Widget _buildScanButton() {
    return SizedBox(
      height: 50,
      child: ElevatedButton(
        onPressed: () {
          Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (context) => const Scan()));
        },
        style: ElevatedButton.styleFrom(
          backgroundColor: _buttonFill,
          foregroundColor: IOS27Colors.grayWhite,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: Row(
          spacing: 8,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.photo_camera_outlined, size: 22),
            Text('Scan a Contact', style: IOS27Typography.bodyEmphasized),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Identity?>(
      future: _identity,
      builder: (context, snapshot) {
        final identity = snapshot.data;

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: GestureDetector(
                  onTap: () {
                    if (identity != null) {
                      unawaited(
                        SharePlus.instance.share(
                          ShareParams(
                            text: identity.card.encode(),
                            title: 'Share your ID',
                          ),
                        ),
                      );
                    }
                  },
                  child: const Icon(Icons.ios_share, size: 24, color: _accent),
                ),
              ),
              const SizedBox(height: 13.5),
              Text(
                'My Card',
                style: IOS27Typography.largeTitleEmphasized.copyWith(
                  color: IOS27Colors.darkLabelPrimary,
                ),
              ),
              const SizedBox(height: 19.5),
              Center(child: _buildQrCard(identity)),
              const SizedBox(height: 12.5),
              Text(
                'Show this code to your contact while you are standing together.',
                textAlign: TextAlign.center,
                style: IOS27Typography.subheadline.copyWith(
                  color: IOS27Colors.darkLabelSecondary,
                ),
              ),
              const SizedBox(height: 23.5),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('FINGERPRINT', style: _secondaryFootnote),
              ),
              const SizedBox(height: 4.5),
              FingerprintBox(
                identity?.id,
                color: IOS27Colors.darkBackgroundSecondary,
              ),
              const SizedBox(height: 7),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'The first 16 characters of your ID. Read them out loud so your contact can compare.',
                  style: _secondaryFootnote,
                ),
              ),
              const SizedBox(height: 24.5),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: _buildScanButton(),
              ),
              const SizedBox(height: 12),
              Text(
                'Your card holds two public keys and nothing else. It is safe to show, photograph or print.',
                textAlign: TextAlign.center,
                style: _secondaryFootnote,
              ),
            ],
          ),
        );
      },
    );
  }
}
