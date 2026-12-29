import '../models/benchmark_item.dart';

/// The one list of circuits. The menu, Run All and the tests all read it.
class CircuitRegistry {
  static const _groth16 = ['SHA256', 'Keccak256', 'Blake2s256', 'Blake3', 'MiMC256', 'Pedersen', 'Poseidon', 'Poseidon2', 'RescuePrime'];

  static const circuits = {
    'arkworks': _groth16,
    'rapidsnark': _groth16,
    'barretenberg': ['SHA256', 'Keccak256', 'Poseidon', 'Poseidon2', 'MiMC', 'Blake2', 'Blake3', 'RescuePrime', 'Anemoi'],
    'risc0': ['SHA256'],
    'cairo': ['SHA256', 'Blake2s256', 'Blake3', 'Keccak256', 'MiMC', 'Poseidon2', 'RescuePrime'],
    'imp1': _groth16,
    'provekit': ['Anemoi', 'MiMC', 'Poseidon', 'RescuePrime'],
  };

  /// Frameworks where Run All covers less than the menu. RISC Zero proving
  /// crashes phones with little memory.
  static const _runAll = {
    'risc0': <String>[],
    'cairo': ['SHA256'],
  };

  static const inputSizes = {
    'bytes': ['16', '32', '64', '128', '256', '512', '1024'],
    'field_elements': ['1f', '2f', '3f', '5f', '9f', '17f', '34f'],
    'm31_field': ['5m', '9m', '17m', '34m', '67m', '133m', '265m'],
    'u32': ['4u', '8u', '16u', '32u', '64u', '128u', '256u'],
  };

  static const _bytesAlgorithms = ['SHA256', 'Keccak256', 'Blake2s256', 'Blake3', 'Pedersen', 'Blake2'];

  static String groth16Name(String algorithm, String inputName) {
    final family = algorithm == 'RescuePrime' ? 'rescue-prime' : algorithm.toLowerCase();
    return '${family}_${inputName.split(' ').last}';
  }

  static String zkeyPath(String algorithm, String inputName) =>
      'assets/groth16/zkey/${groth16Name(algorithm, inputName)}.zkey';

  static String noirName(String algorithm, String inputName) {
    final family = algorithm == 'RescuePrime' ? 'rescue_prime' : algorithm.toLowerCase();
    final kind = _bytesAlgorithms.contains(algorithm) ? 'bytes' : 'field';
    return '${family}_${kind}_${inputName.split(' ').last.replaceAll('f', '')}';
  }

  /// The power of two that the circuit's gates fit in, for each input size. A larger SRS file works too, but takes
  /// longer to read. tests/barretenberg.rs compares them with Barretenberg.
  static const _srsPowers = {
    'SHA256': [16, 16, 16, 16, 16, 16, 17],
    'Keccak256': [16, 16, 16, 16, 16, 17, 18],
    'Poseidon': [13, 13, 13, 13, 13, 14, 14],
    'Poseidon2': [12, 12, 12, 12, 12, 12, 13],
    'MiMC': [12, 13, 13, 13, 13, 14, 14],
    'Blake2': [15, 15, 15, 15, 15, 15, 16],
    'Blake3': [15, 15, 15, 15, 15, 15, 16],
    'RescuePrime': [13, 13, 13, 13, 13, 14, 14],
    'Anemoi': [13, 13, 13, 13, 14, 16, 18],
  };

  static ({String circuitPath, String srsPath, bool onChain, bool lowMemoryMode}) barretenbergSettings(String algorithm, String inputName) {
    final power = _srsPowers[algorithm]![inputsFor('barretenberg', algorithm).indexOf(inputName)];
    return (
      circuitPath: 'assets/barretenberg/${noirName(algorithm, inputName)}.json',
      srsPath: 'assets/barretenberg/2pow$power.srs',
      onChain: algorithm != 'Poseidon' && algorithm != 'Poseidon2',
      lowMemoryMode: false,
    );
  }

  static String inputPath(String inputName) {
    final size = inputName.split(' ').last;
    final folder = inputSizes.entries.firstWhere((sizes) => sizes.value.contains(size)).key;
    return 'inputs/$folder/input$size.json';
  }

  static ({String programPath, String entrypoint, String inputsJson}) cairoSettings(String algorithm, List<String> values) {
    final bytes = values.length * 4;
    final (program, entrypoint, rest) = switch (algorithm) {
      'SHA256' => ('sha256', 'sha256_hash', [values.length]),
      'Blake2s256' => ('blake2s', 'blake2s_hash', [bytes]),
      'Blake3' => ('blake3', 'blake3_hash', [bytes]),
      'Keccak256' => ('keccak256', 'keccak256_hash', [bytes]),
      'MiMC' => ('mimc', 'multi_mimc7', [values.length, 0]),
      'Poseidon2' => ('poseidon2', 'poseidon2_hash', [values.length]),
      'RescuePrime' => ('rescue_prime', 'rescue_prime_hash', [values.length]),
      _ => throw ArgumentError('no Cairo-M program for $algorithm'),
    };
    return (
      programPath: 'assets/cairo-m/cairo_$program.json',
      entrypoint: entrypoint,
      inputsJson: '[[${values.join(', ')}], ${rest.join(', ')}]',
    );
  }

  static List<String> inputsFor(String framework, String algorithm) {
    final bytes = _bytesAlgorithms.contains(algorithm);
    final sizes = framework == 'cairo'
        ? inputSizes[bytes ? 'u32' : 'm31_field']!
        : inputSizes[bytes ? 'bytes' : 'field_elements']!;
    final largest = bytes && circuits[framework] == _groth16 ? 4 : sizes.length;
    return [for (final size in sizes.take(largest)) 'Input $size'];
  }

  static List<BenchmarkResult> getFullBenchmarkSuite() => [
        for (final framework in circuits.keys)
          for (final algorithm in _runAll[framework] ?? circuits[framework]!)
            for (final inputName in inputsFor(framework, algorithm))
              BenchmarkResult(
                framework: framework,
                algorithm: algorithm,
                inputName: inputName,
                status: BenchmarkStatus.pending,
              ),
      ];

  static List<String> getAlgorithmsForFramework(String framework) => circuits[framework] ?? [];
}
