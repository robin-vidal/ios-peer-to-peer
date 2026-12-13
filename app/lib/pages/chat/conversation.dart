import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/client_registry_manager.dart';
import 'package:p2pchat/data/model/chat_message_model.dart';
import 'package:p2pchat/data/model/contact.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';
import 'package:registry_client/registry_client.dart';

const Color _secondaryLabel = IOS27Colors.darkLabelSecondary;

class Conversation extends StatefulWidget {
  const Conversation({
    super.key,
    required this.appIdentity,
    required this.name,
    required this.contact,
    required this.conversationId,
  });

  final String name;
  final Contact contact;
  final Identity appIdentity;
  final Uint8List conversationId;

  @override
  State<StatefulWidget> createState() => _ConversationState();
}

class _ConversationState extends State<Conversation> {
  List<ChatMessageModel> messages = [];
  ClientRegistryManager? _clientRegistryManager;
  final TextEditingController _messageController = TextEditingController();

  Future<void> _fetchMessages() async {
    messages = await ChatMessageModel.getMessages(widget.conversationId);
    if (mounted) {
      setState(() {});
    }
  }

  void _onMessageSend() {
    final value = _messageController.text;
    if (value.isEmpty) {
      return;
    }
    unawaited(_clientRegistryManager?.sendMessage(widget.contact, value));
    _messageController.clear();
  }

  void _onMessageReceived(Uint8List conversationId, Uint8List msgId) async {
    final message = await ChatMessageModel.getMessageById(
      conversationId,
      msgId,
    );
    if (message != null && mounted) {
      setState(() {
        messages.add(message);
      });
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_fetchMessages());
    unawaited(
      ClientRegistryManager.instance.then((instance) {
        _clientRegistryManager = instance;
      }),
    );
    ClientRegistryManager.addNewMessageListener(_onMessageReceived);
  }

  @override
  void dispose() {
    ClientRegistryManager.removeNewMessageListener(_onMessageReceived);
    _messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: IOS27Colors.darkBackgroundPrimary,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 13, 16, 0),
              child: Row(
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.arrow_back_ios_new,
                      size: 16,
                      color: IOS27Colors.blue,
                    ),
                    label: Text(
                      "Chats",
                      style: IOS27Typography.body.copyWith(
                        color: IOS27Colors.blue,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          widget.name,
                          style: IOS27Typography.headline.copyWith(
                            color: IOS27Colors.darkLabelPrimary,
                          ),
                        ),
                        Text(
                          "Connected",
                          style: IOS27Typography.caption1.copyWith(
                            color: IOS27Colors.green,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.info_outline,
                    color: IOS27Colors.blue,
                    size: 24,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            const SizedBox(
              height: 1,
              child: ColoredBox(color: IOS27Colors.darkSeparatorOpaque),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.lock_outline,
                  size: 14,
                  color: _secondaryLabel,
                ),
                const SizedBox(width: 4),
                Text(
                  "End-to-end encrypted. Keys verified in person.",
                  style: IOS27Typography.footnote.copyWith(
                    color: _secondaryLabel,
                  ),
                ),
              ],
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                itemCount: messages.length,
                itemBuilder: (context, index) {
                  final message = messages[index];
                  final showDateHeader =
                      index == 0 ||
                      !_isSameDay(
                        messages[index - 1].timestamp,
                        message.timestamp,
                      );
                  final showDelivered =
                      message.byUser &&
                      (index == messages.length - 1 ||
                          !messages[index + 1].byUser);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (showDateHeader) _DateHeader(message.timestamp),
                      _ConversationBubble(message: message),
                      if (showDelivered && message.ack)
                        Padding(
                          padding: const EdgeInsets.only(
                            right: 4,
                            bottom: 8,
                          ),
                          child: Text(
                            "Delivered",
                            textAlign: TextAlign.right,
                            style: IOS27Typography.caption2.copyWith(
                              color: _secondaryLabel,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: IOS27Colors.darkFillTertiary,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.add,
                      color: IOS27Colors.darkLabelSecondary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 36),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: IOS27Colors.darkSeparatorOpaque,
                        ),
                      ),
                      child: TextField(
                        controller: _messageController,
                        minLines: 1,
                        maxLines: 5,
                        style: IOS27Typography.body.copyWith(
                          color: IOS27Colors.darkLabelPrimary,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: 'Message',
                          hintStyle: IOS27Typography.body.copyWith(
                            color: _secondaryLabel,
                          ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ),
                  if (_messageController.text.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: _onMessageSend,
                      child: const Icon(
                        Icons.arrow_upward_rounded,
                        color: IOS27Colors.blue,
                        size: 28,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _isSameDay(int a, int b) {
    final dateA = DateTime.fromMillisecondsSinceEpoch(a);
    final dateB = DateTime.fromMillisecondsSinceEpoch(b);
    return dateA.year == dateB.year &&
        dateA.month == dateB.month &&
        dateA.day == dateB.day;
  }
}

class _DateHeader extends StatelessWidget {
  const _DateHeader(this.timestamp);

  final int timestamp;

  @override
  Widget build(BuildContext context) {
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final now = DateTime.now();
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;
    final day = isToday ? 'Today' : DateFormat.MMMMd().format(date);
    final time = DateFormat.Hm().format(date);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: RichText(
          text: TextSpan(
            style: IOS27Typography.footnote.copyWith(color: _secondaryLabel),
            children: [
              TextSpan(
                text: '$day ',
                style: IOS27Typography.footnoteEmphasized.copyWith(
                  color: _secondaryLabel,
                ),
              ),
              TextSpan(text: time),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConversationBubble extends StatelessWidget {
  const _ConversationBubble({required this.message});

  final ChatMessageModel message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Align(
        alignment: message.byUser
            ? Alignment.centerRight
            : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.75,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: message.byUser
                  ? IOS27Colors.blue
                  : IOS27Colors.darkFillPrimary,
            ),
            child: Text(
              message.message,
              style: IOS27Typography.body.copyWith(
                color: IOS27Colors.darkLabelPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
