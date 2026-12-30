# DownloadEngine

A small Swift 6 SDK-style concurrency lab: download a bounded batch with structured tasks, preserve input ordering, return typed per-item failures, and cancel without refilling the task group. No third-party dependency, background daemon, media access or real account credentials.

## Continuous integration

[Swift CI — successful first run](https://github.com/surfahub/DownloadEngine/actions/runs/52795009921) verifies the Swift build, unit tests, synthetic demo and real URLSession loopback checks on a standard macOS 26 GitHub-hosted runner. The workflow is read-only, pins checkout and specifies Xcode 26.6; it runs on relevant source changes and pull requests to main. This is not an iOS device or distribution build.

## Run it

macOS 14+, Swift 6.2+ (verified Apple Swift 6.4 / macOS 27.3 arm64).

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build --jobs 2
swift test --jobs 2
swift run --skip-build DownloadDemo
```

The default executable uses an in-memory synthetic transport. Its placeholder example.invalid URLs are never contacted.

Optional real URLSession adapter check (Python 3 standard library; after building):

```sh
python3 scripts/loopback_test.py
```

This starts a short-lived HTTP fixture bound only to 127.0.0.1 on an OS-assigned port, tests seven synthetic HTTP responses, then shuts it down and closes the listener. No external request or file download is performed.

## SDK surface

```swift
import DownloadCore
import Foundation

// Construct with any Sendable DownloadTransport.
let engine = try DownloadEngine(transport: transport, maxConcurrent: 2)
let requests = [
    DownloadRequest(
        id: "poster",
        url: URL(string: "https://example.invalid/poster")!,
        expectedMIME: "text/plain",
        maxBytes: 1024
    )
]
let results = try await engine.download(requests)
```

The example above assumes the caller supplies its transport; see the runnable CLI for an offline implementation.

- `DownloadEngine`: configurable 1–8 concurrent children per call, maximum 64 items; empty batch supported. IDs must be unique/nonempty, expected MIME nonempty, byte caps between 1 and 1 MiB.
- `DownloadTransport`: Sendable injected dependency. The engine uses a throwing task group; each child captures an immutable request and returns its indexed result. Only the parent mutates the result array and adds replacement tasks as slots complete.
- `DownloadResult`: input-order ID plus `Result<Data, DownloadFailure>`. Per-item errors do not abort siblings; malformed batch input and batch cancellation throw instead.
- `URLSessionTransport`: ephemeral per-item session, HTTP GET, 2xx status and exact case-insensitive MIME validation, declared-size and streamed-byte ceiling. Only HTTPS or explicit 127.0.0.1 HTTP URLs are allowed, embedded URL credentials and redirects refused. Cookie, credential and cache stores are disabled; the session is invalidated and cancelled on exit.

## Cancellation and resource policy

Cancellation prevents refill via task cancellation checks and `addTaskUnlessCancelled`. If a transport ignores cancellation, structured concurrency still waits for that child to exit; no promise of preemptive cancellation or immediate return. A cancelled batch throws rather than returning a partial ordered array. A completed batch can contain both successful and failed items.

The adapter keeps only bounded response content in memory and creates no download files. It limits delivered payload per request, not Foundation's underlying network buffers. The engine checks returned sizes from injected transports but cannot control an untrusted transport's own memory or I/O. A batch can retain up to 64 MiB of payload plus overhead; separate simultaneous batches have independent limits. The URLSession request/resource timeout is configured (10/15 seconds), not a tested hard deadline for arbitrary transports. This is not a background/resumable downloader, an SSRF sandbox, a production retry/cache/storage SDK, or a global concurrency limiter. Public HTTPS/TLS, live HTTP cancellation, and timeout behavior have not been runtime-tested.

[Verification.md](Verification.md) records the actual tests and loopback evidence.

Vladislav Tugolukov — AI-assisted portfolio lab, locally built and verified.
