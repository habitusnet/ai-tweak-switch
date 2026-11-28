import CryptoKit
import Foundation

public struct ModelArtifact: Codable, Sendable {
    public let name: String
    public let size: Int64
    public let digest: String
    public let algorithm: String
}

public struct ModelDescriptor: Codable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let revision: String
    public let files: [ModelArtifact]
    public let note: String
    public let license: String
    public var size: Int64 { files.reduce(0) { $0 + $1.size } }
    public var folderName: String { id.replacingOccurrences(of: "/", with: "--") + "--" + revision }

    /// A readable model name for a library folder: the catalog name for a pinned folder,
    /// otherwise the folder name without its trailing revision hash.
    public static func displayName(forFolder folder: String) -> String {
        if let match = catalog.first(where: { $0.folderName == folder }) { return match.name }
        return folder.replacingOccurrences(of: "--[0-9a-f]{40}$", with: "", options: .regularExpression)
    }

    /// Replaces library folder names inside recorded titles, including records written before names were resolved.
    public static func readableTitle(_ title: String) -> String {
        var text = title
        for item in catalog { text = text.replacingOccurrences(of: item.folderName, with: item.name) }
        return text.replacingOccurrences(of: "--[0-9a-f]{40}\\b", with: "", options: .regularExpression)
    }
    public static let catalog: [ModelDescriptor] = {
        guard let url = Bundle.module.url(forResource: "Models", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let values = try? JSONDecoder().decode([ModelDescriptor].self, from: data) else { return [] }
        return values
    }()
}

public struct ValidatedModel: Sendable {
    public let directory: URL
    public let bytes: UInt64
    public let architecture: String
}

public enum ModelValidation {
    public static func safeFilename(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\") && !name.contains("\0")
    }

    /// Benign metadata that Finder or git adds to folders. Matched by exact name, and only as regular files.
    public static let ignoredMetadataFiles: Set<String> = [".DS_Store", ".gitattributes", ".localized"]

    /// Imports are read-only. Reject symlinks and executable/custom-code layouts before native loading.
    public static func inspect(_ directory: URL) throws -> ValidatedModel {
        guard directory.isFileURL,
              (try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])).isDirectory == true,
              directory.standardizedFileURL == directory.resolvingSymlinksInPath().standardizedFileURL else {
            throw ControlError.message("Select a real model folder without symbolic links.")
        }
        let files = try FileManager.default.contentsOfDirectory(at: directory,
                         includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        var bytes: UInt64 = 0
        var weights = false
        for file in files {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isSymbolicLink != true, values.isRegularFile == true else {
                throw ControlError.message("Unsupported model file: \(file.lastPathComponent). Use a flat, data-only MLX model folder.")
            }
            // Finder and git metadata are tolerated by exact name only; the native loader never reads them.
            if ignoredMetadataFiles.contains(file.lastPathComponent) { continue }
            let kind = file.pathExtension
            // The native loader reads only an exact lowercase `safetensors` extension, so any other
            // spelling is rejected rather than allowed through without weight inspection.
            guard kind.lowercased() != "safetensors" || kind == "safetensors",
                  ["json", "safetensors", "txt", "md", "model", "jinja"].contains(kind.lowercased()) else {
                throw ControlError.message("Unsupported model file: \(file.lastPathComponent). Use a flat, data-only MLX model folder.")
            }
            bytes += UInt64(values.fileSize ?? 0)
            if kind == "safetensors" { try inspectWeights(file); weights = true }
            if kind != "safetensors", (values.fileSize ?? 0) > 32 * 1_048_576 {
                throw ControlError.message("Model metadata exceeds the supported size limit.")
            }
        }
        for name in ["config.json", "tokenizer.json", "tokenizer_config.json"] {
            guard files.contains(where: { $0.lastPathComponent == name }) else {
                throw ControlError.message("Missing \(name). Select a complete MLX model folder.")
            }
        }
        guard weights else {
            throw ControlError.message("No safetensors weights found.")
        }
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("config.json")))
        guard let config = object as? [String: Any], let type = config["model_type"] as? String,
              ["llama", "qwen2"].contains(type), config["auto_map"] == nil else {
            throw ControlError.message("This build supports data-only Llama/SmolLM2 and Qwen2 model layouts. Custom model code is not supported.")
        }
        if files.contains(where: { $0.lastPathComponent == "model.safetensors.index.json" }) {
            let index = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("model.safetensors.index.json"))) as? [String: Any]
            guard let mapping = index?["weight_map"] as? [String: String], !mapping.isEmpty,
                  mapping.values.allSatisfy({ safeFilename($0) && files.contains(directory.appendingPathComponent($0)) }) else {
                throw ControlError.message("The model index references missing or unsafe weight files.")
            }
        }
        return ValidatedModel(directory: directory, bytes: bytes, architecture: type)
    }

    private static func inspectWeights(_ file: URL) throws {
        let handle = try FileHandle(forReadingFrom: file); defer { try? handle.close() }
        guard let prefix = try handle.read(upToCount: 8), prefix.count == 8 else {
            throw ControlError.message("Truncated safetensors file.")
        }
        let length = prefix.enumerated().reduce(UInt64(0)) { $0 | UInt64($1.element) << ($1.offset * 8) }
        let fileSize = UInt64(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        guard length > 0, length < 32 * 1_048_576, fileSize >= 8 + length,
              let header = try handle.read(upToCount: Int(length)), header.count == length,
              let entries = try JSONSerialization.jsonObject(with: header) as? [String: Any] else {
            throw ControlError.message("Invalid safetensors header.")
        }
        for (key, value) in entries where key != "__metadata__" {
            guard let tensor = value as? [String: Any], let offsets = tensor["data_offsets"] as? [UInt64],
                  offsets.count == 2, offsets[0] <= offsets[1], offsets[1] <= fileSize - 8 - length else {
                throw ControlError.message("Invalid or truncated weight data.")
            }
        }
    }

    /// Streams the file once through the digest the artifact names, checking for cancellation between chunks.
    public static func verify(_ file: URL, artifact: ModelArtifact) throws {
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, Int64(values.fileSize ?? -1) == artifact.size else {
            throw ControlError.message("Size or file type mismatch for \(artifact.name). Download again.")
        }
        var digest: any IncrementalDigest
        switch artifact.algorithm {
        case "sha256": digest = SHA256Digest()
        case "git-sha1": digest = GitBlobDigest(size: artifact.size)
        default: throw ControlError.message("Unsupported integrity algorithm for \(artifact.name). The file was not accepted.")
        }
        let handle = try FileHandle(forReadingFrom: file); defer { try? handle.close() }
        try Task.checkCancellation()
        // A pool per chunk, so each read's buffer is released before the next instead of when verification ends.
        while try autoreleasepool(invoking: {
            guard let data = try handle.read(upToCount: 1_048_576), !data.isEmpty else { return false }
            try Task.checkCancellation()
            digest.update(data); return true
        }) {}
        try Task.checkCancellation()
        guard digest.hex() == artifact.digest else {
            throw ControlError.message("Integrity check failed for \(artifact.name). The file was not accepted.")
        }
    }

    /// Verifies every artifact in `folder` off the caller's actor. Unlike `Task.detached`, this runs as
    /// part of the calling task, so cancelling that task (Stop) interrupts hashing between chunks.
    @concurrent
    public static func verify(_ artifacts: [ModelArtifact], in folder: URL) async throws {
        for artifact in artifacts { try verify(folder.appendingPathComponent(artifact.name), artifact: artifact) }
    }
}

private protocol IncrementalDigest {
    mutating func update(_ data: Data)
    func hex() -> String
}

private struct SHA256Digest: IncrementalDigest {
    var state = SHA256()
    mutating func update(_ data: Data) { state.update(data: data) }
    func hex() -> String { state.finalize().map { String(format: "%02x", $0) }.joined() }
}

/// Git blob object ID: SHA-1 over `blob <size>\0` followed by the file bytes.
private struct GitBlobDigest: IncrementalDigest {
    var state = Insecure.SHA1()
    init(size: Int64) { state.update(data: Data("blob \(size)\0".utf8)) }
    mutating func update(_ data: Data) { state.update(data: data) }
    func hex() -> String { state.finalize().map { String(format: "%02x", $0) }.joined() }
}

public actor ModelLibrary {
    private struct Ownership: Codable, Equatable { let id: String; let revision: String }
    public let root: URL
    public init(root: URL) { self.root = root }
    public nonisolated func directory(for model: ModelDescriptor) -> URL { root.appendingPathComponent(model.folderName, isDirectory: true) }

    public func download(_ model: ModelDescriptor, progress: @Sendable (Double, String) async -> Void) async throws -> URL {
        guard model.revision.count == 40, model.revision.allSatisfy(\.isHexDigit),
              model.files.allSatisfy({ ModelValidation.safeFilename($0.name) }) else {
            throw ControlError.message("Invalid pinned model manifest.")
        }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard root.standardizedFileURL == root.resolvingSymlinksInPath().standardizedFileURL else {
            throw ControlError.message("The model library must not use symbolic links.")
        }
        let destination = directory(for: model)
        if FileManager.default.fileExists(atPath: destination.path) {
            try verifyOwnership(destination, model: model)
            try await ModelValidation.verify(model.files, in: destination)
            _ = try ModelValidation.inspect(destination)
            return destination
        }
        let staging = root.appendingPathComponent(model.folderName + ".partial", isDirectory: true)
        if FileManager.default.fileExists(atPath: staging.path) {
            try verifyOwnership(staging, model: model)
        } else {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let receipt = try JSONEncoder().encode(Ownership(id: model.id, revision: model.revision))
            try receipt.write(to: staging.appendingPathComponent(".aiswitch-owner.json"), options: .atomic)
        }
        guard staging.standardizedFileURL == staging.resolvingSymlinksInPath().standardizedFileURL else {
            throw ControlError.message("Unsafe download staging directory.")
        }
        guard let free = try root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage else {
            throw ControlError.message("Available disk space could not be checked. Review the library location and disk access before retrying.")
        }
        guard free > model.size + 256 * 1_048_576 else { throw ControlError.message("Not enough disk space for this model and a download safety margin.") }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 3600
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var completed: Int64 = 0
        for artifact in model.files {
            try Task.checkCancellation()
            await progress(Double(completed) / Double(model.size), "Preparing \(artifact.name)")
            let target = staging.appendingPathComponent(artifact.name)
            if (try? ModelValidation.verify(target, artifact: artifact)) == nil {
                let url = URL(string: "https://huggingface.co/\(model.id)/resolve/\(model.revision)/\(artifact.name)")!
                try Task.checkCancellation()
                let temporary: URL
                let response: URLResponse
                do { (temporary, response) = try await session.download(from: url) }
                catch let error as URLError {
                    if Task.isCancelled { throw CancellationError() }
                    throw ControlError.message(error.code == .timedOut
                        ? "The model download timed out. Retry when the connection improves; verified files will be reused."
                        : "The model download could not reach its source. Check your connection or import prepared local files. Verified files will be reused on retry.")
                }
                defer { try? FileManager.default.removeItem(at: temporary) }
                guard let http = response as? HTTPURLResponse else {
                    throw ControlError.message("The model source returned an unexpected response. No file was accepted.")
                }
                if http.statusCode != 200 { throw ControlError.message(Self.downloadFailure(http.statusCode)) }
                try ModelValidation.verify(temporary, artifact: artifact)
                if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
                try FileManager.default.moveItem(at: temporary, to: target)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
            }
            completed += artifact.size
            await progress(Double(completed) / Double(model.size), "Verified \(artifact.name)")
        }
        _ = try ModelValidation.inspect(staging)
        try FileManager.default.moveItem(at: staging, to: destination)
        return destination
    }

    public nonisolated static func downloadFailure(_ status: Int) -> String {
        switch status {
        case 401, 403:
            return "The model source refused access (HTTP \(status)). This preview downloads public models only. Review the model source or import prepared local files."
        case 404:
            return "The pinned model file is unavailable (HTTP 404). Review the model source or import prepared local files; retrying cannot restore a missing source file."
        case 429:
            return "The model source is rate limiting downloads (HTTP 429). Wait before retrying; verified files will be reused."
        case 500...599:
            return "The model source is temporarily unavailable (HTTP \(status)). Retry later; verified files will be reused."
        default:
            return "The model download failed (HTTP \(status)). Review the source before retrying. No file was accepted."
        }
    }

    /// Only exact catalog-owned paths are removable. Imports never enter this API.
    public func remove(_ model: ModelDescriptor) throws {
        for suffix in ["", ".partial"] {
            let target = root.appendingPathComponent(model.folderName + suffix)
            guard target.deletingLastPathComponent().standardizedFileURL == root.standardizedFileURL,
                  target.standardizedFileURL == target.resolvingSymlinksInPath().standardizedFileURL else {
                throw ControlError.message("Unsafe model cleanup path.")
            }
            if FileManager.default.fileExists(atPath: target.path) {
                try verifyOwnership(target, model: model)
                try FileManager.default.removeItem(at: target)
            }
        }
    }

    private func verifyOwnership(_ directory: URL, model: ModelDescriptor) throws {
        let receipt = directory.appendingPathComponent(".aiswitch-owner.json")
        guard directory.standardizedFileURL == directory.resolvingSymlinksInPath().standardizedFileURL,
              (try? receipt.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true,
              let data = try? Data(contentsOf: receipt),
              let owner = try? JSONDecoder().decode(Ownership.self, from: data),
              owner == Ownership(id: model.id, revision: model.revision) else {
            throw ControlError.message("This directory has no matching AI Switch ownership receipt. Its files were left untouched.")
        }
    }
}
