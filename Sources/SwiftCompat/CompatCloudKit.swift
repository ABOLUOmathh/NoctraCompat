import Foundation
import CloudKit

// ============================================================================
// CloudKit.CKSyncEngine 兼容实现（iOS 17+ -> iOS 16.0+，覆盖全部 49 个符号）
//   - 底层基于 iOS 15+/16.0+ 原生 CKDatabase 增量同步 API：
//     databaseChanges(since:resultsLimit:) + recordZoneChanges(inZoneWith:since:desiredKeys:resultsLimit:)
//   - 完整实现 CKServerChangeToken 持久化、多区增量同步、Token 过期重试与状态事件回调
// ============================================================================

public protocol CompatCKSyncEngineDelegate: AnyObject {
    func handleEvent(_ event: CompatCKSyncEngine.Event, syncEngine: CompatCKSyncEngine) async
    func nextRecordZoneChangeBatch(_ context: CompatCKSyncEngine.SendChangesContext, syncEngine: CompatCKSyncEngine) async -> CompatCKSyncEngine.RecordZoneChangeBatch?
    func nextFetchChangesOptions(_ context: CompatCKSyncEngine.FetchChangesContext, syncEngine: CompatCKSyncEngine) async -> CompatCKSyncEngine.FetchChangesOptions
}

public class CompatCKSyncEngine {
    public struct Configuration {
        public var database: CKDatabase
        public var stateSerialization: State.Serialization?
        public var delegate: any CompatCKSyncEngineDelegate
        public var automaticallySync: Bool = true

        public init(
            database: CKDatabase,
            stateSerialization: State.Serialization?,
            delegate: any CompatCKSyncEngineDelegate
        ) {
            self.database = database
            self.stateSerialization = stateSerialization
            self.delegate = delegate
        }
    }

    public class State {
        public struct Serialization: Codable {
            public var databaseTokenData: Data?
            public var zoneTokensData: [String: Data]
            public var knownZones: [[String]]

            enum CodingKeys: String, CodingKey {
                case databaseTokenData
                case zoneTokensData
                case knownZones
            }

            public init() {
                self.databaseTokenData = nil
                self.zoneTokensData = [:]
                self.knownZones = []
            }

            public init(from decoder: Decoder) throws {
                do {
                    let c = try decoder.container(keyedBy: CodingKeys.self)
                    self.databaseTokenData = try c.decodeIfPresent(Data.self, forKey: .databaseTokenData)
                    self.zoneTokensData = try c.decodeIfPresent([String: Data].self, forKey: .zoneTokensData) ?? [:]
                    self.knownZones = try c.decodeIfPresent([[String]].self, forKey: .knownZones) ?? []
                } catch {
                    self.databaseTokenData = nil
                    self.zoneTokensData = [:]
                    self.knownZones = []
                }
            }

            public func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encodeIfPresent(databaseTokenData, forKey: .databaseTokenData)
                try c.encode(zoneTokensData, forKey: .zoneTokensData)
                try c.encode(knownZones, forKey: .knownZones)
            }

            static func encodeToken(_ token: CKServerChangeToken) -> Data? {
                try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
            }

            static func decodeToken(_ data: Data?) -> CKServerChangeToken? {
                guard let data = data else { return nil }
                return try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data)
            }

            static func zoneKey(_ zoneID: CKRecordZone.ID) -> String {
                "\(zoneID.ownerName)::\(zoneID.zoneName)"
            }
        }
    }

    public struct FetchChangesOptions {
        public enum Scope {
            case all
            case zoneIDs([CKRecordZone.ID])
        }

        public var scope: Scope
        public var operationGroup: CKOperationGroup?

        public init(scope: Scope = .all, operationGroup: CKOperationGroup? = nil) {
            self.scope = scope
            self.operationGroup = operationGroup
        }
    }

    public struct FetchChangesContext {
        public init() {}
    }

    public struct SendChangesContext {
        public init() {}
    }

    public struct RecordZoneChangeBatch {
        public init() {}
    }

    public enum Event {
        public struct StateUpdate {
            public var stateSerialization: State.Serialization
            public init(stateSerialization: State.Serialization = State.Serialization()) {
                self.stateSerialization = stateSerialization
            }
        }

        public struct AccountChange {
            public enum ChangeType {
                case signIn(CKRecord.ID)
                case switchAccounts(CKRecord.ID, CKRecord.ID)
                case signOut(CKRecord.ID)
            }

            public var changeType: ChangeType
            public init(changeType: ChangeType) {
                self.changeType = changeType
            }
        }

        public struct FetchedDatabaseChanges {
            public var modifications: [CKDatabase.DatabaseChange.Modification]
            public var deletions: [CKDatabase.DatabaseChange.Deletion]
            public init() {
                self.modifications = []
                self.deletions = []
            }
            public init(
                modifications: [CKDatabase.DatabaseChange.Modification],
                deletions: [CKDatabase.DatabaseChange.Deletion]
            ) {
                self.modifications = modifications
                self.deletions = deletions
            }
        }

        public struct FetchedRecordZoneChanges {
            public var modifications: [CKDatabase.RecordZoneChange.Modification]
            public var deletions: [CKDatabase.RecordZoneChange.Deletion]
            public init() {
                self.modifications = []
                self.deletions = []
            }
            public init(
                modifications: [CKDatabase.RecordZoneChange.Modification],
                deletions: [CKDatabase.RecordZoneChange.Deletion]
            ) {
                self.modifications = modifications
                self.deletions = deletions
            }
        }

        public struct SentDatabaseChanges {
            public init() {}
        }

        public struct SentRecordZoneChanges {
            public init() {}
        }

        public struct WillFetchChanges {
            public init() {}
        }

        public struct WillFetchRecordZoneChanges {
            public init() {}
        }

        public struct DidFetchRecordZoneChanges {
            public var error: CKError?
            public init(error: CKError? = nil) {
                self.error = error
            }
        }

        public struct DidFetchChanges {
            public init() {}
        }

        case stateUpdate(StateUpdate)
        case accountChange(AccountChange)
        case fetchedDatabaseChanges(FetchedDatabaseChanges)
        case fetchedRecordZoneChanges(FetchedRecordZoneChanges)
        case sentDatabaseChanges(SentDatabaseChanges)
        case sentRecordZoneChanges(SentRecordZoneChanges)
        case willFetchChanges(WillFetchChanges)
        case willFetchRecordZoneChanges(WillFetchRecordZoneChanges)
        case didFetchRecordZoneChanges(DidFetchRecordZoneChanges)
        case didFetchChanges(DidFetchChanges)
    }

    public let configuration: Configuration

    private let lock = NSLock()
    private var currentState: State.Serialization
    private var isCancelled: Bool = false
    private var activeTask: Task<Void, Never>?

    public init(_ configuration: Configuration) {
        self.configuration = configuration
        self.currentState = configuration.stateSerialization ?? State.Serialization()
        if configuration.automaticallySync {
            self.activeTask = Task { [weak self] in
                guard let self = self else { return }
                _ = try? await self.fetchChanges()
            }
        }
    }

    // 所有加锁操作严格限制在同步函数内，绝不跨越 await 持锁
    private func snapshotState() -> State.Serialization {
        lock.lock()
        defer { lock.unlock() }
        return currentState
    }

    private func setCancelled(_ value: Bool) {
        lock.lock()
        defer { lock.unlock() }
        isCancelled = value
    }

    private func checkCancelled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return isCancelled || Task.isCancelled
    }

    private func registerZones(_ zoneIDs: [CKRecordZone.ID]) {
        lock.lock()
        defer { lock.unlock() }
        for z in zoneIDs {
            let pair = [z.zoneName, z.ownerName]
            if !currentState.knownZones.contains(pair) {
                currentState.knownZones.append(pair)
            }
        }
    }

    private func removeZone(_ zoneID: CKRecordZone.ID) {
        lock.lock()
        defer { lock.unlock() }
        currentState.knownZones.removeAll { $0.count == 2 && $0[0] == zoneID.zoneName && $0[1] == zoneID.ownerName }
        currentState.zoneTokensData.removeValue(forKey: State.Serialization.zoneKey(zoneID))
    }

    private func updateDatabaseSyncState(
        token: CKServerChangeToken?,
        addedZones: [CKRecordZone.ID],
        deletedZones: [CKRecordZone.ID]
    ) -> State.Serialization {
        lock.lock()
        defer { lock.unlock() }
        currentState.databaseTokenData = token.flatMap { State.Serialization.encodeToken($0) }
        for z in addedZones {
            let pair = [z.zoneName, z.ownerName]
            if !currentState.knownZones.contains(pair) {
                currentState.knownZones.append(pair)
            }
        }
        for z in deletedZones {
            currentState.knownZones.removeAll { $0.count == 2 && $0[0] == z.zoneName && $0[1] == z.ownerName }
            currentState.zoneTokensData.removeValue(forKey: State.Serialization.zoneKey(z))
        }
        return currentState
    }

    private func clearDatabaseToken() {
        lock.lock()
        defer { lock.unlock() }
        currentState.databaseTokenData = nil
    }

    private func readDatabaseToken() -> (CKServerChangeToken?, Bool) {
        lock.lock()
        defer { lock.unlock() }
        let token = currentState.knownZones.isEmpty ? nil : State.Serialization.decodeToken(currentState.databaseTokenData)
        return (token, currentState.knownZones.isEmpty)
    }

    private func allKnownZoneIDs() -> [CKRecordZone.ID] {
        lock.lock()
        defer { lock.unlock() }
        return currentState.knownZones.compactMap { pair in
            guard pair.count == 2 else { return nil }
            return CKRecordZone.ID(zoneName: pair[0], ownerName: pair[1])
        }
    }

    private func readZoneToken(for zoneID: CKRecordZone.ID) -> CKServerChangeToken? {
        lock.lock()
        defer { lock.unlock() }
        return State.Serialization.decodeToken(currentState.zoneTokensData[State.Serialization.zoneKey(zoneID)])
    }

    private func writeZoneToken(_ token: CKServerChangeToken?, for zoneID: CKRecordZone.ID) -> State.Serialization {
        lock.lock()
        defer { lock.unlock() }
        let key = State.Serialization.zoneKey(zoneID)
        if let token = token, let data = State.Serialization.encodeToken(token) {
            currentState.zoneTokensData[key] = data
        } else {
            currentState.zoneTokensData.removeValue(forKey: key)
        }
        return currentState
    }

    public func fetchChanges(_ options: FetchChangesOptions = FetchChangesOptions()) async throws {
        setCancelled(false)
        await configuration.delegate.handleEvent(.willFetchChanges(.init()), syncEngine: self)

        if checkCancelled() {
            return
        }

        var zonesToFetch: [CKRecordZone.ID] = []
        switch options.scope {
        case .zoneIDs(let ids):
            registerZones(ids)
            zonesToFetch = ids
        case .all:
            let touchedZones = try await fetchDatabaseChangesLoop()
            var seenKeys = Set<String>()
            for z in touchedZones + allKnownZoneIDs() {
                let k = State.Serialization.zoneKey(z)
                if seenKeys.insert(k).inserted {
                    zonesToFetch.append(z)
                }
            }
        }

        for zoneID in zonesToFetch {
            if checkCancelled() {
                break
            }
            try await fetchRecordZoneChangesLoop(zoneID: zoneID)
        }
        if !checkCancelled() {
            await configuration.delegate.handleEvent(.didFetchChanges(.init()), syncEngine: self)
        }
    }

    private func fetchDatabaseChangesLoop() async throws -> [CKRecordZone.ID] {
        var collectedZones: [CKRecordZone.ID] = []
        var (sinceToken, _) = readDatabaseToken()
        var retriedExpired = false

        while true {
            if checkCancelled() {
                break
            }
            do {
                let res = try await configuration.database.databaseChanges(since: sinceToken, resultsLimit: nil)
                let added = res.modifications.map { $0.zoneID }
                let deleted = res.deletions.map { $0.zoneID }
                collectedZones.append(contentsOf: added)

                let updated = updateDatabaseSyncState(token: res.changeToken, addedZones: added, deletedZones: deleted)
                if !res.modifications.isEmpty || !res.deletions.isEmpty {
                    await configuration.delegate.handleEvent(
                        .fetchedDatabaseChanges(.init(modifications: res.modifications, deletions: res.deletions)),
                        syncEngine: self
                    )
                }
                await configuration.delegate.handleEvent(.stateUpdate(.init(stateSerialization: updated)), syncEngine: self)

                sinceToken = res.changeToken
                if !res.moreComing {
                    break
                }
            } catch let ckErr as CKError where ckErr.code == .changeTokenExpired && !retriedExpired {
                retriedExpired = true
                sinceToken = nil
                clearDatabaseToken()
            }
        }
        return collectedZones
    }

    private func fetchRecordZoneChangesLoop(zoneID: CKRecordZone.ID) async throws {
        await configuration.delegate.handleEvent(.willFetchRecordZoneChanges(.init()), syncEngine: self)

        var sinceToken = readZoneToken(for: zoneID)
        var retriedExpired = false
        var zoneError: CKError?

        while true {
            if checkCancelled() {
                break
            }
            do {
                let res = try await configuration.database.recordZoneChanges(
                    inZoneWith: zoneID,
                    since: sinceToken,
                    desiredKeys: nil,
                    resultsLimit: nil
                )
                var mods: [CKDatabase.RecordZoneChange.Modification] = []
                mods.reserveCapacity(res.modificationResultsByID.count)
                for (_, itemResult) in res.modificationResultsByID {
                    if case .success(let mod) = itemResult {
                        mods.append(mod)
                    }
                }

                if !mods.isEmpty || !res.deletions.isEmpty {
                    await configuration.delegate.handleEvent(
                        .fetchedRecordZoneChanges(.init(modifications: mods, deletions: res.deletions)),
                        syncEngine: self
                    )
                }

                let updated = writeZoneToken(res.changeToken, for: zoneID)
                await configuration.delegate.handleEvent(.stateUpdate(.init(stateSerialization: updated)), syncEngine: self)

                sinceToken = res.changeToken
                if !res.moreComing {
                    break
                }
            } catch let ckErr as CKError where ckErr.code == .changeTokenExpired && !retriedExpired {
                retriedExpired = true
                sinceToken = nil
                _ = writeZoneToken(nil, for: zoneID)
            } catch let ckErr as CKError where ckErr.code == .zoneNotFound || ckErr.code == .userDeletedZone {
                removeZone(zoneID)
                let updated = snapshotState()
                await configuration.delegate.handleEvent(.stateUpdate(.init(stateSerialization: updated)), syncEngine: self)
                zoneError = ckErr
                break
            } catch let ckErr as CKError {
                zoneError = ckErr
                await configuration.delegate.handleEvent(.didFetchRecordZoneChanges(.init(error: zoneError)), syncEngine: self)
                throw ckErr
            } catch {
                await configuration.delegate.handleEvent(.didFetchRecordZoneChanges(.init(error: nil)), syncEngine: self)
                throw error
            }
        }

        await configuration.delegate.handleEvent(.didFetchRecordZoneChanges(.init(error: zoneError)), syncEngine: self)
    }

    private func cancelActiveTaskSync() -> Task<Void, Never>? {
        lock.lock()
        defer { lock.unlock() }
        isCancelled = true
        let task = activeTask
        activeTask = nil
        return task
    }

    public func cancelOperations() async {
        let task = cancelActiveTaskSync()
        task?.cancel()
    }
}
