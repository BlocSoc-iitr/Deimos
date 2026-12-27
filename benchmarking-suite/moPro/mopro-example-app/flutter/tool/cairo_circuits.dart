import 'dart:convert';
import 'dart:io';

// ignore: avoid_relative_lib_imports
import '../lib/utils/circuit_registry.dart';

void main() {
  for (final algorithm in CircuitRegistry.circuits['cairo']!) {
    for (final inputName in CircuitRegistry.inputsFor('cairo', algorithm)) {
      final inputPath = CircuitRegistry.inputPath(inputName);
      final values = List<String>.from(jsonDecode(File(inputPath).readAsStringSync())['in']);
      final settings = CircuitRegistry.cairoSettings(algorithm, values);
      final program = settings.programPath.split('/cairo_').last.replaceAll('.json', '');
      stdout.writeln([
        '$program/${inputName.split(' ').last}',
        settings.programPath,
        settings.entrypoint,
        settings.inputsJson,
        inputPath,
      ].join('\t'));
    }
  }
}
