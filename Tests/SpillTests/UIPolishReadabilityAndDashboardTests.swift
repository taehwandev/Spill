import XCTest
@testable import Spill

@MainActor
final class UIPolishReadabilityAndDashboardTests: XCTestCase {
    func testDashboardSideColumnUsesUnifiedWidthAcrossStates() throws {
        XCTAssertEqual(TokenMeteringDashboardView.sideColumnWidth, 304)

        let source = try readSource("Sources/Spill/TokenMetering/Dashboard/Screen/TokenMeteringDashboardView.swift")
        XCTAssertTrue(source.contains(".frame(width: Self.sideColumnWidth)"))
        XCTAssertFalse(source.contains(".frame(width: 286)"))
        XCTAssertFalse(source.contains(".frame(width: 320)"))
    }

    func testKPIComparisonBadgeUsesNeutralColorAndKeepsDirectionArrows() throws {
        let source = try readSource("Sources/Spill/TokenMetering/Dashboard/Sections/TokenMeteringDashboardKPIStrip.swift")
        XCTAssertTrue(source.contains(#""arrow.up.right" : "arrow.down.right""#))
        XCTAssertFalse(source.contains("Color.green : Color.red"))
        XCTAssertTrue(source.contains("Color.primary.opacity(0.76)"))
    }

    func testSessionsTableProvidesExpandAndCollapseBeyondEightItems() throws {
        XCTAssertEqual(TokenMeteringDashboardSessionsTable.collapsedSessionLimit, 8)
        let source = try readSource("Sources/Spill/TokenMetering/Dashboard/Sections/TokenMeteringDashboardSessionsTable.swift")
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
