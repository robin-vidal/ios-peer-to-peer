import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/utils.dart';

class FingerprintBox extends StatelessWidget {
  const FingerprintBox(this.id, {required this.color, super.key});

  final String? id;
  final Color color;

  static const TextStyle _monospace = TextStyle(
    fontFamily: 'Menlo',
    fontFamilyFallback: <String>['Courier'],
    fontSize: 22,
    height: 26 / 22,
    fontWeight: FontWeight.w500,
    color: IOS27Colors.darkLabelPrimary,
  );

  @override
  Widget build(BuildContext context) {
    final id = this.id;

    return Container(
      height: 50,
      width: double.infinity,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        id == null ? '' : groupCharacters(id.substring(0, 16), 4).toUpperCase(),
        style: _monospace,
      ),
    );
  }
}
