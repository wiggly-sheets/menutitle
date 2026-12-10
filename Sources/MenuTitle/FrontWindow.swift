import Foundation

struct FrontWindowInfo {
    let app: String
    let title: String
    let pid: pid_t
    let fullscreen: Bool
}

enum Yabai {
    struct Window: Decodable {
        let app: String
        let pid: pid_t
        let title: String?
        let space: Int?
        let isNativeFullscreen: Bool?

        enum CodingKeys: String, CodingKey {
            case app, pid, title, space
            case isNativeFullscreen = "is-native-fullscreen"
        }
    }

    struct Space: Decodable {
        let id: Int
        let isNativeFullscreen: Bool?

        enum CodingKeys: String, CodingKey {
            case id
            case isNativeFullscreen = "is-native-fullscreen"
        }
    }

    static let path: String? = [
        "/opt/homebrew/bin/yabai",
        "/usr/local/bin/yabai",
        "/run/current-system/sw/bin/yabai",
    ].first(where: { FileManager.default.isExecutableFile(atPath: $0) })

    /// Runs a query through yabai. A missing binary, nonzero exit, timeout, or
    /// empty response counts as unavailable.
    static func isAvailable() -> Bool {
        guard let data = run(["-m", "query", "--windows"]),
              let object = try? JSONSerialization.jsonObject(with: data),
              let windows = object as? [Any] else { return false }
        return !windows.isEmpty
    }

    static func queryFrontWindow() -> FrontWindowInfo? {
        guard let window: Window = query(["-m", "query", "--windows", "--window"]) else { return nil }

        let title = (window.title ?? "")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)

        // Only ask for the Space when the window itself says it is not
        // fullscreen. The second process is an accepted cost: this runs on
        // BarController's query queue, never on the main thread.
        var space: Space?
        if window.isNativeFullscreen != true {
            space = query(["-m", "query", "--spaces", "--space"])
        }

        return FrontWindowInfo(
            app: window.app,
            title: title,
            pid: window.pid,
            fullscreen: isFullscreen(window: window, space: space)
        )
    }

    /// True when the window or the Space it lives on is in native fullscreen.
    /// yabai can report the window as not fullscreen while its Space is.
    static func isFullscreen(window: Window, space: Space?) -> Bool {
        if window.isNativeFullscreen == true { return true }
        guard let spaceID = window.space, space?.id == spaceID else { return false }
        return space?.isNativeFullscreen == true
    }

    private static func query<T: Decodable>(_ arguments: [String]) -> T? {
        guard let data = run(arguments) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    /// Raw JSON from a yabai query, or nil when yabai is unavailable or fails.
    private static func run(_ arguments: [String]) -> Data? {
        guard let path else { return nil }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }

        let killer = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1, execute: killer)

        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        killer.cancel()

        guard process.terminationStatus == 0 else { return nil }
        return data
    }
}
