import 'dart:typed_data';
import 'package:mopro_flutter/mopro_flutter.dart';
import 'circuit_registry.dart';

class CircuitUtils {
  static final Map<String, Uint8List> _noirVerificationKeys = {};

  static Future<({String circuitPath, String srsPath, bool onChain, Uint8List vk})> getNoirSettings(
    MoproFlutter plugin,
    String algorithm, 
    String inputName,
  ) async {
    final (:circuitPath, :srsPath, :onChain) = CircuitRegistry.barretenbergSettings(algorithm, inputName);
    final vk = _noirVerificationKeys[circuitPath] ??=
        await plugin.getBarretenbergVerificationKey(circuitPath, srsPath, onChain, false);
    return (circuitPath: circuitPath, srsPath: srsPath, onChain: onChain, vk: vk);
  }
}
