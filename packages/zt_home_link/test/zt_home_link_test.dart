import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:zt_home_link/zt_home_link.dart';

void main() {
  final key = Uint8List.fromList(List.generate(32, (i) => i));

  group('pairing code', () {
    test('survives the QR code', () {
      final code = HomePairing(
        name: 'Edo laptop',
        addresses: ['192.168.1.20', '100.64.0.7'],
        port: 47600,
        key: key,
      ).encode();
      expect(code, startsWith('ztah1.'));
      final read = HomePairing.parse('  $code\n')!;
      expect(read.name, 'Edo laptop');
      expect(read.addresses, ['192.168.1.20', '100.64.0.7']);
      expect(read.port, 47600);
      expect(read.key, key);
    });

    test('anything else is not a pairing code', () {
      expect(HomePairing.parse('https://example.com'), isNull);
      expect(HomePairing.parse('ztah1.not-base64!'), isNull);
      final short = base64Url.encode(
        utf8.encode(jsonEncode({'n': 'x', 'a': ['1.2.3.4'], 'p': 1, 'k': 'AAAA'})),
      );
      expect(HomePairing.parse('ztah1.$short'), isNull);
    });

    test('new keys are 32 bytes and differ', () {
      final a = HomePairing.newKey(), b = HomePairing.newKey();
      expect(a.length, 32);
      expect(a, isNot(b));
    });
  });

  group('seal', () {
    test('opens what it sealed, and nothing looks the same twice', () async {
      final seal = await HomeSeal.of(key);
      final text = utf8.encode('שלום, home');
      final a = await seal.seal(text, toHome: true, bound: 'r1');
      final b = await seal.seal(text, toHome: true, bound: 'r1');
      expect(a, isNot(b));
      expect(await seal.open(a, toHome: true, bound: 'r1'), text);
    });

    test('refuses another key, another direction, another place, a changed '
        'byte', () async {
      final seal = await HomeSeal.of(key);
      final other = await HomeSeal.of(Uint8List(32));
      final sealed = await seal.seal([1, 2, 3], toHome: true, bound: 'r1:0');
      const broken = TypeMatcher<HomeSealBroken>();
      expect(other.open(sealed, toHome: true, bound: 'r1:0'), throwsA(broken));
      expect(seal.open(sealed, toHome: false, bound: 'r1:0'), throwsA(broken));
      expect(seal.open(sealed, toHome: true, bound: 'r1:1'), throwsA(broken));
      final changed = Uint8List.fromList(sealed)..[14] ^= 1;
      expect(seal.open(changed, toHome: true, bound: 'r1:0'), throwsA(broken));
      expect(seal.open([1, 2, 3], toHome: true), throwsA(broken));
    });
  });

  group('frames', () {
    test('come out whole however the network cuts them', () async {
      final frames = [
        Uint8List.fromList([1, 2, 3]),
        Uint8List(0),
        Uint8List.fromList(List.generate(300, (i) => i % 256)),
      ];
      final all = [for (final frame in frames) ...HomeFrames.wrap(frame)];
      for (final size in [1, 2, 5, 7, 1000]) {
        final parts = [
          for (var i = 0; i < all.length; i += size)
            all.sublist(i, i + size > all.length ? all.length : i + size),
        ];
        expect(
          await HomeFrames.split(Stream.fromIterable(parts)).toList(),
          frames,
          reason: 'parts of $size',
        );
      }
    });

    test('a stream cut in the middle of a frame is an error', () {
      final wrapped = HomeFrames.wrap([1, 2, 3, 4]);
      expect(
        HomeFrames.split(Stream.value(wrapped.sublist(0, 6))).toList(),
        throwsFormatException,
      );
    });
  });
}
