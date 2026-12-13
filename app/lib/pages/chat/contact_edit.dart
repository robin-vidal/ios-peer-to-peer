import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/data/model/contact.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';
import 'package:p2pchat/widgets/avatar.dart';
import 'package:p2pchat/widgets/fingerprint_box.dart';
import 'package:registry_client/registry_client.dart';

const Color _secondaryLabel = IOS27Colors.darkLabelSecondary;

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: IOS27Typography.footnote.copyWith(color: _secondaryLabel),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Text(
            label,
            style: IOS27Typography.body.copyWith(
              color: IOS27Colors.darkLabelPrimary,
            ),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: IOS27Typography.body.copyWith(color: _secondaryLabel),
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: IOS27Colors.darkBackgroundSecondary,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.only(left: 16),
                child: SizedBox(
                  height: 1,
                  child: ColoredBox(color: IOS27Colors.darkSeparatorOpaque),
                ),
              ),
            rows[i],
          ],
        ],
      ),
    );
  }
}

class ContactEdit extends StatefulWidget {
  const ContactEdit({
    super.key,
    required this.contact,
    required this.isOnline,
    required this.onRescanClick,
    required this.onDeleteClick,
    this.address,
  });

  final Contact contact;
  final SignedPeerAddress? address;
  final bool isOnline;

  final void Function() onRescanClick;
  final void Function() onDeleteClick;

  @override
  State<StatefulWidget> createState() => _ContactEditState();
}

class _ContactEditState extends State<ContactEdit> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.contact.name,
  );

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _onNameChanged(String value) {
    if (value != widget.contact.name) {
      unawaited(
        Contact.update(
          widget.contact.id,
          value,
          widget.contact.contactCard.encode(),
          widget.contact.blocked,
        ),
      );
    }
  }

  String _publishedText() {
    final address = widget.address;
    if (address == null) {
      return '';
    }
    final timeDiff = DateTime.now().difference(address.publishedAt);
    if (timeDiff.inSeconds < 60) {
      return "${timeDiff.inSeconds} sec ago";
    } else if (timeDiff.inMinutes < 60) {
      return "${timeDiff.inMinutes} min ago";
    } else if (timeDiff.inHours < 24) {
      return "${timeDiff.inHours} hours ago";
    } else if (timeDiff.inDays < 30) {
      return "${timeDiff.inDays} days ago";
    }
    return DateFormat.yMMMd().format(address.publishedAt);
  }

  @override
  Widget build(BuildContext context) {
    final addedText = DateFormat.yMMMMd().format(
      DateTime.fromMillisecondsSinceEpoch(widget.contact.createdAtEpoch),
    );

    return Scaffold(
      backgroundColor: IOS27Colors.darkBackgroundPrimary,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).pop(),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.chevron_left,
                      color: IOS27Colors.blue,
                      size: 28,
                    ),
                    Text(
                      'Chats',
                      style: IOS27Typography.body.copyWith(
                        color: IOS27Colors.blue,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: Avatar(
                  name: widget.contact.name ?? '',
                  size: 80,
                  isOnline: widget.isOnline,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _nameController,
                textAlign: TextAlign.center,
                onChanged: _onNameChanged,
                style: IOS27Typography.title1Emphasized.copyWith(
                  color: IOS27Colors.darkLabelPrimary,
                ),
                decoration: const InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                "Added $addedText, scanned in person",
                textAlign: TextAlign.center,
                style: IOS27Typography.footnote.copyWith(
                  color: _secondaryLabel,
                ),
              ),
              const SizedBox(height: 28),
              const _SectionLabel('VERIFICATION'),
              const SizedBox(height: 5),
              FingerprintBox(
                widget.contact.contactCard.id,
                color: IOS27Colors.darkBackgroundSecondary,
              ),
              const SizedBox(height: 27),
              const _SectionLabel('IDENTITY'),
              const SizedBox(height: 5),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: IOS27Colors.darkBackgroundSecondary,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  widget.contact.contactCard.id,
                  style: IOS27Typography.subheadline.copyWith(
                    color: IOS27Colors.darkLabelPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 27),
              const _SectionLabel('NETWORK'),
              const SizedBox(height: 5),
              _Card(
                rows: [
                  _Row(
                    label: 'Last Address',
                    value: widget.address?.address.host ?? 'Unknown',
                  ),
                  _Row(label: 'Published', value: _publishedText()),
                ],
              ),
              const SizedBox(height: 28),
              _Card(
                rows: [
                  TextButton(
                    onPressed: widget.onRescanClick,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      minimumSize: const Size.fromHeight(44),
                      alignment: Alignment.center,
                    ),
                    child: const Text('Scan Again in Person'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _Card(
                rows: [
                  TextButton(
                    onPressed: widget.onDeleteClick,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      minimumSize: const Size.fromHeight(44),
                      alignment: Alignment.center,
                      foregroundColor: IOS27Colors.red,
                    ),
                    child: const Text('Remove Contact'),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                "Removing deletes this contact's keys. Adding them back "
                "requires another in-person scan.",
                style: IOS27Typography.footnote.copyWith(
                  color: _secondaryLabel,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
