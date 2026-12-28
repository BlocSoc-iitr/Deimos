import 'package:flutter/services.dart';
import 'package:mopro_flutter/mopro_flutter.dart';
import 'circuit_registry.dart';

class CircuitUtils {
  static final Map<String, Uint8List> _noirVerificationKeys = {};

  static Future<String> getZkeyPath(String algorithm, String inputName) {
    final path = CircuitRegistry.zkeyPath(algorithm, inputName);
    // Not async: once Flutter has cached the manifest, a throw after await is also reported as unhandled.
    return AssetManifest.loadFromAssetBundle(rootBundle).then((assets) {
      if (assets.getAssetVariants(path) == null) {
        throw Exception('${path.split('/').last} is missing: run tool/fetch_keys.sh, then build the app again');
      }
      return path;
    });
  }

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
