// iOS 17 Core Data 分阶段迁移（NSStagedMigrationManager 一族）在 iOS 16 上的同名类。
// iOS 16 的 Core Data 不认识分阶段迁移：这里的类只负责让应用正常构造和传递对象；
// 迁移选项在本文件末尾被过滤掉（选项键常量在 runtime18.c），存储照常走 iOS 16 的自动轻量迁移（全新安装不需要迁移）。
import Foundation
import CoreData
import CryptoKit

@_silgen_name("ios16compat_note") private func compatStagedNote(_ text: UnsafePointer<CChar>)

@objc(NSMigrationStage) open class CompatNSMigrationStage: NSObject {
    @objc public var label: String?
}

@objc(NSManagedObjectModelReference) public final class CompatNSManagedObjectModelReference: NSObject {
    @objc public let resolvedModel: NSManagedObjectModel
    @objc public let versionChecksum: String

    @objc(initWithModel:versionChecksum:) public init(model: NSManagedObjectModel, versionChecksum: String) {
        resolvedModel = model
        self.versionChecksum = versionChecksum
        super.init()
    }

    @objc(initWithFileURL:versionChecksum:) public convenience init?(fileURL: URL, versionChecksum: String) {
        guard let m = NSManagedObjectModel(contentsOf: fileURL) else { return nil }
        self.init(model: m, versionChecksum: versionChecksum)
    }

    @objc(initWithName:inBundle:versionChecksum:) public convenience init?(name: String, in bundle: Bundle?, versionChecksum: String) {
        let b = bundle ?? .main
        guard let url = b.url(forResource: name, withExtension: "mom") ?? b.url(forResource: name, withExtension: "momd"),
              let m = NSManagedObjectModel(contentsOf: url) else { return nil }
        self.init(model: m, versionChecksum: versionChecksum)
    }
}

@objc(NSCustomMigrationStage) open class CompatNSCustomMigrationStage: CompatNSMigrationStage {
    @objc public let currentModel: CompatNSManagedObjectModelReference
    @objc public let nextModel: CompatNSManagedObjectModelReference
    @objc public var willMigrateHandler: AnyObject?
    @objc public var didMigrateHandler: AnyObject?

    @objc(initWithCurrentModelReference:nextModelReference:)
    public init(currentModelReference: CompatNSManagedObjectModelReference, nextModelReference: CompatNSManagedObjectModelReference) {
        currentModel = currentModelReference
        nextModel = nextModelReference
        super.init()
    }

    /// CoreData Swift 扩展：NSCustomMigrationStage(migratingFrom:to:)
    public convenience init(migratingFrom: CompatNSManagedObjectModelReference, to: CompatNSManagedObjectModelReference) {
        self.init(currentModelReference: migratingFrom, nextModelReference: to)
    }
}

@objc(NSStagedMigrationManager) open class CompatNSStagedMigrationManager: NSObject {
    @objc public let stages: [CompatNSMigrationStage]
    @objc public var container: NSPersistentContainer?

    @objc(initWithMigrationStages:) public init(migrationStages: [CompatNSMigrationStage]) {
        stages = migrationStages
        super.init()
    }

    /// CoreData Swift 扩展：NSStagedMigrationManager(_:)
    public convenience init(_ stages: [CompatNSMigrationStage]) {
        self.init(migrationStages: stages)
    }
}

// MARK: 系统类补充（加载时由 runtime18.c 的构造函数调用）


private let compatStagedOptionKey = "NSPersistentStoreStagedMigrationManagerOptionKey"
private var compatOrigSetOption: IMP?

@_cdecl("ios16compat_install_coredata17")
public func compatInstallCoreData17() {
    // 系统已自带分阶段迁移（iOS 17+）时什么都不做
    if let h = dlopen("/System/Library/Frameworks/CoreData.framework/CoreData", RTLD_NOLOAD | RTLD_LAZY),
       dlsym(h, compatStagedOptionKey) != nil { return }
    guard let model = NSClassFromString("NSManagedObjectModel") else { return }
    // NSManagedObjectModel.versionChecksum（iOS 17）：按实体版本哈希生成稳定的校验串
    let checksumSel = NSSelectorFromString("versionChecksum")
    if class_getInstanceMethod(model, checksumSel) == nil {
        let block: @convention(block) (NSManagedObjectModel) -> NSString = { m in
            var h = SHA256()
            for (name, data) in m.entityVersionHashesByName.sorted(by: { $0.key < $1.key }) {
                h.update(data: Data(name.utf8))
                h.update(data: data)
            }
            return Data(h.finalize()).base64EncodedString() as NSString
        }
        class_addMethod(model, checksumSel, imp_implementationWithBlock(block), "@@:")
    }
    // 存储描述里的分阶段迁移选项：iOS 16 不认识，丢掉，存储照常自动轻量迁移
    let setSel = NSSelectorFromString("setOption:forKey:")
    if let desc = NSClassFromString("NSPersistentStoreDescription"),
       let m = class_getInstanceMethod(desc, setSel) {
        compatOrigSetOption = method_getImplementation(m)
        typealias SetFn = @convention(c) (AnyObject, Selector, AnyObject?, NSString) -> Void
        let block: @convention(block) (AnyObject, AnyObject?, NSString) -> Void = { obj, value, key in
            if (key as String) == compatStagedOptionKey {
                compatStagedNote("[iOS16Compat] Core Data 分阶段迁移选项在 iOS 16 上忽略（改用自动轻量迁移）")
                return
            }
            unsafeBitCast(compatOrigSetOption!, to: SetFn.self)(obj, setSel, value, key)
        }
        method_setImplementation(m, imp_implementationWithBlock(block))
    }
}
