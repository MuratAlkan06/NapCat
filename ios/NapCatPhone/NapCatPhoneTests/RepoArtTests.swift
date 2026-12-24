import CoreGraphics
import Foundation
@testable import NapCatPhone
import Testing
import UIKit

/// The cat's drawings (#409): the repository's own art/idle, bundled whole
/// and in place, the ones the Mac's menu bar frames are rendered from.
@Suite struct RepoArtTests {
    static let artDir = CloudKitStructureTests.repoRoot.appendingPathComponent("art/idle")

    static func pngs(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".png") }.sorted()
    }

    /// The app holds the folder's drawings and no other, each byte for byte
    /// as the repository has it, and `RepoArt` names each of them.
    @Test func theCatIsTheRepositorysDrawingForDrawing() throws {
        let bundled: URL = try #require(Bundle.main.resourceURL).appendingPathComponent("idle")
        let names: [String] = try Self.pngs(in: Self.artDir)
        #expect(names.count == RepoArt.idleCount)
        #expect(try Self.pngs(in: bundled) == names)
        #expect((0..<RepoArt.idleCount).map { "\(RepoArt.idle($0)).png" } == names.map { "idle/\($0)" })
        for name in names {
            let source: Data = try Data(contentsOf: Self.artDir.appendingPathComponent(name))
            #expect(try Data(contentsOf: bundled.appendingPathComponent(name)) == source, "\(name) is not the repository's")
        }
        for number in 0..<RepoArt.idleCount {
            let image: UIImage = try #require(UIImage(named: RepoArt.idle(number)), "drawing \(number) does not load")
            #expect(image.size == CGSize(width: 640, height: 640))
        }
    }

    /// One source, no second copy: the project names the repository's
    /// folder, and nothing under ios/ holds a drawing of its own.
    @Test func theDrawingsAreReferencedInPlace() throws {
        let spec: String = try String(contentsOf: EntitlementsTests.projectDir.appendingPathComponent("project.yml"), encoding: .utf8)
        #expect(spec.contains("\n      - path: ../../art/idle\n        group: RepoArt\n        type: folder\n        buildPhase: resources\n"))
        #expect(CloudKitStructureTests.occurrences(of: "/art/", in: spec) == 1, "one folder of art, and no other file")
        let project: String = try String(contentsOf: EntitlementsTests.projectDir
            .appendingPathComponent("NapCatPhone.xcodeproj/project.pbxproj"), encoding: .utf8)
        #expect(project.contains("path = ../../art/idle; sourceTree = SOURCE_ROOT;"))
        let held: [String] = try #require(FileManager.default.subpaths(atPath: EntitlementsTests.projectDir.path))
        #expect(held.contains { $0.hasSuffix("AppIcon.png") }, "vacuity: the folder's pictures are seen")
        #expect(held.filter { $0.hasSuffix(".png") && !$0.hasSuffix("AppIcon.png") && !$0.contains("DerivedData") }.isEmpty)
    }

    /// What `CatView` takes off under him: every drawing's paws reach the
    /// line it leaves, and none goes further than the drawing itself.
    @Test func hisPawsReachTheLineInEveryDrawing() throws {
        for number in 0..<RepoArt.idleCount {
            let drawing: CGImage = try #require(UIImage(named: RepoArt.idle(number))?.cgImage)
            let picture = Picture(drawing)
            let lowest: Int = try #require(picture.inkedRows.last)
            let line: Double = Double(picture.height) * (1 - RepoArt.belowPaws)
            #expect(Double(lowest) + 1 >= line, "drawing \(number) floats: \(lowest), the line is at \(line)")
        }
        #expect(RepoArt.belowPaws > 0 && RepoArt.belowPaws < 0.02)
    }
}
