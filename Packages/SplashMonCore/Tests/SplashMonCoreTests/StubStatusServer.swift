import Foundation
import Network

/// Minimal loopback `/status` stub for poller integration tests — the Swift
/// twin of upstream's ThreadingHTTPServer fixture in tests/test_client.py.
final class StubStatusServer {
    var statusCode = 200
    var payloadData = Data()
    var requireKey: String?

    private let listener: NWListener
    private let queue = DispatchQueue(label: "stub-status-server")
    private let connectionQueue = DispatchQueue(label: "stub-status-connections", attributes: .concurrent)

    init() throws {
        var parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        listener = try NWListener(using: parameters)
    }

    var port: UInt16? { listener.port?.rawValue }

    func start() throws {
        let started = DispatchSemaphore(value: 0)
        var failure: Error?
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                started.signal()
            case .failed(let error):
                failure = error
                started.signal()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.start(queue: queue)
        if started.wait(timeout: .now() + 5) != .success {
            throw NSError(domain: "StubStatusServer", code: -1)
        }
        if let failure { throw failure }
    }

    func stop() {
        listener.cancel()
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: connectionQueue)
        var buffer = Data()

        func respond() {
            let requestText = String(decoding: buffer, as: UTF8.self)
        let firstLine = requestText.split(separator: "\r\n").first.map(String.init) ?? ""
        let headers = requestText.components(separatedBy: "\r\n")
        let authHeader = headers.first { $0.lowercased().hasPrefix("authorization:") }?
            .split(separator: " ", maxSplits: 1).last.map(String.init)?
            .trimmingCharacters(in: .whitespaces)

        let responseData: Data
        let statusLine: String
        if !firstLine.hasPrefix("GET /status") {
            statusLine = "HTTP/1.1 404 Not Found"
            responseData = Data()
        } else if let requireKey, authHeader != "Bearer \(requireKey)" {
            statusLine = "HTTP/1.1 401 Unauthorized"
            responseData = Data()
        } else {
            statusLine = "HTTP/1.1 \(statusCode) OK"
            responseData = payloadData
        }

        var response = Data()
        response.append(Data("\(statusLine)\r\n".utf8))
        response.append(Data("Content-Type: application/json\r\n".utf8))
        response.append(Data("Content-Length: \(responseData.count)\r\n".utf8))
        response.append(Data("Connection: close\r\n\r\n".utf8))
        response.append(responseData)

            connection.send(content: response, completion: .contentProcessed { _ in
                connection.cancel()
            })
        }

        func receiveLoop() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) {
                data, _, isComplete, error in
                if let data { buffer.append(data) }
                if isComplete || error != nil || buffer.contains(Data("\r\n\r\n".utf8)) {
                    respond()
                    return
                }
                receiveLoop()
            }
        }
        receiveLoop()
    }
}