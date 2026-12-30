import Foundation

public struct DownloadRequest: Sendable, Equatable {
    public let id: String
    public let url: URL
    public let expectedMIME: String
    public let maxBytes: Int

    public init(id: String, url: URL, expectedMIME: String, maxBytes: Int) {
        self.id = id
        self.url = url
        self.expectedMIME = expectedMIME
        self.maxBytes = maxBytes
    }
}

public enum DownloadFailure: Error, Equatable, Sendable {
    case invalidURL
    case nonHTTPResponse
    case httpStatus(Int)
    case unexpectedMIME(String?)
    case tooLarge
    case transport
}

public enum BatchError: Error, Equatable, Sendable {
    case invalidConcurrency, tooManyRequests, invalidRequest, duplicateID
}

public struct DownloadResult: Sendable, Equatable {
    public let id: String
    public let outcome: Result<Data, DownloadFailure>
}

public protocol DownloadTransport: Sendable {
    func fetch(_ request: DownloadRequest) async throws -> Data
}

/// One batch, bounded child tasks, parent-owned result assembly.
public struct DownloadEngine: Sendable {
    private let transport: any DownloadTransport
    private let limit: Int

    public init(transport: any DownloadTransport, maxConcurrent: Int) throws {
        guard (1...8).contains(maxConcurrent) else { throw BatchError.invalidConcurrency }
        self.transport = transport
        self.limit = maxConcurrent
    }

    public func download(_ requests: [DownloadRequest]) async throws -> [DownloadResult] {
        guard requests.count <= 64 else { throw BatchError.tooManyRequests }
        var ids = Set<String>()
        for request in requests {
            guard !request.id.isEmpty, !request.expectedMIME.isEmpty,
                  (1...1_048_576).contains(request.maxBytes) else { throw BatchError.invalidRequest }
            guard ids.insert(request.id).inserted else { throw BatchError.duplicateID }
        }
        try Task.checkCancellation()

        return try await withThrowingTaskGroup(of: (Int, DownloadResult).self) { group in
            var results = Array<DownloadResult?>(repeating: nil, count: requests.count)
            var next = 0

            while next < min(limit, requests.count) {
                let index = next
                let request = requests[index]
                try Task.checkCancellation()
                guard group.addTaskUnlessCancelled(operation: {
                    try await (index, fetch(request))
                }) else { throw CancellationError() }
                next += 1
            }

            while let (index, result) = try await group.next() {
                try Task.checkCancellation()
                results[index] = result
                if next < requests.count {
                    let index = next
                    let request = requests[index]
                    guard group.addTaskUnlessCancelled(operation: {
                        try await (index, fetch(request))
                    }) else { throw CancellationError() }
                    next += 1
                }
            }

            try Task.checkCancellation()
            return results.compactMap { $0 }
        }
    }

    private func fetch(_ request: DownloadRequest) async throws -> DownloadResult {
        try Task.checkCancellation()
        let outcome: Result<Data, DownloadFailure>
        do {
            let data = try await transport.fetch(request)
            outcome = data.count <= request.maxBytes ? .success(data) : .failure(.tooLarge)
        } catch {
            try Task.checkCancellation()
            outcome = .failure(error as? DownloadFailure ?? .transport)
        }
        try Task.checkCancellation()
        return DownloadResult(id: request.id, outcome: outcome)
    }
}
