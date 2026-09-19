import Foundation

nonisolated enum NetworkRetry {
    private static let retryableCodes: Set<URLError.Code> = [
        .cannotConnectToHost,
        .cannotFindHost,
        .dnsLookupFailed,
        .networkConnectionLost,
        .secureConnectionFailed,
        .timedOut,
    ]

    static func run<Value>(
        maxAttempts: Int = 3,
        delayNanoseconds: UInt64 = 250_000_000,
        operation: () async throws -> Value
    ) async throws -> Value {
        precondition(maxAttempts > 0)

        for attempt in 1...maxAttempts {
            do {
                return try await operation()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let code = (error as? URLError)?.code
                guard attempt < maxAttempts, code.map(retryableCodes.contains) == true else {
                    throw error
                }
                if delayNanoseconds > 0 {
                    try await Task.sleep(
                        nanoseconds: delayNanoseconds * UInt64(attempt)
                    )
                }
            }
        }

        preconditionFailure("Network retry exhausted without returning or throwing")
    }
}
