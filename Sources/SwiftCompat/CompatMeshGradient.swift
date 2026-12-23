import SwiftUI
// 本文件需在 scripts/build.sh 的源文件列表中登记才会参与编译

// ----------------------------------------------------------------------------
// SwiftUI.MeshGradient（iOS 18）。iOS 16 没有网格渐变：按网格各行颜色与纵向位置
// 画一条竖直渐变，再叠一层按各列颜色的横向渐变，近似原效果。
// ----------------------------------------------------------------------------
public struct CompatMeshGradient: View {
    public enum Locations {
        case points([SIMD2<Float>])
    }
    public enum Colors {
        case colors([Color])
    }

    let width: Int
    let height: Int
    let locations: Locations
    let colors: Colors
    let background: Color

    init(width: Int, height: Int, locations: Locations, colors: Colors, background: Color) {
        self.width = width
        self.height = height
        self.locations = locations
        self.colors = colors
        self.background = background
    }

    private var grid: [Color] {
        if case .colors(let c) = colors { return c }
        return []
    }
    private var points: [SIMD2<Float>] {
        if case .points(let p) = locations { return p }
        return []
    }

    // 第 col 列从上到下的色标
    private func columnStops(_ col: Int) -> [Gradient.Stop] {
        let g = grid, p = points
        guard width > 0, height > 0, g.count >= width * height else { return [] }
        var stops: [Gradient.Stop] = []
        for row in 0..<height {
            let i = row * width + col
            let y = p.count > i ? CGFloat(p[i].y) : (height > 1 ? CGFloat(row) / CGFloat(height - 1) : 0)
            stops.append(.init(color: g[i], location: min(max(y, 0), 1)))
        }
        return stops.sorted { $0.location < $1.location }
    }

    public var body: some View {
        let mid = columnStops(max(0, width / 2))
        let left = columnStops(0)
        let right = columnStops(max(0, width - 1))
        return ZStack {
            background
            if !mid.isEmpty {
                LinearGradient(stops: mid, startPoint: .top, endPoint: .bottom)
                HStack(spacing: 0) {
                    LinearGradient(stops: left, startPoint: .top, endPoint: .bottom)
                    LinearGradient(stops: mid, startPoint: .top, endPoint: .bottom)
                    LinearGradient(stops: right, startPoint: .top, endPoint: .bottom)
                }
                .blur(radius: 40)
                .opacity(0.8)
            } else if !grid.isEmpty {
                LinearGradient(colors: grid, startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .clipped()
    }
}

extension CompatMeshGradient {
    // App 调用的是 iOS 18 SDK 的完整初始化方法；colorSpace 在 iOS 16 上无对应能力，只接收不使用
    // （按指针宽度接收，不读取、不释放，与其按值或按地址传递都兼容）
    @_silgen_name("$s7SwiftUI12MeshGradientV5width6height9locations6colors10background13smoothsColors10colorSpaceACSi_SiAC9LocationsOAC0K0OAA5ColorVSbAA0D0V0oM0VtcfC")
    public static func _compatInit(width: Int, height: Int, locations: Locations, colors: Colors,
                                   background: Color, smoothsColors: Bool, colorSpace: UnsafeRawPointer?) -> CompatMeshGradient {
        CompatMeshGradient(width: width, height: height, locations: locations, colors: colors, background: background)
    }
}
