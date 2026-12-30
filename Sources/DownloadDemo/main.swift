import DownloadCore
import Foundation

private struct SyntheticTransport: DownloadTransport {
    func fetch(_ request: DownloadRequest) async throws -> Data {
        if request.id == "missing" { throw DownloadFailure.httpStatus(404) }
        return Data("Synthetic payload: \(request.id)".utf8)
    }
}

@main
struct Demo {
    static func main() async throws {
        let args = CommandLine.arguments
        if args.count == 3, args[1] == "--loopback-test", let port = UInt16(args[2]), port > 0 {
            try await checkLoopback(port: port)
            return
        }
        guard args.count == 1 else { throw BatchError.invalidRequest }
        let requests = ["poster", "missing", "caption"].map {
            DownloadRequest(id: $0, url: URL(string: "https://example.invalid/\($0)")!,
                            expectedMIME: "text/plain", maxBytes: 128)
        }
        let engine = try DownloadEngine(transport: SyntheticTransport(), maxConcurrent: 2)
        for result in try await engine.download(requests) {
            switch result.outcome {
            case .success(let data): print("\(result.id): \(data.count) bytes")
            case .failure(let error): print("\(result.id): \(error)")
            }
        }
    }

    private static func checkLoopback(port: UInt16) async throws {
        let paths = ["ok", "missing", "mime", "declared-large", "stream-large", "redirect", "exact"]
        let requests = paths.map {
            DownloadRequest(id: $0, url: URL(string: "http://127.0.0.1:\(port)/\($0)")!,
                            expectedMIME: "text/plain", maxBytes: 16)
        }
        let engine = try DownloadEngine(transport: URLSessionTransport(), maxConcurrent: 2)
        let results = try await engine.download(requests)
        let expected: [Result<Data, DownloadFailure>] = [
            .success(Data("synthetic".utf8)), .failure(.httpStatus(404)),
            .failure(.unexpectedMIME("application/json")), .failure(.tooLarge),
            .failure(.tooLarge), .failure(.httpStatus(302)),
            .success(Data(repeating: 65, count: 16))
        ]
        guard results.map(\.id) == paths, results.map(\.outcome) == expected else {
            for result in results { print("\(result.id): \(result.outcome)") }
            throw BatchError.invalidRequest
        }
        for result in results { print("PASS \(result.id)") }
    }
}
