import Foundation

/// A small, in-memory HTTP adapter. HTTPS and explicit local IPv4 test URLs only.
public struct URLSessionTransport: DownloadTransport {
    public init() {}

    public func fetch(_ request: DownloadRequest) async throws -> Data {
        let url = request.url
        let https = url.scheme?.lowercased() == "https" && url.host != nil
        let loopback = url.scheme?.lowercased() == "http" && url.host == "127.0.0.1" && url.port != nil
        guard (https || loopback), url.user == nil, url.password == nil else {
            throw DownloadFailure.invalidURL
        }
        guard (1...1_048_576).contains(request.maxBytes) else { throw DownloadFailure.tooLarge }
        try Task.checkCancellation()

        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        let session = URLSession(configuration: config, delegate: RejectRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "GET"
        urlRequest.setValue(request.expectedMIME, forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: urlRequest)
        guard let response = response as? HTTPURLResponse else { throw DownloadFailure.nonHTTPResponse }
        guard (200...299).contains(response.statusCode) else { throw DownloadFailure.httpStatus(response.statusCode) }
        guard response.mimeType?.lowercased() == request.expectedMIME.lowercased() else {
            throw DownloadFailure.unexpectedMIME(response.mimeType)
        }
        guard response.expectedContentLength <= Int64(request.maxBytes) else { throw DownloadFailure.tooLarge }

        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < request.maxBytes else { throw DownloadFailure.tooLarge }
            data.append(byte)
        }
        try Task.checkCancellation()
        return data
    }
}

private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
