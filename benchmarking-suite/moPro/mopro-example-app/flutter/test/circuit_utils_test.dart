import 'dart:typed_data';

import 'package:Deimos/utils/circuit_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mopro_flutter/mopro_flutter.dart';

class _Plugin extends MoproFlutter {
  @override
  Future<Uint8List> getBarretenbergVerificationKey(String circuitPath, String? srsPath, bool onChain, bool lowMemoryMode) async =>
      Uint8List(0);
}

void main() {
  test('Barretenberg gets every value of an input size that is added later', () async {
    final values = List.filled(2048, '1');
    final settings = await CircuitUtils.getNoirSettings(_Plugin(), 'SHA256', 'Input 2048');
    expect(CircuitUtils.inputDataToNoirInput(values, settings.targetInputSize), values);
  });
}
