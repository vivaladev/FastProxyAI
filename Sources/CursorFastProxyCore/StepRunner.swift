public enum StepRunner {
    public static func run(_ steps: [(String, () throws -> Void)]) throws {
        try runWeighted(steps.map { ($0.0, 1, $0.1) }, progress: nil)
    }

    public static func runWeighted(
        _ steps: [(String, Int, () throws -> Void)],
        progress: ((Double, Double) -> Void)?
    ) throws {
        let total = steps.reduce(0) { $0 + max($1.1, 0) }
        let scale = Double(max(total, 1))
        var done = 0
        if steps.isEmpty {
            progress?(1, 1)
            return
        }
        for (name, weight, body) in steps {
            let floor = Double(done) / scale
            let ceil = Double(done + weight) / scale
            progress?(floor, ceil)
            do {
                try body()
            } catch let error as WorkflowError {
                throw error
            } catch {
                throw WorkflowError(step: name, message: ErrorText.describe(error))
            }
            done += weight
        }
        progress?(1, 1)
    }
}
