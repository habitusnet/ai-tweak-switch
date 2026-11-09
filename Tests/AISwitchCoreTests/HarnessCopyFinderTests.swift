import XCTest
@testable import AISwitchCore

final class HarnessCopyFinderTests: XCTestCase {
    private var home: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        let made = fm.temporaryDirectory.appendingPathComponent("finder-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: made, withIntermediateDirectories: true)
        home = URL(fileURLWithPath: String(cString: realpath(made.path, nil)), isDirectory: true)
    }
    override func tearDownWithError() throws { try? fm.removeItem(at: home) }

    @discardableResult
    private func file(_ relative: String, _ text: String = "#!/bin/sh\n", executable: Bool = true) throws -> URL {
        let url = home.appendingPathComponent(relative)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        if executable { try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
        return url
    }
    private func catalogue() throws -> HarnessCatalogue { try HarnessCatalogue.bundled() }
    private func finder(path: [String]) throws -> HarnessCopyFinder {
        HarnessCopyFinder(catalogue: try catalogue(), home: home, path: path.joined(separator: ":"),
                          systemRoot: home.appendingPathComponent("sysroot").path)
    }

    func testFindsCopiesInPathOrderWithRank() throws {
        try file("a/claude"); try file("b/claude")
        let copies = try finder(path: [home.appendingPathComponent("a").path, home.appendingPathComponent("b").path]).find()
            .filter { $0.harnessID == "claude-code" }
        XCTAssertEqual(copies.map(\.pathRank), [0, 1])
        XCTAssertEqual(copies.map(\.placeLabel), ["~/a/claude", "~/b/claude"])
    }

    func testResolvesSymlinkAndKeepsOriginal() throws {
        let target = try file(".local/share/claude/versions/2.1.319")
        try fm.createDirectory(at: home.appendingPathComponent("bin"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: home.appendingPathComponent("bin/claude"), withDestinationURL: target)
        let copy = try XCTUnwrap(try finder(path: [home.appendingPathComponent("bin").path]).find().first { $0.harnessID == "claude-code" && $0.pathRank == 0 })
        XCTAssertEqual(copy.originalPath, home.appendingPathComponent("bin/claude").path)
        XCTAssertEqual(copy.resolvedPath, target.path)
        XCTAssertEqual(copy.method, .nativeInstaller)
        XCTAssertEqual(copy.version, "2.1.319")
    }

    func testStaticVersionFromPackageJson() throws {
        try file("npm/lib/node_modules/@anthropic-ai/claude-code/package.json", #"{"name":"@anthropic-ai/claude-code","version":"2.1.0"}"#, executable: false)
        let cli = try file("npm/lib/node_modules/@anthropic-ai/claude-code/cli.js")
        try fm.createDirectory(at: home.appendingPathComponent("npm/bin"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: home.appendingPathComponent("npm/bin/claude"), withDestinationURL: cli)
        let copy = try XCTUnwrap(try finder(path: [home.appendingPathComponent("npm/bin").path]).find().first { $0.harnessID == "claude-code" })
        XCTAssertEqual(copy.version, "2.1.0")
        XCTAssertEqual(copy.method, .npmGlobal)
    }

    func testStaticVersionFromInfoPlist() throws {
        try file("Apps/Thing.app/Contents/Info.plist", """
        <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleShortVersionString</key><string>3.4.5</string></dict></plist>
        """, executable: false)
        try file("Apps/Thing.app/Contents/MacOS/kiro-cli")
        let copy = try XCTUnwrap(try finder(path: [home.appendingPathComponent("Apps/Thing.app/Contents/MacOS").path]).find().first { $0.harnessID == "kiro" })
        XCTAssertEqual(copy.version, "3.4.5")
    }

    func testUnknownVersionStaysNil() throws {
        try file("x/gemini")
        let copy = try XCTUnwrap(try finder(path: [home.appendingPathComponent("x").path]).find().first { $0.harnessID == "gemini-cli" })
        XCTAssertNil(copy.version)
        XCTAssertEqual(copy.method, .unknown)
    }

    func testOneOffRunnerCacheIsTrace() throws {
        try file(".npm/_npx/abc123/node_modules/@openai/codex/package.json", #"{"name":"@openai/codex","version":"0.99.0"}"#, executable: false)
        let copy = try XCTUnwrap(try finder(path: []).find().first { $0.harnessID == "codex-cli" })
        XCTAssertTrue(copy.oneOffTrace)
        XCTAssertEqual(copy.method, .oneOffRunner)
        XCTAssertEqual(copy.version, "0.99.0")
        XCTAssertNil(copy.pathRank)
    }

    func testKnownPlaceFoundWithoutPath() throws {
        try file(".ao/data/harnesses/codex/versions/v3/bin/codex")
        let copy = try XCTUnwrap(try finder(path: []).find().first { $0.harnessID == "codex-cli" })
        XCTAssertEqual(copy.method, .agentOrchestrator)
        XCTAssertNil(copy.pathRank)
    }

    func testHostilePathEntriesAreBounded() throws {
        try file("real/codex")
        var entries = ["relative/dir", "", home.appendingPathComponent("missing").path]
        entries += (0..<500).map { home.appendingPathComponent("none\($0)").path }
        entries.insert(home.appendingPathComponent("real").path, at: 1)
        let copies = try finder(path: entries).find().filter { $0.pathRank != nil }
        XCTAssertEqual(copies.map(\.placeLabel), ["~/real/codex"])
        XCTAssertEqual(copies.first?.pathRank, 1)
        try file("late/opencode")
        let late = try finder(path: entries + [home.appendingPathComponent("late").path]).find().filter { $0.harnessID == "opencode" && $0.pathRank != nil }
        XCTAssertTrue(late.isEmpty, "entries past the 64th are not read")
    }

    func testSymlinkLoopOnPathIsSkipped() throws {
        try fm.createDirectory(at: home.appendingPathComponent("loop"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: home.appendingPathComponent("loop/claude").path, withDestinationPath: home.appendingPathComponent("loop/claude2").path)
        try fm.createSymbolicLink(atPath: home.appendingPathComponent("loop/claude2").path, withDestinationPath: home.appendingPathComponent("loop/claude").path)
        XCTAssertTrue(try finder(path: [home.appendingPathComponent("loop").path]).find().filter { $0.pathRank != nil }.isEmpty)
    }

    func testNonExecutableFileIsNotACopy() throws {
        try file("sysroot/opt/homebrew/Cellar/opencode/2.2.6/etc/bash_completion.d/opencode", "complete -F x opencode\n", executable: false)
        try file("sysroot/opt/homebrew/Cellar/opencode/2.2.6/bin/opencode")
        try file("plain/codex", "text", executable: false)
        let copies = try finder(path: [home.appendingPathComponent("plain").path]).find()
        XCTAssertEqual(copies.filter { $0.harnessID == "opencode" }.map { $0.resolvedPath.hasSuffix("bin/opencode") }, [true])
        XCTAssertTrue(copies.filter { $0.harnessID == "codex-cli" }.isEmpty)
    }

    func testHermesInstallerLauncherIsAKnownPlace() throws {
        try file(".local/bin/hermes", "#!/usr/bin/env bash\nexec x\n")
        let copy = try XCTUnwrap(try finder(path: [home.appendingPathComponent(".local/bin").path]).find().first { $0.harnessID == "hermes-agent" })
        XCTAssertEqual(copy.method, .nativeInstaller)
    }

    func testNeverExecutes() throws {
        let marker = home.appendingPathComponent("ran")
        try file("bin/claude", "#!/bin/sh\ntouch \(marker.path)\n")
        _ = try finder(path: [home.appendingPathComponent("bin").path]).find()
        XCTAssertFalse(fm.fileExists(atPath: marker.path))
    }

    func testPlaceLabels() {
        XCTAssertEqual(HarnessCopyFinder.placeLabel(home.appendingPathComponent("x/y").path, home: home), "~/x/y")
        XCTAssertEqual(HarnessCopyFinder.placeLabel("/opt/homebrew/bin/codex", home: home), "/opt/homebrew/bin/codex")
        XCTAssertEqual(HarnessCopyFinder.placeLabel("/Applications/A.app/x", home: home), "/Applications/A.app/x")
        XCTAssertEqual(HarnessCopyFinder.placeLabel("/Volumes/Other/codex", home: home), "elsewhere")
    }
}
