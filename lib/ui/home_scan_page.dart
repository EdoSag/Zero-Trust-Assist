import 'package:flutter/material.dart';
import 'package:zt_qr_scan/zt_qr_scan.dart';

import '../home/home_model.dart';
import '../l10n/l10n.dart';

/// The pairing code in [code], as scanned, when it is one ZT Assist Home
/// shows; null for any other QR code, so the scan page keeps going.
String? readHomeCode(ZtScannedCode code) =>
    HomePairing.parse(code.text) == null ? null : code.text;

/// Scans the pairing code ZT Assist Home shows and pops it. The suite's
/// shared scan page (zt_qr_scan) with ZT Assist's own words and check. The
/// picture never leaves the phone.
class HomeScanPage extends StatelessWidget {
  const HomeScanPage({super.key, this.scanView});

  /// The camera view; the real camera when not given. For tests.
  final ZtScanViewBuilder? scanView;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ZtQrScanPage<String>(
      accept: readHomeCode,
      title: l.homeScan,
      hint: l.homeScanHint,
      wrongCode: l.homeBadCode,
      cameraRefused: l.homeCameraRefused,
      scanView: scanView,
    );
  }
}
