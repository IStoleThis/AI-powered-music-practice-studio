import Foundation
import OnnxRuntimeKit

/// Lightweight link-time/runtime smoke check for the experimental ONNX backend.
/// This does not change the production Core ML separation path.
enum ONNXRuntimeAvailability {
    static var linkedRuntimeVersion: String {
        OnnxRuntime.version
    }

    static var isRuntimeLinked: Bool {
        linkedRuntimeVersion != "unknown"
    }
}
