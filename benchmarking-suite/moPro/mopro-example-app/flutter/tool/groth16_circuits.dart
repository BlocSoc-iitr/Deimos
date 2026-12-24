import 'dart:io';

// ignore: avoid_relative_lib_imports
import '../lib/utils/circuit_registry.dart';

void main() {
  for (final system in ['arkworks', 'rapidsnark']) {
    for (final algorithm in CircuitRegistry.circuits[system]!) {
      for (final inputName in CircuitRegistry.inputsFor(system, algorithm)) {
        final size = inputName.split(' ').last;
        final folder = CircuitRegistry.inputSizes.entries
            .firstWhere((sizes) => sizes.value.contains(size))
            .key;
        stdout.writeln([
          system,
          CircuitRegistry.zkeyPath(algorithm, inputName),
          'inputs/$folder/input$size.json',
        ].join('\t'));
      }
    }
  }
}
