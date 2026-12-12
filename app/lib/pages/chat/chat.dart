import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/data/model/contact.dart';
import 'package:p2pchat/pages/chat/chat_view_model.dart';
import 'package:p2pchat/pages/chat/contact_edit.dart';
import 'package:p2pchat/pages/chat/conversation.dart';
import 'package:p2pchat/pages/scan/scan.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';
import 'package:p2pchat/widgets/avatar.dart';
import 'package:registry_client/registry_client.dart';

class Chat extends StatefulWidget {
  const Chat({
    super.key,
    required this.registryHost,
    required this.registryPort,
    required this.pinnedSha256,
    required this.appIdentity,
  });

  final String registryHost;
  final int registryPort;
  final String pinnedSha256;
  final Identity appIdentity;

  @override
  State<StatefulWidget> createState() => _ChatState();
}

class _ChatState extends State<Chat> {
  late final ChatViewModel chatViewModel;

  bool _isEdit = false;
  String _filter = "";

  Future<void> _setUp() async {
    chatViewModel = ChatViewModel(
      registryHost: widget.registryHost,
      registryPort: widget.registryPort,
      pinnedSha256: widget.pinnedSha256,
      appIdentity: widget.appIdentity,
    );

    await chatViewModel.connect();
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
    final circle = chatViewModel.isConnected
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
          chatViewModel.isConnected
              ? "Connected to ${widget.registryHost}"
              : "Disconnected to ${widget.registryHost}",
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final showedContacts = chatViewModel.contacts
        .where((c) => c.name != null && c.name!.contains(_filter))
        .toList();

    final onlineContactsNumber = chatViewModel.contacts.length;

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

          showedContacts.isNotEmpty
              ? ListView.separated(
                  itemBuilder: (context, i) {
                    final contact = showedContacts[i];
                    return GestureDetector(
                      onTap: () {
                        final navigator = Navigator.of(context);
                        if (_isEdit) {
                          navigator.push(
                            MaterialPageRoute(
                              builder: (_) => ContactEdit(
                                contact: contact,
                                isOnline: false,
                                onRescanClick: () {
                                  navigator
                                    ..pop()
                                    ..push(
                                      MaterialPageRoute(
                                        builder: (_) => Scan(toUpdate: contact),
                                      ),
                                    );
                                },
                                onDeleteClick: () async {
                                  navigator.pop();
                                  await Contact.delete(contact.id);
                                  chatViewModel.refreshContact();
                                },
                              ),
                            ),
                          );
                        } else {
                          navigator.push(
                            MaterialPageRoute(
                              builder: (_) => Conversation(
                                outbox: chatViewModel.outbox,
                                appIdentity: widget.appIdentity,
                                name: contact.name ?? 'Unamed',
                                contact: contact,
                                conversationId: conversationIdOf(
                                  widget.appIdentity.id,
                                  contact.id,
                                ).toString(),
                              ),
                            ),
                          );
                        }
                      },
                      child: _ContactRow(
                        contact: contact,
                        notifyNumber: 0,
                        key: ValueKey(contact.contactCard.shortFingerprint),
                      ),
                    );
                  },
                  separatorBuilder: (_, _) {
                    return Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: IOS27Colors.darkFillTertiary,
                          ),
                        ),
                      ),
                    );
                  },
                  itemCount: showedContacts.length,
                )
              : Text("No contact to show."),

          _registryStatus(),

          Text(
            "$onlineContactsNumber of ${chatViewModel.contacts.length} reachable now. The registry only hands out addresses.",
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
