import Foundation
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The launch screen (#409) shows the default palette's own ground, in light
/// and in dark mode, so the app's first frame follows it without a flash.
@Suite struct LaunchGroundTests {
    static let name = "LaunchGround"

    /// Read from the built app: the launch screen names the color.
    @Test func theLaunchScreenNamesItsGround() throws {
        let screen = try #require(Bundle.main.infoDictionary?["UILaunchScreen"] as? [String: Any])
        #expect(screen["UIColorName"] as? String == Self.name)
        #expect(screen.count == 1)
    }

    /// The color, which the launch screen can only take from the asset
    /// catalog, is the default palette's ground: this holds the two alike.
    @Test(arguments: PaletteLint.schemes)
    func itIsTheDefaultPalettesGround(_ scheme: ColorScheme) throws {
        let color = try #require(UIColor(named: Self.name))
        let ground = PaletteLint.SRGB(PaletteID.fallback.colors.ground.color, scheme)
        let launch = PaletteLint.SRGB(Color(uiColor: color), scheme)
        #expect(launch.hex == ground.hex, "\(scheme): \(String(launch.hex, radix: 16)), not \(String(ground.hex, radix: 16))")
        #expect(launch.opacity == 1)
    }

    /// The one hand-written plist holds the launch screen and nothing else;
    /// every other key is generated from the spec.
    @Test func theHandWrittenPlistHoldsTheLaunchScreenAlone() throws {
        let data = try Data(contentsOf: EntitlementsTests.projectDir.appendingPathComponent("Info.plist"))
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(Array(plist.keys) == ["UILaunchScreen"])
        let spec = try String(contentsOf: EntitlementsTests.projectDir.appendingPathComponent("project.yml"), encoding: .utf8)
        #expect(spec.contains("\n        GENERATE_INFOPLIST_FILE: YES\n") && spec.contains("\n        INFOPLIST_FILE: Info.plist\n"))
    }
}
