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
    final dotSize = size * 0.28;
    return Center(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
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
            if (isOnline)
              Positioned(
                right: -dotSize * 0.15,
                bottom: -dotSize * 0.15,
                child: Container(
                  width: dotSize,
                  height: dotSize,
                  decoration: BoxDecoration(
                    color: IOS27Colors.green,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: IOS27Colors.darkBackgroundPrimary,
                      width: dotSize * 0.12,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
