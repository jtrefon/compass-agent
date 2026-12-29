import Foundation

struct ReadFact: Codable, Equatable, Sendable {
    let path: String
    let hash: String
    let lines: ClosedRange<Int>
}

struct TurnContext: Codable, Equatable, Sendable {
    var rules: [String]
    var facts: [ReadFact] = []
    var summary: String?
    var offset = 0
    static let capacity = 24576

    mutating func observe(_ updates: [ReadFact]) {
        for fact in updates {
            facts.removeAll { $0.path == fact.path && $0.lines == fact.lines }
            facts.append(fact)
        }
    }

    static func estimate(_ messages: [ChatMessage]) -> Int {
        messages.reduce(0) { count, item in
            let bytes = item.content.utf8.count + (item.toolResult?.content.utf8.count ?? 0)
            let calls = (try? JSONEncoder().encode(item.toolCalls).count) ?? 0
            return count + 12 + (bytes + calls + 2) / 3 + (item.visual == nil ? 0 : 2048)
        }
    }

    mutating func request(_ messages: [ChatMessage], meter: inout RunMeter) throws -> [ChatMessage] {
        var result = assembled(messages)
        if Self.estimate(result) > Self.capacity {
            try meter.compact()
            guard let index = messages.lastIndex(where: { $0.role == .user }), index > offset else { throw RunLimit.compaction }
            let excerpts = messages[offset ..< index].filter { $0.role != .tool }.map {
                "\($0.role.rawValue): \($0.content.prefix(180))"
            }
            summary = String(([summary ?? "Earlier turns"] + excerpts).joined(separator: "\n").suffix(2000))
            offset = index
            result = assembled(messages)
            guard Self.estimate(result) <= Self.capacity else { throw RunLimit.compaction }
        }
        try meter.charge(tokens: Self.estimate(result))
        return result
    }

    func assembled(_ messages: [ChatMessage]) -> [ChatMessage] {
        var items = Array(messages.dropFirst(offset))
        var context = rules
        if let summary {
            context.append(summary)
            context += facts.map { "\($0.path) \($0.lines) sha256=\($0.hash)" }
        }
        if !context.isEmpty, !items.isEmpty {
            items[0].content = "Workspace guidance, later rules take precedence within app policy.\n"
                + context.joined(separator: "\n") + "\nUser request:\n" + items[0].content
        }
        return items
    }
}
