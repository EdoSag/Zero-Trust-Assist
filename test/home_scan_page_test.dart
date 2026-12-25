import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_assist/ui/home_scan_page.dart';
import 'package:zt_qr_scan/zt_qr_scan.dart';

import 'support/app.dart';

/// A camera view with no camera: the test reads the codes itself.
class _Camera implements ZtScanCamera {
  ZtScanViewRequest? request;

  Widget build(BuildContext context, ZtScanViewRequest r) {
    request = r;
    return const ColoredBox(key: Key('fake-camera'), color: Colors.black);
  }

  void read(String text) => request!.onCode(ZtScannedCode(text));

  void permission(bool allowed) => request!.onPermission(allowed);

  @override
  Future<void> pause() async {}

  @override
  Future<bool> hasLight() async => false;

  @override
  Future<void> toggleLight() async {}
}

/// A button that opens the scan page and keeps what it popped.
class _Opener extends StatelessWidget {
  const _Opener(this.camera, this.popped);

  final _Camera camera;
  final List<String?> popped;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: TextButton(
      key: const Key('open-scan'),
      onPressed: () async => popped.add(
        await Navigator.of(context).push<String>(
          MaterialPageRoute(
            builder: (_) => HomeScanPage(scanView: camera.build),
          ),
        ),
      ),
      child: const Text('Scan'),
    ),
  );
}

void main() {
  test('only a ZT Assist Home pairing code is taken, as scanned', () {
    final code = homeCode();
    expect(readHomeCode(ZtScannedCode(code)), code);
    expect(readHomeCode(const ZtScannedCode('https://example.com')), isNull);
    expect(readHomeCode(const ZtScannedCode('')), isNull);
  });

  testWidgets('another code keeps scanning and says so; the pairing code '
      'comes back', (tester) async {
    phone(tester);
    final camera = _Camera();
    final popped = <String?>[];
    await tester.pumpWidget(app(_Opener(camera, popped), TestWorld()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-scan')));
    await tester.pumpAndSettle();

    expect(find.text('Scan the code'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('zt-qr-scan-hint'))).data,
      'Point the camera at the code in the ZT Assist Home window.',
    );

    camera.read('https://example.com');
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('zt-qr-scan-hint'))).data,
      'This is not a ZT Assist Home code.',
    );
    expect(find.byKey(const Key('fake-camera')), findsOneWidget);
    expect(popped, isEmpty);

    final code = homeCode();
    camera.read(code);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fake-camera')), findsNothing);
    expect(popped, [code]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a refused camera says to paste the code, and asks again', (
    tester,
  ) async {
    phone(tester);
    final camera = _Camera();
    final popped = <String?>[];
    await tester.pumpWidget(app(_Opener(camera, popped), TestWorld()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-scan')));
    await tester.pumpAndSettle();

    camera.permission(false);
    await tester.pump();
    expect(find.byKey(const Key('zt-qr-scan-refused')), findsOneWidget);
    expect(
      find.text('Without the camera, paste the code instead.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('fake-camera')), findsNothing);

    await tester.tap(find.byKey(const Key('zt-qr-scan-try-again')));
    await tester.pump();
    expect(find.byKey(const Key('fake-camera')), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(popped, [null]);
    expect(tester.takeException(), isNull);
  });
}
