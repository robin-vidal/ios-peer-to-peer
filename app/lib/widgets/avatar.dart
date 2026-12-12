import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';

class Avatar extends StatelessWidget {
  const Avatar({
    super.key,
    required this.name,
    required this.size,
    required this.isOnline,
  });

  final String name;
  final double size;
  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: IOS27Colors.gray,
          shape: BoxShape.circle,
        ),
        child: Text(
          name.isEmpty ? '' : name.substring(0, 1).toUpperCase(),
          style: IOS27Typography.title1Emphasized.copyWith(
            color: IOS27Colors.grayWhite,
          ),
        ),
      ),
    );
  }
}
