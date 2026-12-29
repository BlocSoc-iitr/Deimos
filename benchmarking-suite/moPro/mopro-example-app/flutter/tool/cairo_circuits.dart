import 'dart:convert';
import 'dart:io';

// ignore: avoid_relative_lib_imports
import '../lib/utils/circuit_registry.dart';

void main() {
  final lengths = jsonDecode(File('tool/cairo_lengths.json').readAsStringSync());
  for (final algorithm in CircuitRegistry.circuits['cairo']!) {
    final inputNames = CircuitRegistry.inputsFor('cairo', algorithm);
    for (final inputName in inputNames) {
      final inputPath = CircuitRegistry.inputPath(inputName);
      final values = List<String>.from(jsonDecode(File(inputPath).readAsStringSync())['in']);
      final settings = CircuitRegistry.cairoSettings(algorithm, values);
      final program = settings.programPath.split('/cairo_').last.replaceAll('.json', '');
      void add(Object size, String inputsJson) => stdout.writeln(
          ['$program/$size', settings.programPath, settings.entrypoint, inputsJson, inputPath].join('\t'));
      add(inputName.split(' ').last, settings.inputsJson);
      if (inputName == inputNames.last) {
        for (final length in lengths[program] ?? []) {
          add(length, '[[${values.join(', ')}], $length]');
        }
      }
    }
  }
}
