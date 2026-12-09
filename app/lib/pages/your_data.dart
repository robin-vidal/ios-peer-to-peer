import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';
import 'package:p2pchat/widgets/buttons/primary_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

const consentSharedKey = "HAVE_CONSENT";

const Color _accent = Color(0xFF409CFF);
const Color _secondaryLabel = Color(0xFF98989F);
const Color _keptFill = Color(0xFF248A3D);
const Color _sentFill = Color(0xFF0071E3);
const Color _neverFill = Color(0xFF636366);

class YourData extends StatelessWidget {
  const YourData({required this.onConsentGiven, super.key});

  final void Function() onConsentGiven;

  Future<void> _onAgree() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(consentSharedKey, true);
    onConsentGiven();
  }

  Widget _buildBack(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.maybePop(context),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.arrow_back_ios_new, size: 17, color: _accent),
            const SizedBox(width: 6),
            Text('Back', style: IOS27Typography.body.copyWith(color: _accent)),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoItem(
    Widget glyph,
    Color glyphBackgroundColor,
    String title,
    String description,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 11.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: glyphBackgroundColor,
              borderRadius: BorderRadius.circular(7),
            ),
            child: glyph,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 3.5),
                Text(
                  title,
                  style: IOS27Typography.body.copyWith(
                    color: IOS27Colors.darkLabelPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  style: IOS27Typography.subheadline.copyWith(
                    color: _secondaryLabel,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSeparator() {
    return const Padding(
      padding: EdgeInsets.only(left: 60),
      child: SizedBox(
        height: 1,
        child: ColoredBox(color: IOS27Colors.darkSeparatorOpaque),
      ),
    );
  }

  Widget _buildCard() {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: IOS27Colors.darkBackgroundSecondary,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildInfoItem(
            const Icon(
              Icons.phone_iphone,
              size: 18,
              color: IOS27Colors.grayWhite,
            ),
            _keptFill,
            'Kept on This iPhone',
            'Your keys, your contacts and every message, encrypted at rest.',
          ),
          _buildSeparator(),
          _buildInfoItem(
            SvgPicture.asset(
              'assets/icons/server.svg',
              width: 18,
              height: 18,
              colorFilter: const ColorFilter.mode(
                IOS27Colors.grayWhite,
                BlendMode.srcIn,
              ),
            ),
            _sentFill,
            'Sent to the Registry',
            'Your public ID, and an address sealed for each contact. Nothing else.',
          ),
          _buildSeparator(),
          _buildInfoItem(
            const Icon(
              Icons.visibility_off_outlined,
              size: 18,
              color: IOS27Colors.grayWhite,
            ),
            _neverFill,
            'Never Collected',
            'No analytics, address book, location or push token.',
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: IOS27Colors.darkBackgroundPrimary,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 22.5),
            Padding(
              padding: const EdgeInsets.only(left: 11.7),
              child: _buildBack(context),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Your Data',
                style: IOS27Typography.largeTitleEmphasized.copyWith(
                  color: IOS27Colors.darkLabelPrimary,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'What p2pchat keeps, what it sends, and what it never touches.',
                style: IOS27Typography.body.copyWith(color: _secondaryLabel),
              ),
            ),
            const SizedBox(height: 24.5),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _buildCard(),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: PrimaryButton(
                onPressed: _onAgree,
                child: const Text('Agree and Continue'),
              ),
            ),
            const SizedBox(height: 11.5),
            Text(
              'Shown once, on first launch.',
              textAlign: TextAlign.center,
              style: IOS27Typography.footnote.copyWith(color: _secondaryLabel),
            ),
            const SizedBox(height: 16.5),
          ],
        ),
      ),
    );
  }
}
