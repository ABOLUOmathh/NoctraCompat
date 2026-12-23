import Foundation
import SwiftUI
import UIKit
import MapKit
import CoreLocation

// ============================================================================
// iOS 17 SwiftUI 地图接口（Map(position:...){ 地图内容 }、MapCameraPosition、Annotation、MapPolyline 等）-> iOS 16
// iOS 16 已有同名的 Map 类型但没有“地图内容”这套接口：打包时把 Map 的类型描述符与 View 遵循整体接管到 CompatMap，
// 由 MKMapView 绘制。只实现 ChatGPT 用到的部分：标注（SwiftUI 视图）、用户位置、折线、选中、相机位置与变化回调、地图样式。
// ============================================================================

// MARK: 地图内容协议与收集

public protocol CompatMapContent {}

/// 地图内容展开后的条目
enum CompatMapItem {
    case annotation(CompatMapAnnotationItem)
    case user(anchor: UnitPoint, view: AnyView?)
    case polyline(CompatMapPolylineItem)
}

struct CompatMapAnnotationItem {
    var coordinate: CLLocationCoordinate2D
    var anchor: UnitPoint
    var title: String?
    var view: AnyView
    var tag: AnyHashable?
}

struct CompatMapPolylineItem {
    var polyline: MKPolyline
    var color: UIColor?
    var lineWidth: CGFloat?
    var dash: [CGFloat]?
    var tag: AnyHashable?
}

/// 各地图内容类型把自己展开成条目
protocol CompatMapItemsProvider {
    func _compatCollect(into items: inout [CompatMapItem])
}

func compatCollectMapItems(_ value: Any, into items: inout [CompatMapItem]) {
    if let p = value as? CompatMapItemsProvider {
        p._compatCollect(into: &items)
        return
    }
    // 元组（多个内容）或可选值：逐个展开
    let mirror = Mirror(reflecting: value)
    if mirror.displayStyle == .tuple || mirror.displayStyle == .optional {
        for child in mirror.children { compatCollectMapItems(child.value, into: &items) }
    }
}

@frozen
public struct CompatTupleMapContent<T>: CompatMapContent {
    public var value: T
    @inlinable internal init(_ value: T) { self.value = value }
}

extension CompatTupleMapContent: CompatMapItemsProvider {
    func _compatCollect(into items: inout [CompatMapItem]) {
        let mirror = Mirror(reflecting: value)
        if mirror.displayStyle == .tuple {
            for child in mirror.children { compatCollectMapItems(child.value, into: &items) }
        } else {
            compatCollectMapItems(value, into: &items)
        }
    }
}

// MARK: ForEach 作为地图内容

/// 只有一个字段的视图外壳：借 SwiftUI 现成的 ForEach(视图) 构造，再按位转换成 ForEach(地图内容)
struct CompatMapViewBox<C>: View {
    var content: C
    var body: Never { fatalError("CompatMapViewBox 不应被当作视图绘制") }
}

extension ForEach where Content: CompatMapContent {
    public init(_ data: Data, content: @escaping (Data.Element) -> Content)
    where ID == Data.Element.ID, Data.Element: Identifiable {
        let boxed = ForEach<Data, ID, CompatMapViewBox<Content>>(data) { CompatMapViewBox(content: content($0)) }
        self = unsafeBitCast(boxed, to: ForEach<Data, ID, Content>.self)
    }
}

extension ForEach: CompatMapItemsProvider where Content: CompatMapContent {
    func _compatCollect(into items: inout [CompatMapItem]) {
        for element in data { compatCollectMapItems(content(element), into: &items) }
    }
}

// MARK: 标注、用户位置、折线

public struct CompatAnnotation<Label: View, Content: View>: CompatMapContent {
    var coordinate: CLLocationCoordinate2D
    var anchor: UnitPoint
    var title: String
    var content: Content

    public init<S: StringProtocol>(_ title: S, coordinate: CLLocationCoordinate2D, anchor: UnitPoint = .center,
                                   @ViewBuilder content: () -> Content) where Label == Text {
        self.title = String(title)
        self.coordinate = coordinate
        self.anchor = anchor
        self.content = content()
    }
}

extension CompatAnnotation: CompatMapItemsProvider {
    func _compatCollect(into items: inout [CompatMapItem]) {
        items.append(.annotation(CompatMapAnnotationItem(coordinate: coordinate, anchor: anchor, title: title,
                                                         view: AnyView(content), tag: nil)))
    }
}

public struct CompatUserAnnotation<Content: View>: CompatMapContent {
    var anchor: UnitPoint
    var content: () -> Content

    public init(anchor: UnitPoint = .center, @ViewBuilder content: @escaping () -> Content) {
        self.anchor = anchor
        self.content = content
    }
}

extension CompatUserAnnotation: CompatMapItemsProvider {
    func _compatCollect(into items: inout [CompatMapItem]) {
        items.append(.user(anchor: anchor, view: AnyView(content())))
    }
}

public struct CompatMapPolyline: CompatMapContent {
    var polyline: MKPolyline

    public init(_ polyline: MKPolyline) {
        self.polyline = polyline
    }
}

extension CompatMapPolyline: CompatMapItemsProvider {
    func _compatCollect(into items: inout [CompatMapItem]) {
        items.append(.polyline(CompatMapPolylineItem(polyline: polyline, color: nil, lineWidth: nil, dash: nil, tag: nil)))
    }
}

// MARK: 地图内容修饰：tag / stroke

struct CompatMapTaggedContent<C: CompatMapContent, V: Hashable>: CompatMapContent, CompatMapItemsProvider {
    var content: C
    var tag: V
    func _compatCollect(into items: inout [CompatMapItem]) {
        var inner: [CompatMapItem] = []
        compatCollectMapItems(content, into: &inner)
        for item in inner {
            switch item {
            case .annotation(var a): a.tag = AnyHashable(tag); items.append(.annotation(a))
            case .polyline(var p): p.tag = AnyHashable(tag); items.append(.polyline(p))
            case .user: items.append(item)
            }
        }
    }
}

struct CompatMapStrokedContent<C: CompatMapContent>: CompatMapContent, CompatMapItemsProvider {
    var content: C
    var color: UIColor?
    var style: StrokeStyle
    func _compatCollect(into items: inout [CompatMapItem]) {
        var inner: [CompatMapItem] = []
        compatCollectMapItems(content, into: &inner)
        for item in inner {
            if case .polyline(var p) = item {
                p.color = color ?? p.color
                p.lineWidth = style.lineWidth
                p.dash = style.dash.isEmpty ? nil : style.dash
                items.append(.polyline(p))
            } else {
                items.append(item)
            }
        }
    }
}

extension CompatMapContent {
    public func tag<V: Hashable>(_ tag: V) -> some CompatMapContent {
        CompatMapTaggedContent(content: self, tag: tag)
    }

    public func stroke<S: ShapeStyle>(_ content: S, style: StrokeStyle) -> some CompatMapContent {
        var color: UIColor?
        if let c = content as? Color { color = UIColor(c) }
        return CompatMapStrokedContent(content: self, color: color, style: style)
    }
}

// MARK: 相机

public struct CompatMapCamera: Equatable {
    public var centerCoordinate: CLLocationCoordinate2D
    public var distance: Double
    public var heading: Double
    public var pitch: Double

    public init(centerCoordinate: CLLocationCoordinate2D, distance: Double, heading: Double = 0, pitch: Double = 0) {
        self.centerCoordinate = centerCoordinate
        self.distance = distance
        self.heading = heading
        self.pitch = pitch
    }

    public init(_ camera: MKMapCamera) {
        self.init(centerCoordinate: camera.centerCoordinate, distance: camera.centerCoordinateDistance,
                  heading: camera.heading, pitch: camera.pitch)
    }

    public static func == (a: CompatMapCamera, b: CompatMapCamera) -> Bool {
        a.centerCoordinate.latitude == b.centerCoordinate.latitude && a.centerCoordinate.longitude == b.centerCoordinate.longitude
            && a.distance == b.distance && a.heading == b.heading && a.pitch == b.pitch
    }
}

public struct CompatMapCameraBounds {
    var centerRegion: MKCoordinateRegion?
    var minimumDistance: Double?
    var maximumDistance: Double?

    public init(centerCoordinateBounds: MKCoordinateRegion, minimumDistance: Double? = nil, maximumDistance: Double? = nil) {
        centerRegion = centerCoordinateBounds
        self.minimumDistance = minimumDistance
        self.maximumDistance = maximumDistance
    }

    public init(minimumDistance: Double? = nil, maximumDistance: Double? = nil) {
        centerRegion = nil
        self.minimumDistance = minimumDistance
        self.maximumDistance = maximumDistance
    }
}

public struct CompatMapCameraPosition: Equatable {
    enum Kind {
        case automatic
        case region(MKCoordinateRegion)
        case userLocation(followsHeading: Bool)
        case camera(CompatMapCamera)
    }

    var kind: Kind
    var fallbackBox: [CompatMapCameraPosition] = []   // 用数组装下递归的后备位置
    var byUser = false

    public static var automatic: CompatMapCameraPosition { CompatMapCameraPosition(kind: .automatic) }

    public static func region(_ region: MKCoordinateRegion) -> CompatMapCameraPosition {
        CompatMapCameraPosition(kind: .region(region))
    }

    public static func userLocation(followsHeading: Bool = false, fallback: CompatMapCameraPosition) -> CompatMapCameraPosition {
        CompatMapCameraPosition(kind: .userLocation(followsHeading: followsHeading), fallbackBox: [fallback])
    }

    static func camera(_ camera: CompatMapCamera) -> CompatMapCameraPosition {
        CompatMapCameraPosition(kind: .camera(camera))
    }

    public var region: MKCoordinateRegion? {
        if case .region(let r) = kind { return r }
        return nil
    }

    public var followsUserLocation: Bool {
        if case .userLocation = kind { return true }
        return false
    }

    public var positionedByUser: Bool { byUser }

    var fallback: CompatMapCameraPosition? { fallbackBox.first }

    public static func == (a: CompatMapCameraPosition, b: CompatMapCameraPosition) -> Bool {
        guard a.byUser == b.byUser, a.fallbackBox == b.fallbackBox else { return false }
        switch (a.kind, b.kind) {
        case (.automatic, .automatic): return true
        case let (.region(x), .region(y)): return compatRegionEqual(x, y)
        case let (.userLocation(x), .userLocation(y)): return x == y
        case let (.camera(x), .camera(y)): return x == y
        default: return false
        }
    }
}

func compatRegionEqual(_ a: MKCoordinateRegion, _ b: MKCoordinateRegion) -> Bool {
    a.center.latitude == b.center.latitude && a.center.longitude == b.center.longitude
        && a.span.latitudeDelta == b.span.latitudeDelta && a.span.longitudeDelta == b.span.longitudeDelta
}

public struct CompatMapCameraUpdateContext {
    public let camera: CompatMapCamera
    public let region: MKCoordinateRegion
    public let rect: MKMapRect
}

public struct CompatMapCameraUpdateFrequency {
    var isContinuous: Bool
    public static var continuous: CompatMapCameraUpdateFrequency { CompatMapCameraUpdateFrequency(isContinuous: true) }
    public static var onEnd: CompatMapCameraUpdateFrequency { CompatMapCameraUpdateFrequency(isContinuous: false) }
}

extension MapInteractionModes {
    /// iOS 16 的 MapInteractionModes 只有平移与缩放；旋转用一个未占用的位表示，由 CompatMap 自己解释
    @_silgen_name("$s15_MapKit_SwiftUI0A16InteractionModesV6rotateACvgZ")
    public static func _compatRotate() -> MapInteractionModes { MapInteractionModes(rawValue: 1 << 8) }

    static var _compatRotateBit: MapInteractionModes { MapInteractionModes(rawValue: 1 << 8) }
}

// MARK: 地图样式

public struct CompatPointOfInterestCategories {
    var excludesAll: Bool
    public static var excludingAll: CompatPointOfInterestCategories { CompatPointOfInterestCategories(excludesAll: true) }
    public static var all: CompatPointOfInterestCategories { CompatPointOfInterestCategories(excludesAll: false) }
}

public struct CompatMapStyle {
    public struct Elevation {
        var isRealistic: Bool
        public static var automatic: Elevation { Elevation(isRealistic: false) }
        public static var flat: Elevation { Elevation(isRealistic: false) }
        public static var realistic: Elevation { Elevation(isRealistic: true) }
    }

    public struct StandardEmphasis {
        var isMuted: Bool
        public static var automatic: StandardEmphasis { StandardEmphasis(isMuted: false) }
        public static var muted: StandardEmphasis { StandardEmphasis(isMuted: true) }
    }

    var elevation: Elevation
    var emphasis: StandardEmphasis
    var pointsOfInterest: CompatPointOfInterestCategories
    var showsTraffic: Bool

    public static func standard(elevation: Elevation = .automatic, emphasis: StandardEmphasis = .automatic,
                                pointsOfInterest: CompatPointOfInterestCategories = .all, showsTraffic: Bool = false) -> CompatMapStyle {
        CompatMapStyle(elevation: elevation, emphasis: emphasis, pointsOfInterest: pointsOfInterest, showsTraffic: showsTraffic)
    }

    static var defaultStyle: CompatMapStyle { .standard() }

    func apply(to map: MKMapView) {
        let config = MKStandardMapConfiguration(elevationStyle: elevation.isRealistic ? .realistic : .flat,
                                                emphasisStyle: emphasis.isMuted ? .muted : .default)
        config.pointOfInterestFilter = pointsOfInterest.excludesAll ? .excludingAll : nil
        config.showsTraffic = showsTraffic
        map.preferredConfiguration = config
    }
}

// MARK: 环境：地图样式与相机变化回调（由 View 修饰符写入，CompatMap 读取）

struct CompatMapCameraHandler {
    var continuous: Bool
    var action: (CompatMapCameraUpdateContext) -> Void
}

private struct CompatMapStyleKey: EnvironmentKey {
    static var defaultValue: CompatMapStyle? { nil }
}

private struct CompatMapCameraHandlersKey: EnvironmentKey {
    static var defaultValue: [CompatMapCameraHandler] { [] }
}

extension EnvironmentValues {
    var compatMapStyle: CompatMapStyle? {
        get { self[CompatMapStyleKey.self] }
        set { self[CompatMapStyleKey.self] = newValue }
    }

    var compatMapCameraHandlers: [CompatMapCameraHandler] {
        get { self[CompatMapCameraHandlersKey.self] }
        set { self[CompatMapCameraHandlersKey.self] = newValue }
    }
}

extension View {
    public func _c_mapStyle(_ style: CompatMapStyle) -> some View {
        environment(\.compatMapStyle, style)
    }

    public func _c_onMapCameraChange(frequency: CompatMapCameraUpdateFrequency = .onEnd,
                                     _ action: @escaping (CompatMapCameraUpdateContext) -> Void) -> some View {
        transformEnvironment(\.compatMapCameraHandlers) {
            $0.append(CompatMapCameraHandler(continuous: frequency.isContinuous, action: action))
        }
    }
}

// MARK: Map 与 MapContentView

public struct CompatMap<Content: View>: View {
    var content: Content

    public var body: some View { content }
}

extension CompatMap {
    public init<SelectedValue, C>(position: Binding<CompatMapCameraPosition>, bounds: CompatMapCameraBounds? = nil,
                                  interactionModes: MapInteractionModes = .all, selection: Binding<SelectedValue?>,
                                  scope: Namespace.ID? = nil, content: () -> C)
    where Content == CompatMapContentView<SelectedValue, C>, SelectedValue: Hashable, C: CompatMapContent {
        self.content = CompatMapContentView(position: position, bounds: bounds, interactionModes: interactionModes,
                                            selection: selection, mapContent: content())
    }
}

public struct CompatMapContentView<SelectionValue: Hashable, Content: CompatMapContent>: View {
    var position: Binding<CompatMapCameraPosition>
    var bounds: CompatMapCameraBounds?
    var interactionModes: MapInteractionModes
    var selection: Binding<SelectionValue?>
    var mapContent: Content

    @Environment(\.compatMapStyle) private var style
    @Environment(\.compatMapCameraHandlers) private var handlers

    public var body: some View {
        var items: [CompatMapItem] = []
        compatCollectMapItems(mapContent, into: &items)
        return CompatMapRepresentable(position: position, bounds: bounds, interactionModes: interactionModes,
                                      selection: selection, items: items, style: style ?? .defaultStyle, handlers: handlers)
    }
}

// MARK: MKMapView 桥接

final class CompatMapPointAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let title: String?
    let index: Int
    init(_ item: CompatMapAnnotationItem, index: Int) {
        coordinate = item.coordinate
        title = item.title
        self.index = index
    }
}

final class CompatMapTaggedPolyline: MKPolyline {
    var item: CompatMapPolylineItem?
}

final class CompatMapHostingAnnotationView: MKAnnotationView {
    private var host: UIHostingController<AnyView>?

    func setContent(_ view: AnyView, anchor: UnitPoint) {
        if let host {
            host.rootView = view
        } else {
            let h = UIHostingController(rootView: view)
            h.view.backgroundColor = .clear
            addSubview(h.view)
            host = h
        }
        guard let hv = host?.view else { return }
        let size = hv.sizeThatFits(CGSize(width: 400, height: 400))
        hv.frame = CGRect(origin: .zero, size: size)
        frame = CGRect(origin: frame.origin, size: size)
        // anchor 指出视图中与坐标对齐的点；MKAnnotationView 默认以中心对齐
        centerOffset = CGPoint(x: (0.5 - anchor.x) * size.width, y: (0.5 - anchor.y) * size.height)
    }
}

struct CompatMapRepresentable<SelectionValue: Hashable>: UIViewRepresentable {
    var position: Binding<CompatMapCameraPosition>
    var bounds: CompatMapCameraBounds?
    var interactionModes: MapInteractionModes
    var selection: Binding<SelectionValue?>
    var items: [CompatMapItem]
    var style: CompatMapStyle
    var handlers: [CompatMapCameraHandler]

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        context.coordinator.map = map
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let c = context.coordinator
        c.parent = self
        style.apply(to: map)
        applyInteraction(map)
        applyBounds(map)
        c.sync(items: items, on: map)
        c.applyPosition(position.wrappedValue, on: map)
        c.applySelection(on: map)
    }

    private func applyInteraction(_ map: MKMapView) {
        let all = interactionModes.contains(.all)
        map.isScrollEnabled = all || interactionModes.contains(.pan)
        map.isZoomEnabled = all || interactionModes.contains(.zoom)
        map.isRotateEnabled = all || interactionModes.contains(MapInteractionModes._compatRotateBit)
        map.isPitchEnabled = all
    }

    private func applyBounds(_ map: MKMapView) {
        guard let bounds else { return }
        if let r = bounds.centerRegion { map.cameraBoundary = MKMapView.CameraBoundary(coordinateRegion: r) }
        switch (bounds.minimumDistance, bounds.maximumDistance) {
        case let (lo?, hi?): map.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: lo, maxCenterCoordinateDistance: hi)
        case let (lo?, nil): map.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: lo)
        case let (nil, hi?): map.cameraZoomRange = MKMapView.CameraZoomRange(maxCenterCoordinateDistance: hi)
        default: break
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: CompatMapRepresentable?
        weak var map: MKMapView?
        private var annotationItems: [CompatMapAnnotationItem] = []
        private var userItem: (anchor: UnitPoint, view: AnyView?)?
        private var lastSignature = ""
        private var lastApplied: CompatMapCameraPosition?
        private var applyingCamera = false
        private var didFitAutomatic = false

        // 内容变化时整体重建标注与折线（地图内容一般很少）
        func sync(items: [CompatMapItem], on map: MKMapView) {
            var annotations: [CompatMapAnnotationItem] = []
            var polylines: [CompatMapPolylineItem] = []
            userItem = nil
            for item in items {
                switch item {
                case .annotation(let a): annotations.append(a)
                case .polyline(let p): polylines.append(p)
                case .user(let anchor, let view): userItem = (anchor, view)
                }
            }
            map.showsUserLocation = userItem != nil
            let signature = annotations.map { "\($0.coordinate.latitude),\($0.coordinate.longitude),\($0.title ?? ""),\(String(describing: $0.tag))" }.joined(separator: ";")
                + "|" + polylines.map { "\($0.polyline.pointCount),\($0.polyline.coordinate.latitude),\($0.polyline.coordinate.longitude)" }.joined(separator: ";")
            annotationItems = annotations
            if signature == lastSignature {
                // 只刷新已显示标注里的 SwiftUI 内容
                for case let a as CompatMapPointAnnotation in map.annotations where a.index < annotations.count {
                    (map.view(for: a) as? CompatMapHostingAnnotationView)?.setContent(annotations[a.index].view, anchor: annotations[a.index].anchor)
                }
                return
            }
            lastSignature = signature
            map.removeAnnotations(map.annotations.filter { !($0 is MKUserLocation) })
            map.removeOverlays(map.overlays)
            map.addAnnotations(annotations.enumerated().map { CompatMapPointAnnotation($0.element, index: $0.offset) })
            for p in polylines {
                var coords = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: p.polyline.pointCount)
                p.polyline.getCoordinates(&coords, range: NSRange(location: 0, length: p.polyline.pointCount))
                let line = CompatMapTaggedPolyline(coordinates: coords, count: coords.count)
                line.item = p
                map.addOverlay(line)
            }
            didFitAutomatic = false
        }

        func applyPosition(_ position: CompatMapCameraPosition, on map: MKMapView) {
            // 用户拖动产生的位置已经是地图当前状态，不再回设
            if position.positionedByUser { lastApplied = position; return }
            if let last = lastApplied, last == position {
                if case .automatic = position.kind, !didFitAutomatic { fitAutomatic(map) }
                return
            }
            lastApplied = position
            apply(position, on: map, animated: map.window != nil)
        }

        private func apply(_ position: CompatMapCameraPosition, on map: MKMapView, animated: Bool) {
            applyingCamera = true
            defer { applyingCamera = false }
            switch position.kind {
            case .automatic:
                map.userTrackingMode = .none
                didFitAutomatic = false
                fitAutomatic(map)
            case .region(let r):
                map.userTrackingMode = .none
                map.setRegion(r, animated: animated)
            case .camera(let c):
                map.userTrackingMode = .none
                let cam = MKMapCamera(lookingAtCenter: c.centerCoordinate, fromDistance: c.distance, pitch: c.pitch, heading: c.heading)
                map.setCamera(cam, animated: animated)
            case .userLocation(let followsHeading):
                if map.userLocation.location == nil, let fb = position.fallback {
                    apply(fb, on: map, animated: animated)
                }
                map.setUserTrackingMode(followsHeading ? .followWithHeading : .follow, animated: animated)
            }
        }

        private func fitAutomatic(_ map: MKMapView) {
            let annotations = map.annotations.filter { !($0 is MKUserLocation) }
            var rect = MKMapRect.null
            for a in annotations {
                let p = MKMapPoint(a.coordinate)
                rect = rect.union(MKMapRect(x: p.x, y: p.y, width: 0.1, height: 0.1))
            }
            for o in map.overlays { rect = rect.union(o.boundingMapRect) }
            guard !rect.isNull, map.bounds.width > 0 else { return }
            didFitAutomatic = true
            let pad: CGFloat = 40
            map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: pad, left: pad, bottom: pad, right: pad), animated: false)
        }

        func applySelection(on map: MKMapView) {
            guard let sel = parent?.selection.wrappedValue else {
                for a in map.selectedAnnotations { map.deselectAnnotation(a, animated: false) }
                return
            }
            for case let a as CompatMapPointAnnotation in map.annotations where a.index < annotationItems.count {
                if let tag = annotationItems[a.index].tag, tag == AnyHashable(sel) {
                    if !map.selectedAnnotations.contains(where: { $0 === a }) { map.selectAnnotation(a, animated: false) }
                    return
                }
            }
        }

        // MARK: MKMapViewDelegate

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is MKUserLocation {
                guard let user = userItem, let view = user.view else { return nil }
                let v = (mapView.dequeueReusableAnnotationView(withIdentifier: "compat.user") as? CompatMapHostingAnnotationView)
                    ?? CompatMapHostingAnnotationView(annotation: annotation, reuseIdentifier: "compat.user")
                v.annotation = annotation
                v.setContent(view, anchor: user.anchor)
                return v
            }
            guard let a = annotation as? CompatMapPointAnnotation, a.index < annotationItems.count else { return nil }
            let item = annotationItems[a.index]
            let v = (mapView.dequeueReusableAnnotationView(withIdentifier: "compat.annotation") as? CompatMapHostingAnnotationView)
                ?? CompatMapHostingAnnotationView(annotation: annotation, reuseIdentifier: "compat.annotation")
            v.annotation = annotation
            v.canShowCallout = false
            v.setContent(item.view, anchor: item.anchor)
            return v
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? CompatMapTaggedPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let r = MKPolylineRenderer(polyline: line)
            r.strokeColor = line.item?.color ?? .systemBlue
            r.lineWidth = line.item?.lineWidth ?? 3
            if let dash = line.item?.dash { r.lineDashPattern = dash.map { NSNumber(value: Double($0)) } }
            r.lineCap = .round
            r.lineJoin = .round
            return r
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            guard let a = view.annotation as? CompatMapPointAnnotation, a.index < annotationItems.count,
                  let tag = annotationItems[a.index].tag, let value = tag.base as? SelectionValue else { return }
            if parent?.selection.wrappedValue != value { parent?.selection.wrappedValue = value }
        }

        func mapView(_ mapView: MKMapView, didDeselect view: MKAnnotationView) {
            guard view.annotation is CompatMapPointAnnotation else { return }
            DispatchQueue.main.async { [weak self, weak mapView] in
                guard let self, let mapView, mapView.selectedAnnotations.isEmpty else { return }
                if self.parent?.selection.wrappedValue != nil { self.parent?.selection.wrappedValue = nil }
            }
        }

        private func context(_ map: MKMapView) -> CompatMapCameraUpdateContext {
            CompatMapCameraUpdateContext(camera: CompatMapCamera(map.camera), region: map.region, rect: map.visibleMapRect)
        }

        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
            guard let handlers = parent?.handlers, handlers.contains(where: { $0.continuous }) else { return }
            let ctx = context(mapView)
            for h in handlers where h.continuous { h.action(ctx) }
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            let ctx = context(mapView)
            for h in parent?.handlers ?? [] where !h.continuous { h.action(ctx) }
            // 用户手势改变了视野：按 iOS 17 的做法把位置写回为“用户定位”
            guard !applyingCamera, let parent, userInitiated(mapView) else { return }
            var p = CompatMapCameraPosition.region(mapView.region)
            p.byUser = true
            lastApplied = p
            DispatchQueue.main.async { parent.position.wrappedValue = p }
        }

        private func userInitiated(_ map: MKMapView) -> Bool {
            guard let recognizers = map.subviews.first?.gestureRecognizers else { return false }
            return recognizers.contains { $0.state == .began || $0.state == .changed || $0.state == .ended }
        }
    }
}
