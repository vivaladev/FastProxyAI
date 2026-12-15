import Foundation

public struct ShellResult: Equatable {
    public var status: Int32
    public var stdout: String
    public var stderr: String

    public init(status: Int32, stdout: String, stderr: String) {
        self.status = status
        self.stdout = stdout
        self.stderr = stderr
    }
}

public protocol Shell {
    func run(executable: String, arguments: [String], environment: [String: String], standardInput: Data?) throws -> ShellResult
}

public enum TextFiles {
    public static func read(_ url: URL) throws -> String? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try String(contentsOf: url, encoding: .utf8)
    }

    public static func write(_ url: URL, _ text: String, permissions: UInt16?) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let previous = attributes?[.posixPermissions] as? NSNumber
        try Data(text.utf8).write(to: url, options: .atomic)
        let mode = permissions ?? previous?.uint16Value
        if let mode {
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
        }
    }
}
