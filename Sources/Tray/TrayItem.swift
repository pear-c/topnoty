import Foundation
import UniformTypeIdentifiers

public struct TrayItem: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let bookmark: Data
    public var name: String
    public var kindLabel: String
    public var byteCount: Int64?
    public var isImage: Bool
    public let addedAt: Date

    public var meta: String {
        guard let byteCount else { return kindLabel }
        let size = ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
        return "\(kindLabel) · \(size)"
    }

    init(id: UUID = UUID(), bookmark: Data, url: URL, addedAt: Date = Date()) {
        self.id = id
        self.bookmark = bookmark
        self.addedAt = addedAt
        let described = Self.describe(url)
        name = described.name
        kindLabel = described.kindLabel
        byteCount = described.byteCount
        isImage = described.isImage
    }

    mutating func refresh(from url: URL) {
        let described = Self.describe(url)
        name = described.name
        kindLabel = described.kindLabel
        byteCount = described.byteCount
        isImage = described.isImage
    }

    private static func describe(_ url: URL) -> (
        name: String, kindLabel: String, byteCount: Int64?, isImage: Bool
    ) {
        let values = try? url.resourceValues(forKeys: [
            .isDirectoryKey, .fileSizeKey, .contentTypeKey,
        ])
        let isDirectory = values?.isDirectory ?? false
        let isImage = values?.contentType?.conforms(to: .image) ?? false
        let kindLabel: String
        if isDirectory {
            kindLabel = "폴더"
        } else if url.pathExtension.lowercased() == "md" {
            kindLabel = "Markdown"
        } else if !url.pathExtension.isEmpty {
            kindLabel = url.pathExtension.uppercased()
        } else {
            kindLabel = "파일"
        }
        let byteCount = isDirectory ? nil : values?.fileSize.map(Int64.init)
        return (url.lastPathComponent, kindLabel, byteCount, isImage)
    }
}
