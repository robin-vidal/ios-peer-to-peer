import 'package:material_ui/material_ui.dart';

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.settings,
    this.bottomText,
    super.key,
  });

  final Text title;
  final List<(Widget, Widget?)> settings;
  final Text? bottomText;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        title,
        ListView.separated(
          itemBuilder: (BuildContext context, int index) => Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.transparent),
            ),
            child: Row(
              children: [
                settings[index].$1,
                settings[index].$2 ?? SizedBox.shrink(),
              ],
            ),
          ),
          separatorBuilder: (BuildContext context, int index) =>
              Container(height: 1),
          itemCount: settings.length,
        ),
        bottomText ?? SizedBox.shrink(),
      ],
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
    const Key centerKey = ValueKey<String>('sliver-list');

    final List<Widget> widgets = [
      _Section(
        key: ValueKey<String>('identity'),
        title: Text('IDENTITY'),
        settings: [(Text('My Card'), Text(shortFingerprint))],
      ),
      _Section(
        key: ValueKey<String>('registry'),
        title: Text('REGISTRY'),
        settings: [
          (Text('Host'), Text(registry)),
          (Text('Pinned Certificate'), Text(pinnedCertificat)),
        ],
        bottomText: Text(
          'The registry only hands out addresses. It never sees a message.',
        ),
      ),
      _Section(
        key: ValueKey<String>('data'),
        title: Text('DATA'),
        settings: [
          (Text('Messages'), Text('Encrypted on Device')),
          (
            TextButton(
              onPressed: onDeleteClick,
              child: Text('Erase Identity and Messages'),
            ),
            null,
          ),
        ],
        bottomText: Text(
          'Erasing deltes your Secure Enclave key. You get a new ID, and every contact has to scan you again.',
        ),
      ),
    ];
    return CustomScrollView(
      slivers: [
        const SliverAppBar(
          pinned: true,
          flexibleSpace: FlexibleSpaceBar(title: Text('Settings')),
        ),
        SliverList.builder(
          key: centerKey,
          itemCount: widgets.length,
          itemBuilder: (BuildContext context, int index) {
            return widgets[index];
          },
        ),
      ],
    );
  }
}
