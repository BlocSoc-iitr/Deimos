package com.example.mopro_flutter

import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

import uniffi.mopro.*

import io.flutter.plugin.common.StandardMethodCodec
import android.os.Handler
import android.os.Looper
import java.util.concurrent.Executors

class FlutterG1(x: String, y: String, z: String) {
    val x = x
    val y = y
    val z = z
}

class FlutterG2(x: List<String>, y: List<String>, z: List<String>) {
    val x = x
    val y = y
    val z = z
}

class FlutterGroth16Proof(a: FlutterG1, b: FlutterG2, c: FlutterG1, protocol: String, curve: String) {
    val a = a
    val b = b
    val c = c
    val protocol = protocol
    val curve = curve
}

class FlutterGroth16ProofResult(proof: FlutterGroth16Proof, inputs: List<String>) {
    val proof = proof
    val inputs = inputs
}

fun convertGroth16Proof(res: Groth16ProofResult): Map<String, Any> {
    val g1a = FlutterG1(res.proof.a.x, res.proof.a.y, res.proof.a.z)
            val g2b = FlutterG2(res.proof.b.x, res.proof.b.y, res.proof.b.z)
            val g1c = FlutterG1(res.proof.c.x, res.proof.c.y, res.proof.c.z)
            val circomProof = FlutterGroth16Proof(g1a, g2b, g1c, res.proof.protocol, res.proof.curve)
            val circomProofResult = FlutterGroth16ProofResult(circomProof, res.inputs)
            // Convert to Map before sending
    val resultMap = mapOf(
        "proof" to mapOf(
            "a" to mapOf(
                "x" to circomProofResult.proof.a.x,
                "y" to circomProofResult.proof.a.y,
                "z" to circomProofResult.proof.a.z
            ),
            "b" to mapOf(
                "x" to circomProofResult.proof.b.x,
                "y" to circomProofResult.proof.b.y,
                "z" to circomProofResult.proof.b.z
            ),
            "c" to mapOf(
                "x" to circomProofResult.proof.c.x,
                "y" to circomProofResult.proof.c.y,
                "z" to circomProofResult.proof.c.z
            ),
            "protocol" to circomProofResult.proof.protocol,
            "curve" to circomProofResult.proof.curve
        ),
        "inputs" to circomProofResult.inputs
    )
    return resultMap
}
fun convertGroth16ProofResult(proofResult: Map<String, Any>): Groth16ProofResult {
    val proofMap = proofResult["proof"] as Map<String, Any>
    val aMap = proofMap["a"] as Map<String, Any>
    val g1a = G1(
        aMap["x"] as String,
        aMap["y"] as String,
        aMap["z"] as String
    )
    val bMap = proofMap["b"] as Map<String, Any>
    val g2b = G2(
        bMap["x"] as List<String>,
        bMap["y"] as List<String>,
        bMap["z"] as List<String>
    )
    val cMap = proofMap["c"] as Map<String, Any>
    val g1c = G1(
        cMap["x"] as String,
        cMap["y"] as String,
        cMap["z"] as String
    )
    val groth16Proof = Groth16Proof(
        g1a,
        g2b,
        g1c,
        proofMap["protocol"] as String,
        proofMap["curve"] as String
    )
    val groth16ProofResult = Groth16ProofResult(groth16Proof, proofResult["inputs"] as List<String>)
    return groth16ProofResult
  }

private class MissingArgument(name: String) : Exception("Missing $name")

private fun <T> MethodCall.arg(name: String): T = argument<T>(name) ?: throw MissingArgument(name)

private fun MethodCall.proofLib(): ProofLib =
    if (arg<Int>("proofLib") == 0) ProofLib.ARKWORKS else ProofLib.RAPIDSNARK

/** MoproFlutterPlugin */
class MoproFlutterPlugin : FlutterPlugin, MethodCallHandler {
    /// The MethodChannel that will the communication between Flutter and native Android
    ///
    /// This local reference serves to register the plugin with the Flutter Engine and unregister it
    /// when the Flutter Engine is detached from the Activity
    private lateinit var channel: MethodChannel

    // Proof generation/verification is heavy native work; run it off the Android
    // main/UI thread so long proofs don't block the UI and trigger an ANR.
    // Single-threaded: proofs are invoked sequentially and shouldn't run concurrently.
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var appContext: android.content.Context? = null

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        appContext = flutterPluginBinding.applicationContext
        channel = MethodChannel(
            flutterPluginBinding.binaryMessenger,
            "mopro_flutter",
            StandardMethodCodec.INSTANCE
        )
        channel.setMethodCallHandler(this)
    }

    /// Current battery temperature in °C (proxy for device thermal state), or
    /// null if unavailable. Uses the sticky ACTION_BATTERY_CHANGED intent — no
    /// permission required.
    private fun batteryTemperatureC(): Double? {
        val ctx = appContext ?: return null
        val intent = ctx.registerReceiver(
            null,
            android.content.IntentFilter(android.content.Intent.ACTION_BATTERY_CHANGED)
        ) ?: return null
        val tenths = intent.getIntExtra(android.os.BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)
        return if (tenths == Int.MIN_VALUE) null else tenths / 10.0
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        // Hand off to a background thread; results are marshalled back to the
        // main thread (Flutter requires Result callbacks on the platform thread).
        val mainThreadResult = MainThreadResult(result, mainHandler)
        executor.execute {
            try {
                handleMethodCall(call, mainThreadResult)
            } catch (e: MissingArgument) {
                mainThreadResult.error("ARGUMENT_ERROR", e.message, null)
            }
        }
    }

    private fun handleMethodCall(call: MethodCall, result: Result) {
        if (call.method == "generateGroth16Proof") {
            val zkeyPath = call.arg<String>("zkeyPath")

            val inputs = call.arg<String>("inputs")
            
            val proofLib = call.proofLib()

            try {
                val res = generateGroth16Proof(zkeyPath, inputs, proofLib)
                val resultMap = convertGroth16Proof(res)
                result.success(resultMap)
            } catch (e: Exception) {
                result.error("PROOF_GENERATION_ERROR", "Failed to generate Groth16 proof", e.message)
            }
        } else if (call.method == "verifyGroth16Proof") {
            val zkeyPath = call.arg<String>("zkeyPath")

            val proof = call.arg<Map<String, Any>>("proof")

            val proofLib = call.proofLib()

            try {
                val circomProofResult = convertGroth16ProofResult(proof)
                val res = verifyGroth16Proof(zkeyPath, circomProofResult, proofLib)
                result.success(res)
            } catch (e: Exception) {
                result.error("PROOF_VERIFICATION_ERROR", "Failed to verify Groth16 proof", e.message)
            }

        } else if (call.method== "generateBarretenbergProof") {
            val circuitPath = call.arg<String>("circuitPath")

            val srsPath = call.argument<String>("srsPath") 

            val inputs = call.arg<List<String>>("inputs")

            val onChain = call.arg<Boolean>("onChain")

            val vk = call.arg<ByteArray>("vk")

            val lowMemoryMode = call.arg<Boolean>("lowMemoryMode")

            val res = generateBarretenbergProof(circuitPath, srsPath, inputs, onChain, vk, lowMemoryMode)
            result.success(res)
        } else if (call.method== "verifyBarretenbergProof") {
            val circuitPath = call.arg<String>("circuitPath")

            val proof = call.arg<ByteArray>("proof")

            val onChain = call.arg<Boolean>("onChain")

            val vk = call.arg<ByteArray>("vk")

            val lowMemoryMode = call.arg<Boolean>("lowMemoryMode")

            val res = verifyBarretenbergProof(circuitPath, proof, onChain, vk, lowMemoryMode)
            result.success(res)

        } else if (call.method== "getBarretenbergVerificationKey") {
            val circuitPath = call.arg<String>("circuitPath")

            val srsPath = call.argument<String>("srsPath")

            val onChain = call.arg<Boolean>("onChain")

            val lowMemoryMode = call.arg<Boolean>("lowMemoryMode")

            val res = getBarretenbergVerificationKey(circuitPath, srsPath, onChain, lowMemoryMode)
            result.success(res)

        } else if (call.method== "generateRisc0Proof") {
            val input = call.arg<Int>("input")

            try {
                val res = risc0Prove(input.toUInt())
                val resultMap = mapOf(
                    "receipt" to res.receipt
                )
                result.success(resultMap)
            } catch (e: Exception) {
                result.error("PROOF_GENERATION_ERROR", "Failed to generate RISC0 proof", e.message)
            }

        } else if (call.method== "verifyRisc0Proof") {
            val receiptBytes = call.arg<ByteArray>("receiptBytes")

            try {
                val res = risc0Verify(receiptBytes)
                val resultMap = mapOf(
                    "isValid" to res.isValid,
                    "outputValue" to res.outputValue.toInt()
                )
                result.success(resultMap)
            } catch (e: Exception) {
                result.error("PROOF_VERIFICATION_ERROR", "Failed to verify RISC0 proof", e.message)
            }
            
            
        } else if (call.method == "generateCairoProof") {
            val programJson = call.arg<String>("programJson")
            val inputsJson = call.arg<String>("inputsJson")
            val entrypoint = call.arg<String>("entrypoint")

            try {
                val res = cairoProve(programJson, inputsJson, entrypoint)
                val resultMap = mapOf(
                    "proof" to res.proof
                )
                result.success(resultMap)
            } catch (e: Exception) {
                result.error("CAIRO_PROOF_ERROR", "Failed to generate Cairo proof: ${e.message}", null)
            }

        } else if (call.method == "verifyCairoProof") {
            val proof = call.arg<ByteArray>("proof")

            try {
                val res = cairoVerify(proof)
                val resultMap = mapOf(
                    "is_valid" to res.isValid
                )
                result.success(resultMap)
            } catch (e: Exception) {
                result.error("CAIRO_VERIFY_ERROR", "Failed to verify Cairo proof: ${e.message}", null)
            }

        } else if (call.method == "generateProveKitProof") {
            val proverPath = call.arg<String>("proverPath")
            val inputToml = call.arg<String>("inputToml")

            try {
                val res = provekitProve(proverPath, inputToml)
                val resultMap = mapOf(
                    "proof" to res.proof
                )
                result.success(resultMap)
            } catch (e: Exception) {
                result.error("PROVEKIT_PROOF_ERROR", "Failed to generate ProveKit proof: ${e.message}", null)
            }

        } else if (call.method == "verifyProveKitProof") {
            val verifierPath = call.arg<String>("verifierPath")
            val proof = call.arg<ByteArray>("proof")

            try {
                val res = provekitVerify(verifierPath, proof)
                val resultMap = mapOf(
                    "is_valid" to res.isValid
                )
                result.success(resultMap)
            } catch (e: Exception) {
                result.error("PROVEKIT_VERIFY_ERROR", "Failed to verify ProveKit proof: ${e.message}", null)
            }

        } else if (call.method == "getBatteryTemperature") {
            result.success(batteryTemperatureC())
        } else {
            result.notImplemented()
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        executor.shutdown()
    }
}

/// Wraps a MethodChannel.Result so its callbacks always run on the main thread,
/// allowing the actual work to happen on a background thread.
private class MainThreadResult(
    private val result: Result,
    private val handler: Handler,
) : Result {
    override fun success(value: Any?) {
        handler.post { result.success(value) }
    }

    override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
        handler.post { result.error(errorCode, errorMessage, errorDetails) }
    }

    override fun notImplemented() {
        handler.post { result.notImplemented() }
    }
}
