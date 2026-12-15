import Foundation

public enum CommandLog {
    public static func format(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }

    public static func mask(_ text: String, secrets: [String: String]) -> String {
        var result = text
        let pairs = secrets
            .filter { !$0.value.isEmpty }
            .sorted { $0.value.count > $1.value.count }
        for (name, value) in pairs {
            result = result.replacingOccurrences(of: value, with: name)
        }
        return result
    }

    public static func commandLine(date: Date, command: String, secrets: [String: String], timeZone: TimeZone) -> String {
        "\(format(date, timeZone: timeZone))-\(mask(command, secrets: secrets))"
    }

    public static func errorLine(date: Date, step: String, message: String, secrets: [String: String], timeZone: TimeZone) -> String {
        "\(format(date, timeZone: timeZone))-ERROR \(step): \(mask(message, secrets: secrets))"
    }

    public static func tail(_ url: URL) throws -> String {
        let empty = "В журнале пока нет записей."
        guard FileManager.default.fileExists(atPath: url.path) else { return empty }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let size = try file.seekToEnd()
        let offset = size - min(size, 256 * 1024)
        try file.seek(toOffset: offset)
        let data = try file.read(upToCount: 256 * 1024) ?? Data()
        let lines = String(decoding: data, as: UTF8.self).split(separator: "\n").dropFirst(offset > 0 ? 1 : 0)
        return lines.isEmpty ? empty : lines.suffix(300).joined(separator: "\n")
    }

    public static func append(_ line: String, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = Data((line + "\n").utf8)
        if FileManager.default.fileExists(atPath: url.path) {
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
        } else {
            try data.write(to: url, options: .atomic)
        }
    }
}
