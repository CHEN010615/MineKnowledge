// Simulator-only entry point in a disposable build of the real scheme.
// The production app has its own Core. One process may open exactly one Core.
import Foundation
import MKCore
import MKRealCoreAdapters
import SwiftUI

private struct CheckFailed: Error { let line: Int }

private struct LockedCredentials: ProviderCredentials {
    func get(key: String) async throws -> String? {
        throw CoreError.Failure(status: Status(code: 50302, retryable: true))
    }
    func set(key: String, value: String) async throws { preconditionFailure("Unexpected credential write") }
    func delete(key: String) async throws { preconditionFailure("Unexpected credential deletion") }
}

private func fixtureKey(_ base: String, _ name: String) -> String {
    "m3-\(URL(string: base)!.port!)-\(name)"
}

private func check(_ value: Bool, line: Int = #line) throws {
    if !value { throw CheckFailed(line: line) }
}

private func status(_ actual: UInt32, _ expected: UInt32, line: Int = #line) throws {
    if actual != expected {
        print("M3 status \(actual), expected \(expected)")
        throw CheckFailed(line: line)
    }
}

@main
struct Scenario: App {
    var body: some Scene {
        WindowGroup {
            Text("MineKnowledge").task {
                let stage = CommandLine.arguments[1]
                do {
                    try await run(stage)
                    print("M3 PASS \(stage)")
                    exit(0)
                } catch CoreError.Failure(let result) {
                    print("M3 Core \(result.code)")
                } catch let failure as CheckFailed {
                    print("M3 assertion at line \(failure.line)")
                } catch {
                    print("M3 failure \(type(of: error))")
                }
                exit(1)
            }
        }
    }

    private func run(_ stage: String) async throws {
        try check(coreVersion() == "0.3.0")
        let root = URL.applicationSupportDirectory
        let data = try CoreDirectories.real.prepareData(in: root)
        let core = try await openCore(
            config: CoreConfig(
                dataDir: data.path, cacheDir: URL.cachesDirectory.path,
                device: DeviceProfile(maxThreads: 4, memoryBudgetMb: 512, embedBatchSize: 16),
                fake: nil
            ),
            backgroundScheduler: ForegroundOnlyScheduler(), sourceResolver: BookmarkSourceResolver()
        )
        try await core.jobs().enterForeground()
        let store = try await ProviderStore(
            chats: core.chats(), credentials: KeychainSecretStore(service: "com.mineknowledge.m3"),
            scope: .real, root: root
        )
        if stage == "offline" {
            try await reopen(core, store)
            return
        }
        let base = CommandLine.arguments[2]
        let isOpenAI = stage == "openai"
        if isOpenAI {
            try check(store.defaultModel == nil)
            try check(!(try await core.chats().privacyNoticeAcknowledged()))
            try await prepare(core)
        }
        let libraries = try await core.libraries().listLibraries()
        try check(libraries.count == 1)
        let library = libraries[0].id
        let result = try await core.search().search(libraryId: library, query: "向量检索", limit: 10)
        try check(result.coverage.totalDocs == 2 && result.coverage.semanticDocs == 2)
        try check(result.hits.contains { !$0.highlights.isEmpty && $0.snippet.contains("向量检索") })
        print("M3 semantic and lexical retrieval OK")
        let probe = ChatTarget(
            baseUrl: base + (isOpenAI ? "/probe/v1" : "/probe"),
            apiFormat: isOpenAI ? .openAi : .anthropic, modelName: "probe"
        )
        let reply = try await store.testConnection(
            providerID: nil, target: probe, key: fixtureKey(base, "probe"))
        try status(reply.status.code, 20000)
        try check(reply.latencyMs != nil)
        print("M3 probe OK")
        let chat = try await conversation(core, store, library, base, isOpenAI)
        if !isOpenAI {
            try await verifyLocked(core, chat.id)
            try await deletionAndSwitch(core, chat, result)
        }
    }

    private func wait(_ id: String, _ core: Core) async throws {
        for try await _ in core.jobs().watchJob(id: id).events() {}
        let info = try await core.jobs().getJob(id: id)
        print("M3 job \(info.state.status.code)")
        try status(info.state.status.code, 20000)
    }

    private func prepare(_ core: Core) async throws {
        let groups = try await core.groups().listGroups()
        let group = groups.first { $0.isDefault }!
        try check(group.documentCount == 0)
        let dir = URL.documentsDirectory
        let files = ["text", "text", "encrypted", "textless"].map {
            PickerFileSource(url: dir.appending(path: "\($0).pdf"))
        }
        let docs = core.documents()
        let batch = try await docs.importFiles(files: files, groupId: group.id)
        try await wait(batch, core)
        guard case .import(let items) = try await core.jobs().jobResult(id: batch) else {
            throw CheckFailed(line: #line)
        }
        try check(items.map { $0.outcome.status.code } == [20000, 20800, 42201, 42202])
        let text = items[0].outcome.docId!
        try check(items[1].outcome.existingDocId == text)
        let folder = PickerFolderSource(url: dir.appending(path: "folder"))
        let tree = try await docs.importFolder(folder: folder, groupId: group.id)
        try await wait(tree, core)
        guard case .import(let members) = try await core.jobs().jobResult(id: tree) else {
            throw CheckFailed(line: #line)
        }
        try check(members.count == 1 && members[0].relativePath == "sub/sample.pdf")
        try status(members[0].outcome.status.code, 20000)
        let article = members[0].outcome.docId!
        print("M3 imports OK")
        let change = try await core.libraries().createLibrary(
            name: "M3", selection: [.document(id: article), .document(id: text)]
        )
        if let download = change.downloadJob { try await wait(download, core) }
        try await wait(change.embedJob!, core)
        let ready = try await core.libraries().getLibrary(id: change.library.id)
        try status(ready.summary.status.status.code, 20000)
    }

    private func finish(_ stream: AnswerStream, _ code: UInt32) async throws -> Turn {
        var turns: [Turn] = []
        for try await event in stream.events() {
            switch event {
            case .delta:
                if code == 49900 { stream.cancel() }
            case .finished(let turn):
                turns.append(turn)
            default: break
            }
        }
        try check(turns.count == 1)
        try status(turns[0].status.status.code, code)
        if code == 20000 {
            try check(turns[0].answer.contains("模拟回答") && !turns[0].citations.isEmpty)
        }
        return turns[0]
    }

    private func blocked(
        _ store: ProviderStore, _ chat: ChatSummary, _ request: ConversationRequest, _ code: UInt32
    ) async throws {
        do {
            _ = try await store.send(chat: chat, request: request)
            throw CheckFailed(line: #line)
        } catch CoreError.Failure(let error) {
            try status(error.code, code)
            try check(error.retryable == (code == 50302))
        }
    }

    private func verifyLocked(_ core: Core, _ id: String) async throws {
        let locked = try await ProviderStore(
            chats: core.chats(), credentials: LockedCredentials(), scope: .real,
            root: URL.applicationSupportDirectory
        )
        let before = try await core.chats().getChat(id: id)
        try await blocked(locked, before.summary, .question("向量检索"), 50302)
        try check(try await core.chats().getChat(id: id) == before)
        print("M3 unavailable credentials 50302, history intact")
    }

    private func conversation(
        _ core: Core, _ store: ProviderStore, _ library: String, _ base: String, _ openAI: Bool
    ) async throws -> ChatSummary {
        let first: ApiFormat = openAI ? .openAi : .anthropic
        let second: ApiFormat = openAI ? .anthropic : .openAi
        let prefix = openAI ? "OA" : "AN"
        func url(_ target: String, _ format: ApiFormat) -> String {
            base + "/" + target + (format == .openAi ? "/v1" : "")
        }
        func add(_ name: String, _ format: ApiFormat) async throws -> Provider {
            try await store.saveConnection(
                id: nil, name: prefix + name, baseUrl: url(name, format), apiFormat: format,
                firstModel: "model-" + name, key: fixtureKey(base, name)
            )
        }
        let a = try await add("a", first)
        let b = try await add("b", second)
        let ra = ModelRef(providerId: a.id, modelId: a.models[0].id)
        let rb = ModelRef(providerId: b.id, modelId: b.models[0].id)
        try store.setDefaultModel(ra)
        let chat = try await store.createChat(libraryID: library, model: nil)
        try check(chat.model == ra)
        let question = ConversationRequest.question("向量检索")
        if openAI {
            try await blocked(store, chat, question, 40302)
            try check(try await core.chats().getChat(id: chat.id).turns.isEmpty)
        }
        let initial = try await finish(
            store.send(chat: chat, request: question, acknowledgingPrivacy: openAI), 20000)
        try check(initial.model == ra)
        try store.setDefaultModel(rb)
        let next = try await finish(store.send(chat: chat, request: question), 20000)
        try check(next.model == ra)
        let failed = try await finish(store.send(chat: chat, request: question), 42900)
        let before = try await core.chats().getChat(id: chat.id)
        try check(before.turns.last == failed && before.turns.count == 3)

        let address = url("limit", first)
        let target = ChatTarget(baseUrl: address, apiFormat: first, modelName: "model-a")
        let unbound = try await store.testConnection(providerID: a.id, target: target, key: nil)
        try status(unbound.status.code, 40101)
        try check(unbound.latencyMs == nil)
        let moved = try await store.saveConnection(
            id: a.id, name: a.name, baseUrl: address, apiFormat: first, firstModel: nil, key: nil
        )
        try check(moved.id != a.id && !moved.hasApiKey)
        let missing = try await store.testConnection(providerID: moved.id, target: target, key: nil)
        try status(missing.status.code, 40101)
        try check(missing.latencyMs == nil)
        try await blocked(store, chat, .retryLast, 40402)
        try check(try await core.chats().getChat(id: chat.id).turns == before.turns)
        let selected = try await store.switchModel(chatID: chat.id, model: rb)
        let replacement = try await finish(store.send(chat: selected, request: .retryLast), 20000)
        try check(replacement.model == rb && replacement.id != failed.id)
        let after = try await core.chats().getChat(id: chat.id)
        try check(after.turns == [initial, next, replacement])
        print("M3 routing, 429, destination change and regeneration OK")

        let slow = try await add("slow", second)
        let slowChat = try await store.createChat(
            libraryID: library, model: ModelRef(providerId: slow.id, modelId: slow.models[0].id)
        )
        let stopped = try await finish(store.send(chat: slowChat, request: question), 49900)
        try check(stopped.answer.contains("模拟回答"))
        try await store.deleteProvider(id: slow.id)
        try await blocked(store, slowChat, .retryLast, 40402)
        try check(try await core.chats().getChat(id: slowChat.id).turns == [stopped])
        print("M3 cancellation and retained history OK")
        return selected
    }

    private struct Snapshot: Codable {
        let library, chat, search, provider, model: String
        let turns: [String]
        let hits: [String?]
        let citations: [[String?]]
    }

    private var snapshot: URL { URL.documentsDirectory.appending(path: "snapshot.json") }

    private func deletionAndSwitch(_ core: Core, _ chat: ChatSummary, _ result: SearchResult) async throws {
        let before = try await core.chats().getChat(id: chat.id)
        let document = before.turns[0].citations[0].source!.docId
        try check(result.hits.contains { $0.docId == document })
        func remaining(_ hit: Hit) -> String? { hit.docId == document ? nil : hit.docId }
        let stored = Snapshot(
            library: chat.libraryId!, chat: chat.id, search: result.searchId,
            provider: chat.model.providerId, model: chat.model.modelId,
            turns: before.turns.map(\.id), hits: result.hits.map(remaining),
            citations: before.turns.map { turn in turn.citations.map { remaining($0.source!) } }
        )
        try await core.documents().deleteDocuments(ids: [document])
        try await verifyHistory(core, stored)
        try JSONEncoder().encode(stored).write(to: snapshot)
        let models = core.embeddingModels()
        let old = try await models.currentModel()
        try check(old.isDefault && old.dimensions == 1024)
        let e5 = try await models.listModels().first { $0.dimensions == 384 }!
        let estimate = try await models.estimateSwitch(id: e5.id)
        try check(estimate.docsToEmbed == 1)
        try await wait(models.switchModel(id: e5.id), core)
        try check(try await models.currentModel().id == e5.id)
        print("M3 deleted source and model switch OK")
    }

    private func verifyHistory(_ core: Core, _ stored: Snapshot) async throws {
        let record = try await core.history().getSearch(id: stored.search)
        try check(record.hits.map { $0?.docId } == stored.hits)
        let detail = try await core.chats().getChat(id: stored.chat)
        try check(detail.turns.map(\.id) == stored.turns)
        try check(detail.turns.allSatisfy { $0.answer.contains("模拟回答") })
        let sources = detail.turns.map { turn in turn.citations.map { $0.source?.docId } }
        try check(sources == stored.citations)
    }

    private func reopen(_ core: Core, _ store: ProviderStore) async throws {
        let stored = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: snapshot))
        try await verifyLocked(core, stored.chat)
        try await verifyHistory(core, stored)
        let model = ModelRef(providerId: stored.provider, modelId: stored.model)
        try check(store.defaultModel == model && store.model(model) != nil)
        try check(store.configured.contains { $0.id == model.providerId && $0.hasApiKey })
        try check(try await core.chats().privacyNoticeAcknowledged())
        try check(try await core.embeddingModels().currentModel().dimensions == 384)
        let result = try await core.search().search(libraryId: stored.library, query: "PDF", limit: 10)
        try check(result.coverage.totalDocs == 1 && result.coverage.semanticDocs == 1)
        try check(!result.hits.isEmpty)
        print("M3 offline reopen, default, history and e5 coverage OK")
    }
}
