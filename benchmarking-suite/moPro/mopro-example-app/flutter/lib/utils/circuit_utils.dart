import 'dart:typed_data';
import 'package:mopro_flutter/mopro_flutter.dart';
import 'circuit_registry.dart';

class CircuitUtils {
  static final Map<String, Uint8List> _noirVerificationKeys = {};

  static Future<({String circuitPath, String srsPath, bool onChain, bool lowMemoryMode, Uint8List vk})> getNoirSettings(
    MoproFlutter plugin,
    String algorithm, 
    String inputName,
  ) async {
    final (:circuitPath, :srsPath, :onChain, :lowMemoryMode) = CircuitRegistry.barretenbergSettings(algorithm, inputName);
    final vk = _noirVerificationKeys[circuitPath] ??=
        await plugin.getBarretenbergVerificationKey(circuitPath, srsPath, onChain, lowMemoryMode);
    return (circuitPath: circuitPath, srsPath: srsPath, onChain: onChain, lowMemoryMode: lowMemoryMode, vk: vk);
  }
}
