import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';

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
  _BottomNavBarState();

  int _selectedIndex = 0;

  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    List<Widget> widgetOptions = <Widget>[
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
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(
            top: BorderSide(color: IOS27Colors.darkSeparatorOpaque, width: 0.5),
          ),
        ),
        child: BottomNavigationBar(
          type: BottomNavigationBarType.fixed,
          backgroundColor: IOS27Colors.darkBackgroundSecondary,
          elevation: 0,
          iconSize: 24,
          selectedItemColor: IOS27Colors.blue,
          unselectedItemColor: IOS27Colors.gray,
          selectedLabelStyle: IOS27Typography.caption2,
          unselectedLabelStyle: IOS27Typography.caption2,
          items: const <BottomNavigationBarItem>[
            BottomNavigationBarItem(
              icon: Icon(Icons.chat_bubble_outline_rounded),
              label: 'Chats',
            ),
            BottomNavigationBarItem(icon: Icon(Icons.qr_code), label: 'My Card'),
            BottomNavigationBarItem(
              icon: Icon(Icons.settings_outlined),
              label: 'Settings',
            ),
          ],
          currentIndex: _selectedIndex,
          onTap: _onItemTapped,
        ),
      ),
    );
  }
}
