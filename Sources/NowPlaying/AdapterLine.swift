import Foundation

public enum AdapterOutput: Sendable, Equatable {
    case info(NowPlayingInfo)
    case cleared
}

public enum AdapterLineError: Error, Equatable {
    case notJSONObject
}

public enum AdapterLine {
    /// stream 한 줄을 해석한다. 데이터 줄이 아니면 nil.
    public static func parse(_ line: String) throws -> AdapterOutput? {
        guard
            let data = line.data(using: .utf8),
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { throw AdapterLineError.notJSONObject }
        guard root["type"] as? String == "data" else { return nil }
        guard let payload = root["payload"] as? [String: Any] else { return .cleared }
        return info(from: payload).map(AdapterOutput.info) ?? .cleared
    }

    static func info(from payload: [String: Any]) -> NowPlayingInfo? {
        guard
            let title = payload["title"] as? String, !title.isEmpty,
            let isPlaying = payload["playing"] as? Bool
        else { return nil }
        let rate = (payload["playbackRate"] as? Double).flatMap { $0 > 0 ? $0 : nil } ?? 1
        return NowPlayingInfo(
            title: title,
            artist: payload["artist"] as? String,
            album: payload["album"] as? String,
            artworkData: (payload["artworkData"] as? String).flatMap { Data(base64Encoded: $0) },
            duration: seconds(payload, micros: "durationMicros", plain: "duration"),
            elapsedTime: seconds(payload, micros: "elapsedTimeMicros", plain: "elapsedTime") ?? 0,
            timestamp: timestamp(payload),
            playbackRate: rate,
            isPlaying: isPlaying,
            bundleIdentifier: payload["bundleIdentifier"] as? String ?? "",
            parentBundleIdentifier: payload["parentApplicationBundleIdentifier"] as? String,
            supportedCommands: commands(payload["supportedCommands"])
        )
    }

    private static func seconds(_ payload: [String: Any], micros: String, plain: String)
        -> TimeInterval?
    {
        if let value = payload[micros] as? Double { return value / 1_000_000 }
        return payload[plain] as? Double
    }

    private static func timestamp(_ payload: [String: Any]) -> Date? {
        if let micros = payload["timestampEpochMicros"] as? Double {
            return Date(timeIntervalSince1970: micros / 1_000_000)
        }
        guard let text = payload["timestamp"] as? String else { return nil }
        return try? Date(text, strategy: .iso8601)
    }

    private static func commands(_ raw: Any?) -> [MediaCommand]? {
        guard let list = raw as? [[String: Any]] else { return nil }
        return list.compactMap { entry in
            guard let id = entry["id"] as? Int else { return nil }
            return MediaCommand(
                id: id,
                name: entry["name"] as? String,
                isEnabled: entry["enabled"] as? Bool ?? true
            )
        }
    }
}
