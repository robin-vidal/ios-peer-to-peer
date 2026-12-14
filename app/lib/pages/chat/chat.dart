import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/app_identity.dart';
import 'package:p2pchat/client_registry_manager.dart';
import 'package:p2pchat/data/model/contact.dart';
import 'package:p2pchat/pages/chat/chat_view_model.dart';
import 'package:p2pchat/pages/chat/contact_edit.dart';
import 'package:p2pchat/pages/chat/conversation.dart';
import 'package:p2pchat/pages/scan/scan.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';
import 'package:p2pchat/widgets/avatar.dart';
import 'package:registry_client/registry_client.dart';

const Color _secondaryLabel = IOS27Colors.darkLabelSecondary;
const String _registryHost = String.fromEnvironment('REGISTRY_HOST');

class Chat extends StatefulWidget {
  const Chat({super.key});

  @override
  State<StatefulWidget> createState() => _ChatState();
}

class _ChatState extends State<Chat> {
  late final ChatViewModel chatViewModel;

  bool _isEdit = false;
  String _filter = "";
  late final Identity _appIdentity;

  @override
  void initState() {
    super.initState();
    chatViewModel = ChatViewModel();
    chatViewModel.addListener(_onViewModelChanged);
    unawaited(chatViewModel.connect().then((_) => _onViewModelChanged()));
    unawaited(chatViewModel.refreshContact());

    unawaited(
      getAppIdentity().then((identity) {
        setState(() {
          _appIdentity = identity!;
        });
      }),
    );

    ClientRegistryManager.addSessionChangeListener(
      chatViewModel.onPeersSessionChange,
    );
  }

  void _onViewModelChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    chatViewModel.removeListener(_onViewModelChanged);
    ClientRegistryManager.removeSessionChangeListener(
      chatViewModel.onPeersSessionChange,
    );
    super.dispose();
  }

  void _onPersonAddClick(BuildContext context) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (context) => const Scan()));
  }

  Widget _registryStatus() {
    final color = chatViewModel.isConnected
        ? IOS27Colors.green
        : IOS27Colors.red;

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              chatViewModel.isConnected
                  ? "Connected to $_registryHost"
                  : "Disconnected from $_registryHost",
              style: IOS27Typography.subheadline.copyWith(
                color: _secondaryLabel,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          "${chatViewModel.contacts.length} contact${chatViewModel.contacts.length == 1 ? '' : 's'}. "
          "The registry only hands out addresses.",
          textAlign: TextAlign.center,
          style: IOS27Typography.footnote.copyWith(color: _secondaryLabel),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final showedContacts = chatViewModel.contacts
        .where((c) => c.name != null && c.name!.contains(_filter))
        .toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 9, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () {
                  setState(() {
                    _isEdit = !_isEdit;
                  });
                },
                child: Text(_isEdit ? "Cancel" : "Edit"),
              ),
              GestureDetector(
                onTap: () => _onPersonAddClick(context),
                child: const Icon(
                  Icons.person_add_outlined,
                  color: IOS27Colors.blue,
                  size: 26,
                ),
              ),
            ],
          ),
          const SizedBox(height: 1),
          Text(
            'Chats',
            style: IOS27Typography.largeTitleEmphasized.copyWith(
              color: IOS27Colors.darkLabelPrimary,
            ),
          ),
          const SizedBox(height: 9),
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: IOS27Colors.darkFillTertiary,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.search,
                  color: IOS27Colors.darkLabelSecondary,
                  size: 20,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    keyboardType: TextInputType.text,
                    cursorColor: IOS27Colors.blue,
                    style: IOS27Typography.body.copyWith(
                      color: IOS27Colors.darkLabelPrimary,
                    ),
                    decoration: InputDecoration(
                      filled: false,
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      hintText: 'Search',
                      hintStyle: IOS27Typography.body.copyWith(
                        color: _secondaryLabel,
                      ),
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
          const SizedBox(height: 12),
          showedContacts.isNotEmpty
              ? ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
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
                                isOnline: chatViewModel.isContactOnline(
                                  contact,
                                ),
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
                                  await chatViewModel.refreshContact();
                                },
                              ),
                            ),
                          );
                        } else {
                          navigator.push(
                            MaterialPageRoute(
                              builder: (_) => Conversation(
                                appIdentity: _appIdentity,
                                name: contact.name ?? 'Unamed',
                                contact: contact,
                                conversationId: conversationIdOf(
                                  _appIdentity.id,
                                  contact.id,
                                ),
                              ),
                            ),
                          );
                        }
                      },
                      child: _ContactRow(
                        contact: contact,
                        notifyNumber: 0,
                        isOnline: chatViewModel.isContactOnline(contact),
                      ),
                    );
                  },
                  separatorBuilder: (_, _) => const Padding(
                    padding: EdgeInsets.only(left: 68),
                    child: SizedBox(
                      height: 1,
                      child: ColoredBox(color: IOS27Colors.darkSeparatorOpaque),
                    ),
                  ),
                  itemCount: showedContacts.length,
                )
              : Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    "No contact to show.",
                    textAlign: TextAlign.center,
                    style: IOS27Typography.body.copyWith(
                      color: _secondaryLabel,
                    ),
                  ),
                ),
          const SizedBox(height: 28),
          _registryStatus(),
        ],
      ),
    );
  }
}

class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.contact,
    required this.notifyNumber,
    required this.isOnline,
  });

  final Contact contact;
  final int notifyNumber;
  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    final lastActivity = DateTime.fromMillisecondsSinceEpoch(
      contact.createdAtEpoch,
    );
    final now = DateTime.now();
    final timeDiff = now.difference(lastActivity);
    String timeText;

    if (lastActivity.day == now.day &&
        lastActivity.month == now.month &&
        lastActivity.year == now.year) {
      timeText =
          "${lastActivity.hour.toString().padLeft(2, '0')}:${lastActivity.minute.toString().padLeft(2, '0')}";
    } else if (timeDiff.inDays == 1) {
      timeText = "Yesterday";
    } else if (timeDiff.inDays < 7) {
      timeText = DateFormat('EEEE').format(lastActivity);
    } else {
      timeText = DateFormat.MMMMd().format(lastActivity);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Avatar(name: contact.name ?? '', size: 52, isOnline: isOnline),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  contact.name ?? 'Unnamed',
                  style: IOS27Typography.bodyEmphasized.copyWith(
                    color: IOS27Colors.darkLabelPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  "Added · ${contact.contactCard.shortFingerprint}",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IOS27Typography.subheadline.copyWith(
                    color: _secondaryLabel,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                timeText,
                style: IOS27Typography.subheadline.copyWith(
                  color: _secondaryLabel,
                ),
              ),
              const SizedBox(height: 6),
              if (notifyNumber > 0)
                Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: IOS27Colors.blue,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    notifyNumber.toString(),
                    style: IOS27Typography.caption1Emphasized.copyWith(
                      color: IOS27Colors.grayWhite,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
