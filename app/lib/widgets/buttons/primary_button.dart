import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';

const Color _fill = Color(0xFF0071E3);

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({this.onPressed, this.child, super.key});

  final VoidCallback? onPressed;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        backgroundColor: _fill,
        foregroundColor: IOS27Colors.grayWhite,
        textStyle: IOS27Typography.bodyEmphasized,
        elevation: 0,
      ),
      child: child,
    );
  }
}
