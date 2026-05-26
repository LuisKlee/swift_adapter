import Vapor

struct PlatformEvent: Content {
    var messageId: String = ""
    var userId: String = ""
    var groupId: String?
    var nickname: String?
    var groupName: String?
    var text: String = ""
    var timestamp: Double?
}

struct SendRequest: Content {
    var platform: String?
    var target: TargetPayload?
    var content: ContentPayload?
    var source: SourcePayload?
}

struct TargetPayload: Content {
    var groupId: String?
    var userId: String?
}

struct ContentPayload: Content {
    var type: String?
    var text: String?
}

struct SourcePayload: Content {
    var messageId: String?
}

actor EventQueue {
    private var events: [PlatformEvent] = []

    func push(_ event: PlatformEvent) {
        events.append(event)
    }

    func popBatch(max: Int) -> [PlatformEvent] {
        let count = min(max, events.count)
        let batch = Array(events.prefix(count))
        events.removeFirst(count)
        return batch
    }

    var count: Int { events.count }
}

let queue = EventQueue()

let app = try Application(.detect())

app.http.server.configuration.hostname = "0.0.0.0"
app.http.server.configuration.port = 18086

app.get("health") { _ in ["status": "ok"] }

app.get("bot-info") { _ in
    ["botId": "swift-bot", "botName": "Swift Bridge Bot", "platform": "swift"]
}

app.post("ingest") { req async throws -> [String: Any] in
    var event = try req.content.decode(PlatformEvent.self)
    if event.timestamp == nil { event.timestamp = Date().timeIntervalSince1970 }
    await queue.push(event)
    let c = await queue.count
    return ["ok": true, "queued": c]
}

app.get("poll") { req async throws -> [String: Any] in
    let timeoutMs = Int(req.query[String.self, at: "timeoutMs"] ?? "1000") ?? 1000
    let max = max(1, min(200, Int(req.query[String.self, at: "max"] ?? "20") ?? 20))

    let deadline = Date().addingTimeInterval(Double(timeoutMs) / 1000.0)
    while await queue.count == 0 && Date() < deadline {
        try await Task.sleep(nanoseconds: 100_000_000)
    }

    let events = await queue.popBatch(max: max)
    return ["events": events]
}

app.post("send") { req async throws -> [String: Any] in
    let body = try req.content.decode(SendRequest.self)
    print("Outbound message => \(body)")
    return ["ok": true]
}

try app.run()
