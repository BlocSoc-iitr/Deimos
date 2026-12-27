import Flutter
import Foundation
import UIKit

struct ArgumentError: LocalizedError {
  let name: String
  var errorDescription: String? { "Missing \(name)" }
}

func groth16Map(_ r: Groth16ProofResult) -> [String: Any] {
  let p = r.proof
  return [
    "proof": [
      "a": ["x": p.a.x, "y": p.a.y, "z": p.a.z],
      "b": ["x": p.b.x, "y": p.b.y, "z": p.b.z],
      "c": ["x": p.c.x, "y": p.c.y, "z": p.c.z],
      "protocol": p.protocol, "curve": p.curve,
    ] as [String: Any],
    "inputs": r.inputs,
  ]
}

func groth16Result(_ map: [String: Any]) throws -> Groth16ProofResult {
  guard let p = map["proof"] as? [String: Any], let inputs = map["inputs"] as? [String],
    let a = p["a"] as? [String: String], let b = p["b"] as? [String: [String]], let c = p["c"] as? [String: String],
    let proto = p["protocol"] as? String, let curve = p["curve"] as? String
  else { throw ArgumentError(name: "proof") }
  return Groth16ProofResult(
    proof: Groth16Proof(
      a: G1(x: a["x"] ?? "0", y: a["y"] ?? "0", z: a["z"] ?? "1"),
      b: G2(x: b["x"] ?? [], y: b["y"] ?? [], z: b["z"] ?? []),
      c: G1(x: c["x"] ?? "0", y: c["y"] ?? "0", z: c["z"] ?? "1"), protocol: proto, curve: curve), inputs: inputs)
}

public class MoproFlutterPlugin: NSObject, FlutterPlugin {
  // One proof at a time and never on the main thread, like the Android plugin
  private let queue: OperationQueue = {
    let q = OperationQueue()
    q.maxConcurrentOperationCount = 1
    q.qualityOfService = .userInitiated
    return q
  }()

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "mopro_flutter", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(MoproFlutterPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "getIOSMemoryUsage" { return result(getMemoryUsage()) }
    if call.method == "getIOSCpuUsage" { return result(getCpuUsage()) }
    if call.method == "getBatteryTemperature" { return result(nil) }  // iOS doesn't tell apps
    let arguments = call.arguments as? [String: Any] ?? [:]
    queue.addOperation {
      let done = DispatchSemaphore(value: 0)
      let work = Thread {
        defer { done.signal() }
        let answer: Any?
        do { answer = try self.run(call.method, arguments) } catch {
          NSLog("Deimos: %@ failed: %@", call.method, String(describing: error))
          answer = FlutterError(code: "PROOF_ERROR", message: "\(call.method) failed: \(error)", details: nil)
        }
        DispatchQueue.main.async { result(answer) }
      }
      work.stackSize = 64 << 20  // the provers use deep stacks; background threads get 512 KB by default
      work.start()
      done.wait()
    }
  }

  private func run(_ method: String, _ args: [String: Any]) throws -> Any? {
    func arg<T>(_ name: String) throws -> T {
      guard let v = args[name] as? T else { throw ArgumentError(name: name) }
      return v
    }
    func bytes(_ name: String) throws -> Data { (try arg(name) as FlutterStandardTypedData).data }
    func lib() throws -> ProofLib { (try arg("proofLib") as Int) == 0 ? .arkworks : .rapidsnark }
    switch method {
    case "generateGroth16Proof":
      return groth16Map(try generateGroth16Proof(zkeyPath: arg("zkeyPath"), circuitInputs: arg("inputs"), proofLib: lib()))
    case "verifyGroth16Proof":
      return try verifyGroth16Proof(zkeyPath: arg("zkeyPath"), proofResult: groth16Result(arg("proof")), proofLib: lib())
    case "getBarretenbergVerificationKey":
      return FlutterStandardTypedData(bytes: try getBarretenbergVerificationKey(
        circuitPath: arg("circuitPath"), srsPath: args["srsPath"] as? String, onChain: arg("onChain"), lowMemoryMode: arg("lowMemoryMode")))
    case "generateBarretenbergProof":
      return FlutterStandardTypedData(bytes: try generateBarretenbergProof(
        circuitPath: arg("circuitPath"), srsPath: args["srsPath"] as? String, inputs: arg("inputs"), onChain: arg("onChain"),
        vk: bytes("vk"), lowMemoryMode: arg("lowMemoryMode")))
    case "verifyBarretenbergProof":
      return try verifyBarretenbergProof(
        circuitPath: arg("circuitPath"), proof: bytes("proof"), onChain: arg("onChain"), vk: bytes("vk"), lowMemoryMode: arg("lowMemoryMode"))
    case "generateRisc0Proof":
      return ["receipt": FlutterStandardTypedData(bytes: try risc0Prove(message: bytes("message")).receipt)]
    case "verifyRisc0Proof":
      let r = try risc0Verify(receiptBytes: bytes("receiptBytes"))
      return ["isValid": r.isValid, "output": FlutterStandardTypedData(bytes: r.output)]
    case "generateCairoProof":
      return ["proof": FlutterStandardTypedData(bytes: try cairoProve(
        programJson: arg("programJson"), inputsJson: arg("inputsJson"), entrypoint: arg("entrypoint")).proof)]
    case "verifyCairoProof":
      return ["is_valid": try cairoVerify(proof: bytes("proof")).isValid]
    case "generateProveKitProof":
      return ["proof": FlutterStandardTypedData(bytes: try provekitProve(proverPath: arg("proverPath"), inputToml: arg("inputToml")).proof)]
    case "verifyProveKitProof":
      return ["is_valid": try provekitVerify(verifierPath: arg("verifierPath"), proof: bytes("proof")).isValid]
    default:
      return FlutterMethodNotImplemented
    }
  }

  /// Total process CPU time (user + system) across all live threads, in ms.
  func getCpuUsage() -> [String: Int] {
      var threadsList: thread_act_array_t?
      var threadCount: mach_msg_type_number_t = 0
      guard task_threads(mach_task_self_, &threadsList, &threadCount) == KERN_SUCCESS,
            let threads = threadsList else {
          return ["cpuTimeMs": 0]
      }

      var totalMicros: Int64 = 0
      for i in 0..<Int(threadCount) {
          var info = thread_basic_info()
          var count = mach_msg_type_number_t(MemoryLayout<thread_basic_info_data_t>.size / MemoryLayout<natural_t>.size)
          let kerr: kern_return_t = withUnsafeMutablePointer(to: &info) {
              $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                  thread_info(threads[i], thread_flavor_t(THREAD_BASIC_INFO), $0, &count)
              }
          }
          if kerr == KERN_SUCCESS {
              totalMicros += Int64(info.user_time.seconds) * 1_000_000 + Int64(info.user_time.microseconds)
              totalMicros += Int64(info.system_time.seconds) * 1_000_000 + Int64(info.system_time.microseconds)
          }
      }

      // Release the thread port array allocated by task_threads.
      vm_deallocate(mach_task_self_,
                    vm_address_t(UInt(bitPattern: UnsafeRawPointer(threads))),
                    vm_size_t(Int(threadCount) * MemoryLayout<thread_t>.stride))

      return ["cpuTimeMs": Int(totalMicros / 1000)]
  }

  func getMemoryUsage() -> [String: Int64] {
      var taskInfo = mach_task_basic_info()
      var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
      let kerr: kern_return_t = withUnsafeMutablePointer(to: &taskInfo) {
          $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
              task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
          }
      }

      var usedMemory: Int64 = 0
      if kerr == KERN_SUCCESS {
          usedMemory = Int64(taskInfo.resident_size)
      }

      let totalMemory = Int64(ProcessInfo.processInfo.physicalMemory)
      
      return ["used": usedMemory, "total": totalMemory]
  }
}
