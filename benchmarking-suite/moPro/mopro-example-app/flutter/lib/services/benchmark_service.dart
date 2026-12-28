import 'dart:typed_data';
import 'package:mopro_flutter/mopro_flutter.dart';
import 'package:mopro_flutter/mopro_types.dart';
import 'package:Deimos/channels/imp1_channel.dart';
import '../models/benchmark_item.dart';
import '../utils/circuit_registry.dart';
import '../utils/circuit_utils.dart';
import 'device_stats_service.dart';

class BenchmarkRun {
  final BenchmarkResult result;
  final Object proof;

  /// The hash that RISC Zero's check gives back. The other systems have none.
  final Uint8List? publicOutput;

  BenchmarkRun(this.result, this.proof, this.publicOutput);

  bool get isValid => result.status == BenchmarkStatus.completed;
}

class BenchmarkService {
  static const warmupRuns = 1;
  static const measuredRuns = 3;

  // Two coordinates each in A and C, four in B, of 32 bytes on BN254 (EIP-197).
  static const _groth16ProofSize = 256;

  final MoproFlutter _moproFlutter = MoproFlutter();

  /// [onRun] hears the number of each run before it starts, and ends the benchmark by returning false.
  Future<BenchmarkRun?> run(BenchmarkResult item, InputData input, bool Function(int run) onRun) async {
    if (!CircuitRegistry.getAlgorithmsForFramework(item.framework).contains(item.algorithm)) {
      throw Exception('${item.framework} has no circuit ${item.algorithm}');
    }
    if (input.values.isEmpty) throw Exception('${input.name} is empty');
    for (final value in input.values) {
      if (!RegExp(r'^\d+$').hasMatch(value)) throw Exception('${input.name} has a value that is not a number: $value');
    }

    final measured = <BenchmarkRun>[];
    for (var run = 0; run < warmupRuns + measuredRuns; run++) {
      if (run > warmupRuns) await Future.delayed(const Duration(milliseconds: 300));
      if (!onRun(run)) return null;
      final done = await _proveAndVerify(item, input);
      if (run >= warmupRuns) measured.add(done);
    }
    measured.sort((a, b) => a.result.provingTime!.compareTo(b.result.provingTime!));
    final verificationTimes = [for (final run in measured) run.result.verificationTime!]..sort();
    // The first measured run can still hold the key of the proof before it, so the memory has its own median.
    final memories = [for (final run in measured) run.result.memoryInfo!]
      ..sort((a, b) => (a['peakMemoryUsage'] as int).compareTo(b['peakMemoryUsage']));
    const middle = measuredRuns ~/ 2;
    return BenchmarkRun(
      measured[middle].result.copyWith(
        status: measured.every((run) => run.isValid) ? BenchmarkStatus.completed : BenchmarkStatus.failed,
        verificationTime: verificationTimes[middle],
        memoryInfo: memories[middle],
      ),
      measured[middle].proof,
      measured[middle].publicOutput,
    );
  }

  Future<BenchmarkRun> _proveAndVerify(BenchmarkResult item, InputData input) async {
    final monitor = ResourceMonitor();
    MoproFlutter.resetPreprocessing();
    await monitor.start();
    final stopwatch = Stopwatch()..start();
    final Object proof;
    final Duration provingTime;
    final Map<String, dynamic> resources;
    try {
      proof = await _generateProof(item.framework, item.algorithm, item.inputName, input);
      provingTime = stopwatch.elapsed;
    } finally {
      resources = await monitor.finish();
    }
    final preprocessingSize = MoproFlutter.preprocessingBytes;
    final temperatureC = await DeviceStatsService.getBatteryTemperatureC();

    stopwatch.reset();
    final (isValid, publicOutput) = await _verifyProof(item.framework, item.algorithm, item.inputName, proof);
    return BenchmarkRun(
      item.copyWith(
        status: isValid ? BenchmarkStatus.completed : BenchmarkStatus.failed,
        provingTime: provingTime,
        verificationTime: stopwatch.elapsed,
        proofSize: _proofSize(proof),
        preprocessingSize: preprocessingSize > 0 ? preprocessingSize : null,
        temperatureC: temperatureC,
        memoryInfo: resources['memory'],
        cpuInfo: resources['cpu'],
      ),
      proof,
      publicOutput,
    );
  }

  static int _proofSize(Object proof) => switch (proof) {
        Groth16ProofResult() || IMP1ProofResult() => _groth16ProofSize,
        Uint8List() => proof.length,
        Risc0ProofOutput() => proof.receipt.length,
        CairoProofOutput() => proof.proof.length,
        ProveKitProofOutput() => proof.proof.length,
        _ => throw ArgumentError('no proof size for ${proof.runtimeType}'),
      };

  Future<Object> _generateProof(String framework, String algorithm, String inputName, InputData inputData) async {
    switch (framework.toLowerCase()) {
      case 'arkworks':
      case 'rapidsnark':
        return await _generateGroth16Proof(framework, algorithm, inputName, inputData);
      case 'barretenberg':
        return await _generateBarretenbergProof(algorithm, inputName, inputData);
      case 'risc0':
        return await _moproFlutter.generateRisc0Proof(inputData.bytes);
      case 'cairo':
        return await _generateCairoProof(algorithm, inputData);
      case 'imp1':
        return await _generateIMP1Proof(algorithm, inputName);
      case 'provekit':
        return await _generateProveKitProof(algorithm, inputName, inputData);
      default:
        throw Exception('Unknown framework: $framework');
    }
  }

  Future<(bool, Uint8List?)> _verifyProof(String framework, String algorithm, String inputName, dynamic proofData) async {
    switch (framework.toLowerCase()) {
      case 'arkworks':
      case 'rapidsnark':
        final proofLib = framework == 'rapidsnark' ? ProofLib.rapidsnark : ProofLib.arkworks;
        return (await _moproFlutter.verifyGroth16Proof(CircuitRegistry.zkeyPath(algorithm, inputName), proofData, proofLib), null);
      case 'barretenberg':
        final settings = await CircuitUtils.getNoirSettings(_moproFlutter, algorithm, inputName);
        return (await _moproFlutter.verifyBarretenbergProof(settings.circuitPath, proofData, settings.onChain, settings.vk, settings.lowMemoryMode), null);
      case 'risc0':
        final verifyResult = await _moproFlutter.verifyRisc0Proof(proofData.receipt);
        return (verifyResult.isValid, verifyResult.output);
      case 'cairo':
        final verifyResult = await _moproFlutter.verifyCairoProof(proofData.proof);
        return (verifyResult.isValid, null);
      case 'imp1':
        final verifyResult = await IMP1Channel.verifyProof(
          circuitName: CircuitRegistry.groth16Name(algorithm, inputName),
          proofData: proofData.proof,
          publicInputs: proofData.publicInputs,
        );
        return (verifyResult.isValid, null);
      case 'provekit':
        final pkvPath = 'assets/provekit/${CircuitRegistry.noirName(algorithm, inputName)}.pkv';
        final verifyResult = await _moproFlutter.verifyProveKitProof(pkvPath, proofData.proof);
        return (verifyResult.isValid, null);
      default:
        throw Exception('Unknown framework: $framework');
    }
  }

  Future<Groth16ProofResult> _generateGroth16Proof(String framework, String algorithm, String inputName, InputData inputData) async {
    final inputs = '{"in": [${inputData.values.map((v) => '"$v"').join(', ')}]}';
    final zkeyPath = await CircuitUtils.getZkeyPath(algorithm, inputName);
    final proofLib = framework == 'rapidsnark' ? ProofLib.rapidsnark : ProofLib.arkworks;
    final result = await _moproFlutter.generateGroth16Proof(zkeyPath, inputs, proofLib);
    if (result == null) throw Exception('Failed to generate Groth16 proof');
    return result;
  }

  Future<Uint8List> _generateBarretenbergProof(String algorithm, String inputName, InputData inputData) async {
    final settings = await CircuitUtils.getNoirSettings(_moproFlutter, algorithm, inputName);
    return await _moproFlutter.generateBarretenbergProof(
      settings.circuitPath, settings.srsPath, inputData.values, settings.onChain, settings.vk, settings.lowMemoryMode
    );
  }

  Future<CairoProofOutput> _generateCairoProof(String algorithm, InputData inputData) async {
    final settings = CircuitRegistry.cairoSettings(algorithm, inputData.values);
    final result = await _moproFlutter.generateCairoProof(settings.programPath, settings.inputsJson, settings.entrypoint);
    if (result == null) throw Exception('Failed to generate Cairo proof');
    return result;
  }

  Future<IMP1ProofResult> _generateIMP1Proof(String algorithm, String inputName) async {
    await CircuitUtils.getZkeyPath(algorithm, inputName);
    final circuitName = CircuitRegistry.groth16Name(algorithm, inputName);
    return await IMP1Channel.generateProof(circuitName: circuitName);
  }

  Future<ProveKitProofOutput> _generateProveKitProof(String algorithm, String inputName, InputData inputData) async {
    final circuitName = CircuitRegistry.noirName(algorithm, inputName);
    final pkpPath = 'assets/provekit/$circuitName.pkp';
    final inputToml = 'input = [${inputData.values.map((v) => '"$v"').join(', ')}]\n';
    return await _moproFlutter.generateProveKitProof(pkpPath, inputToml);
  }
}
