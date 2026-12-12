import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/data/model/contact.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/widgets/avatar.dart';
import 'package:p2pchat/widgets/fingerprint_box.dart';

class ContactEdit extends StatefulWidget {
  const ContactEdit({
    super.key,
    required this.contact,
    required this.isOnline,
    required this.onRescanClick,
    required this.onDeleteClick,
  });

  final Contact contact;
  final bool isOnline;

  final void Function() onRescanClick;
  final void Function() onDeleteClick;

  @override
  State<StatefulWidget> createState() => _ContactEditState();
}

class _ContactEditState extends State<ContactEdit> {
  String? _newContactName;

  @override
  void dispose() async {
    super.dispose();

    if (_newContactName != null && _newContactName != widget.contact.name) {
      Contact.update(
        widget.contact.id,
        _newContactName!,
        widget.contact.contactCard.encode(),
        widget.contact.blocked,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final timeText = DateFormat.yMMMMd().format(
      DateTime.fromMillisecondsSinceEpoch(widget.contact.createdAtEpoch),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentGeometry.centerLeft,
            child: TextButton.icon(
              onPressed: () async {
                Navigator.of(context).pop();
              },
              icon: Icon(Icons.arrow_back_ios_outlined),
              label: Text('Back'),
            ),
          ),
          Avatar(
            name: widget.contact.name ?? '',
            size: 64,
            isOnline: widget.isOnline,
          ),
          TextField(
            controller: TextEditingController(text: widget.contact.name),
            onChanged: (value) {
              _newContactName = value;
            },
          ),
          Text("Added $timeText"),

          Text("Verification"),
          FingerprintBox(
            widget.contact.contactCard.id,
            color: IOS27Colors.darkBackgroundSecondary,
          ),

          Text("Identity"),
          Container(
            width: double.infinity,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: IOS27Colors.darkBackgroundSecondary,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(widget.contact.contactCard.id),
          ),

          Text('Network'),
          Container(
            width: double.infinity,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: IOS27Colors.darkBackgroundSecondary,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Align(
                      alignment: AlignmentGeometry.centerLeft,
                      child: Text('Last Address'),
                    ),
                    Align(
                      alignment: AlignmentGeometry.centerRight,
                      child: Text(''),
                    ),
                  ],
                ),
                Container(
                  decoration: BoxDecoration(
                    border: BoxBorder.all(
                      width: 1,
                      color: IOS27Colors.darkFillTertiary,
                    ),
                  ),
                ),
                Row(
                  children: [
                    Align(
                      alignment: AlignmentGeometry.centerLeft,
                      child: Text('Published'),
                    ),
                    Align(
                      alignment: AlignmentGeometry.centerRight,
                      child: Text(''),
                    ),
                  ],
                ),

                Container(
                  width: double.infinity,
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: IOS27Colors.darkBackgroundSecondary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: TextButton(
                    onPressed: widget.onRescanClick,
                    child: Text('Scan Again'),
                  ),
                ),

                Container(
                  width: double.infinity,
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: IOS27Colors.darkBackgroundSecondary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: TextButton(
                    onPressed: widget.onDeleteClick,
                    child: Text("Remove Contact"),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
