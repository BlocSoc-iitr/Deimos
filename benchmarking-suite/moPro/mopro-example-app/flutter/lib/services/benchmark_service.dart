import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:mopro_flutter/mopro_flutter.dart';
import 'package:mopro_flutter/mopro_types.dart';
import 'package:Deimos/channels/imp1_channel.dart';
import '../models/benchmark_item.dart';
import '../utils/circuit_registry.dart';
import '../utils/circuit_utils.dart';
import 'device_stats_service.dart';

class BenchmarkService {
  final MoproFlutter _moproFlutter = MoproFlutter();


  Future<BenchmarkResult> runBenchmark(BenchmarkResult item, InputData inputData) async {
    final monitor = ResourceMonitor();
    // Track the prover-artifact size copied during proving (preprocessing size).
    MoproFlutter.resetPreprocessing();
    await monitor.start();

    final stopwatch = Stopwatch()..start();

    try {
      final proofData = await _generateProof(item.framework, item.algorithm, item.inputName, inputData);
      final provingTime = stopwatch.elapsed;

      // Capture resource usage for the proving window before verification runs.
      final resources = await monitor.finish();
      final preprocessingSize = MoproFlutter.preprocessingBytes;
      final temperatureC = await DeviceStatsService.getBatteryTemperatureC();

      stopwatch.reset();
      stopwatch.start();

      final isValid = await _verifyProof(item.framework, item.algorithm, item.inputName, proofData);
      final verificationTime = stopwatch.elapsed;

      final proofSize = _getProofSize(item.framework, proofData);

      return item.copyWith(
        status: isValid ? BenchmarkStatus.completed : BenchmarkStatus.failed,
        provingTime: provingTime,
        verificationTime: verificationTime,
        proofSize: proofSize,
        preprocessingSize: preprocessingSize > 0 ? preprocessingSize : null,
        temperatureC: temperatureC,
        memoryInfo: resources['memory'] as Map<String, dynamic>,
        cpuInfo: resources['cpu'] as Map<String, dynamic>,
      );
    } catch (e) {
      await monitor.finish();
      return item.copyWith(
        status: BenchmarkStatus.failed,
        error: e.toString(),
      );
    }
  }

  int _getProofSize(String framework, dynamic proofData) {
    if (proofData == null) return 0;
    try {
      switch (framework.toLowerCase()) {
        case 'arkworks':
        case 'rapidsnark':
        case 'imp1': 
          return 256; 
        case 'barretenberg':
          return (proofData as Uint8List).length;
        case 'risc0':
          return (proofData as Risc0ProofOutput).receipt.length;
        case 'cairo':
          return (proofData as CairoProofOutput).proof.length;
        case 'provekit':
          return (proofData as ProveKitProofOutput).proof.length;
        default:
          return 0;
      }
    } catch (_) {
      return 0;
    }
  }


  Future<dynamic> _generateProof(String framework, String algorithm, String inputName, InputData inputData) async {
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

  Future<bool> _verifyProof(String framework, String algorithm, String inputName, dynamic proofData) async {
    switch (framework.toLowerCase()) {
      case 'arkworks':
      case 'rapidsnark':
        final proofLib = framework == 'rapidsnark' ? ProofLib.rapidsnark : ProofLib.arkworks;
        return await _moproFlutter.verifyGroth16Proof(CircuitRegistry.zkeyPath(algorithm, inputName), proofData, proofLib);
      case 'barretenberg':
        final settings = await CircuitUtils.getNoirSettings(_moproFlutter, algorithm, inputName);
        return await _moproFlutter.verifyBarretenbergProof(settings.circuitPath, proofData, settings.onChain, settings.vk, settings.lowMemoryMode);
      case 'risc0':
        final verifyResult = await _moproFlutter.verifyRisc0Proof(proofData.receipt);
        return verifyResult.isValid;
      case 'cairo':
        final verifyResult = await _moproFlutter.verifyCairoProof(proofData.proof);
        return verifyResult.isValid;
      case 'imp1':
        final verifyResult = await IMP1Channel.verifyProof(
          circuitName: CircuitRegistry.groth16Name(algorithm, inputName),
          proofData: proofData.proof,
          publicInputs: proofData.publicInputs,
        );
        return verifyResult.isValid;
      case 'provekit':
        final pkvPath = 'assets/provekit/${CircuitRegistry.noirName(algorithm, inputName)}.pkv';
        final verifyResult = await _moproFlutter.verifyProveKitProof(pkvPath, proofData.proof);
        return verifyResult.isValid;
      default:
        return false;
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
