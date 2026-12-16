import Foundation
import MKCore
import MKCoreAdapters
import Synchronization
import XCTest

private struct LegacyEvidence: Decodable {
    let schemaVersion: Int
    let documentID: String
    let documentName: String
    let libraryID: String
    let searchID: String
    let chatID: String
    let turnID: String
    let question: String
    let answer: String
    let citationIndex: Int32
    let citationDocumentID: String
    let citationPage: Int32
    let citationSnippet: String
    let providerID: String
    let modelID: String
    let providerBaseURL: String
    let modelName: String
    let privacyAcknowledged: Bool

    var model: ModelRef { ModelRef(providerId: providerID, modelId: modelID) }
}

@MainActor
final class M3UpgradeVerifyTests: XCTestCase {
    private let editedDefault = ModelRef(providerId: "provider-anthropic", modelId: "claude-sonnet")

    func testFailedImportRetainsExport() async throws {
        let root = try scratchRoot()
        let proof = try evidence(in: root)
        let core = try await open(in: root, scenario: "default")
        let source = export(in: root)
        let original = try Data(contentsOf: source)
        XCTAssertNil(original.range(of: Data(UpgradeCredentials.legacyKey.utf8)))
        XCTAssertNil(original.range(of: Data("has_api_key".utf8)))

        // Block the atomic write after the real export has been decoded and resolved.
        let destination = root.appending(path: "Providers-fake/providers.json")
        let chats = UpgradeChats(core.chats(), blockWriteAt: destination)
        let keys = UpgradeCredentials(legacyProvider: proof.providerID)
        do {
            _ = try await load(chats, keys: keys, in: root)
            XCTFail("Expected configuration write to fail")
        } catch CoreError.Failure(let status) {
            XCTAssertEqual(status.code, 50001)
            XCTAssertTrue(status.retryable)
        }
        XCTAssertTrue(chats.blockedWrite)
        XCTAssertEqual(try Data(contentsOf: source), original)
        let counts = await keys.counts
        XCTAssertEqual(counts, [0, 0, 0])
        _ = try await verifyHistory(core, proof, in: root)
        try original.write(to: root.appending(path: "m3-export-copy.json"), options: .atomic)
        try FileManager.default.removeItem(at: destination)
        print("M3_UPGRADE_WRITE_FAILURE_OK")
    }

    func testRecoverUpgrade() async throws {
        let root = try scratchRoot()
        let proof = try evidence(in: root)
        let core = try await open(in: root, scenario: "default")
        let source = export(in: root)
        let original = try Data(contentsOf: root.appending(path: "m3-export-copy.json"))
        XCTAssertEqual(try Data(contentsOf: source), original)
        let chats = UpgradeChats(core.chats())
        let keys = UpgradeCredentials(legacyProvider: proof.providerID)
        let store = try await load(chats, keys: keys, in: root)

        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(store.defaultModel, proof.model)
        let provider = try XCTUnwrap(store.providers.first { $0.id == proof.providerID })
        XCTAssertEqual(provider.kind, .custom)
        XCTAssertEqual(provider.baseUrl, proof.providerBaseURL)
        XCTAssertEqual(provider.apiFormat, .openAi)
        let model = try XCTUnwrap(store.model(proof.model))
        XCTAssertEqual(model.name, proof.modelName)
        XCTAssertEqual(model.contextWindow, 8192)
        XCTAssertEqual(model.maxOutput, 2048)
        XCTAssertTrue(store.configured.isEmpty)

        let before = try await verifyHistory(core, proof, in: root)
        let probe = try await store.testConnection(
            providerID: provider.id,
            target: ChatTarget(
                baseUrl: proof.providerBaseURL, apiFormat: provider.apiFormat, modelName: model.name),
            key: nil
        )
        XCTAssertEqual(probe.status.code, 40101)
        XCTAssertNil(probe.latencyMs)
        do {
            _ = try await store.send(chat: before.summary, request: .question("M3 blocked legacy key check"))
            XCTFail("Expected the migrated provider to require a new key")
        } catch CoreError.Failure(let status) {
            XCTAssertEqual(status.code, 40101)
        }
        let after = try await core.chats().getChat(id: proof.chatID)
        XCTAssertEqual(after, before)
        let counts = await keys.counts
        XCTAssertEqual(counts, [0, 0, 0])
        XCTAssertEqual(chats.requestCount, 0)

        try store.setDefaultModel(editedDefault)
        // Reproduce the export still being present after configuration was committed.
        try original.write(to: source, options: .atomic)
        print("M3_UPGRADE_RECOVERY_OK")
    }

    func testReopenDoesNotReimport() async throws {
        let root = try scratchRoot()
        let proof = try evidence(in: root)
        let core = try await open(in: root, scenario: "default")
        let source = export(in: root)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        let keys = UpgradeCredentials(legacyProvider: proof.providerID)
        let reopened = try await load(core.chats(), keys: keys, in: root)
        XCTAssertEqual(reopened.defaultModel, editedDefault)
        XCTAssertEqual(reopened.providers.filter { $0.id == proof.providerID }.count, 1)
        XCTAssertTrue(reopened.configured.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        _ = try await verifyHistory(core, proof, in: root)
        let counts = await keys.counts
        XCTAssertEqual(counts, [0, 0, 0])
        print("M3_UPGRADE_REOPEN_OK")
    }

    func testFreshInstall() async throws {
        let root = try scratchRoot().appending(path: "fresh", directoryHint: .isDirectory)
        let core = try await open(in: root, scenario: "empty")
        let keys = UpgradeCredentials(legacyProvider: "synthetic-fresh")
        let store = try await load(core.chats(), keys: keys, in: root, scenario: "empty")
        XCTAssertNil(store.defaultModel)
        XCTAssertTrue(store.configured.isEmpty)
        XCTAssertFalse(store.providers.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: export(in: root).path))
        let acknowledged = try await core.chats().privacyNoticeAcknowledged()
        XCTAssertFalse(acknowledged)
        let history = try await core.history().listHistory(page: PageRequest(cursor: nil, limit: 20))
        XCTAssertTrue(history.items.isEmpty)
        let counts = await keys.counts
        XCTAssertEqual(counts, [0, 0, 0])
        print("M3_UPGRADE_FRESH_OK")
    }

    private func scratchRoot() throws -> URL {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["MK_UPGRADE_ROOT"])
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private func evidence(in root: URL) throws -> LegacyEvidence {
        let proof = try JSONDecoder().decode(
            LegacyEvidence.self, from: Data(contentsOf: root.appending(path: "seed.json"))
        )
        XCTAssertEqual(proof.schemaVersion, 1)
        XCTAssertTrue(proof.privacyAcknowledged)
        return proof
    }

    private func export(in root: URL) -> URL {
        root.appending(path: "core/provider-export-v1.json")
    }

    private func open(in root: URL, scenario: String) async throws -> Core {
        XCTAssertEqual(coreVersion(), "0.3.0")
        let data = root.appending(path: "core", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        return try await openCore(
            config: CoreConfig(
                dataDir: data.path,
                cacheDir: root.appending(path: "cache").path,
                device: DeviceProfile(maxThreads: 2, memoryBudgetMb: 256, embedBatchSize: 8),
                fake: FakeOptions(scenario: scenario, speed: 4, persist: true)
            ),
            backgroundScheduler: ForegroundOnlyScheduler(),
            sourceResolver: BookmarkSourceResolver()
        )
    }

    private func load(
        _ chats: any ChatServiceProtocol, keys: UpgradeCredentials, in root: URL, scenario: String = "default"
    ) async throws -> ProviderStore {
        try await ProviderStore(
            chats: chats, credentials: keys,
            scope: .fake(dataDirectory: root.appending(path: "core"), scenario: scenario), root: root
        )
    }

    private func verifyHistory(_ core: Core, _ proof: LegacyEvidence, in root: URL) async throws -> ChatDetail
    {
        let document = try await core.documents().getDocument(id: proof.documentID)
        XCTAssertEqual(document.id, proof.documentID)
        XCTAssertEqual(document.name, proof.documentName)
        let copyPath = try await core.documents().pdfFilePath(id: proof.documentID)
        XCTAssertEqual(
            try Data(contentsOf: URL(fileURLWithPath: copyPath)),
            try Data(contentsOf: root.appending(path: "m3-upgrade.pdf"))
        )
        let search = try await core.history().getSearch(id: proof.searchID)
        XCTAssertEqual(search.summary.id, proof.searchID)
        XCTAssertEqual(search.summary.query, proof.question)
        XCTAssertTrue(search.hits.contains { $0?.docId == proof.documentID })

        let chat = try await core.chats().getChat(id: proof.chatID)
        XCTAssertEqual(chat.summary.id, proof.chatID)
        XCTAssertEqual(chat.summary.libraryId, proof.libraryID)
        XCTAssertEqual(chat.summary.model, proof.model)
        XCTAssertEqual(chat.turns.map(\.id), [proof.turnID])
        let turn = try XCTUnwrap(chat.turns.last)
        XCTAssertEqual(turn.question, proof.question)
        XCTAssertEqual(turn.answer, proof.answer)
        XCTAssertEqual(turn.model, proof.model)
        XCTAssertEqual(turn.status.status.code, 20000)
        let citation = try XCTUnwrap(turn.citations.first { $0.index == proof.citationIndex })
        let hit = try XCTUnwrap(citation.source)
        XCTAssertEqual(hit.docId, proof.citationDocumentID)
        XCTAssertEqual(hit.location.page, proof.citationPage)
        XCTAssertEqual(hit.snippet, proof.citationSnippet)
        let acknowledged = try await core.chats().privacyNoticeAcknowledged()
        XCTAssertEqual(acknowledged, proof.privacyAcknowledged)
        return chat
    }
}

private actor UpgradeCredentials: ProviderCredentials {
    static let legacyKey = "m3-legacy-synthetic-key"

    private var items: [String: String]
    private(set) var counts = [0, 0, 0]

    init(legacyProvider: String) {
        items = ["mk.provider." + legacyProvider: Self.legacyKey]
    }

    func get(key: String) -> String? {
        counts[0] += 1
        return items[key]
    }
    func set(key: String, value: String) {
        counts[1] += 1
        items[key] = value
    }
    func delete(key: String) {
        counts[2] += 1
        items[key] = nil
    }
}

private final class UpgradeChats: ChatServiceProtocol {
    private let service: any ChatServiceProtocol
    private let blockWriteAt: Mutex<URL?>
    private let didBlockWrite = Mutex(false)
    private let requests = Mutex(0)

    var blockedWrite: Bool { didBlockWrite.withLock { $0 } }
    var requestCount: Int { requests.withLock { $0 } }

    init(_ service: any ChatServiceProtocol, blockWriteAt: URL? = nil) {
        self.service = service
        self.blockWriteAt = Mutex(blockWriteAt)
    }

    func fitsRag(contextWindow: Int32, maxOutput: Int32) throws -> Bool {
        try blockWriteAt.withLock { pending in
            if let destination = pending {
                try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
                pending = nil
                didBlockWrite.withLock { $0 = true }
            }
        }
        return try service.fitsRag(contextWindow: contextWindow, maxOutput: maxOutput)
    }

    func ask(id: String, question: String, config: ChatConfig, apiKey: String) async throws -> AnswerStream {
        requests.withLock { $0 += 1 }
        return try await service.ask(id: id, question: question, config: config, apiKey: apiKey)
    }

    func retryLast(id: String, config: ChatConfig, apiKey: String) async throws -> AnswerStream {
        requests.withLock { $0 += 1 }
        return try await service.retryLast(id: id, config: config, apiKey: apiKey)
    }

    func testConnection(target: ChatTarget, apiKey: String) async throws -> ConnectionTestResult {
        requests.withLock { $0 += 1 }
        return try await service.testConnection(target: target, apiKey: apiKey)
    }

    func createChat(libraryId: String, model: ModelRef) async throws -> ChatSummary {
        try await service.createChat(libraryId: libraryId, model: model)
    }

    func switchModel(id: String, model: ModelRef) async throws -> ChatSummary {
        try await service.switchModel(id: id, model: model)
    }

    func acknowledgePrivacyNotice() async throws { try await service.acknowledgePrivacyNotice() }
    func privacyNoticeAcknowledged() async throws -> Bool { try await service.privacyNoticeAcknowledged() }
    func getChat(id: String) async throws -> ChatDetail { try await service.getChat(id: id) }
    func watchActiveTurn(id: String) async throws -> AnswerStream? {
        try await service.watchActiveTurn(id: id)
    }
    func stop(id: String) async throws { try await service.stop(id: id) }
    func renameChat(id: String, title: String) async throws -> ChatSummary {
        try await service.renameChat(id: id, title: title)
    }
}
