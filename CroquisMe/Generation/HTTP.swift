import Foundation

enum HTTP {
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 180
        configuration.timeoutIntervalForResource = 600
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    static func jsonRequest(_ url: URL, method: String = "POST", body: Any?, headers: [String: String] = [:]) throws -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        return request
    }

    static func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GeneratorError.badResponse("no HTTP response") }
        guard (200..<300).contains(http.statusCode) else {
            throw GeneratorError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        return data
    }

    static func json(_ request: URLRequest) async throws -> [String: Any] {
        let data = try await send(request)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GeneratorError.badResponse(String(data: data.prefix(300), encoding: .utf8) ?? "not JSON")
        }
        return object
    }

    /// Downloads an http(s) URL, or decodes a data: URL.
    static func fetchImage(_ text: String) async throws -> Data {
        if text.hasPrefix("data:"), let comma = text.firstIndex(of: ",") {
            guard let data = Data(base64Encoded: String(text[text.index(after: comma)...])) else { throw GeneratorError.badResponse("bad data URL") }
            return data
        }
        guard let url = URL(string: text) else { throw GeneratorError.badResponse("bad image URL") }
        return try await send(URLRequest(url: url))
    }

    static func dataURI(_ data: Data, mime: String) -> String {
        "data:\(mime);base64,\(data.base64EncodedString())"
    }

    /// multipart/form-data body with one file and optional text fields.
    static func multipart(fileField: String, filename: String, mime: String, data: Data, fields: [String: String]) -> (body: Data, contentType: String) {
        let boundary = "croquis-\(UUID().uuidString)"
        var body = Data()
        func line(_ text: String) { body.append(Data((text + "\r\n").utf8)) }
        for (key, value) in fields.sorted(by: { $0.key < $1.key }) {
            line("--\(boundary)")
            line("Content-Disposition: form-data; name=\"\(key)\"")
            line("")
            line(value)
        }
        line("--\(boundary)")
        line("Content-Disposition: form-data; name=\"\(fileField)\"; filename=\"\(filename)\"")
        line("Content-Type: \(mime)")
        line("")
        body.append(data)
        line("")
        line("--\(boundary)--")
        return (body, "multipart/form-data; boundary=\(boundary)")
    }
}
