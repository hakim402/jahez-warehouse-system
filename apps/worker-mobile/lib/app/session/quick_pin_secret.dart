import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:pointycastle/export.dart';

class QuickPinSecret {
  const QuickPinSecret._(this._salt, this._key);

  static const _platform = MethodChannel('online.jahez.worker/quick-pin');
  static const _rounds = 600000;

  static const maxAttempts = 5;
  static final _random = Random.secure();

  final Uint8List _salt;
  final Uint8List _key;

  static bool isValidPin(String pin) => RegExp(r'^[0-9]{6}$').hasMatch(pin);

  static Uint8List _bytes(int length) =>
      Uint8List.fromList(List.generate(length, (_) => _random.nextInt(256)));

  static Future<QuickPinSecret> derive(String pin, [Uint8List? salt]) async {
    final nonce = salt ?? _bytes(16);
    final Uint8List key;
    try {
      final result = await _platform.invokeMethod<Uint8List>('derive', {
        'pin': pin,
        'salt': nonce,
        'rounds': _rounds,
      });
      if (result == null || result.length != 32) {
        throw PlatformException(code: 'quick_pin_key');
      }
      key = result;
    } on MissingPluginException {
      // Keep the same standard derivation on older Android and in Flutter tests.
      return QuickPinSecret._(nonce, await compute(_deriveKey, (pin, nonce)));
    }
    return QuickPinSecret._(nonce, key);
  }

  static Uint8List _deriveKey((String, Uint8List) input) {
    final (pin, salt) = input;
    final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, _rounds, 32));
    return derivator.process(Uint8List.fromList(utf8.encode(pin)));
  }

  Map<String, Object> seal(String contents, String binding) {
    final nonce = _bytes(12);
    return {
      'salt': base64Encode(_salt),
      'nonce': base64Encode(nonce),
      'ciphertext': base64Encode(
        _cipher(
          true,
          nonce,
          binding,
        ).process(Uint8List.fromList(utf8.encode(contents))),
      ),
    };
  }

  String open(String ciphertext, String nonce, String binding) => utf8.decode(
    _cipher(
      false,
      base64Decode(nonce),
      binding,
    ).process(base64Decode(ciphertext)),
  );

  GCMBlockCipher _cipher(bool encrypt, Uint8List nonce, String binding) =>
      GCMBlockCipher(AESEngine())..init(
        encrypt,
        AEADParameters(
          KeyParameter(_key),
          128,
          nonce,
          Uint8List.fromList(utf8.encode(binding)),
        ),
      );
}
