import Darwin
import Foundation
import Testing

/// A fresh directory under the system temp folder, removed by `cleanUp()`.
struct TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appending(path: "topnoty-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func file(_ name: String, contents: String = "", executable: Bool = false) throws -> URL {
        let file = url.appending(path: name, directoryHint: .notDirectory)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: file)
        if executable {
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o755], ofItemAtPath: file.path(percentEncoded: false))
        }
        return file
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: url)
    }
}

func setQuarantine(on url: URL) throws {
    let value = Array("0081;00000000;Safari;".utf8)
    let result = setxattr(
        url.path(percentEncoded: false), "com.apple.quarantine", value, value.count, 0, 0)
    try #require(result == 0, "setxattr failed: errno \(errno)")
}
