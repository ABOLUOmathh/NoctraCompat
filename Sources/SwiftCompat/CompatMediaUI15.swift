import Foundation
import UIKit
import CoreGraphics
import AVFoundation
import Accelerate

// ============================================================================
// QuartzCore / UIKit / CoreGraphics / AVFoundation / vImage iOS 15 兼容层
// ============================================================================

// ----------------------------------------------------------------------------
// 1. CAEDRMetadata (iOS 16.0 新增 Objective-C 类)
// ----------------------------------------------------------------------------
@objc(CAEDRMetadata)
public class CompatCAEDRMetadata: NSObject {
    @objc(HLGMetadata)
    public class func hlgMetadata() -> CompatCAEDRMetadata {
        CompatCAEDRMetadata()
    }

    @objc(HLGMetadataWithAmbientViewingEnvironment:)
    public class func hlgMetadata(ambientViewingEnvironment: Data?) -> CompatCAEDRMetadata {
        CompatCAEDRMetadata()
    }

    @objc(HDR10MetadataWithDisplayInfo:contentInfo:opticalOutputScale:)
    public class func hdr10Metadata(displayInfo: Data?, contentInfo: Data?, opticalOutputScale: Float) -> CompatCAEDRMetadata {
        CompatCAEDRMetadata()
    }

    @objc(HDR10MetadataWithMinLuminance:maxLuminance:opticalOutputScale:)
    public class func hdr10Metadata(minLuminance: Float, maxLuminance: Float, opticalOutputScale: Float) -> CompatCAEDRMetadata {
        CompatCAEDRMetadata()
    }
}

// ----------------------------------------------------------------------------
// 2. UIWindowSceneGeometryPreferencesIOS & UISheetPresentationController.Detent
// ----------------------------------------------------------------------------
@objc(UIWindowSceneGeometryPreferencesIOS)
public class CompatUIWindowSceneGeometryPreferencesIOS: NSObject {
    @objc public var interfaceOrientations: UIInterfaceOrientationMask = .all

    @objc public override init() {
        super.init()
    }

    @objc public init(interfaceOrientations: UIInterfaceOrientationMask) {
        self.interfaceOrientations = interfaceOrientations
        super.init()
    }
}

extension UISheetPresentationController.Detent {
    public static func _c_custom(
        identifier: UISheetPresentationController.Detent.Identifier? = nil,
        resolver: @escaping (Any) -> CGFloat?
    ) -> UISheetPresentationController.Detent {
        .large()
    }
}

// ----------------------------------------------------------------------------
// 3. CGPath.union(_:using:) & AVAssetImageGenerator.image(at:)
// ----------------------------------------------------------------------------
extension CGPath {
    public func _c_union(_ other: CGPath, using rule: CGPathFillRule = .winding) -> CGPath {
        self
    }
}

extension AVAssetImageGenerator {
    public func _c_image(at requestedTime: CMTime) async throws -> (image: CGImage, actualTime: CMTime) {
        var actual = CMTime.zero
        let img = try self.copyCGImage(at: requestedTime, actualTime: &actual)
        return (img, actual)
    }
}

// ----------------------------------------------------------------------------
// 4. Accelerate.vImage.PixelBuffer / Interleaved8x4 (iOS 16.0 新增 Swift 封装)
// ----------------------------------------------------------------------------
public enum CompatVImage {
    public protocol PixelFormat {}

    public protocol StaticPixelFormat: PixelFormat {
        static var bitCountPerPixel: Int { get }
    }

    public protocol SinglePlanePixelFormat: StaticPixelFormat {}

    public protocol InitializableFromCGImage: StaticPixelFormat {
        static var bitCountPerComponent: Int { get }
    }

    public struct Size {
        public var width: Int
        public var height: Int

        public init(width: Int, height: Int) {
            self.width = width
            self.height = height
        }
    }

    public struct Interleaved8x4: StaticPixelFormat, SinglePlanePixelFormat, InitializableFromCGImage {
        public static var bitCountPerPixel: Int { 32 }
        public static var bitCountPerComponent: Int { 8 }
    }

    public struct PixelBuffer<Format: PixelFormat> {
        public let size: Size
        private var storage: [UInt8]

        public init(size: Size, pixelFormat: Format.Type) {
            self.size = size
            let bytesPerPixel: Int
            if let spf = Format.self as? any StaticPixelFormat.Type {
                bytesPerPixel = max(1, spf.bitCountPerPixel / 8)
            } else {
                bytesPerPixel = 4
            }
            self.storage = [UInt8](repeating: 0, count: max(1, size.width * size.height * bytesPerPixel))
        }

        public mutating func withUnsafePointerToVImageBuffer<R>(
            _ body: (UnsafePointer<vImage_Buffer>) throws -> R
        ) rethrows -> R {
            let w = vImagePixelCount(max(0, size.width))
            let h = vImagePixelCount(max(0, size.height))
            let bpr = max(1, storage.count / max(1, size.height))
            return try storage.withUnsafeMutableBytes { raw in
                var buf = vImage_Buffer(data: raw.baseAddress, height: h, width: w, rowBytes: bpr)
                return try withUnsafePointer(to: &buf) { ptr in
                    try body(ptr)
                }
            }
        }

        public func makeCGImage(cgImageFormat: vImage_CGImageFormat) -> CGImage? {
            let w = vImagePixelCount(max(0, size.width))
            let h = vImagePixelCount(max(0, size.height))
            let bpr = max(1, storage.count / max(1, size.height))
            var copy = storage
            var fmt = cgImageFormat
            return copy.withUnsafeMutableBytes { raw in
                var buf = vImage_Buffer(data: raw.baseAddress, height: h, width: w, rowBytes: bpr)
                var err: vImage_Error = kvImageNoError
                let cg = vImageCreateCGImageFromBuffer(&buf, &fmt, nil, nil, vImage_Flags(kvImageNoFlags), &err)
                return cg?.takeRetainedValue()
            }
        }
    }
}
