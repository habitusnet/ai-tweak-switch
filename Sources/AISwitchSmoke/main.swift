import AISwitchCore
import AISwitchInference
import Foundation

/// Opt-in real-model check; never reads or writes system preferences or the user's journal.
@main
struct Smoke {
    static func main() async throws {
        guard CommandLine.arguments.contains("--run"), let index = CommandLine.arguments.firstIndex(of: "--library"),
              CommandLine.arguments.count > index + 1 else {
            FileHandle.standardError.write(Data("Usage: AISwitchSmoke --run --library <test-folder> [--quality] [--download]\n".utf8))
            exit(1)
        }
        let root = URL(fileURLWithPath: CommandLine.arguments[index + 1], isDirectory: true)
        let library = ModelLibrary(root: root)
        guard let model = CommandLine.arguments.contains("--quality") ? ModelDescriptor.catalog.last : ModelDescriptor.catalog.first else {
            throw ControlError.message("Model catalog is missing from the bundle.")
        }
        let folder: URL
        if CommandLine.arguments.contains("--download") {
            folder = try await library.download(model) { fraction, file in
                print("\(Int(fraction * 100))% \(file)")
            }
        } else {
            folder = library.directory(for: model)
            // A missing folder is the first-run case: say what to run instead of failing on a file check.
            guard FileManager.default.fileExists(atPath: folder.path) else {
                let quality = CommandLine.arguments.contains("--quality")
                FileHandle.standardError.write(Data("""
                    No prepared \(model.id) in \(root.path).
                    Run ./scripts/smoke.sh \(quality ? "--quality " : "")--download (\(quality ? "~880 MB" : "~148 MB")) once, then repeat offline without --download.

                    """.utf8))
                exit(1)
            }
        }
        for artifact in model.files { try ModelValidation.verify(folder.appendingPathComponent(artifact.name), artifact: artifact) }
        let runtime = NativeRuntime()
        try await runtime.load(directory: folder)
        print("Loaded: \(model.id) at \(model.revision)")
        var parameters = InferenceSettings(); parameters.maxTokens = 32; parameters.temperature = 0
        let evidence = Evidence()
        try await runtime.generate(prompt: "Name one planet in our solar system.", settings: parameters) { event in
            await evidence.accept(event)
        }
        guard await evidence.hasTextAndMetrics else { throw ControlError.message("Generation did not return text and completion metrics.") }
        await runtime.clear()
        print("Generation and context reset verified")
        parameters.maxTokens = 2048
        let cancellation = Task {
            try await runtime.generate(prompt: "Count from one to a thousand, one number at a time.", settings: parameters) { _ in }
        }
        try await Task.sleep(for: .milliseconds(250))
        cancellation.cancel()
        do { try await cancellation.value; print("Generation finished before cancellation") }
        catch is CancellationError { print("Cancellation settled") }
        await runtime.unload()
        print("Unloaded; reloading to verify lifecycle")
        try await runtime.load(directory: folder)
        await runtime.unload()
        print("PASS: prepare / validate / load / generate / clear / cancel / unload / reload")
    }
}

actor Evidence {
    var text = ""
    var hasMetrics = false
    var hasTextAndMetrics: Bool { !text.isEmpty && hasMetrics }
    func accept(_ event: InferenceEvent) {
        switch event {
        case .text(let value): text += value
        case .metrics(let value):
            hasMetrics = value.tokens > 0
            print("Measured \(value.tokens) tokens, \(String(format: "%.1f", value.tokensPerSecond)) tokens/s")
        }
    }
}
