import Foundation
import MKCore
import MKCoreAdapters
import Synchronization
import UIKit
import XCTest

@MainActor
final class M3UpgradeSeedTests: XCTestCase {
    func testSeedLegacyFake() async throws {
        XCTAssertEqual(coreVersion(), "0.2.0")
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["MK_UPGRADE_ROOT"])
        guard path.hasPrefix("/") else { throw SeedFailure.invalidScratchPath }
        let root = URL(fileURLWithPath: path, isDirectory: true)
        let data = root.appending(path: "core", directoryHint: .isDirectory)
        let cache = root.appending(path: "cache", directoryHint: .isDirectory)
        let receipt = root.appending(path: "seed.json")
        let source = root.appending(path: "m3-upgrade.pdf")
        guard
            [data, cache, receipt, source].allSatisfy({
                !FileManager.default.fileExists(atPath: $0.path)
            })
        else {
            throw SeedFailure.scratchStateAlreadyExists
        }

        let secrets = LegacyUpgradeSecrets()
        let core = try await openCore(
            config: CoreConfig(
                dataDir: data.path,
                cacheDir: cache.path,
                device: DeviceProfile(maxThreads: 2, memoryBudgetMb: 256, embedBatchSize: 8),
                fake: FakeOptions(scenario: "default", speed: 4, persist: true)
            ),
            secretStore: secrets,
            backgroundScheduler: ForegroundOnlyScheduler(),
            sourceResolver: BookmarkSourceResolver()
        )
        let jobs = core.jobs()
        try await jobs.enterForeground()
        let groups = try await core.groups().listGroups()
        let group = try XCTUnwrap(groups.first(where: \.isDefault))

        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 300))
        let pdf = renderer.pdfData { context in
            context.beginPage()
            ("M3 Fake upgrade fixture" as NSString).draw(at: CGPoint(x: 30, y: 40), withAttributes: [:])
        }
        try pdf.write(to: source, options: .atomic)
        let documents = core.documents()
        let importID = try await documents.importFiles(
            files: [PickerFileSource(url: source)], groupId: group.id)
        try await verifyComplete(jobs, id: importID)
        guard case .import(let items) = try await jobs.jobResult(id: importID) else {
            throw SeedFailure.expectedImport
        }
        XCTAssertEqual(items.count, 1)
        let imported = try XCTUnwrap(items.first)
        XCTAssertEqual(imported.outcome.status.code, 20000)
        let documentID = try XCTUnwrap(imported.outcome.docId)
        let document = try await documents.getDocument(id: documentID)
        let savedPDF = try await documents.pdfFilePath(id: documentID)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: savedPDF)), pdf)

        let libraries = core.libraries()
        let membership = try await libraries.createLibrary(
            name: "M3 Fake Upgrade", selection: [.document(id: documentID)]
        )
        if let download = membership.downloadJob { try await verifyComplete(jobs, id: download) }
        if let embedding = membership.embedJob { try await verifyComplete(jobs, id: embedding) }
        let library = try await libraries.getLibrary(id: membership.library.id)
        XCTAssertEqual(library.members.map(\.docId), [documentID])
        XCTAssertEqual(library.summary.status.status.code, 20000)

        let question = "什么是混合检索？"
        let search = try await core.search().search(libraryId: library.summary.id, query: question, limit: 5)
        XCTAssertTrue(search.hits.contains(where: { $0.docId == documentID }))

        let providers = core.providers()
        let provider = try await providers.createCustomProvider(
            input: CustomProviderInput(
                name: "M3 Legacy Vendor", apiFormat: .openAi, baseUrl: "https://m3-fake.example.invalid/v1"
            ))
        let model = try await providers.addModel(
            id: provider.id,
            input: ChatModelInput(
                name: "m3-legacy-chat-model", contextWindow: 8192, maxOutput: 2048
            ))
        let selected = ModelRef(providerId: provider.id, modelId: model.id)
        let syntheticKey = "m3-legacy-synthetic-key"
        try await providers.setApiKey(id: provider.id, key: syntheticKey)
        XCTAssertTrue(secrets.get(key: "mk.provider.\(provider.id)") == syntheticKey)
        try await providers.setDefaultModel(model: selected)
        let savedDefault = try await providers.defaultModel()
        XCTAssertEqual(savedDefault, selected)
        try await providers.acknowledgePrivacyNotice()
        let acknowledged = try await providers.privacyNoticeAcknowledged()
        XCTAssertTrue(acknowledged)

        let chats = core.chats()
        let summary = try await chats.createChat(libraryId: library.summary.id, model: nil)
        XCTAssertEqual(summary.model, selected)
        let answer = try await chats.ask(id: summary.id, question: question)
        var finished: [Turn] = []
        for try await event in answer.events() {
            if case .finished(let turn) = event { finished.append(turn) }
        }
        XCTAssertEqual(finished.count, 1)
        let turn = try XCTUnwrap(finished.first)
        XCTAssertEqual(turn.status.status.code, 20000)
        XCTAssertEqual(turn.model, selected)
        XCTAssertFalse(turn.answer.isEmpty)
        let citation = try XCTUnwrap(turn.citations.first(where: { $0.source?.docId == documentID }))
        let hit = try XCTUnwrap(citation.source)
        let history = try await chats.getChat(id: summary.id)
        XCTAssertEqual(history.turns, [turn])

        let evidence = SeedEvidence(
            documentID: documentID, documentName: document.name, libraryID: library.summary.id,
            searchID: search.searchId, chatID: summary.id, turnID: turn.id,
            question: turn.question, answer: turn.answer,
            citationIndex: citation.index, citationDocumentID: hit.docId,
            citationPage: hit.location.page, citationSnippet: hit.snippet,
            providerID: provider.id, modelID: model.id, providerBaseURL: provider.baseUrl,
            modelName: model.name, privacyAcknowledged: acknowledged
        )
        try JSONEncoder().encode(evidence).write(to: receipt, options: .atomic)
    }

    private func verifyComplete(_ jobs: JobService, id: String) async throws {
        for try await _ in jobs.watchJob(id: id).events() {}
        let job = try await jobs.getJob(id: id)
        XCTAssertEqual(job.state.status.code, 20000)
    }
}

private struct SeedEvidence: Encodable {
    let schemaVersion = 1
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
}

private enum SeedFailure: Error {
    case invalidScratchPath
    case scratchStateAlreadyExists
    case expectedImport
}

private final class LegacyUpgradeSecrets: SecretStore {
    private let values = Mutex<[String: String]>([:])

    func get(key: String) -> String? { values.withLock { $0[key] } }
    func set(key: String, value: String) { values.withLock { $0[key] = value } }
    func delete(key: String) { values.withLock { $0[key] = nil } }
    func listKeys() -> [String] { values.withLock { Array($0.keys) } }
}
