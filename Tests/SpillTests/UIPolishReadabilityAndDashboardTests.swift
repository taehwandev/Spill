import XCTest
@testable import Spill

@MainActor
final class UIPolishReadabilityAndDashboardTests: XCTestCase {
    func testDashboardColumnsUseOneWidthAcrossStates() throws {
        XCTAssertEqual(TokenMeteringDashboardView.sidebarWidth, 232)
        XCTAssertEqual(TokenMeteringDashboardView.inspectorWidth, 304)

        let source = try readSource("Sources/Spill/TokenMetering/Dashboard/Screen/TokenMeteringDashboardView.swift")
        XCTAssertTrue(source.contains("Self.sidebarWidth"))
        XCTAssertTrue(source.contains("Self.inspectorWidth"))
    }

    func testComparisonBadgeUsesNeutralColorAndKeepsDirectionArrows() throws {
        let source = try readSource("Sources/Spill/TokenMetering/Dashboard/Components/DataDisplay/TokenMeteringDashboardDeltaBadge.swift")
        XCTAssertTrue(source.contains("arrow.up.right"))
        XCTAssertTrue(source.contains("arrow.down.right"))
        XCTAssertFalse(source.contains("Color.green"))
        XCTAssertTrue(source.contains("Color.primary.opacity(0.76)"))
    }

    func testSessionsCardProvidesExpandAndCollapseBeyondFiveItems() throws {
        XCTAssertEqual(TokenMeteringDashboardSessionsCard.collapsedSessionLimit, 5)
        let source = try readSource("Sources/Spill/TokenMetering/Dashboard/Sections/TokenMeteringDashboardSessionsCard.swift")
        XCTAssertTrue(source.contains("showsAllSessions"))
        XCTAssertTrue(source.contains("showAllSessionsToggle"))
        XCTAssertTrue(source.contains("TokenMeteringL10n.showAllRows("))
        XCTAssertTrue(source.contains("t(.showFewerRows)"))
        XCTAssertTrue(source.contains(".prefix(Self.collapsedSessionLimit)"))
    }

    func testShowAllAndShowFewerLocalizationsExistInAllThreeLanguages() {
        for language in TokenMeteringLanguage.allCases {
            let showAll = TokenMeteringL10n.showAllRows(count: 12, language: language)
            let showLess = TokenMeteringL10n.text(.showFewerRows, language: language)
            XCTAssertFalse(showAll.isEmpty)
            XCTAssertFalse(showLess.isEmpty)
            XCTAssertTrue(showAll.contains("12"))
        }
    }

    private func readSource(_ relativePath: String) throws -> String {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        return try String(
            contentsOf: root.appendingPathComponent(relativePath),
            encoding: .utf8
        )
    }
}
