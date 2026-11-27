import Foundation

private final class FixtureBundleAnchor: NSObject {}

/// Xcode copies the same fixtures into the test bundle; SwiftPM retains source-relative access.
func testFixtureURL(_ name: String) throws -> URL {
    #if !SWIFT_PACKAGE
    if let bundled = Bundle(for: FixtureBundleAnchor.self).url(forResource: name, withExtension: nil, subdirectory: "Fixtures") { return bundled }
    #endif
    let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures").appendingPathComponent(name)
    guard FileManager.default.fileExists(atPath: source.path) else {
        throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: name])
    }
    return source
}
