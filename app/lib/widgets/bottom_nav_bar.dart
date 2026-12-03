import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';

const Color _barBackground = Color(0xFF161618);
const Color _barSeparator = Color(0xFF2C2C2E);
const Color _accent = Color(0xFF409CFF);

class BottomNavBar extends StatefulWidget {
  const BottomNavBar({
    required this.homeWidget,
    required this.codeWidget,
    required this.settingsWidget,
    super.key,
  });

  final Widget homeWidget;
  final Widget codeWidget;
  final Widget settingsWidget;

  @override
  State<BottomNavBar> createState() => _BottomNavBarState();
}

class _BottomNavBarState extends State<BottomNavBar> {
  int _selectedIndex = 0;

  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  Widget _buildItem(int index, IconData icon, String label) {
    final color = index == _selectedIndex ? _accent : IOS27Colors.gray;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _onItemTapped(index),
        child: Column(
          children: [
            const SizedBox(height: 3.5),
            Icon(icon, size: 28, color: color),
            const SizedBox(height: 1),
            Text(label, style: IOS27Typography.caption2.copyWith(color: color)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> widgetOptions = <Widget>[
      widget.homeWidget,
      widget.codeWidget,
      widget.settingsWidget,
    ];

    return Scaffold(
      backgroundColor: IOS27Colors.darkBackgroundPrimary,
      body: SafeArea(
        bottom: false,
        child: widgetOptions.elementAt(_selectedIndex),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 0.5, child: ColoredBox(color: _barSeparator)),
          ColoredBox(
            color: _barBackground,
            child: SafeArea(
              top: false,
              child: SizedBox(
                height: 49,
                child: Row(
                  children: [
                    _buildItem(0, Icons.chat_bubble_outline_rounded, 'Chats'),
                    _buildItem(1, Icons.qr_code, 'My Card'),
                    _buildItem(2, Icons.settings_outlined, 'Settings'),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
