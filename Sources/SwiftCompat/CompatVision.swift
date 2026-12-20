import Foundation
import Vision
import CoreVideo

// ============================================================================
// Vision iOS 17+ 前景主体抠图类兼容实现（iOS 15.0+ 安全可加载、调用返回规范错误）
// ============================================================================
@objc(VNInstanceMaskObservation)
public class CompatVNInstanceMaskObservation: VNObservation {
    @objc public var allInstances: IndexSet {
        IndexSet()
    }

    @objc(generateScaledMaskForImageForInstances:fromRequestHandler:error:)
    public func generateScaledMaskForImage(
        forInstances instances: IndexSet,
        from handler: VNImageRequestHandler
    ) throws -> CVPixelBuffer {
        throw NSError(
            domain: "VNErrorDomain",
            code: 9,
            userInfo: [NSLocalizedDescriptionKey: "Foreground instance mask requires iOS 17 or later."]
        )
    }
}

@objc(VNGenerateForegroundInstanceMaskRequest)
public class CompatVNGenerateForegroundInstanceMaskRequest: VNImageBasedRequest {
    public override var results: [VNObservation]? {
        nil
    }
}
