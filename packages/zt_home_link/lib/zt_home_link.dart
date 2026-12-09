/// The link between ZT Assist on a phone and ZT Assist Home, the small
/// program on the user's own computer that passes requests to a model
/// running there.
///
/// Pairing: the computer makes a 32-byte secret once and shows it, with its
/// addresses, as a QR code ([HomePairing]). The phone scans it. From then on
/// every request and every piece of an answer is sealed with keys derived
/// from that secret ([HomeSeal]): ChaCha20-Poly1305, a fresh random nonce
/// per message, one key per direction. Anyone on the network sees only
/// sealed bytes, and the computer answers only a phone that holds the
/// secret. Nothing goes through any server.
///
/// One request is one TCP connection: the phone sends one sealed frame and
/// the computer answers with a stream of sealed frames ([HomeFrames]), each
/// bound to the request's id and its place in the stream, and the last one
/// says it is the last, so pieces cannot be replayed, reordered or silently
/// dropped. Anything else that connects is hung up on without a byte.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// The protocol version both sides speak.
const int homeProtocol = 1;

/// The port ZT Assist Home listens on unless told otherwise.
const int homeDefaultPort = 47600;

/// How far a request's clock may be from the computer's. Older requests
/// are refused, so a recorded request cannot be sent again later.
const Duration homeClockSlack = Duration(minutes: 5);

/// What the QR code holds: where the computer is and the shared secret.
class HomePairing {
  HomePairing({
    required this.name,
    required this.addresses,
    required this.port,
    required this.key,
  }) : assert(key.length == 32);

  /// The computer's name, to show on the phone.
  final String name;

  /// Every address the computer can be reached at (home Wi-Fi, a VPN),
  /// tried in order.
  final List<String> addresses;
  final int port;

  /// The 32-byte secret. Never shown again after pairing.
  final Uint8List key;

  static const _prefix = 'ztah1.';

  /// The text of the QR code.
  String encode() =>
      _prefix +
      base64Url
          .encode(
            utf8.encode(
              jsonEncode({
                'n': name,
                'a': addresses,
                'p': port,
                'k': base64Url.encode(key),
              }),
            ),
          )
          .replaceAll('=', '');

  /// Reads a scanned or pasted code; null when it is not one.
  static HomePairing? parse(String code) {
    final text = code.trim();
    if (!text.startsWith(_prefix)) return null;
    try {
      final json =
          jsonDecode(
                utf8.decode(
                  base64Url.decode(
                    base64Url.normalize(text.substring(_prefix.length)),
                  ),
                ),
              )
              as Map<String, Object?>;
      final key = base64Url.decode(base64Url.normalize(json['k'] as String));
      final addresses = [
        for (final address in json['a'] as List<Object?>)
          if (address is String && address.isNotEmpty) address,
      ];
      final port = json['p'] as int;
      if (key.length != 32 || addresses.isEmpty || port < 1 || port > 65535) {
        return null;
      }
      return HomePairing(
        name: json['n'] as String? ?? '',
        addresses: addresses,
        port: port,
        key: Uint8List.fromList(key),
      );
    } on Object {
      return null;
    }
  }

  /// A new secret from the system's secure random numbers.
  static Uint8List newKey() {
    final random = Random.secure();
    return Uint8List.fromList(List.generate(32, (_) => random.nextInt(256)));
  }
}

/// A message that was not sealed with the pairing's secret, or was changed.
class HomeSealBroken implements Exception {
  const HomeSealBroken();

  @override
  String toString() => 'HomeSealBroken';
}

/// Seals and opens the link's messages.
class HomeSeal {
  HomeSeal._(this._toHome, this._toPhone);

  final SecretKey _toHome;
  final SecretKey _toPhone;

  static final _cipher = Chacha20.poly1305Aead();
  static final _random = Random.secure();

  /// The two keys of a pairing: one for requests, one for answers.
  static Future<HomeSeal> of(Uint8List pairingKey) async {
    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    Future<SecretKey> derive(String label) => hkdf.deriveKey(
      secretKey: SecretKey(pairingKey),
      nonce: utf8.encode('zt-assist-home'),
      info: utf8.encode('v$homeProtocol $label'),
    );
    return HomeSeal._(await derive('to home'), await derive('to phone'));
  }

  /// [message] sealed for the computer ([toHome]) or for the phone. [bound]
  /// ties it to its place: a request id, a frame number.
  Future<Uint8List> seal(
    List<int> message, {
    required bool toHome,
    String bound = '',
  }) async {
    final nonce = List.generate(12, (_) => _random.nextInt(256));
    final box = await _cipher.encrypt(
      message,
      secretKey: toHome ? _toHome : _toPhone,
      nonce: nonce,
      aad: utf8.encode(bound),
    );
    return Uint8List.fromList([...nonce, ...box.cipherText, ...box.mac.bytes]);
  }

  /// Opens what [seal] made. Throws [HomeSealBroken] for anything else.
  Future<Uint8List> open(
    List<int> sealed, {
    required bool toHome,
    String bound = '',
  }) async {
    if (sealed.length < 28) throw const HomeSealBroken();
    try {
      final clear = await _cipher.decrypt(
        SecretBox(
          sealed.sublist(12, sealed.length - 16),
          nonce: sealed.sublist(0, 12),
          mac: Mac(sealed.sublist(sealed.length - 16)),
        ),
        secretKey: toHome ? _toHome : _toPhone,
        aad: utf8.encode(bound),
      );
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const HomeSealBroken();
    }
  }
}

/// The answer stream: each sealed frame behind its length (4 bytes, big
/// end first).
abstract final class HomeFrames {
  /// The largest frame either side accepts.
  static const maxFrame = 4 * 1024 * 1024;

  static Uint8List wrap(List<int> sealed) {
    final out = Uint8List(4 + sealed.length);
    ByteData.sublistView(out).setUint32(0, sealed.length);
    out.setRange(4, out.length, sealed);
    return out;
  }

  /// The frames in [bytes], however the network cut them up.
  static Stream<Uint8List> split(Stream<List<int>> bytes) async* {
    final buffer = BytesBuilder(copy: false);
    await for (final part in bytes) {
      buffer.add(part);
      while (true) {
        if (buffer.length < 4) break;
        final all = buffer.toBytes();
        final length = ByteData.sublistView(all).getUint32(0);
        if (length > maxFrame) throw const FormatException('Frame too large');
        if (all.length < 4 + length) {
          buffer
            ..clear()
            ..add(all);
          break;
        }
        yield Uint8List.sublistView(all, 4, 4 + length);
        buffer
          ..clear()
          ..add(Uint8List.sublistView(all, 4 + length));
      }
    }
    if (buffer.length != 0) throw const FormatException('Cut off mid-frame');
  }
}

/// What a frame of an answer is bound to: the request and its place.
String frameBound(String requestId, int index) => '$requestId:$index';

/// A new request id.
String newRequestId() {
  final random = Random.secure();
  return base64Url
      .encode(List.generate(12, (_) => random.nextInt(256)))
      .replaceAll('=', '');
}

/// A model on the computer, as the phone lists it.
class HomeModelInfo {
  const HomeModelInfo({
    required this.name,
    this.bytes = 0,
    this.parameters = '',
    this.quantization = '',
  });

  factory HomeModelInfo.fromJson(Map<String, Object?> json) => HomeModelInfo(
    name: json['name'] as String? ?? '',
    bytes: (json['bytes'] as num?)?.toInt() ?? 0,
    parameters: json['parameters'] as String? ?? '',
    quantization: json['quantization'] as String? ?? '',
  );

  /// The runner's own name for it, such as `gemma3:27b`.
  final String name;

  /// Its size on disk, 0 when the runner does not say.
  final int bytes;

  /// Such as `27.4B`.
  final String parameters;

  /// Such as `Q4_K_M`.
  final String quantization;

  Map<String, Object?> toJson() => {
    'name': name,
    'bytes': bytes,
    'parameters': parameters,
    'quantization': quantization,
  };
}
