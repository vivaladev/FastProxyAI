import Foundation

public enum ErrorText {
    public static func describe(_ error: Error) -> String {
        if let workflow = error as? WorkflowError { return workflow.message }
        if let local = error as? LocalizedError, let text = local.errorDescription, !text.isEmpty {
            return text
        }
        return String(describing: error)
    }
}

public struct WorkflowError: Error, Equatable, LocalizedError {
    public var step: String
    public var message: String

    public init(step: String, message: String) {
        self.step = step
        self.message = message
    }

    public var errorDescription: String? { "\(step): \(message)" }
}
