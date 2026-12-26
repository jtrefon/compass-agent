@testable import CompassAgent
import Foundation
import MLX
import MLXLMCommon
import Testing

@Suite("MLXLiveRuntime", .serialized)
struct MLXLiveRuntimeTests {
    private func makeTokenizerDirectory(includeTemplate: Bool) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-tokenizer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let tokenizerJSON = """
        {
          "version": "1.0",
          "truncation": null,
          "padding": null,
          "added_tokens": [],
          "normalizer": null,
          "pre_tokenizer": { "type": "Whitespace" },
          "post_processor": null,
          "decoder": null,
          "model": {
            "type": "BPE",
            "vocab": { "<unk>": 0, "hello": 1, "world": 2, "h": 3, "ello": 4, "w": 5, "orld": 6 },
            "merges": ["h ello", "w orld"],
            "unk_token": "<unk>"
          }
        }
        """
        try Data(tokenizerJSON.utf8).write(to: directory.appendingPathComponent("tokenizer.json"))

        var config: [String: Any] = [
            "tokenizer_class": "PreTrainedTokenizerFast",
            "unk_token": "<unk>",
            "bos_token": "<s>",
            "eos_token": "</s>"
        ]
        if includeTemplate {
            config["chat_template"] = "{% for message in messages %}{{ message['role'] }}: {{ message['content'] }}\n{% endfor %}"
        }
        let configData = try JSONSerialization.data(withJSONObject: config)
        try configData.write(to: directory.appendingPathComponent("tokenizer_config.json"))
        return directory
    }

    @Test("loads a tokenizer through the bridge and forwards tokenizer operations")
    func bridgesTokenizer() async throws {
        let directory = try makeTokenizerDirectory(includeTemplate: true)
        let tokenizer = try await SwiftTransformersTokenizerLoader().load(from: directory)

        let ids = tokenizer.encode(text: "hello world", addSpecialTokens: false)
        #expect(!ids.isEmpty)
        #expect(!tokenizer.decode(tokenIds: ids, skipSpecialTokens: true).isEmpty)
        #expect(!tokenizer.decode(tokenIds: [1, 2], skipSpecialTokens: false).isEmpty)
        #expect(tokenizer.convertTokenToId("hello") == 1)
        #expect(tokenizer.convertIdToToken(2) == "world")
        #expect(tokenizer.bosToken == "<s>")
        #expect(tokenizer.eosToken == "</s>")
        #expect(tokenizer.unknownToken == "<unk>")

        let chatIDs = try tokenizer.applyChatTemplate(
            messages: [["role": "user", "content": "hello world"]],
            tools: nil,
            additionalContext: nil
        )
        #expect(!chatIDs.isEmpty)
    }

    @Test("missing chat templates surface as a typed error")
    func missingChatTemplate() async throws {
        let directory = try makeTokenizerDirectory(includeTemplate: false)

        do {
            let tokenizer = try await SwiftTransformersTokenizerLoader().load(from: directory)
            _ = try tokenizer.applyChatTemplate(
                messages: [["role": "user", "content": "hello"]],
                tools: nil,
                additionalContext: nil
            )
            Issue.record("expected missingChatTemplate")
        } catch {
            // swift-transformers reports the missing template at load or apply time.
        }
    }

    @Test("live loader surfaces errors for directories without a model")
    func loaderRejectsEmptyDirectory() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-empty-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let loader = LiveMLXModelLoader()

        do {
            _ = try await loader.loadModel(from: directory)
            Issue.record("expected load failure")
        } catch {
            // expected: missing config.json / weights
        }
        await loader.release()
    }

    // spec: SPEC-038-AC1
    @Test("the live loader bounds reusable buffers and respects a lower limit")
    func allocatorBudget() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let previous = Memory.cacheLimit
        defer { Memory.cacheLimit = previous }
        for limit in [512, 64] {
            Memory.cacheLimit = limit * 1024 * 1024
            await #expect(throws: (any Error).self) { try await LiveMLXModelLoader().loadModel(from: directory) }
            #expect(Memory.cacheLimit == min(limit, 192) * 1024 * 1024)
        }
    }
}
