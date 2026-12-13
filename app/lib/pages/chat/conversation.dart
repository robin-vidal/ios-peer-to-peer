import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/client_registry_manager.dart';
import 'package:p2pchat/data/model/chat_message_model.dart';
import 'package:p2pchat/data/model/contact.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:registry_client/registry_client.dart';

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
  late final ClientRegistryManager _clientRegistryManager;

  Future<void> _fetchMessages() async {
    messages = await ChatMessageModel.getMessages(widget.conversationId);
    setState(() {
      /* Update showed messages in chat. */
    });
  }

  void _onMessageSend(String message) {
    _clientRegistryManager.sendMessage(widget.contact, message);
  }

  void _onMessageReceived(Uint8List conversationId, Uint8List msgId) async {
    final message = await ChatMessageModel.getMessageById(
      conversationId,
      msgId,
    );
    if (message != null) {
      setState(() {
        messages.add(message);
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _fetchMessages();
    ClientRegistryManager.instance.then((instance) {
      _clientRegistryManager = instance;
    });
    ClientRegistryManager.addNewMessageListener(_onMessageReceived);
  }

  @override
  void dispose() {
    super.dispose();
    ClientRegistryManager.removeNewMessageListener(_onMessageReceived);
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
                  _onMessageSend(messageInputValue);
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
