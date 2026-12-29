class FrameworkMeta {
  final String id;
  final String name;
  final String type;
  final String lang;

  const FrameworkMeta({
    required this.id,
    required this.name,
    required this.type,
    required this.lang,
  });
}

class BenchmarkReferences {
  static const List<FrameworkMeta> frameworks = [
    FrameworkMeta(id: 'arkworks',     name: 'Arkworks',     type: 'Groth16',    lang: 'Rust'),
    FrameworkMeta(id: 'rapidsnark',   name: 'Rapidsnark',   type: 'Groth16',    lang: 'C++'),
    FrameworkMeta(id: 'barretenberg', name: 'Barretenberg', type: 'UltraHonk',  lang: 'C++'),
    FrameworkMeta(id: 'risc0',        name: 'RISC Zero',    type: 'STARK',      lang: 'Rust'),
    FrameworkMeta(id: 'cairo',        name: 'Cairo-M',      type: 'STARK',      lang: 'Rust'),
    FrameworkMeta(id: 'imp1',         name: 'IMP1',         type: 'Groth16',    lang: 'Rust'),
    FrameworkMeta(id: 'provekit',     name: 'ProveKit',     type: 'WHIR',       lang: 'Rust'),
  ];

  static const Map<String, String> _circuitFamilies = {
    'SHA256':      'Hash',
    'Keccak256':   'Hash',
    'Blake2s256':  'Hash',
    'Blake2':      'Hash',
    'Blake3':      'Hash',
    'MiMC256':     'Arithmetic',
    'MiMC':        'Arithmetic',
    'Pedersen':    'Hash',
    'Poseidon':    'Arithmetic',
    'Poseidon2':   'Arithmetic',
    'RescuePrime': 'Arithmetic',
    'Anemoi':      'Arithmetic',
  };

  static FrameworkMeta? getMeta(String id) {
    try {
      return frameworks.firstWhere((f) => f.id == id);
    } catch (_) {
      return null;
    }
  }

  static String getCircuitFamily(String algorithm) =>
      _circuitFamilies[algorithm] ?? 'Circuit';

  static String formatMs(int ms) =>
      ms < 1000 ? '${ms}ms' : '${(ms / 1000).toStringAsFixed(2)}s';
}
