import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/data/model/chat_message_model.dart';
import 'package:p2pchat/data/model/contact.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/utils.dart';
import 'package:registry_client/registry_client.dart';

class Conversation extends StatefulWidget {
  const Conversation({
    super.key,
    required this.outbox,
    required this.appIdentity,
    required this.name,
    required this.contact,
    required this.conversationId,
  });

  final Outbox outbox;
  final String name;
  final Contact contact;
  final Identity appIdentity;
  final Uint8List conversationId;

  @override
  State<StatefulWidget> createState() => _ConversationState();
}

class _ConversationState extends State<Conversation> {
  List<ChatMessageModel> messages = [];

  Future<void> _fetchMessages() async {
    messages = await ChatMessageModel.getMessages(widget.conversationId);
    setState(() {
      /* Update showed messages in chat. */
    });
  }

  @override
  void initState() {
    super.initState();
    _fetchMessages();
  }

  @override
  Widget build(BuildContext context) {
    String messageInputValue = '';

    return Column(
      children: [
        Row(
          children: [
            Align(
              alignment: AlignmentGeometry.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                },
                label: Text("Back"),
                icon: Icon(Icons.arrow_back_ios_outlined),
              ),
            ),
            Align(
              alignment: AlignmentGeometry.center,
              child: Text(widget.name),
            ),
          ],
        ),
        SingleChildScrollView(
          reverse: true,
          child: SizedBox(
            height: MediaQuery.of(context).size.height,
            child: ListView.builder(
              itemBuilder: (context, index) {
                return _ConversationBubble(message: messages[index]);
              },
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                onChanged: (value) {
                  messageInputValue = value;
                },
              ),
            ),
            GestureDetector(
              onTap: () async {
                if (messageInputValue.isNotEmpty) {
                  final random = Random.secure();
                  await widget.outbox.enqueue(
                    contactId: widget.contact.id,
                    msgId: Uint8List.fromList(
                      List<int>.generate(32, (_) => random.nextInt(256)),
                    ),
                    payload: stringToIntList(messageInputValue),
                  );
                  await ChatMessageModel.addMessages(
                    widget.conversationId,
                    messageInputValue,
                    true,
                    DateTime.now(),
                  );

                  _fetchMessages();
                }
              },
              child: Icon(Icons.send_outlined),
            ),
          ],
        ),
      ],
    );
  }
}

class _ConversationBubble extends StatelessWidget {
  final ChatMessageModel message;

  const new({required this.message});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Align(
        alignment: message.byUser
            ? AlignmentGeometry.centerRight
            : AlignmentGeometry.centerLeft,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: Colors.transparent),
            borderRadius: BorderRadius.circular(25),
            color: message.byUser
                ? IOS27Colors.blue
                : IOS27Colors.darkFillPrimary,
          ),
          child: Text(message.message),
        ),
      ),
    );
  }
}
