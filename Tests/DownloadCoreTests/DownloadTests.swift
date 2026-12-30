import Foundation
import Testing
@testable import DownloadCore

private actor ControlledTransport: DownloadTransport {
    private var calls: [String: CheckedContinuation<Data, any Error>] = [:]
    private var waiters: [(Int, CheckedContinuation<Void, Never>)] = []
    private(set) var started: [String] = []
    private(set) var active = 0
    private(set) var peak = 0

    func fetch(_ request: DownloadRequest) async throws -> Data {
        active += 1
        peak = max(peak, active)
        defer { active -= 1 }
        return try await withCheckedThrowingContinuation { continuation in
            calls[request.id] = continuation
            started.append(request.id)
            let ready = waiters.filter { $0.0 <= started.count }
            waiters.removeAll { $0.0 <= started.count }
            for (_, waiter) in ready { waiter.resume() }
        }
    }

    func waitForStarted(_ count: Int) async {
        if started.count >= count { return }
        await withCheckedContinuation { waiters.append((count, $0)) }
    }

    func succeed(_ id: String, bytes: Data? = nil) {
        calls.removeValue(forKey: id)?.resume(returning: bytes ?? Data(id.utf8))
    }

    func fail(_ id: String, error: DownloadFailure) {
        calls.removeValue(forKey: id)?.resume(throwing: error)
    }
}

private struct OversizeTransport: DownloadTransport {
    func fetch(_ request: DownloadRequest) async throws -> Data {
        Data(repeating: 1, count: request.maxBytes + 1)
    }
}

private func request(_ id: String, maxBytes: Int = 16) -> DownloadRequest {
    DownloadRequest(id: id, url: URL(string: "https://example.invalid/item")!,
                    expectedMIME: "text/plain", maxBytes: maxBytes)
}

struct DownloadTests {
    @Test func boundedRefillInputOrderAndPartialFailure() async throws {
        let transport = ControlledTransport()
        let engine = try DownloadEngine(transport: transport, maxConcurrent: 2)
        let task = Task { try await engine.download(["a", "b", "c", "d"].map { request($0) }) }
        await transport.waitForStarted(2)
        #expect(Set(await transport.started) == Set(["a", "b"]))
        #expect(await transport.active == 2)
        await transport.succeed("b")
        await transport.waitForStarted(3)
        #expect(Set(await transport.started) == Set(["a", "b", "c"]))
        await transport.fail("c", error: .httpStatus(404))
        await transport.waitForStarted(4)
        #expect(await transport.peak == 2)
        await transport.succeed("d")
        await transport.succeed("a")
        let results = try await task.value
        #expect(results.map(\.id) == ["a", "b", "c", "d"])
        #expect(results.map(\.outcome) == [
            .success(Data("a".utf8)), .success(Data("b".utf8)),
            .failure(.httpStatus(404)), .success(Data("d".utf8))
        ])
        #expect(await transport.active == 0)
    }

    @Test func cancellationWaitsForChildrenAndNeverSchedulesMore() async throws {
        let transport = ControlledTransport()
        let engine = try DownloadEngine(transport: transport, maxConcurrent: 2)
        let task = Task { try await engine.download(["a", "b", "c", "d"].map { request($0) }) }
        await transport.waitForStarted(2)
        task.cancel()
        // Even a non-cooperative transport that completes late cannot refill the group.
        await transport.succeed("a")
        await transport.fail("b", error: .httpStatus(404))
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(Set(await transport.started) == Set(["a", "b"]))
        #expect(await transport.active == 0)
        #expect(await transport.peak == 2)
    }

    @Test func invalidInputStartsNoWork() async throws {
        let transport = ControlledTransport()
        #expect(throws: BatchError.invalidConcurrency) {
            try DownloadEngine(transport: transport, maxConcurrent: 0)
        }
        #expect(throws: BatchError.invalidConcurrency) {
            try DownloadEngine(transport: transport, maxConcurrent: 9)
        }
        let engine = try DownloadEngine(transport: transport, maxConcurrent: 2)
        await #expect(throws: BatchError.duplicateID) {
            try await engine.download([request("a"), request("a")])
        }
        await #expect(throws: BatchError.invalidRequest) {
            try await engine.download([request("a", maxBytes: 0)])
        }
        await #expect(throws: BatchError.tooManyRequests) {
            try await engine.download((0..<65).map { request(String($0)) })
        }
        #expect(try await engine.download([]).isEmpty)
        #expect(await transport.started.isEmpty)
    }

    @Test func injectedTransportCannotReturnAnOversizedSuccess() async throws {
        let engine = try DownloadEngine(transport: OversizeTransport(), maxConcurrent: 1)
        let results = try await engine.download([request("a", maxBytes: 5)])
        #expect(results.first?.outcome == .failure(.tooLarge))
    }

    @Test func adapterRejectsNonHTTPAndRemotePlaintextBeforeRequest() async throws {
        let transport = URLSessionTransport()
        for url in ["file:///not-a-real-file", "http://example.invalid", "https://user:password@example.invalid"] {
            let request = DownloadRequest(id: "invalid", url: URL(string: url)!, expectedMIME: "text/plain", maxBytes: 8)
            await #expect(throws: DownloadFailure.invalidURL) { try await transport.fetch(request) }
        }
    }
}
