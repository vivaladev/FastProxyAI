import Foundation

public protocol CredentialStore {
    func read() throws -> ZshrcSettings.Credentials?
    func write(_ value: ZshrcSettings.Credentials) throws
}

public extension CredentialStore {
    func save(_ credentials: ZshrcSettings.Credentials) throws {
        try ZshrcSettings.validate(credentials)
        try write(credentials)
        guard try read() == credentials else {
            throw WorkflowError(step: "Связка ключей", message: "Не удалось подтвердить запись данных VPS.")
        }
    }

    func loadMigrating(_ paths: AppPaths) throws -> (ZshrcSettings.Credentials?, Bool) {
        let saved = try read()
        guard let original = try TextFiles.read(paths.zshrc),
              original.contains(ZshrcSettings.begin) || original.contains(ZshrcSettings.end) else {
            return (saved, false)
        }
        guard let legacy = try ZshrcSettings.read(original) else { throw ZshrcError.brokenMarker }
        let cleaned = try ZshrcSettings.removingLegacy(original, credentials: legacy)
        if let saved, saved != legacy {
            throw WorkflowError(step: "Перенос", message: "Данные в Связке ключей и ~/.zshrc различаются. Проверь их и удали старый блок cursor-fast-proxy вручную.")
        }
        if saved == nil { try save(legacy) }
        // A Keychain access prompt can leave time for concurrent edits.
        let file = paths.zshrc.resolvingSymlinksInPath()
        guard try TextFiles.read(file) == original else {
            throw WorkflowError(step: "Перенос", message: "~/.zshrc изменился. Перезапусти FastProxyAI для повтора.")
        }
        try TextFiles.write(file, cleaned, permissions: nil)
        return (legacy, true)
    }
}
