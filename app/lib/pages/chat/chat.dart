import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/data/model/contact.dart';
import 'package:p2pchat/pages/scan/scan.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';
import 'package:p2pchat/widgets/avatar.dart';

class Chat extends StatefulWidget {
  const Chat({
    super.key,
    required this.connectedToRegistry,
    required this.registry,
  });

  final bool connectedToRegistry;
  final String registry;

  @override
  State<StatefulWidget> createState() => _ChatState();
}

class _ChatState extends State<Chat> {
  bool _isEdit = false;
  String _filter = "";

  List<Contact> _contacts = [];

  Future<void> _setUp() async {
    final contacts = await Contact.getContacts();
    setState(() {
      _contacts = contacts.toList();
    });
  }

  @override
  void initState() {
    super.initState();
    _setUp();
  }

  void _onPersonAddClick(BuildContext context) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (context) => const Scan()));
  }

  Widget _registryStatus() {
    final circle = widget.connectedToRegistry
        ? Container(
            width: 8,
            height: 8,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: IOS27Colors.green,
              shape: BoxShape.circle,
            ),
          )
        : Container(
            width: 8,
            height: 8,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: IOS27Colors.red,
              shape: BoxShape.circle,
            ),
          );

    return Row(
      children: [
        circle,
        Text(
          widget.connectedToRegistry
              ? "Connected to ${widget.registry}"
              : "Disconnected to ${widget.registry}",
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final showedContacts = _contacts
        .where((c) => c.name != null && c.name!.contains(_filter))
        .toList();

    final onlineContactsNumber = _contacts.length;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Align(
                alignment: AlignmentGeometry.centerLeft,
                child: TextButton(
                  onPressed: () {
                    setState(() {
                      _isEdit = !_isEdit;
                    });
                  },
                  child: Text(_isEdit ? "Cancel" : "Edit"),
                ),
              ),

              Align(
                alignment: AlignmentGeometry.centerRight,
                child: GestureDetector(
                  onTap: () {
                    _onPersonAddClick(context);
                  },
                  child: Icon(
                    Icons.person_add_outlined,
                    color: IOS27Colors.blue,
                  ),
                ),
              ),
            ],
          ),

          Text(
            'Chat',
            style: IOS27Typography.largeTitleEmphasized.copyWith(
              color: IOS27Colors.darkLabelPrimary,
            ),
          ),

          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              border: Border.all(),
            ),
            child: Row(
              children: [
                Icon(Icons.search_outlined),
                Expanded(
                  child: TextField(
                    keyboardType: TextInputType.text,
                    cursorColor: IOS27Colors.blue,
                    style: IOS27Typography.body.copyWith(
                      color: IOS27Colors.darkLabelPrimary,
                    ),
                    decoration: const InputDecoration(
                      filled: false,
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                    onChanged: (newFilter) {
                      setState(() {
                        _filter = newFilter;
                      });
                    },
                  ),
                ),
              ],
            ),
          ),

          ListView.separated(
            itemBuilder: (context, i) {
              final contact = showedContacts[i];
              return _ContactRow(
                contact: contact,
                notifyNumber: 0,
                key: ValueKey(contact.contactCard.shortFingerprint),
              );
            },
            separatorBuilder: (_, _) {
              return Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: IOS27Colors.darkFillTertiary),
                  ),
                ),
              );
            },
            itemCount: showedContacts.length,
          ),

          _registryStatus(),

          Text(
            "$onlineContactsNumber of ${_contacts.length} reachable now. The registry only hands out addresses.",
          ),
        ],
      ),
    );
  }
}

class _ContactRow extends StatelessWidget {
  const _ContactRow({
    super.key,
    required this.contact,
    required this.notifyNumber,
  });

  final Contact contact;
  final int notifyNumber;

  @override
  Widget build(BuildContext context) {
    final lastActivity = DateTime.fromMillisecondsSinceEpoch(
      contact.createdAtEpoch,
    );
    final now = DateTime.now();
    final timeDiff = lastActivity.difference(now);
    String timeText = '';

    if (lastActivity.day == now.day) {
      timeText =
          "${lastActivity.hour.toString().padRight(2, '0')}:${lastActivity.minute}";
    } else if (timeDiff.inDays == 1) {
      timeText = "Yesterday";
    } else if (timeDiff.inDays < 7) {
      timeText = DateFormat('MMMM').format(lastActivity);
    } else {
      timeText = DateFormat.MMMMd().format(lastActivity);
    }

    return Row(
      children: [
        Align(
          alignment: AlignmentGeometry.centerLeft,
          child: Avatar(name: contact.name ?? '', size: 16, isOnline: false),
        ),

        Expanded(child: Column(children: [Text(contact.name ?? 'Empty Name')])),

        Align(
          alignment: AlignmentGeometry.centerRight,
          child: Column(
            children: [
              Text(timeText),
              notifyNumber > 0
                  ? Container(
                      width: 8,
                      height: 8,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: IOS27Colors.blue,
                        shape: BoxShape.circle,
                      ),
                      child: Text(notifyNumber.toString()),
                    )
                  : SizedBox.shrink(),
            ],
          ),
        ),
      ],
    );
  }
}
