import AISwitchCore
import Foundation
import Metal
import MLX
import MLXLLM
import MLXLMCommon
import Tokenizers

public struct InferenceSettings: Codable, Sendable, Equatable {
    public var maxTokens = 256
    public var temperature: Float = 0.6
    public var topP: Float = 0.9
    public var seed: UInt64 = 42
    public init() {}
    public func validate() throws {
        guard (16...2048).contains(maxTokens), temperature.isFinite, (0...1.5).contains(temperature),
              topP.isFinite, (0.1...1).contains(topP) else {
            throw ControlError.message("Generation settings are outside their supported bounds.")
        }
    }
}

public struct InferenceMetrics: Equatable, Sendable {
    public let tokens: Int
    public let tokensPerSecond: Double
    public let seconds: Double
    public let activeBytes: Int
    public let cacheBytes: Int
    public init(tokens: Int, tokensPerSecond: Double, seconds: Double, activeBytes: Int, cacheBytes: Int) {
        self.tokens = tokens; self.tokensPerSecond = tokensPerSecond; self.seconds = seconds
        self.activeBytes = activeBytes; self.cacheBytes = cacheBytes
    }
    public var hasValidMeasurements: Bool {
        tokens > 0 && tokensPerSecond.isFinite && tokensPerSecond > 0 && seconds.isFinite && seconds > 0
            && activeBytes >= 0 && cacheBytes >= 0
    }
}

public enum InferenceEvent: Sendable {
    case text(String)
    case metrics(InferenceMetrics)
}

public protocol InferenceRuntime: Actor {
    func load(directory: URL) async throws
    func generate(prompt: String, settings: InferenceSettings,
                  onEvent: @Sendable (InferenceEvent) async -> Void) async throws
    func clear() async
    func unload() async
}

public actor NativeRuntime: InferenceRuntime {
    private var container: ModelContainer?
    private var session: ChatSession?
    private var busy = false
    private var originalCacheLimit: Int?
    public init() {}

    public nonisolated static var readiness: String? {
        #if !arch(arm64)
        return "Local MLX inference requires Apple silicon. Monitoring remains available."
        #else
        guard MTLCreateSystemDefaultDevice() != nil else { return "A supported Metal device is unavailable." }
        return nil
        #endif
    }

    public func load(directory: URL) async throws {
        guard !busy, container == nil else { throw ControlError.message("Unload the current model before loading another.") }
        if let reason = Self.readiness { throw ControlError.message(reason) }
        busy = true; defer { busy = false }
        let validated = try ModelValidation.inspect(directory)
        guard validated.bytes < ProcessInfo.processInfo.physicalMemory / 2 else {
            throw ControlError.message("This model exceeds the conservative half-of-RAM weight limit. Choose a smaller model. Runtime memory can exceed file size.")
        }
        try Task.checkCancellation()
        let model = try await LLMModelFactory.shared.loadContainer(from: directory, using: LocalTokenizerLoader())
        try Task.checkCancellation()
        originalCacheLimit = Memory.cacheLimit
        Memory.cacheLimit = 64 * 1_048_576
        container = model
        session = ChatSession(model)
    }

    public func generate(prompt: String, settings: InferenceSettings,
                         onEvent: @Sendable (InferenceEvent) async -> Void) async throws {
        guard !busy, let session else { throw ControlError.message("Load a model before generating.") }
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, prompt.utf8.count <= 16_384 else {
            throw ControlError.message("Enter a prompt up to 16 KB.")
        }
        try settings.validate()
        busy = true; defer { busy = false }
        session.generateParameters = GenerateParameters(maxTokens: settings.maxTokens, maxKVSize: 4096,
                                                        temperature: settings.temperature, topP: settings.topP, seed: settings.seed)
        do {
            for try await event in session.streamDetails(to: prompt) {
                try Task.checkCancellation()
                switch event {
                case .chunk(let text): await onEvent(.text(text))
                case .info(let info):
                    await onEvent(.metrics(InferenceMetrics(tokens: info.generationTokenCount,
                        tokensPerSecond: info.tokensPerSecond,
                        seconds: info.generateTime, activeBytes: Memory.activeMemory, cacheBytes: Memory.cacheMemory)))
                default: break // No tools are registered or executed.
                }
            }
            await session.synchronize()
            Stream.gpu.synchronize()
            try Task.checkCancellation()
        } catch {
            await session.synchronize()
            Stream.gpu.synchronize()
            // A partial cancelled turn must not invisibly contaminate the next conversation.
            await session.clear()
            throw error
        }
    }

    public func clear() async { guard !busy else { return }; await session?.clear() }

    public func unload() async {
        guard !busy else { return }
        await session?.synchronize()
        session = nil; container = nil
        Stream.gpu.synchronize()
        Memory.clearCache()
        if let originalCacheLimit { Memory.cacheLimit = originalCacheLimit }
        originalCacheLimit = nil
    }
}

private struct LocalTokenizerLoader: MLXLMCommon.TokenizerLoader {
    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        LocalTokenizer(base: try await AutoTokenizer.from(modelFolder: directory))
    }
}

private struct LocalTokenizer: MLXLMCommon.Tokenizer {
    let base: any Tokenizers.Tokenizer
    func encode(text: String, addSpecialTokens: Bool) -> [Int] { base.encode(text: text, addSpecialTokens: addSpecialTokens) }
    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String { base.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens) }
    func convertTokenToId(_ token: String) -> Int? { base.convertTokenToId(token) }
    func convertIdToToken(_ id: Int) -> String? { base.convertIdToToken(id) }
    var bosToken: String? { base.bosToken }
    var eosToken: String? { base.eosToken }
    var unknownToken: String? { base.unknownToken }
    func applyChatTemplate(messages: [[String: any Sendable]], tools: [[String: any Sendable]]?,
                           additionalContext: [String: any Sendable]?) throws -> [Int] {
        try base.applyChatTemplate(messages: messages, tools: tools, additionalContext: additionalContext)
    }
}
