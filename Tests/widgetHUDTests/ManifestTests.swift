import Foundation
import HUDKit
import XCTest
@testable import widgetHUD
import widgetHUDKit

/// The shipped machud.json and settings schemas are what MacHUD reads without launching
/// widgetHUD; keep them valid and in step with the code.
final class ManifestTests: XCTestCase {
    static var repo: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    static var resources: URL { repo.appendingPathComponent("Sources/widgetHUD/Resources") }

    private func manifest() throws -> HUDManifest {
        try HUDManifest.decode(Data(contentsOf: Self.resources.appendingPathComponent(HUDManifest.fileName)))
    }

    private func schema(_ name: String) throws -> HUDSettingsSchema {
        try HUDSettingsSchema.decode(Data(contentsOf: Self.resources.appendingPathComponent(name)))
    }

    func testCalendarIsOwnedByCalHUD() throws {
        XCTAssertEqual(try manifest().widgetPanels.map(\.id), ["clock", "weather"])
        let data = try Data(contentsOf: Self.resources.appendingPathComponent("Info.plist"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertNil(plist["NSCalendarsFullAccessUsageDescription"])
    }

    func testManifestFollowsTheConventions() throws {
        let manifest = try manifest()
        XCTAssertEqual(manifest.id, "xyz.machud.widgethud")
        XCTAssertEqual(manifest.socket, "widgethud", "socket name = CLI name = repo name")
    }

    func testAWidgetOnlyApp() throws {
        let manifest = try manifest()
        XCTAssertEqual(manifest.widgetPanels.map(\.id), ControlHost.widgetTypes)
        XCTAssertTrue(manifest.dockPanels.isEmpty, "no dock button")
        XCTAssertTrue(manifest.panels.allSatisfy { $0.kind == .widget })
        XCTAssertEqual(manifest.panel(id: "clock")?.widget?.sizes, [.small, .medium])
        XCTAssertEqual(manifest.panel(id: "weather")?.widget?.sizes, [.small, .medium, .large])
        XCTAssertTrue(manifest.widgetPanels.allSatisfy { $0.widget?.multiple == true })
    }

    @MainActor
    func testBuiltinManifestMirrorsTheFile() throws {
        XCTAssertEqual(ControlHost.builtinManifest, try manifest())
    }

    /// Every command is valid (HUDKit's rules: ids, one panel or action, an action listed in a
    /// panel's `verbs`, hotkeys) and names an action `performAction` handles. Static on purpose:
    /// a test never runs a command, since a real one may act on the user's Mac.
    @MainActor
    func testCommandsAreValidAndHandled() throws {
        let manifest = try manifest()
        try manifest.validate()
        XCTAssertEqual(manifest.usableCommands.count, manifest.commands.count)
        XCTAssertFalse(manifest.commands.isEmpty)
        for command in manifest.commands {
            if let action = command.action {
                XCTAssertTrue(ControlHost.actions.contains(action), "command \(command.id): performAction does not handle \(action)")
            }
        }
        let refresh = try XCTUnwrap(manifest.command(id: "refresh"))
        XCTAssertEqual(refresh.action, "refresh")
        XCTAssertNil(refresh.hotkey)
        XCTAssertFalse(refresh.confirm)
    }

    func testAppSettingsSchemaMatchesAppSettings() throws {
        let name = try XCTUnwrap(try manifest().panels.first { $0.settingsSchema != nil }?.settingsSchema)
        XCTAssertEqual(name, "settings.json")
        let schema = try schema(name)
        XCTAssertEqual(Set(schema.settings.map(\.key)), AppSettings.keys)
        // Every option the schema offers parses, and its default is the code's.
        for field in schema.settings {
            for option in field.options { XCTAssertNoThrow(try AppSettings().applying([field.key: option.value]), field.key) }
        }
        XCTAssertEqual(try AppSettings().applying(schema.defaults.mapValues { "\($0)" }), AppSettings())
    }

    /// Each type's per-instance schema lists the keys the Kit reads, with the Kit's defaults.
    func testInstanceSchemasMatchTheKit() throws {
        let manifest = try manifest()
        func instanceSchema(_ type: String) throws -> HUDSettingsSchema {
            try schema(XCTUnwrap(manifest.panel(id: type)?.widget?.settingsSchema))
        }
        let clock = try instanceSchema("clock"), weather = try instanceSchema("weather")
        XCTAssertEqual(Set(clock.settings.map(\.key)), ClockOptions.keys)
        XCTAssertEqual(Set(weather.settings.map(\.key)), WeatherOptions.keys)
        XCTAssertTrue(WeatherOptions.keys.isDisjoint(with: WeatherOptions.resolvedKeys), "lookup results stay out of the form")
        XCTAssertEqual(ClockOptions(settings: clock.defaults), ClockOptions(settings: [:]))
        XCTAssertEqual(WeatherOptions(settings: weather.defaults), WeatherOptions(settings: [:]))
        for schema in [clock, weather] { XCTAssertTrue(schema.settings.allSatisfy { $0.default != nil }) }
        XCTAssertEqual(Set(clock.field("style")?.options.map(\.value) ?? []), Set(ClockOptions.Style.allCases.map(\.rawValue)))
    }

    func testInfoPlistAndEntitlements() throws {
        let data = try Data(contentsOf: Self.resources.appendingPathComponent("Info.plist"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(plist["CFBundleIdentifier"] as? String, "xyz.machud.widgethud")
        XCTAssertEqual(plist["CFBundleExecutable"] as? String, "widgetHUD")
        XCTAssertEqual(plist["LSUIElement"] as? Bool, true)
        XCTAssertNotNil(plist["NSHumanReadableCopyright"])
        let ent = try Data(contentsOf: Self.repo.appendingPathComponent("widgetHUD.entitlements"))
        let entitlements = try XCTUnwrap(PropertyListSerialization.propertyList(from: ent, format: nil) as? [String: Any])
        XCTAssertNil(entitlements["com.apple.security.personal-information.calendars"])
    }
}
