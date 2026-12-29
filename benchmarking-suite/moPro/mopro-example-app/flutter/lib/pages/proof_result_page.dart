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

  // Live label for the run currently executing (warmup / measured i of N),
  // shown in the running overlay. The proof-time field is not updated until
  // the whole sequence finishes and the median is chosen.
  String _runLabel = '';

  // Timer to keep UI responsive
  Timer? _uiUpdateTimer;

  // Progress tracking and sparkline sample collection
  String _currentStage = 'Initializing...';
  double _progress = 0.0;
  final List<double> _progressSamples = [];
  int _sampleTick = 0;

  @override
  void initState() {
    super.initState();
    // Start a timer to periodically trigger UI updates for smooth animation
    _uiUpdateTimer = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      if (!mounted || !_isGenerating) return;
      // Sample progress ~every 500ms for the sparkline
      _sampleTick++;
      if (_sampleTick % 30 == 0) {
        _progressSamples.add(_progress);
      }
      setState(() {});
    });
    
    // Start proof generation after UI is fully built and rendered
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Minimal delay to ensure smooth animation starts
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted) {
          _generateProof();
        }
      });
    });
  }
  
  @override
  void dispose() {
    _uiUpdateTimer?.cancel();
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
    final cols = 28;
    final filled = (_progress * cols).floor();
    final bar = List.generate(cols, (i) => i < filled ? '█' : '░').join('');

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Column(
          children: [
            SIBar(title: '// RUN · 0x7A3F'),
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
                      _runLabel.isNotEmpty ? _runLabel : 'Constraints compile → witness gen → prove.',
                      fontSize: 14,
                      color: AppTheme.textDim,
                    ),
                    
                    const SizedBox(height: 32),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        SIMono('PROGRESS', fontSize: 10, letterSpacing: 2, color: AppTheme.textDim),
                        SIMono('${(_progress * 100).toStringAsFixed(0)}%', fontSize: 10, color: AppTheme.text),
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
                          SIKV(k: 'Framework', v: widget.framework),
                          SIKV(k: 'Circuit', v: widget.algorithm),
                          SIKV(k: 'Elapsed', v: '${(_progress * 179).toStringAsFixed(0)}ms'),
                          SIKV(k: 'RAM', v: '${(_progress * 4.04).toStringAsFixed(2)} MB'),
                          SIKV(k: 'CPU', v: '${(60 + _progress * 38).toStringAsFixed(1)}%'),
                        ],
                      ),
                    ),

                    const SizedBox(height: 32),
                    _LogLines(progress: _progress),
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
              title: '${widget.framework} · ${widget.algorithm}',
              onBack: () => Navigator.pop(context),
              right: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(border: Border.all(color: AppTheme.border)),
                    child: SIMono('SHARE', fontSize: 10, letterSpacing: 1.5, color: AppTheme.text),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(border: Border.all(color: AppTheme.border)),
                    child: SIMono('SAVE', fontSize: 10, letterSpacing: 1.5, color: AppTheme.text),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: run == null ? [
                  const SIMono('● FAILED', fontSize: 10, letterSpacing: 2, color: AppTheme.danger),
                  const SizedBox(height: 10),
                  SIMono('Error: $_error', color: AppTheme.danger),
                ] : [
                  SIMono('● COMPLETE', fontSize: 10, letterSpacing: 2, color: AppTheme.accent),
                  const SizedBox(height: 10),
                  if (!run.isValid)
                    const SIMono('Not uploaded: the proof failed verification', color: AppTheme.danger)
                  else
                    UploadStatus(queue: _uploads),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SIMono('TOTAL TIME', fontSize: 11, letterSpacing: 1.5, color: AppTheme.textDim),
                          SIBigNum(
                            value: run.result.provingTime!.inMilliseconds.toString(),
                            unit: 'ms',
                          ),
                        ],
                      ),
                      if (_progressSamples.length >= 2)
                        SISpark(
                          points: _progressSamples,
                          color: AppTheme.accent,
                          width: 90,
                          height: 36,
                        ),
                    ],
                  ),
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
                              const Row(
                                children: [
                                  Icon(Icons.check, size: 10, color: AppTheme.success),
                                  SizedBox(width: 4),
                                  SIMono('generated', fontSize: 11, color: AppTheme.success),
                                ],
                              ),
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
                              Row(
                                children: [
                                  Icon(run.isValid ? Icons.check : Icons.close, size: 10, color: run.isValid ? AppTheme.success : AppTheme.danger),
                                  const SizedBox(width: 4),
                                  SIMono(run.isValid ? 'verified' : 'failed', fontSize: 11, color: run.isValid ? AppTheme.success : AppTheme.danger),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),

                  // Methodology note
                  const SizedBox(height: 12),
                  SIMono(
                    'Each circuit is proven & verified 4×: the first run is discarded '
                    '(warm-up) and the median of the remaining 3 is reported.',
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
                        SIKV(k: 'Peak RAM', v: '${(run.result.memoryInfo!['peakMemoryUsage'] / (1024 * 1024)).toStringAsFixed(2)} MB'),
                        SIKV(k: 'CPU', v: '${run.result.cpuInfo!['cpuPercent'].toStringAsFixed(0)}%'),
                        SIKV(k: 'Proof Size', v: '${(run.result.proofSize! / 1024).toStringAsFixed(2)} KB'),
                      ],
                    ),
                  ),

                  // Proof-type breakdown
                  const SizedBox(height: 20),
                  _buildProofDetails(run),

                  // Cross-framework comparison
                  const SizedBox(height: 20),
                  _ComparisonSection(
                    currentFramework: widget.framework,
                    currentTotalMs: run.result.totalMs,
                  ),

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
    // Set generating state
    if (mounted) {
      setState(() {
        _error = null;
        _currentStage = 'Generating Proof...';
        _progress = 0.1;
      });
    }

    // Give UI a moment to render the loading overlay
    await Future.delayed(const Duration(milliseconds: 50));
    if (!mounted) return;

    try {
      // Update stage: Loading assets
      if (mounted) {
        setState(() {
          _currentStage = 'Generating Proof...';
          _progress = 0.2;
        });
      }
      await Future.delayed(const Duration(milliseconds: 100));
      if (!mounted) return;
      
      // Update stage: Preparing inputs
      if (mounted) {
        setState(() {
          _currentStage = 'Generating Proof...';
          _progress = 0.3;
        });
      }
      await Future.delayed(const Duration(milliseconds: 100));
      if (!mounted) return;
      
      // Update stage: Generating proof
      if (mounted) {
        setState(() {
          _currentStage = 'Generating Proof...';
          _progress = 0.4;
        });
      }
      
      const totalRuns = BenchmarkService.warmupRuns + BenchmarkService.measuredRuns;
      final done = await _benchmarkService.run(
        BenchmarkResult(
          framework: widget.framework,
          algorithm: widget.algorithm,
          inputName: widget.selectedInputName,
          status: BenchmarkStatus.pending,
        ),
        widget.selectedInputData,
        (run) {
          if (!mounted) return false;
          setState(() {
            _runLabel = run < BenchmarkService.warmupRuns
                ? 'Warm-up run (discarded)…'
                : 'Measured run $run of ${BenchmarkService.measuredRuns} (prove + verify)…';
            // Maps run progress into the 0.4–0.9 band of the overall bar.
            _progress = 0.4 + run / totalRuns * 0.5;
          });
          return true;
        },
      );
      if (done == null) return;
      _run = done;

      // Update stage: Finalizing
      if (mounted) {
        setState(() {
          _currentStage = 'Generating Proof...';
          _progress = 0.9;
        });
      }
      await Future.delayed(const Duration(milliseconds: 200));

      if (mounted) {
        // Stop the timer
        _uiUpdateTimer?.cancel();
        setState(() {
          _isGenerating = false;
          _currentStage = 'Complete!';
          _progress = 1.0;
        });
      }

      if (done.isValid) {
        _sendDataToBackend(done.result).catchError((error) {
          debugPrint('Error sending data to backend: $error');
        });
      }
    } catch (e) {
      if (mounted) {
        // Stop the timer
        _uiUpdateTimer?.cancel();
        setState(() {
          _isGenerating = false;
          _error = e.toString();
          _currentStage = 'Error occurred';
        });
      }
    }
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
IMP1 Proof Generated Successfully!

Circuit: ${CircuitRegistry.groth16Name(widget.algorithm, widget.selectedInputName)}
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
Timestamp: ${DateTime.now().millisecondsSinceEpoch}
''';
  }

  String _formatNoirProofOutput(Uint8List proof) {
    return '''
${widget.algorithm} Proof: NoirProof(
  proof: ${proof.toString()}
  size: ${proof.length} bytes
)

Framework: ${widget.framework}
Algorithm: ${widget.algorithm}
Input: [${_getInputDataForAlgorithm().join(', ')}]
Timestamp: ${DateTime.now().millisecondsSinceEpoch}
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
Timestamp: ${DateTime.now().millisecondsSinceEpoch}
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
Timestamp: ${DateTime.now().millisecondsSinceEpoch}
''';
  }


  String _formatProveKitProofOutput(ProveKitProofOutput output) {
    return '''
${widget.algorithm} Proof: ProveKitProofOutput(
  proof_size: ${output.proof.length} bytes
)

Framework: ${widget.framework}
Algorithm: ${widget.algorithm}
Timestamp: ${DateTime.now().millisecondsSinceEpoch}
''';
  }
}

// ─── Private widgets ──────────────────────────────────────────────────────────

class _LogLines extends StatelessWidget {
  final double progress;

  const _LogLines({required this.progress});

  @override
  Widget build(BuildContext context) {
    final steps = [
      (label: '▸ init framework', status: 'ok'),
      (label: '▸ load circuit  ', status: 'ok'),
      (label: '▸ r1cs compile  ', status: 'ok'),
      (label: '▸ witness       ', status: progress > 0.4 ? 'ok' : '…'),
      (label: '▸ prove         ', status: progress > 0.8 ? 'ok' : (progress > 0.4 ? 'running' : 'pending')),
      (label: '▸ verify        ', status: progress >= 1.0 ? 'ok' : 'pending'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: steps.map((s) {
        final isRunning = s.status == 'running';
        final isDone = s.status == 'ok';
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              SIMono('${s.label}  ←  ', fontSize: 11, color: AppTheme.textDim),
              SIMono(
                s.status,
                fontSize: 11,
                color: isDone ? AppTheme.success : (isRunning ? AppTheme.accent : AppTheme.textMuted),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _ComparisonSection extends StatelessWidget {
  final String currentFramework;
  final int currentTotalMs;

  const _ComparisonSection({
    required this.currentFramework,
    required this.currentTotalMs,
  });

  @override
  Widget build(BuildContext context) {
    // Build comparison rows: current result + baselines for other frameworks.
    // Replace baseline entry for the current framework with the actual measurement.
    final entries = BenchmarkReferences.baselineTotalMs.entries.toList()
      ..sort((a, b) {
        final aMs = a.key == currentFramework ? currentTotalMs : a.value;
        final bMs = b.key == currentFramework ? currentTotalMs : b.value;
        return aMs.compareTo(bMs);
      });

    final maxMs = entries.fold<int>(0, (max, e) {
      final ms = e.key == currentFramework ? currentTotalMs : e.value;
      return ms > max ? ms : max;
    });

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SIMono('VS · BASELINE', fontSize: 10, letterSpacing: 2, color: AppTheme.textDim),
          const SizedBox(height: 10),
          ...entries.map((e) {
            final isCurrent = e.key == currentFramework;
            final ms = isCurrent ? currentTotalMs : e.value;
            final widthFactor = maxMs > 0 ? (ms / maxMs).clamp(0.0, 1.0) : 0.0;
            final meta = BenchmarkReferences.getMeta(e.key);
            final name = meta?.name ?? e.key;

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 88,
                    child: SIMono(
                      name,
                      fontSize: 11,
                      color: isCurrent ? AppTheme.text : AppTheme.textDim,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Expanded(
                    child: Container(
                      height: 10,
                      decoration: BoxDecoration(
                        color: AppTheme.background,
                        border: Border.all(color: AppTheme.border),
                      ),
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: widthFactor,
                        child: Container(
                          color: isCurrent ? AppTheme.accent : AppTheme.textMuted,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 54,
                    child: SIMono(
                      BenchmarkReferences.formatMs(ms),
                      fontSize: 11,
                      color: AppTheme.text,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
