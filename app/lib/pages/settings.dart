import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';

const Color _secondaryLabel = IOS27Colors.darkLabelSecondary;

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Text(
        text,
        style: IOS27Typography.footnote.copyWith(color: _secondaryLabel),
      ),
    );
  }
}

class _SectionCaption extends StatelessWidget {
  const _SectionCaption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Text(
        text,
        style: IOS27Typography.footnote.copyWith(color: _secondaryLabel),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, this.value});

  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              label,
              style: IOS27Typography.body.copyWith(
                color: IOS27Colors.darkLabelPrimary,
              ),
            ),
          ),
          if (value != null)
            Expanded(
              flex: 7,
              child: Text(
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                value!,
                style: IOS27Typography.body.copyWith(color: _secondaryLabel),
              ),
            ),
          const SizedBox(width: 4),
          const Icon(
            Icons.chevron_right,
            size: 18,
            color: IOS27Colors.darkLabelTertiary,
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

class Settings extends StatelessWidget {
  const Settings({
    required this.shortFingerprint,
    required this.registry,
    required this.pinnedCertificat,
    required this.onDeleteClick,
    super.key,
  });

  final String shortFingerprint;
  final String registry;
  final String pinnedCertificat;
  final void Function() onDeleteClick;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 60, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Settings',
            style: IOS27Typography.largeTitleEmphasized.copyWith(
              color: IOS27Colors.darkLabelPrimary,
            ),
          ),
          const SizedBox(height: 13),
          const _SectionLabel('IDENTITY'),
          const SizedBox(height: 5),
          _Card(
            rows: [_Row(label: 'My Card', value: shortFingerprint)],
          ),
          const SizedBox(height: 16.5),
          const _SectionLabel('REGISTRY'),
          const SizedBox(height: 5),
          _Card(
            rows: [
              _Row(label: 'Host', value: registry),
              _Row(label: 'Pinned Certificate', value: pinnedCertificat),
            ],
          ),
          const SizedBox(height: 5),
          const _SectionCaption(
            'The registry only hands out addresses. It never sees a message.',
          ),
          const SizedBox(height: 14),
          _Card(
            rows: [
              TextButton(
                onPressed: onDeleteClick,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  minimumSize: const Size.fromHeight(44),
                  alignment: Alignment.centerLeft,
                  foregroundColor: IOS27Colors.red,
                ),
                child: const Text('Erase Identity and Messages'),
              ),
            ],
          ),
          const SizedBox(height: 5),
          const _SectionCaption(
            'Erasing deletes your Secure Enclave key. You get a new ID, and '
            'every contact has to scan you again.',
          ),
        ],
      ),
    );
  }
}
