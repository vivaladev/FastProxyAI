import Foundation

public enum TunnelProbe {
    public static func reached(status: Int32, httpCode: String) -> Bool {
        guard status == 0 else { return false }
        let digits = httpCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let code = Int(digits), (100...599).contains(code) else { return false }
        return true
    }
}
