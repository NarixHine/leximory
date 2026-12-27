import Foundation
import Network
import Testing

func startLoopbackListener(_ listener: NWListener) async throws -> URL {
    let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                listener.stateUpdateHandler = nil
                if let port = listener.port { continuation.resume(returning: port.rawValue) }
                else { continuation.resume(throwing: URLError(.cannotConnectToHost)) }
            case .failed(let error):
                listener.stateUpdateHandler = nil
                continuation.resume(throwing: error)
            default: break
            }
        }
        listener.start(queue: .global())
    }
    return try #require(URL(string: "http://127.0.0.1:\(port)"))
}
