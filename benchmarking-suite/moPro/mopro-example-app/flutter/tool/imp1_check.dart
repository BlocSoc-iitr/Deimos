// The on-device half of imp1-check: proves and verifies every IMP1 circuit the
// way the app does, and records what happened. The computer judges it.
import 'dart:convert';
import 'dart:io';

import 'package:Deimos/channels/imp1_channel.dart';
import 'package:Deimos/utils/circuit_registry.dart';
import 'package:Deimos/utils/circuit_utils.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

const _bn254BaseField = '21888242871839275222246405745257275088696311157297823662689037894645226208583';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final results = File('${(await getApplicationSupportDirectory()).path}/imp1_check.jsonl');
  final cache = (await getTemporaryDirectory()).path;
  void record(Map<String, Object> line) =>
      results.writeAsStringSync('${jsonEncode(line)}\n', mode: FileMode.append, flush: true);

  final inputs = {
    for (final algorithm in CircuitRegistry.circuits['imp1']!)
      for (final input in CircuitRegistry.inputsFor('imp1', algorithm))
        CircuitUtils.getImp1CircuitName(algorithm, input): CircuitRegistry.inputPath(input),
  };
  // The results of an earlier start of this run, if a proof crashed the app.
  final earlier = results.existsSync() ? results.readAsLinesSync().map(jsonDecode).toList() : [];
  final started = {for (final line in earlier) line['started']};
  if (earlier.isEmpty) record({'circuits': inputs.keys.toList()});

  for (final MapEntry(key: name, value: input) in inputs.entries) {
    // The app reuses a cached file whatever the bundled one now holds.
    void clearCache() {
      for (final file in ['$name.wtns', '$name.zkey', '${name}_vk.json']) {
        final cached = File('$cache/$file');
        if (cached.existsSync()) cached.deleteSync();
      }
    }

    clearCache();
    if (started.contains(name)) continue;
    record({'started': name});
    try {
      record({'name': name, 'input': input, 'outcome': await _prove(name)});
    } catch (error) {
      record({
        'name': name,
        'input': input,
        'outcome': {'error': '$error'},
      });
    }
    clearCache();
  }
  record({'done': true});
}

Future<Map<String, Object>> _prove(String name) async {
  final result = await IMP1Channel.generateProof(circuitName: name);
  Future<bool> verify(String proof) async {
    final verification = await IMP1Channel.verifyProof(
      circuitName: name,
      proofData: proof,
      publicInputs: result.publicInputs,
    );
    return verification.isValid;
  }

  final verified = await verify(result.proof);
  // Negating pi_a leaves a valid curve point, so only the verification can fail.
  final changed = jsonDecode(result.proof);
  changed['pi_a'][1] = (BigInt.parse(_bn254BaseField) - BigInt.parse(changed['pi_a'][1])).toString();
  return {
    'publicSignals': jsonDecode(result.publicInputs),
    'verified': verified,
    'changedProofVerified': await verify(jsonEncode(changed)),
  };
}
