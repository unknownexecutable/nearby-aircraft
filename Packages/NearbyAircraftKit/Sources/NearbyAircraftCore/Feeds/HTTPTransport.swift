import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Sends requests. Tests replace the network with a simulated one.
public protocol HTTPTransport: Sendable {
    /// Fails if no data arrives for the `timeoutInterval` of the request.
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(userAgent: String) {
        // Without cookies. The gateway stores the responses that are worth it.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpAdditionalHeaders = ["User-Agent": userAgent]
        session = URLSession(configuration: configuration)
    }

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, response)
    }
}
