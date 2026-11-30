import AppKit
import Foundation
import SwiftUI
import Testing
import TopNotyCore

@testable import Tray

@MainActor
@Suite struct TrayStoreTests {
    private let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrayTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func makeFile(_ name: String, in dir: URL? = nil, bytes: Int = 4) throws -> URL {
        let url = (dir ?? root).appendingPathComponent(name)
        try Data(repeating: 0x41, count: bytes).write(to: url)
        return url
    }

    private func makeStore() -> TrayStore {
        TrayStore(directory: root.appendingPathComponent("support", isDirectory: true))
    }

    @Test func saveRoundTrip() throws {
        let file = try makeFile("a.pdf", bytes: 2048)
        let store = makeStore()
        #expect(store.add([file]) == 1)
        let reloaded = makeStore()
        #expect(reloaded.items.count == 1)
        #expect(reloaded.items[0].name == "a.pdf")
        #expect(reloaded.items[0].kindLabel == "PDF")
        #expect(reloaded.items[0].byteCount == 2048)
        #expect(reloaded.url(for: reloaded.items[0].id)?.lastPathComponent == "a.pdf")
        #expect(store.lastError == nil)
    }

    @Test func capsAtTwentyItems() throws {
        let store = makeStore()
        let files = try (0..<25).map { try makeFile("f\($0).txt") }
        #expect(store.add(files) == 20)
        #expect(store.items.count == TrayStore.maxItems)
        #expect(store.isFull)
        #expect(store.add([try makeFile("extra.txt")]) == 0)
        #expect(makeStore().items.count == 20)
    }

    @Test func dropsItemsWhoseOriginalIsGone() throws {
        let keep = try makeFile("keep.txt")
        let gone = try makeFile("gone.txt")
        let store = makeStore()
        store.add([keep, gone])
        try FileManager.default.removeItem(at: gone)
        let reloaded = makeStore()
        #expect(reloaded.items.map(\.name) == ["keep.txt"])
        #expect(makeStore().items.map(\.name) == ["keep.txt"])
    }

    @Test func followsRenamedOriginal() throws {
        let file = try makeFile("old.txt")
        let store = makeStore()
        store.add([file])
        let renamed = root.appendingPathComponent("new.txt")
        try FileManager.default.moveItem(at: file, to: renamed)
        let reloaded = makeStore()
        #expect(reloaded.items.map(\.name) == ["new.txt"])
    }

    @Test func ignoresDuplicates() throws {
        let file = try makeFile("a.txt")
        let store = makeStore()
        #expect(store.add([file, file]) == 1)
        #expect(store.add([file]) == 0)
        #expect(store.items.count == 1)
    }

    @Test func ignoresNonFileAndMissingURLs() throws {
        let store = makeStore()
        let web = try #require(URL(string: "https://example.com/a.png"))
        let missing = root.appendingPathComponent("nope.txt")
        #expect(store.add([web, missing]) == 0)
        #expect(store.items.isEmpty)
    }

    @Test func removeKeepsOriginalFile() throws {
        let file = try makeFile("a.txt")
        let store = makeStore()
        store.add([file])
        store.remove(store.items[0].id)
        #expect(store.items.isEmpty)
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(makeStore().items.isEmpty)
    }

    @Test func corruptFileIsQuarantined() throws {
        let support = root.appendingPathComponent("support", isDirectory: true)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: support.appendingPathComponent(TrayStore.fileName))
        let store = TrayStore(directory: support)
        #expect(store.items.isEmpty)
        #expect(store.lastError != nil)
        #expect(
            FileManager.default.fileExists(
                atPath: support.appendingPathComponent("tray.corrupt.json").path))
    }

    @Test func staleBookmarkIsRenewedWithSameIdentity() throws {
        let file = try makeFile("a.txt")
        let old = TrayItem(bookmark: Data([1, 2, 3]), url: file)
        let renewed = TrayStore.renewed(old, at: file, isStale: true)
        #expect(renewed.id == old.id)
        #expect(renewed.addedAt == old.addedAt)
        #expect(renewed.bookmark != old.bookmark)
        var isStale = false
        let resolved = try URL(
            resolvingBookmarkData: renewed.bookmark, relativeTo: nil, bookmarkDataIsStale: &isStale)
        #expect(resolved.standardizedFileURL.path == file.standardizedFileURL.path)
        #expect(TrayStore.renewed(old, at: file, isStale: false) == old)
    }

    @Test func moduleReportsLiveActivityOnlyWhileFileDragging() {
        let module = TrayModule(store: makeStore())
        #expect(module.id == .tray)
        #expect(module.liveActivity == nil)
        module.applyFileDrag(true)
        #expect(module.liveActivity?.priority == LiveActivityPriority.trayDrag)
        #expect(module.liveActivity?.priority == 300)
        #expect(module.liveActivity?.showsRing == true)
        module.applyFileDrag(false)
        #expect(module.liveActivity == nil)
    }

    @Test func airDropSymbolExists() {
        #expect(
            NSImage(systemSymbolName: TrayModule.airDropSymbol, accessibilityDescription: nil)
                != nil)
    }
}

@Suite struct DragSessionTests {
    @Test func raisesOnlyForNewFileDrag() {
        var session = DragSession(baseline: 5)
        session.dragged(changeCount: 5, hasFileURLs: true)
        #expect(!session.isFileDrag)
        session.dragged(changeCount: 6, hasFileURLs: false)
        #expect(!session.isFileDrag)
        session.dragged(changeCount: 6, hasFileURLs: true)
        #expect(session.isFileDrag)
    }

    @Test func releaseClearsAndRebases() {
        var session = DragSession(baseline: 5)
        session.dragged(changeCount: 6, hasFileURLs: true)
        session.released(changeCount: 6)
        #expect(!session.isFileDrag)
        session.dragged(changeCount: 6, hasFileURLs: true)
        #expect(!session.isFileDrag)
    }
}
