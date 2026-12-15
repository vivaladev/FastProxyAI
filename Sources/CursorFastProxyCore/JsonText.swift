import Foundation

public enum JsonLiteral: Equatable {
    case string(String)
    case bool(Bool)

    var encoded: String {
        switch self {
        case .string(let value):
            var out = "\""
            for scalar in value.unicodeScalars {
                switch scalar {
                case "\\": out += "\\\\"
                case "\"": out += "\\\""
                case "\n": out += "\\n"
                case "\r": out += "\\r"
                case "\t": out += "\\t"
                default:
                    if scalar.value < 0x20 {
                        out += String(format: "\\u%04x", scalar.value)
                    } else {
                        out.unicodeScalars.append(scalar)
                    }
                }
            }
            out += "\""
            return out
        case .bool(let value):
            return value ? "true" : "false"
        }
    }
}

public enum JsonTextError: Error, Equatable, LocalizedError {
    case notObject
    case broken(String)

    public var errorDescription: String? {
        switch self {
        case .notObject: return "JSON не объект"
        case .broken(let detail): return detail
        }
    }
}

public enum JsonText {
    public static func set(_ source: String, key: String, value: JsonLiteral) throws -> String {
        var parser = Parser(source)
        let tree = try parser.parseObject()
        if let match = tree.properties.first(where: { $0.key == key }) {
            return replace(source, range: match.valueRange, with: value.encoded)
        }
        let insertion = try insertionText(source: source, closing: tree.closing, key: key, encoded: value.encoded)
        return replace(source, range: tree.closing..<tree.closing, with: insertion)
    }

    public static func remove(_ source: String, key: String) throws -> String {
        var parser = Parser(source)
        let tree = try parser.parseObject()
        guard let match = tree.properties.first(where: { $0.key == key }) else { return source }
        let span = deletionSpan(source: source, property: match, properties: tree.properties)
        return replace(source, range: span, with: "")
    }

    static func insertionText(source: String, closing: String.Index, key: String, encoded: String) throws -> String {
        let head = source[..<closing]
        var index = head.endIndex
        while index > head.startIndex {
            let previous = head.index(before: index)
            if head[previous].isWhitespace {
                index = previous
                continue
            }
            break
        }
        let needsComma = index > head.startIndex && head[head.index(before: index)] != "{"
        let comma = needsComma ? "," : ""
        return "\(comma)\n  \(JsonLiteral.string(key).encoded): \(encoded)\n"
    }

    static func deletionSpan(source: String, property: Property, properties: [Property]) -> Range<String.Index> {
        let othersAfter = properties.contains { $0.keyStart > property.valueEnd }
        if othersAfter {
            var end = property.valueEnd
            var index = end
            while index < source.endIndex, source[index].isWhitespace { index = source.index(after: index) }
            if index < source.endIndex, source[index] == "," {
                end = source.index(after: index)
            }
            return property.keyStart..<end
        }
        var start = property.keyStart
        var index = start
        while index > source.startIndex {
            let previous = source.index(before: index)
            if source[previous].isWhitespace {
                index = previous
                continue
            }
            if source[previous] == "," {
                start = previous
            }
            break
        }
        return start..<property.valueEnd
    }

    static func replace(_ source: String, range: Range<String.Index>, with text: String) -> String {
        var copy = source
        copy.replaceSubrange(range, with: text)
        return copy
    }
}

struct Property {
    var key: String
    var keyStart: String.Index
    var valueRange: Range<String.Index>
    var valueEnd: String.Index { valueRange.upperBound }
}

struct ObjectTree {
    var properties: [Property]
    var closing: String.Index
}

struct Parser {
    var source: String
    var index: String.Index

    init(_ source: String) {
        self.source = source
        self.index = source.startIndex
    }

    mutating func parseObject() throws -> ObjectTree {
        skipTrivia()
        guard eat("{") else { throw JsonTextError.notObject }
        var properties: [Property] = []
        while true {
            skipTrivia()
            if eat("}") {
                return ObjectTree(properties: properties, closing: source.index(before: index))
            }
            let keyStart = index
            let key = try readString()
            skipTrivia()
            guard eat(":") else { throw JsonTextError.broken("нет двоеточия у \(key)") }
            skipTrivia()
            let valueStart = index
            try skipValue()
            let valueEnd = index
            properties.append(Property(key: key, keyStart: keyStart, valueRange: valueStart..<valueEnd))
            skipTrivia()
            if eat(",") { continue }
            skipTrivia()
            guard eat("}") else { throw JsonTextError.broken("объект не закрыт") }
            return ObjectTree(properties: properties, closing: source.index(before: index))
        }
    }

    mutating func skipTrivia() {
        while index < source.endIndex {
            let char = source[index]
            if char.isWhitespace {
                index = source.index(after: index)
                continue
            }
            if char == "/" {
                let next = source.index(after: index)
                if next < source.endIndex, source[next] == "/" {
                    index = next
                    while index < source.endIndex, source[index] != "\n" {
                        index = source.index(after: index)
                    }
                    continue
                }
                if next < source.endIndex, source[next] == "*" {
                    index = source.index(after: next)
                    while index < source.endIndex {
                        if source[index] == "*" {
                            let after = source.index(after: index)
                            if after < source.endIndex, source[after] == "/" {
                                index = source.index(after: after)
                                break
                            }
                        }
                        index = source.index(after: index)
                    }
                    continue
                }
            }
            break
        }
    }

    mutating func eat(_ expected: Character) -> Bool {
        guard index < source.endIndex, source[index] == expected else { return false }
        index = source.index(after: index)
        return true
    }

    mutating func readString() throws -> String {
        guard eat("\"") else { throw JsonTextError.broken("ожидалась строка") }
        var value = ""
        while index < source.endIndex {
            let char = source[index]
            index = source.index(after: index)
            if char == "\\" {
                guard index < source.endIndex else { throw JsonTextError.broken("оборванный escape") }
                let escaped = source[index]
                index = source.index(after: index)
                value.append(escaped)
                continue
            }
            if char == "\"" { return value }
            value.append(char)
        }
        throw JsonTextError.broken("строка не закрыта")
    }

    mutating func skipValue() throws {
        guard index < source.endIndex else { throw JsonTextError.broken("нет значения") }
        let char = source[index]
        if char == "\"" {
            _ = try readString()
            return
        }
        if char == "{" {
            _ = try parseObject()
            return
        }
        if char == "[" {
            try skipArray()
            return
        }
        while index < source.endIndex {
            let current = source[index]
            if current == "," || current == "}" || current == "]" || current.isWhitespace || current == "/" {
                break
            }
            index = source.index(after: index)
        }
    }

    mutating func skipArray() throws {
        guard eat("[") else { throw JsonTextError.broken("ожидался массив") }
        while true {
            skipTrivia()
            if eat("]") { return }
            try skipValue()
            skipTrivia()
            if eat(",") { continue }
            skipTrivia()
            guard eat("]") else { throw JsonTextError.broken("массив не закрыт") }
            return
        }
    }
}
