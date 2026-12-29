import 'dart:typed_data';

class InputData {
  final String name;
  final String description;
  final List<String> values;
  
  InputData({required this.name, required this.description, required this.values});

  Uint8List get bytes => Uint8List.fromList([for (final value in values) RangeError.checkValueInInterval(int.parse(value), 0, 255, name)]);
}

enum BenchmarkStatus {
  pending,
  proving,
  verifying,
  completed,
  failed,
}

class BenchmarkResult {
  // Raise it here and in backend/config/constants.js when a result can come out different.
  static const benchmarkVersion = 1;

  final String framework;
  final String algorithm;
  final String inputName;
  final BenchmarkStatus status;
  final Duration? provingTime;
  final Duration? verificationTime;
  final String? error;
  
  final int? proofSize;
  final int? preprocessingSize;
  final double? temperatureC;
  final Map<String, dynamic>? memoryInfo;
  final Map<String, dynamic>? cpuInfo;

  BenchmarkResult({
    required this.framework,
    required this.algorithm,
    required this.inputName,
    required this.status,
    this.provingTime,
    this.verificationTime,
    this.error,
    this.proofSize,
    this.preprocessingSize,
    this.temperatureC,
    this.memoryInfo,
    this.cpuInfo,
  });

  // `u` inputs are 32-bit words. `m` inputs are 31-bit field elements, counted as BN254's 254-bit ones.
  static int _inputSize(String inputName, int rawCount) {
    final suffix = inputName.trim().split(' ').last;
    if (suffix.endsWith('u')) {
      return rawCount * 4;
    } else if (suffix.endsWith('m')) {
      return (rawCount * 31 / 254).ceil();
    }
    return rawCount;
  }

  int get totalMs => (provingTime?.inMilliseconds ?? 0) + (verificationTime?.inMilliseconds ?? 0);

  Map<String, dynamic> toUpload(InputData input, Map<String, dynamic> deviceInfo) => {
        'benchmarkVersion': benchmarkVersion,
        'circuit': algorithm,
        'framework': 'MoPro',
        'language': framework,
        'provingTimeMiliSeconds': provingTime?.inMilliseconds ?? 0,
        'verificationTimeMiliSeconds': verificationTime?.inMilliseconds ?? 0,
        'deviceInfo': {
          ...deviceInfo,
          'memory': memoryInfo,
          'cpu': cpuInfo,
        },
        'proofSize': proofSize,
        'preprocessingSize': preprocessingSize,
        'temperatureC': temperatureC,
        'inputSize': _inputSize(inputName, input.values.length),
        'customInputs': {inputName: '[${input.values.join(', ')}]'},
        'proofBackend': (framework == 'arkworks' || framework == 'rapidsnark') ? framework : 'N/A',
        'timestamp': DateTime.now().toUtc().toIso8601String(),
      };

  BenchmarkResult copyWith({
    BenchmarkStatus? status,
    Duration? provingTime,
    Duration? verificationTime,
    String? error,
    int? proofSize,
    int? preprocessingSize,
    double? temperatureC,
    Map<String, dynamic>? memoryInfo,
    Map<String, dynamic>? cpuInfo,
  }) {
    return BenchmarkResult(
      framework: framework,
      algorithm: algorithm,
      inputName: inputName,
      status: status ?? this.status,
      provingTime: provingTime ?? this.provingTime,
      verificationTime: verificationTime ?? this.verificationTime,
      error: error ?? this.error,
      proofSize: proofSize ?? this.proofSize,
      preprocessingSize: preprocessingSize ?? this.preprocessingSize,
      temperatureC: temperatureC ?? this.temperatureC,
      memoryInfo: memoryInfo ?? this.memoryInfo,
      cpuInfo: cpuInfo ?? this.cpuInfo,
    );
  }
}

