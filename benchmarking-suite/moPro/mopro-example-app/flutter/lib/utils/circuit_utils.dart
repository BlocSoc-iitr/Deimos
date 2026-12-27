import 'dart:typed_data';
import 'package:mopro_flutter/mopro_flutter.dart';
import 'circuit_registry.dart';

class CircuitUtils {
  static final Map<String, Uint8List> _noirVerificationKeys = {};

  static List<String> inputDataToNoirInput(List<String> inputData, int targetSize) {
    final paddedData = List<String>.from(inputData);
    while (paddedData.length < targetSize) paddedData.add('0');
    return paddedData.take(targetSize).toList();
  }

  static Future<({String circuitPath, String srsPath, bool onChain, Uint8List vk, int targetInputSize})> getNoirSettings(
    MoproFlutter plugin,
    String algorithm, 
    String inputName,
  ) async {
    final (:circuitPath, :srsPath, :onChain) = CircuitRegistry.barretenbergSettings(algorithm, inputName);
    final vk = _noirVerificationKeys['$circuitPath|$srsPath|$onChain'] ??=
        await plugin.getBarretenbergVerificationKey(circuitPath, srsPath, onChain, false);
    final targetInputSize = int.parse(inputName.split(' ').last.replaceAll('f', ''));
    return (circuitPath: circuitPath, srsPath: srsPath, onChain: onChain, vk: vk, targetInputSize: targetInputSize);
  }
}
