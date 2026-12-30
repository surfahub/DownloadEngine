# Verification

December 30, 2026. macOS 27.3 arm64, Apple Swift 6.4 (swiftlang-6.4.0.34.1), Xcode toolchain. Package declares macOS 14+/Swift 6.2; older toolchains/OS releases were not tested.

Executed using `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`, `nice -n 12`, and build jobs=2:

- `swift build --jobs 2` — exit 0.
- `swift test --jobs 2` — **5 Swift Testing tests passed** (one suite; XCTest compatibility summary contains zero cases).
- `swift run --skip-build DownloadDemo` — exit 0, default in-memory demo:
  ```text
  poster: 25 bytes
  missing: httpStatus(404)
  caption: 26 bytes
  ```
- `python3 scripts/loopback_test.py` — exit 0; all **7 real URLSession HTTP checks passed** using an ephemeral 127.0.0.1 server (closed on completion):
  ```text
  PASS ok
  PASS missing
  PASS mime
  PASS declared-large
  PASS stream-large
  PASS redirect
  PASS exact
  ```

| Test | Verified |
|---|---|
| boundedRefillInputOrderAndPartialFailure | Deterministic continuation-controlled transport; peak active count two; refill only after a child completes; out-of-order completions and a 404 yield stable input order; zero active children on return. |
| cancellationWaitsForChildrenAndNeverSchedulesMore | Explicit cancellation with two active non-cooperative continuations; late success/error released; batch throws CancellationError, no new children, active count zero. |
| invalidInputStartsNoWork | Invalid concurrency, duplicate IDs, invalid byte cap, oversized batch rejected; empty batch yields empty results without transport calls. |
| injectedTransportCannotReturnAnOversizedSuccess | Engine rejects an oversized injected transport result. |
| adapterRejectsNonHTTPAndRemotePlaintextBeforeRequest | File, remote plaintext HTTP and credential-bearing URL rejected before any request. |

The actual loopback checks exercise a successful payload, non-2xx status, MIME mismatch, over-limit declared Content-Length, missing Content-Length with over-limit streamed data, refused redirects, and exact-cap success.

No external endpoint, user files, background transfers, TLS integration, live HTTP cancellation, timeouts, or physical-device testing was exercised. Structured test cleanup verifies active children drain; loopback fixture cleanup uses shutdown, join, and socket close. The adapter's per-request URLSession is invalidated on exit; network-level cancellation/connection teardown was not separately instrumented.

## GitHub Actions — December 30, 2026

[Swift CI #1](https://github.com/surfahub/DownloadEngine/actions/runs/52795009921) succeeded for exact main commit `e35b3dc991ac58b3f2d5ea245565ec52501c765d`. The hosted job reports successful checkout, toolchain reporting, build, unit tests, synthetic demo and real URLSession loopback checks. The workflow selects the standard macOS 26 runner and Xcode 26.6; checkout is pinned to v7.0.1's full commit and uses no persisted credentials or secret configuration. Ten-minute job timeout; no deployment, signing or device test. This is a workflow result for that commit, not a claim about other repositories or platforms.
