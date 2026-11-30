import Foundation
import Observation
import os

@MainActor
@Observable
public final class TrayStore {
    public static let maxItems = 20
    public static let fileName = "tray.json"

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TopNoty", isDirectory: true)
    }

    private struct Snapshot: Codable {
        var version = 1
        var items: [TrayItem]
    }

    private static let logger = Logger(subsystem: "TopNoty", category: "Tray")

    public private(set) var items: [TrayItem] = []
    public private(set) var lastError: String?

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private var resolved: [UUID: URL] = [:]

    public var isFull: Bool { items.count >= Self.maxItems }

    public init(directory: URL = TrayStore.defaultDirectory) {
        fileURL = directory.appendingPathComponent(Self.fileName)
        reload()
    }

    public func url(for id: TrayItem.ID) -> URL? { resolved[id] }

    public var urls: [URL] { items.compactMap { resolved[$0.id] } }

    /// 실제로 추가된 개수. 파일 URL 이 아니거나, 이미 있거나, 상한을 넘은 항목은 세지 않는다.
    @discardableResult
    public func add(_ candidates: [URL]) -> Int {
        var added = 0
        var known = Set(resolved.values.map(\.path))
        for candidate in candidates where !isFull {
            let url = candidate.standardizedFileURL
            guard url.isFileURL, !known.contains(url.path),
                FileManager.default.fileExists(atPath: url.path)
            else { continue }
            do {
                let item = TrayItem(bookmark: try url.bookmarkData(), url: url)
                items.append(item)
                resolved[item.id] = url
                known.insert(url.path)
                added += 1
            } catch {
                Self.logger.error(
                    "bookmark failed: \(url.lastPathComponent, privacy: .public) \(error.localizedDescription, privacy: .public)"
                )
            }
        }
        if added > 0 { save() }
        return added
    }

    public func remove(_ id: TrayItem.ID) {
        guard items.contains(where: { $0.id == id }) else { return }
        items.removeAll { $0.id == id }
        resolved[id] = nil
        save()
    }

    /// 파일에서 다시 읽는다. 원본이 사라졌거나 휴지통으로 간 항목은 빼고 저장한다.
    public func reload() {
        lastError = nil
        guard let data = readFile() else { return }
        let snapshot: Snapshot
        do {
            snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        } catch {
            quarantineCorruptFile(error)
            return
        }
        var kept: [TrayItem] = []
        var urls: [UUID: URL] = [:]
        var seen = Set<String>()
        for var item in snapshot.items.prefix(Self.maxItems) {
            guard let url = resolve(item), seen.insert(url.path).inserted else { continue }
            item.refresh(from: url)
            kept.append(item)
            urls[item.id] = url
        }
        items = kept
        resolved = urls
        if kept != snapshot.items { save() }
    }

    private func readFile() -> Data? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            items = []
            resolved = [:]
            return nil
        }
        do {
            return try Data(contentsOf: fileURL)
        } catch {
            lastError = "보관함을 읽지 못했습니다: \(error.localizedDescription)"
            Self.logger.error("read failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func quarantineCorruptFile(_ error: Error) {
        let backup = fileURL.deletingLastPathComponent().appendingPathComponent("tray.corrupt.json")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.moveItem(at: fileURL, to: backup)
        items = []
        resolved = [:]
        lastError = "보관함 파일이 손상되어 비웠습니다"
        Self.logger.error("decode failed: \(error.localizedDescription, privacy: .public)")
    }

    private func resolve(_ item: TrayItem) -> URL? {
        var isStale = false
        guard
            let url = try? URL(
                resolvingBookmarkData: item.bookmark,
                options: [.withoutUI, .withoutMounting],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
        else { return nil }
        let standardized = url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: standardized.path),
            !standardized.pathComponents.contains(".Trash")
        else { return nil }
        return standardized
    }

    private func save() {
        let directory = fileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(Snapshot(items: items)).write(to: fileURL, options: .atomic)
            lastError = nil
        } catch {
            lastError = "보관함을 저장하지 못했습니다: \(error.localizedDescription)"
            Self.logger.error("save failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
