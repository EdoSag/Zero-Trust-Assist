import 'package:flutter/material.dart';
import 'package:qr_code_scanner_plus/qr_code_scanner_plus.dart';

import '../home/home_model.dart';
import '../l10n/l10n.dart';

/// Scans the pairing code ZT Assist Home shows and pops it. The picture
/// never leaves the phone.
class HomeScanPage extends StatefulWidget {
  const HomeScanPage({super.key});

  @override
  State<HomeScanPage> createState() => _HomeScanPageState();
}

class _HomeScanPageState extends State<HomeScanPage> {
  final _key = GlobalKey(debugLabel: 'home-qr');
  bool _done = false;
  DateTime _lastWarning = DateTime(2000);

  void _notice(String text) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), duration: const Duration(seconds: 4)),
  );

  void _scanned(String? code, QRViewController controller) {
    if (_done || code == null || !mounted) return;
    if (HomePairing.parse(code) == null) {
      // Some other QR code: say so, but not on every frame.
      final now = DateTime.now();
      if (now.difference(_lastWarning).inSeconds >= 4) {
        _lastWarning = now;
        _notice(context.l10n.homeBadCode);
      }
      return;
    }
    _done = true;
    controller.pauseCamera();
    Navigator.of(context).pop(code);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l.homeScan)),
      body: Stack(
        children: [
          QRView(
            key: _key,
            overlay: QrScannerOverlayShape(
              borderColor: Theme.of(context).colorScheme.primary,
              borderRadius: 12,
              borderLength: 32,
              borderWidth: 8,
              cutOutSize: 280,
            ),
            onPermissionSet: (_, allowed) {
              if (!allowed && mounted) _notice(l.homeCameraRefused);
            },
            onQRViewCreated: (controller) {
              controller.scannedDataStream.listen(
                (barcode) => _scanned(barcode.code, controller),
              );
            },
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 32,
            child: Text(
              l.homeScanHint,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
