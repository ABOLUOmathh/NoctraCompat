import Foundation

/// 写入 Documents/iOS16Compat.log（与 C 侧同一文件），每次启动最多写 limit 行，避免日志膨胀。
enum CompatLog15 {
    private static var count = 0
    private static let lock = NSLock()

    static func write(_ line: String, limit: Int = 300) {
        lock.lock(); defer { lock.unlock() }
        guard count < limit else { return }
        count += 1
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let data = (line + "\n").data(using: .utf8) else { return }
        let url = dir.appendingPathComponent("iOS16Compat.log")
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(data)
            try? h.close()
        } else {
            try? data.write(to: url)
        }
    }

    /// 键路径的可读名：iOS 15 运行时取不到属性名，只能给出根类型与值类型
    static func name(_ keyPath: AnyKeyPath) -> String {
        "\(type(of: keyPath).rootType)->\(type(of: keyPath).valueType)#\(keyPath.hashValue & 0xFFFF)"
    }
}
