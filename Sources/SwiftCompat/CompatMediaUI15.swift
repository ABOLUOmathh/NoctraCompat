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

@objc public protocol CompatUISheetPresentationControllerDetentResolutionContext {}

extension UISheetPresentationController.Detent {
    public static func _c_custom(
        identifier: UISheetPresentationController.Detent.Identifier? = nil,
        resolver: @escaping (any CompatUISheetPresentationControllerDetentResolutionContext) -> CGFloat?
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
public protocol CompatPixelFormat {
    associatedtype ComponentType: Equatable
}

public protocol CompatSinglePlanePixelFormat: CompatPixelFormat {}

public protocol CompatStaticPixelFormat: CompatSinglePlanePixelFormat {
    static var bitCountPerPixel: Int { get }
    static var channelCount: Int { get }
}

public protocol CompatInitializableFromCGImage: CompatSinglePlanePixelFormat {
    static var bitCountPerComponent: Int { get }
}

public enum CompatVImage {
    public struct Size {
        public var width: Int
        public var height: Int

        public init(width: Int, height: Int) {
            self.width = width
            self.height = height
        }
    }

    public struct Interleaved8x4: CompatInitializableFromCGImage, CompatStaticPixelFormat, CompatSinglePlanePixelFormat {
        public typealias ComponentType = Pixel_8
        public static var channelCount: Int { 4 }
        public static var bitCountPerComponent: Int { 8 }
        public static var bitCountPerPixel: Int { 32 }
    }

    public struct PixelBuffer<Format: CompatPixelFormat> {
        internal final class _Storage {
            var bytes: [UInt8]
            init(_ bytes: [UInt8]) {
                self.bytes = bytes
            }
        }

        public let size: Size
        internal let storage: _Storage

        internal init(_rawSize size: Size, storage: [UInt8]) {
            self.size = size
            self.storage = _Storage(storage)
        }
    }

    public static func _c_forceVImageWitnesses() -> (Int, Int) {
        let a: any CompatStaticPixelFormat.Type = Interleaved8x4.self
        let b: any CompatInitializableFromCGImage.Type = Interleaved8x4.self
        let _: any CompatSinglePlanePixelFormat.Type = Interleaved8x4.self
        return (a.bitCountPerPixel, b.bitCountPerComponent)
    }
}

extension CompatVImage.PixelBuffer where Format: CompatStaticPixelFormat {
    public init(size: CompatVImage.Size, pixelFormat: Format.Type) {
        let bytesPerPixel = max(1, Format.bitCountPerPixel / 8)
        let buf = [UInt8](repeating: 0, count: max(1, size.width * size.height * bytesPerPixel))
        self.init(_rawSize: size, storage: buf)
    }

    public func makeCGImage(cgImageFormat: vImage_CGImageFormat) -> CGImage? {
        let w = vImagePixelCount(max(0, size.width))
        let h = vImagePixelCount(max(0, size.height))
        let bpr = max(1, storage.bytes.count / max(1, size.height))
        var copy = storage.bytes
        var fmt = cgImageFormat
        return copy.withUnsafeMutableBytes { raw in
            var buf = vImage_Buffer(data: raw.baseAddress, height: h, width: w, rowBytes: bpr)
            var err: vImage_Error = kvImageNoError
            let cg = vImageCreateCGImageFromBuffer(&buf, &fmt, nil, nil, vImage_Flags(kvImageNoFlags), &err)
            return cg?.takeRetainedValue()
        }
    }
}

extension CompatVImage.PixelBuffer where Format: CompatSinglePlanePixelFormat {
    public func withUnsafePointerToVImageBuffer<R>(
        _ body: (UnsafePointer<vImage_Buffer>) throws -> R
    ) rethrows -> R {
        let w = vImagePixelCount(max(0, size.width))
        let h = vImagePixelCount(max(0, size.height))
        let bpr = max(1, storage.bytes.count / max(1, size.height))
        return try storage.bytes.withUnsafeMutableBytes { raw in
            var buf = vImage_Buffer(data: raw.baseAddress, height: h, width: w, rowBytes: bpr)
            return try withUnsafePointer(to: &buf) { ptr in
                try body(ptr)
            }
        }
    }
}
