import XCTest
@testable import Runner

/// Without these rows the companion's full mode has no preset, and every message fails.
final class CompanionPresetPatchTests: XCTestCase {
  private let bridge = URL(fileURLWithPath: "/private/var/App Support/dsh-go-bridge", isDirectory: true)
  private let bundle = """
    - insert:
        - id: dsh-go-bridge
          name: dsh-go-bridge
        # --- shared rows ---
        - id: preset-dsh-go-companion-full
          plugins:
            - name: dsh-go-bridge/companion/full-context

    """

  func testPresetsLoadTheContextByPathBesideTheAppsOwnRows() throws {
    let rows = try XCTUnwrap(CompanionPresetPatch.rows(bundle: bundle, bridge: bridge))
    let text = try CompanionPresetPatch.text(entries: [["insert": [["id": "dsh-go-ios-phone"]]]], presets: rows)
    XCTAssertEqual(text, """
      - {"insert":[{"id":"dsh-go-ios-phone"}]}
      - insert:
          - id: preset-dsh-go-companion-full
            plugins:
              - name: "/private/var/App Support/dsh-go-bridge/lib/companion/full-context.js"

      """)
  }

  func testUnknownBundleKeepsTheAppsOwnRows() throws {
    XCTAssertNil(CompanionPresetPatch.rows(bundle: "- insert: []\n", bridge: bridge))
    XCTAssertEqual(try CompanionPresetPatch.text(entries: [], presets: nil), "[]")
  }
}

/// The next Node version has to install over a copy this version left behind.
final class RuntimeUpgradeTests: XCTestCase {
  func testAnInstallFromAnotherNodeIsReadForItsFilesAndStillCheckedForSafety() throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("upgrade-" + UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: base) }
    func manifest(_ path: String, sha: String = String(repeating: "a", count: 64)) -> RuntimeManifest {
      RuntimeManifest(schema: 1, runtimeVersion: "older", dshVersion: "1", nodeVersion: "22.0.0",
        files: [RuntimeFile(path: path, size: 1, sha256: sha)])
    }
    func record(_ manifest: RuntimeManifest) throws {
      try JSONEncoder().encode(manifest).write(to: base.appendingPathComponent("installed.json"), options: .atomic)
    }
    let older = manifest("runtime/old-entry.mjs")
    XCTAssertThrowsError(try older.validated(), "as a bundled manifest it fails every fixed check")
    try record(older)
    XCTAssertEqual(try RuntimeInstaller(base: base).installed(), older)
    for unsafe in [manifest("../outside.js"), manifest("a/addon.node"), manifest("a.js", sha: "zz")] {
      try record(unsafe)
      XCTAssertThrowsError(try RuntimeInstaller(base: base).installed())
    }
  }
}

/// A launch with nothing changed answers from the receipt of the last full check instead of
/// decoding the bundled and installed file lists again. Anything that differs is the full check.
/// (Here beside the other EngineRuntime.swift tests.)
final class RuntimeReceiptTests: XCTestCase {
  private var base: URL!
  private var bundle: URL!

  override func setUpWithError() throws {
    bundle = try XCTUnwrap(
      Bundle.main.url(forResource: "runtime", withExtension: "zip", subdirectory: "dsh-runtime"),
      "this build of the app carries no runtime payload")
    base = FileManager.default.temporaryDirectory.appendingPathComponent("receipt-" + UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: base)
  }

  /// What install() publishes last: the bundle's own manifest as `installed.json`.
  private func installed(_ manifest: RuntimeManifest) throws {
    try JSONEncoder().encode(manifest).write(to: base.appendingPathComponent("installed.json"), options: .atomic)
  }

  func testReceiptAnswersOnlyWhileBundleAndInstallAreTheOnesChecked() throws {
    let installer = RuntimeInstaller(base: base)
    XCTAssertNil(installer.receipt(bundle: bundle), "no receipt before a full check")

    var clock = Date()
    let archive = try RuntimeArchive(url: bundle)
    try installed(archive.manifest)
    XCTAssertEqual(try installer.installed(), archive.manifest)
    let full = Date().timeIntervalSince(clock)

    let written = try XCTUnwrap(installer.writeReceipt(bundle: bundle, manifest: archive.manifest))
    clock = Date()
    let kept = try XCTUnwrap(installer.receipt(bundle: bundle))
    let fast = Date().timeIntervalSince(clock)
    XCTAssertEqual(kept, written)
    XCTAssertEqual(kept.runtimeVersion, archive.manifest.runtimeVersion)
    XCTAssertEqual(kept.dshVersion, archive.manifest.dshVersion)
    print(String(
      format: "RECEIPT_TIMING files=%d full_check_ms=%.1f receipt_ms=%.1f", archive.manifest.files.count, full * 1000,
      fast * 1000))

    // The install record changed by a byte: not the one that was checked.
    let record = base.appendingPathComponent("installed.json")
    let original = try Data(contentsOf: record)
    try (original + Data(" ".utf8)).write(to: record)
    XCTAssertNil(installer.receipt(bundle: bundle))
    try original.write(to: record)
    XCTAssertNotNil(installer.receipt(bundle: bundle))

    // An install in its journal (an upgrade under way or cut short).
    let journal = base.appendingPathComponent("installing.json")
    try Data("{}".utf8).write(to: journal)
    XCTAssertNil(installer.receipt(bundle: bundle))
    XCTAssertNil(installer.writeReceipt(bundle: bundle, manifest: archive.manifest))
    try FileManager.default.removeItem(at: journal)
    XCTAssertNotNil(installer.receipt(bundle: bundle))

    // Another bundle (an app update): one byte of its manifest differs.
    let other = base.appendingPathComponent("other.zip")
    var bytes = try Data(contentsOf: bundle)
    bytes[60] ^= 1
    try bytes.write(to: other)
    XCTAssertNil(installer.receipt(bundle: other))

    // Uninstalled.
    try FileManager.default.removeItem(at: record)
    XCTAssertNil(installer.receipt(bundle: bundle))
    try original.write(to: record)

    // A receipt of another schema, or not a receipt at all.
    let file = base.appendingPathComponent("receipt.json")
    let text = try String(contentsOf: file, encoding: .utf8)
    try Data(text.replacingOccurrences(of: "\"schema\":1", with: "\"schema\":2").utf8).write(to: file)
    XCTAssertNil(installer.receipt(bundle: bundle))
    try Data("not json".utf8).write(to: file)
    XCTAssertNil(installer.receipt(bundle: bundle))
  }

  func testManifestDigestRefusesWhatIsNotTheArchiveProfile() throws {
    XCTAssertNotNil(RuntimeArchive.manifestDigest(url: bundle))
    let junk = base.appendingPathComponent("junk.zip")
    try Data(repeating: 0, count: 4096).write(to: junk)
    XCTAssertNil(RuntimeArchive.manifestDigest(url: junk))
    XCTAssertNil(RuntimeArchive.manifestDigest(url: base.appendingPathComponent("absent.zip")))
  }
}
