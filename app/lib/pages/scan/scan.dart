import 'dart:async';

import 'package:fluttertoast/fluttertoast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:p2pchat/client_registry_manager.dart';
import 'package:p2pchat/data/model/contact.dart';
import 'package:p2pchat/pages/scan/scan_view_model.dart';
import 'package:p2pchat/theme/ios27/ios27_colors.dart';
import 'package:p2pchat/theme/ios27/ios27_typography.dart';
import 'package:p2pchat/widgets/avatar.dart';
import 'package:p2pchat/widgets/fingerprint_box.dart';
import 'package:registry_client/registry_client.dart';

const Color _background = Color(0xFF121214);

const double _scanWindowSize = 256;
const double _scanWindowOffset = -61;

class Scan extends StatefulWidget {
  const Scan({super.key, this.toUpdate});

  final Contact? toUpdate;

  @override
  State<StatefulWidget> createState() => _ScanState();
}

class _ScanState extends State<Scan> {
  late final ScanViewModel scanViewModel;
  final MobileScannerController controller = MobileScannerController();

  bool _sheetOpen = false;

  @override
  void initState() {
    super.initState();
    scanViewModel = ScanViewModel(nameText: (widget.toUpdate?.name ?? ''));
    scanViewModel.addListener(_onScanViewModelChanged);
  }

  @override
  void dispose() {
    scanViewModel.removeListener(_onScanViewModelChanged);
    scanViewModel.dispose();
    unawaited(controller.dispose());
    super.dispose();
  }

  void _onScanViewModelChanged() {
    if (_sheetOpen || scanViewModel.scannedFingerprint == null) {
      return;
    }

    _sheetOpen = true;
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: IOS27Colors.darkBackgroundSecondary,
        barrierColor: const Color(0x73000000),
        showDragHandle: false,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
        ),
        builder: (sheetContext) => _NewContactSheet(
          contact: widget.toUpdate,
          scanViewModel: scanViewModel,
          card: ContactCard.decode(scanViewModel.scannedFingerprint!),
          onAdd: () => _addContact(sheetContext),
        ),
      ).whenComplete(() {
        _sheetOpen = false;
        scanViewModel.handleCancel();
      }),
    );
  }

  Future<void> _addContact(BuildContext sheetContext) async {
    if (scanViewModel.scannedFingerprint == null) {
      return;
    }

    final client = await ClientRegistryManager.instance;

    if (await Contact.hasFingerprint(scanViewModel.scannedFingerprint!)) {
      await Fluttertoast.showToast(
        msg: 'This contact is already in contacts.',
        toastLength: Toast.LENGTH_SHORT,
        gravity: ToastGravity.CENTER,
        timeInSecForIosWeb: 1,
        fontSize: 16.0,
      );
    } else {
      String contactId;

      if (widget.toUpdate != null) {
        client.closeSession(widget.toUpdate!);
        await Contact.update(
          widget.toUpdate!.id,
          scanViewModel.nameText,
          scanViewModel.scannedFingerprint!,
          widget.toUpdate!.blocked,
        );
        contactId = widget.toUpdate!.id;
      } else {
        final newContactCard = ContactCard.decode(
          scanViewModel.scannedFingerprint!,
        );
        await Contact.insert(newContactCard, scanViewModel.nameText);
        contactId = newContactCard.id;
      }

      final newContact = await Contact.getContactById(contactId);
      client.connectToContacts([newContact!]);

      await Fluttertoast.showToast(
        msg: 'Contact ${scanViewModel.nameText} added.',
        toastLength: Toast.LENGTH_SHORT,
        gravity: ToastGravity.CENTER,
        timeInSecForIosWeb: 1,
        fontSize: 16.0,
      );

      if (sheetContext.mounted) {
        Navigator.of(sheetContext).pop();
      }
      if (mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: SizedBox(
        height: 44,
        child: Stack(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: GestureDetector(
                onTap: () {
                  Navigator.of(context).pop();
                },
                child: Text(
                  'Cancel',
                  style: IOS27Typography.body.copyWith(
                    color: IOS27Colors.darkLabelPrimary,
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.center,
              child: Text(
                'Scan Contact',
                style: IOS27Typography.bodyEmphasized.copyWith(
                  color: IOS27Colors.darkLabelPrimary,
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: GestureDetector(
                onTap: controller.toggleTorch,
                child: const Icon(
                  Icons.flashlight_on,
                  size: 24,
                  color: IOS27Colors.grayWhite,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHint() {
    return Column(
      children: [
        Text(
          'Point at Your Contact’s Code',
          textAlign: TextAlign.center,
          style: IOS27Typography.title3Emphasized.copyWith(
            color: IOS27Colors.darkLabelPrimary,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'Both phones need to be in the same room.',
          textAlign: TextAlign.center,
          style: IOS27Typography.subheadline.copyWith(
            color: IOS27Colors.darkLabelSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildFooter() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'The camera is only used to read contact codes.\nNothing is stored or uploaded.',
          textAlign: TextAlign.center,
          style: IOS27Typography.footnote.copyWith(
            color: IOS27Colors.darkLabelSecondary,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 50,
          child: ElevatedButton(
            onPressed: () {
              Navigator.of(context).pop();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: IOS27Colors.darkBackgroundTertiary,
              foregroundColor: IOS27Colors.grayWhite,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: Text('Show My Card', style: IOS27Typography.bodyEmphasized),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scanWindow = Rect.fromCenter(
      center: MediaQuery.sizeOf(context)
          .center(const Offset(0, _scanWindowOffset)),
      width: _scanWindowSize,
      height: _scanWindowSize,
    );

    return Scaffold(
      backgroundColor: _background,
      body: Stack(
        children: [
          Positioned.fill(
            child: MobileScanner(
              controller: controller,
              onDetect: scanViewModel.handleBarcode,
              scanWindow: scanWindow,
              fit: BoxFit.cover,
            ),
          ),
          Positioned.fill(
            child: CustomPaint(painter: _ScanFramePainter(scanWindow)),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(bottom: false, child: _buildHeader()),
          ),
          Positioned(
            top: scanWindow.bottom + 30,
            left: 20,
            right: 20,
            child: _buildHint(),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _buildFooter(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScanFramePainter extends CustomPainter {
  const _ScanFramePainter(this.window);

  final Rect window;

  static const double _arm = 44;
  static const double _radius = 18;
  static const Radius _corner = Radius.circular(_radius);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = IOS27Colors.grayWhite
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    final path = Path()
      ..moveTo(window.left, window.top + _arm)
      ..lineTo(window.left, window.top + _radius)
      ..arcToPoint(Offset(window.left + _radius, window.top), radius: _corner)
      ..lineTo(window.left + _arm, window.top)
      ..moveTo(window.right - _arm, window.top)
      ..lineTo(window.right - _radius, window.top)
      ..arcToPoint(Offset(window.right, window.top + _radius), radius: _corner)
      ..lineTo(window.right, window.top + _arm)
      ..moveTo(window.right, window.bottom - _arm)
      ..lineTo(window.right, window.bottom - _radius)
      ..arcToPoint(
        Offset(window.right - _radius, window.bottom),
        radius: _corner,
      )
      ..lineTo(window.right - _arm, window.bottom)
      ..moveTo(window.left + _arm, window.bottom)
      ..lineTo(window.left + _radius, window.bottom)
      ..arcToPoint(
        Offset(window.left, window.bottom - _radius),
        radius: _corner,
      )
      ..lineTo(window.left, window.bottom - _arm);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_ScanFramePainter oldDelegate) =>
      oldDelegate.window != window;
}

class _NewContactSheet extends StatelessWidget {
  const _NewContactSheet({
    required this.scanViewModel,
    required this.card,
    required this.onAdd,
    required this.contact,
  });

  final ScanViewModel scanViewModel;
  final ContactCard card;
  final VoidCallback onAdd;
  final Contact? contact;

  static final TextStyle _secondaryFootnote = IOS27Typography.footnote.copyWith(
    color: IOS27Colors.darkLabelSecondary,
  );

  Widget _buildGrabber() {
    return Center(
      child: Container(
        width: 36,
        height: 5,
        decoration: BoxDecoration(
          color: IOS27Colors.darkLabelTertiary,
          borderRadius: BorderRadius.circular(2.5),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return SizedBox(
      height: 44,
      child: Stack(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: GestureDetector(
              onTap: () {
                Navigator.of(context).pop();
              },
              child: Text(
                'Cancel',
                style: IOS27Typography.body.copyWith(color: IOS27Colors.blue),
              ),
            ),
          ),
          Align(
            alignment: Alignment.center,
            child: Text(
              'New Contact',
              style: IOS27Typography.bodyEmphasized.copyWith(
                color: IOS27Colors.darkLabelPrimary,
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: GestureDetector(
              onTap: onAdd,
              child: Text(
                contact != null ? 'Add' : "Update",
                style: IOS27Typography.body.copyWith(color: IOS27Colors.blue),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNameRow() {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: IOS27Colors.darkBackgroundTertiary,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text(
              'Name',
              style: IOS27Typography.body.copyWith(
                color: IOS27Colors.darkLabelPrimary,
              ),
            ),
          ),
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
              controller: TextEditingController(text: contact?.name),
              onChanged: scanViewModel.onNameTextChange,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 500,
      child: ListenableBuilder(
        listenable: scanViewModel,
        builder: (context, child) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 5),
              _buildGrabber(),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _buildHeader(context),
              ),
              const SizedBox(height: 12),
              Avatar(name: scanViewModel.nameText, size: 64, isOnline: false),
              const SizedBox(height: 9),
              Text(
                'New card, never seen before',
                textAlign: TextAlign.center,
                style: IOS27Typography.subheadline.copyWith(
                  color: IOS27Colors.darkLabelSecondary,
                ),
              ),
              const SizedBox(height: 22),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _buildNameRow(),
              ),
              const SizedBox(height: 23),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text('THEIR FINGERPRINT', style: _secondaryFootnote),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: FingerprintBox(
                  card.id,
                  color: IOS27Colors.darkBackgroundTertiary,
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  'Check that it matches the code on their screen before you add them.',
                  style: _secondaryFootnote,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
