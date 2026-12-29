import 'package:flutter/material.dart';
import 'dart:typed_data';
import 'dart:async';
import 'package:mopro_flutter/mopro_types.dart';

import 'package:Deimos/channels/imp1_channel.dart';
import 'package:Deimos/models/benchmark_item.dart';
import 'package:Deimos/services/api_service.dart';
import 'package:Deimos/services/benchmark_service.dart';
import 'package:Deimos/services/device_stats_service.dart';
import 'package:Deimos/services/upload_queue.dart';
import 'package:Deimos/utils/circuit_registry.dart';
import 'package:Deimos/utils/benchmark_references.dart';
import 'package:Deimos/theme/app_theme.dart';
import 'package:Deimos/pages/proof_data_page.dart';
import 'package:Deimos/widgets/instrument_widgets.dart';
import 'package:Deimos/widgets/upload_status.dart';

class ProofResultPage extends StatefulWidget {
  final String framework;
  final String algorithm;
  final String selectedInputName;
  final InputData selectedInputData;

  const ProofResultPage({
    super.key,
    required this.framework,
    required this.algorithm,
    required this.selectedInputName,
    required this.selectedInputData,
  });

  @override
  State<ProofResultPage> createState() => _ProofResultPageState();
}

class _ProofResultPageState extends State<ProofResultPage> {
  bool _isGenerating = true;
  String? _error;
  final BenchmarkService _benchmarkService = BenchmarkService();
  final UploadQueue _uploads = UploadQueue(ApiService.sendBenchmarks);
  BenchmarkRun? _run;

  Timer? _refresh;
  final Stopwatch _elapsed = Stopwatch();
  int _currentRun = 0;
  DateTime? _finishedAt;

  @override
  void initState() {
    super.initState();
    _refresh = Timer.periodic(const Duration(milliseconds: 100), (_) => setState(() {}));

    // A proof takes all cores, and the page would stutter while it slides in.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(ModalRoute.of(context)!.transitionDuration, () {
        if (mounted) _generateProof();
      });
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isGenerating) {
      return _buildRunningState();
    }
    return _buildResultsState();
  }

  Widget _buildRunningState() {
    final progress = _currentRun / BenchmarkService.totalRuns;
    const cols = 28;
    final filled = (progress * cols).floor();
    final bar = List.generate(cols, (i) => i < filled ? '█' : '░').join('');

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Column(
          children: [
            SIBar(title: _title),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SIMono('STATUS', fontSize: 10, letterSpacing: 2, color: AppTheme.textDim),
                    const SizedBox(height: 6),
                    SIMono(
                      'GENERATING PROOF',
                      fontSize: 26,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -1,
                      color: AppTheme.accent,
                    ),
                    const SizedBox(height: 4),
                    SIMono(
                      _currentRun < BenchmarkService.warmupRuns
                          ? 'Warm-up run (discarded)…'
                          : 'Measured run $_currentRun of ${BenchmarkService.measuredRuns} (prove + verify)…',
                      fontSize: 14,
                      color: AppTheme.textDim,
                    ),
                    
                    const SizedBox(height: 32),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        SIMono('PROGRESS', fontSize: 10, letterSpacing: 2, color: AppTheme.textDim),
                        SIMono('${(progress * 100).toStringAsFixed(0)}%', fontSize: 10, color: AppTheme.text),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SIMono(bar, fontSize: 16, letterSpacing: 1, color: AppTheme.accent),

                    const SizedBox(height: 32),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Column(
                        children: [
                          SIKV(k: 'Framework', v: _frameworkName),
                          SIKV(k: 'Circuit', v: widget.algorithm),
                          SIKV(k: 'Elapsed', v: BenchmarkReferences.formatMs(_elapsed.elapsedMilliseconds)),
                          SIKV(k: 'RAM', v: _megabytes(_benchmarkService.monitor.usedBytes)),
                          SIKV(k: 'CPU', v: _percent(_benchmarkService.monitor.cpuPercent)),
                        ],
                      ),
                    ),

                    const SizedBox(height: 32),
                    _LogLines(currentRun: _currentRun),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultsState() {
    final run = _run;
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Column(
          children: [
            SIBar(
              title: _title,
              onBack: () => Navigator.pop(context),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: run == null ? [
                  _failed,
                  const SizedBox(height: 10),
                  SIMono('Error: $_error', color: AppTheme.danger),
                ] : [
                  if (run.isValid)
                    const SIMono('● COMPLETE', fontSize: 10, letterSpacing: 2, color: AppTheme.accent)
                  else
                    _failed,
                  const SizedBox(height: 10),
                  if (!run.isValid)
                    const SIMono('Not uploaded: the proof failed verification', color: AppTheme.danger)
                  else
                    UploadStatus(queue: _uploads),
                  const SizedBox(height: 10),
                  const SIMono('TOTAL TIME', fontSize: 11, letterSpacing: 1.5, color: AppTheme.textDim),
                  SIBigNum(value: '${run.result.totalMs}', unit: 'ms'),
                  const SizedBox(height: 20),
                  
                  // Dual readout
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppTheme.surface,
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SIMono('PROOF GEN', fontSize: 10, letterSpacing: 1.5, color: AppTheme.textDim),
                              const SizedBox(height: 4),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  SIMono(
                                    run.result.provingTime!.inMilliseconds.toString(),
                                    fontSize: 28,
                                    fontWeight: FontWeight.w500,
                                    color: AppTheme.accent,
                                  ),
                                  const SizedBox(width: 4),
                                  SIMono('ms', fontSize: 14, color: AppTheme.textDim),
                                ],
                              ),
                              const SizedBox(height: 4),
                              _outcome(run.isValid, 'generated', 'invalid'),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppTheme.surface,
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SIMono('VERIFY', fontSize: 10, letterSpacing: 1.5, color: AppTheme.textDim),
                              const SizedBox(height: 4),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  SIMono(
                                    run.result.verificationTime!.inMilliseconds.toString(),
                                    fontSize: 28,
                                    fontWeight: FontWeight.w500,
                                    color: AppTheme.secondary,
                                  ),
                                  const SizedBox(width: 4),
                                  SIMono('ms', fontSize: 14, color: AppTheme.textDim),
                                ],
                              ),
                              const SizedBox(height: 4),
                              _outcome(run.isValid, 'verified', 'failed'),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),

                  // Methodology note
                  const SizedBox(height: 12),
                  SIMono(
                    'Each circuit is proven & verified ${BenchmarkService.totalRuns}×: the first run is discarded '
                    '(warm-up) and the median of the remaining ${BenchmarkService.measuredRuns} is reported.',
                    fontSize: 10,
                    letterSpacing: 0.3,
                    color: AppTheme.textDim,
                  ),

                  // Metrics
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SIMono('METRICS', fontSize: 10, letterSpacing: 2, color: AppTheme.textDim),
                        const SizedBox(height: 6),
                        SIKV(k: 'Peak RAM', v: _megabytes(run.result.memoryInfo!['peakMemoryUsage'])),
                        SIKV(k: 'CPU', v: _percent(run.result.cpuInfo!['cpuPercent'])),
                        SIKV(k: 'Proof Size', v: '${(run.result.proofSize! / 1024).toStringAsFixed(2)} KB'),
                      ],
                    ),
                  ),

                  // Proof-type breakdown
                  const SizedBox(height: 20),
                  _buildProofDetails(run),

                  // View proof calldata
                  const SizedBox(height: 20),
                  GestureDetector(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ProofDataPage(
                          proofData: _formatProof(run.proof),
                          algorithm: widget.algorithm,
                          framework: widget.framework,
                        ),
                      ),
                    ),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      color: AppTheme.text,
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          SIMono('▸ View Proof Data', fontSize: 12, letterSpacing: 2, color: AppTheme.background),
                          SIMono('→', fontSize: 12, color: AppTheme.background),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String get _frameworkName => BenchmarkReferences.getMeta(widget.framework)!.name;

  String get _title => '$_frameworkName · ${widget.algorithm}';

  static const _failed = SIMono('● FAILED', fontSize: 10, letterSpacing: 2, color: AppTheme.danger);

  static String _megabytes(int? bytes) => bytes == null ? '—' : '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';

  static String _percent(double? share) => share == null ? '—' : '${share.toStringAsFixed(0)}%';

  Widget _outcome(bool isValid, String good, String bad) {
    final color = isValid ? AppTheme.success : AppTheme.danger;
    return Row(
      children: [
        Icon(isValid ? Icons.check : Icons.close, size: 10, color: color),
        const SizedBox(width: 4),
        SIMono(isValid ? good : bad, fontSize: 11, color: color),
      ],
    );
  }

  Widget _buildProofDetails(BenchmarkRun run) => switch (run) {
        BenchmarkRun(proof: Groth16ProofResult(:final proof, :final inputs)) => _buildGenericDetails('Groth16 Proof', [
            'Protocol: ${proof.protocol}',
            'Curve: ${proof.curve}',
            'Public Signals: $inputs',
          ]),
        BenchmarkRun(publicOutput: final output?) => _buildGenericDetails('RISC0 Proof', [
            'Public output: ${output.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join()}',
          ]),
        _ => const SizedBox.shrink(),
      };

  Widget _buildGenericDetails(String title, List<String> details) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SIMono(title.toUpperCase(), fontSize: 10, letterSpacing: 2, color: AppTheme.textDim),
          const SizedBox(height: 6),
          ...details.map((d) => Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: SIMono(d, fontSize: 11, color: AppTheme.text),
          )),
        ],
      ),
    );
  }
  
  void _generateProof() async {
    _elapsed.start();
    try {
      final done = await _benchmarkService.run(
        BenchmarkResult(
          framework: widget.framework,
          algorithm: widget.algorithm,
          inputName: widget.selectedInputName,
          status: BenchmarkStatus.pending,
        ),
        widget.selectedInputData,
        (run) {
          if (mounted) setState(() => _currentRun = run);
          return mounted;
        },
      );
      if (done == null) return;
      _finish(() {
        _run = done;
        _finishedAt = DateTime.now();
      });
      if (done.isValid) {
        _sendDataToBackend(done.result).catchError((error) {
          debugPrint('Error sending data to backend: $error');
        });
      }
    } catch (e) {
      _finish(() => _error = e.toString());
    }
  }

  void _finish(VoidCallback update) {
    if (!mounted) return;
    _refresh?.cancel();
    setState(() {
      update();
      _isGenerating = false;
    });
  }

  String _formatProof(Object proof) => switch (proof) {
        Groth16ProofResult() => _formatCircomProofOutput(proof),
        Uint8List() => _formatNoirProofOutput(proof),
        Risc0ProofOutput() => _formatRisc0ProofOutput(proof),
        CairoProofOutput() => _formatCairoProofOutput(proof),
        ProveKitProofOutput() => _formatProveKitProofOutput(proof),
        IMP1ProofResult() => _formatIMP1ProofOutput(proof),
        _ => '$proof',
      };

  String _formatIMP1ProofOutput(IMP1ProofResult proofResult) {
    return '''
IMP1 Proof

Circuit: ${CircuitRegistry.groth16Name(widget.algorithm, widget.selectedInputName)}
Curve: bn128
Proving Time: ${proofResult.provingTimeMs}ms

Proof Data:
${proofResult.proof.substring(0, proofResult.proof.length > 200 ? 200 : proofResult.proof.length)}...

Public Inputs:
${proofResult.publicInputs}
''';
  }

  String _formatCircomProofOutput(Groth16ProofResult proofResult) {
    final proof = proofResult.proof;
    final inputs = proofResult.inputs;
    
    return '''
${widget.algorithm} Proof: ProofCalldata(
  a: G1Point(
    x: ${proof.a.x},
    y: ${proof.a.y},
    z: ${proof.a.z},
  ),
  b: G2Point(
    x: [${proof.b.x.join(', ')}],
    y: [${proof.b.y.join(', ')}],
    z: [${proof.b.z.join(', ')}],
  ),
  c: G1Point(
    x: ${proof.c.x},
    y: ${proof.c.y},
    z: ${proof.c.z},
  ),
  protocol: ${proof.protocol},
  curve: ${proof.curve}
)

Public Signals: ${inputs.toString()}

Framework: ${widget.framework}
Algorithm: ${widget.algorithm}
Input: [${_getInputDataForAlgorithm().join(', ')}]
Timestamp: ${_finishedAt!.millisecondsSinceEpoch}
''';
  }

  String _formatNoirProofOutput(Uint8List proof) {
    return '''
${widget.algorithm} Proof: NoirProof(
  proof: ${proof.toString()}
  size: ${proof.length} bytes
  curve: bn128
)

Framework: ${widget.framework}
Algorithm: ${widget.algorithm}
Input: [${_getInputDataForAlgorithm().join(', ')}]
Timestamp: ${_finishedAt!.millisecondsSinceEpoch}
''';
  }

  String _formatRisc0ProofOutput(Risc0ProofOutput proofResult) {
    return '''
${widget.algorithm} Proof: Risc0ProofOutput(
  receipt: ${proofResult.receipt.toString()}
)

Framework: ${widget.framework}
Algorithm: ${widget.algorithm}
Input: [${_getInputDataForAlgorithm().join(', ')}]
Timestamp: ${_finishedAt!.millisecondsSinceEpoch}
''';
  }





  List<String> _getInputDataForAlgorithm() {
    // Return the raw values from the selected input file.
    // We trust that the input selection logic provided the correct file for the chosen circuit.
    return widget.selectedInputData.values;
  }

  // Collect device information and send to backend
  Future<void> _sendDataToBackend(BenchmarkResult result) async {
    try {
      final deviceInfo = await DeviceStatsService.collectDeviceInfo();
      _uploads.add(result.toUpload(widget.selectedInputData, deviceInfo));
      await _uploads.flush();
    } catch (e) {
      debugPrint('Error in sending data: $e');
    }
  }

  String _formatCairoProofOutput(CairoProofOutput proofResult) {
    return '''
${widget.algorithm} Proof: CairoProofOutput(
  proof_size: ${proofResult.proof.length} bytes
)

Framework: ${widget.framework}
Algorithm: ${widget.algorithm}
Input: ${widget.selectedInputName}
Timestamp: ${_finishedAt!.millisecondsSinceEpoch}
''';
  }


  String _formatProveKitProofOutput(ProveKitProofOutput output) {
    return '''
${widget.algorithm} Proof: ProveKitProofOutput(
  proof_size: ${output.proof.length} bytes
)

Framework: ${widget.framework}
Algorithm: ${widget.algorithm}
Timestamp: ${_finishedAt!.millisecondsSinceEpoch}
''';
  }
}

// ─── Private widgets ──────────────────────────────────────────────────────────

class _LogLines extends StatelessWidget {
  final int currentRun;

  const _LogLines({required this.currentRun});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var run = 0; run < BenchmarkService.totalRuns; run++)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                SIMono('▸ ${run < BenchmarkService.warmupRuns ? 'warm-up' : 'run $run  '}  ←  ', fontSize: 11, color: AppTheme.textDim),
                if (run < currentRun)
                  const SIMono('done', fontSize: 11)
                else if (run == currentRun)
                  const SIMono('running', fontSize: 11, color: AppTheme.accent)
                else
                  const SIMono('pending', fontSize: 11, color: AppTheme.textMuted),
              ],
            ),
          ),
      ],
    );
  }
}
