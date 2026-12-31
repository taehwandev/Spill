import Foundation
import XCTest
@testable import Spill

private final class LimitCaptureCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int { lock.withLock { count } }

    func increment() {
        lock.withLock { count += 1 }
    }
}

final class TokenUsageLimitTests: XCTestCase {
    func testDailyLimitUsageKeepsResetConsumptionAcrossDays() throws {
        let fileURL = temporaryDirectory().appendingPathComponent("limit-snapshots.json")
        let times = [
            "2026-10-14T09:00:00Z", "2026-10-14T09:10:00Z",
            "2026-10-14T10:20:00Z", "2026-10-14T10:30:00Z",
            "2026-10-15T00:10:00Z"
        ].compactMap(ISO8601DateFormatter.parseTokenUsageDate(from:))
        XCTAssertEqual(times.count, 5)
        let store = TokenUsageLimitSnapshotStore(
            fileURL: fileURL,
            timeZone: TimeZone(secondsFromGMT: 0)!,
            now: { times[4].addingTimeInterval(3_600) }
        )
        for (index, percent) in [10.0, 20, 5, 35, 45].enumerated() {
            store.mergeSnapshots(for: .codex, with: [
                snapshot(tool: .codex, key: "codex:primary", label: "Weekly",
                         usedPercent: percent, capturedAt: times[index])
            ])
        }
        store.mergeSnapshots(for: .codex, with: [
            snapshot(tool: .codex, key: "codex:primary", label: "Weekly",
                     usedPercent: 45, capturedAt: times[4])
        ])

        let reader = TokenUsageLimitSnapshotStore(fileURL: fileURL, timeZone: TimeZone(secondsFromGMT: 0)!)
        let first = try XCTUnwrap(reader.dailyUsage(for: "2026-10-14").first)
        XCTAssertEqual(first.startPercent, 10)
        XCTAssertEqual(first.endPercent, 35)
        XCTAssertEqual(first.peakPercent, 35)
        XCTAssertEqual(first.consumedDeltaPercent, 45)
        let second = try XCTUnwrap(reader.dailyUsage(for: "2026-10-15").first)
        XCTAssertEqual(second.startPercent, 0)
        XCTAssertEqual(second.endPercent, 45)
        XCTAssertEqual(second.consumedDeltaPercent, 45)
    }

    func testSnapshotStoreRoundTripsAndMergesPerLimitInsteadOfReplacing() throws {
        let fileURL = temporaryDirectory().appendingPathComponent("limit-snapshots.json")
        let capturedAt = Date(timeIntervalSince1970: 1_000_000)
        let clock = { capturedAt.addingTimeInterval(60) }
        let store = TokenUsageLimitSnapshotStore(fileURL: fileURL, now: clock)

        store.mergeSnapshots(for: .codex, with: [
            snapshot(tool: .codex, key: "codex:primary", label: "Weekly", usedPercent: 60, capturedAt: capturedAt),
            snapshot(tool: .codex, key: "spark:primary", label: "Spark Weekly", usedPercent: 0, capturedAt: capturedAt),
        ])
        store.mergeSnapshots(for: .claude, with: [
            snapshot(tool: .claude, key: "session", label: "5-hour", usedPercent: 93, capturedAt: capturedAt),
        ])

        // A fresh instance over the same file sees both tools (cross-process shape).
        let reader = TokenUsageLimitSnapshotStore(fileURL: fileURL, now: clock)
        XCTAssertEqual(reader.allSnapshots().count, 3)
        XCTAssertEqual(reader.snapshots(for: .codex).count, 2)

        // A pass that only reports one Codex limit updates that limit and
        // leaves the other standing. Whole-set replacement used to delete it,
        // which is what made the chip flicker between windows.
        store.mergeSnapshots(for: .codex, with: [
            snapshot(tool: .codex, key: "codex:primary", label: "Weekly", usedPercent: 69, capturedAt: capturedAt),
        ])
        XCTAssertEqual(
            reader.snapshots(for: .codex).map(\.limitKey).sorted(),
            ["codex:primary", "spark:primary"]
        )
        XCTAssertEqual(
            reader.snapshots(for: .codex).first { $0.limitKey == "codex:primary" }?.usedPercent,
            69
        )
        XCTAssertEqual(reader.snapshots(for: .claude).count, 1)

        // An empty capture changes nothing at all.
        store.mergeSnapshots(for: .codex, with: [])
        XCTAssertEqual(reader.snapshots(for: .codex).count, 2)

        XCTAssertEqual(reader.snapshots(for: .claude).count, 1)
    }

    func testLimitsAgeOutOnTheirOwnRetentionClock() throws {
        let fileURL = temporaryDirectory().appendingPathComponent("limit-snapshots.json")
        let capturedAt = Date(timeIntervalSince1970: 1_000_000)
        var clockValue = capturedAt
        let store = TokenUsageLimitSnapshotStore(fileURL: fileURL, now: { clockValue })

        let weekly = snapshot(
            tool: .codex, key: "codex:primary", label: "Weekly",
            usedPercent: 60, capturedAt: capturedAt
        )
        store.mergeSnapshots(for: .codex, with: [weekly])

        // Retention for a weekly window is two windows; a quiet fortnight is
        // still inside it, so an unused tool keeps its chip.
        clockValue = capturedAt.addingTimeInterval(13 * 24 * 3_600)
        XCTAssertEqual(store.snapshots(for: .codex).count, 1)

        // Past that, the limit no longer describes the account.
        clockValue = capturedAt.addingTimeInterval(15 * 24 * 3_600)
        XCTAssertTrue(store.snapshots(for: .codex).isEmpty)
    }

    func testClosedWindowResolvesToResetInsteadOfDisappearing() throws {
        let fileURL = temporaryDirectory().appendingPathComponent("limit-snapshots.json")
        let capturedAt = Date(timeIntervalSince1970: 1_000_000)
        let resetsAt = capturedAt.addingTimeInterval(2 * 3_600)
        var clockValue = capturedAt
        let store = TokenUsageLimitSnapshotStore(fileURL: fileURL, now: { clockValue })

        // Codex writes its rate limits on every turn, so a window that closed
        // with no newer reading is a window that genuinely went unspent.
        store.mergeSnapshots(for: .codex, with: [
            TokenUsageLimitSnapshot(
                aiTool: .codex, limitKey: "codex:secondary", label: "5-hour",
                usedPercent: 93, remainingCredits: nil, windowMinutes: 300,
                resetsAt: resetsAt, capturedAt: capturedAt, source: .serverExact
            )
        ])

        // Inside the window the stored reading stands unchanged.
        clockValue = capturedAt.addingTimeInterval(3_600)
        let open = try XCTUnwrap(store.snapshots(for: .codex).first)
        XCTAssertEqual(open.usedPercent, 93)
        XCTAssertFalse(open.locallyReset)

        // After the reset moment the allowance is known to be full again. The
        // gauge stays on the chip instead of vanishing, is stamped at the reset
        // moment rather than at capture time, and claims no next reset because
        // a session window opens on first use, not on a clock.
        clockValue = resetsAt.addingTimeInterval(600)
        let reset = try XCTUnwrap(store.snapshots(for: .codex).first)
        XCTAssertEqual(reset.usedPercent, 0)
        XCTAssertEqual(reset.remainingPercent, 100)
        XCTAssertTrue(reset.locallyReset)
        XCTAssertNil(reset.resetsAt)
        XCTAssertEqual(reset.capturedAt, resetsAt)
        XCTAssertFalse(reset.isExpiredReading)
        // The file itself keeps the raw reading; only the read is resolved.
        XCTAssertEqual(store.storedSnapshots().first?.usedPercent, 93)
    }

    func testClosedWindowFromAnOnDemandCacheReportsUnknownRatherThanFull() throws {
        let fileURL = temporaryDirectory().appendingPathComponent("limit-snapshots.json")
        let capturedAt = Date(timeIntervalSince1970: 1_000_000)
        let resetsAt = capturedAt.addingTimeInterval(2 * 3_600)
        var clockValue = capturedAt
        let store = TokenUsageLimitSnapshotStore(fileURL: fileURL, now: { clockValue })

        // Claude Code refreshes this cache only when the user runs `/usage`,
        // so a whole window can be spent without a single new reading landing.
        store.mergeSnapshots(for: .claude, with: [
            TokenUsageLimitSnapshot(
                aiTool: .claude, limitKey: "session_5h", label: "5-hour",
                usedPercent: 93, remainingCredits: nil, windowMinutes: 300,
                resetsAt: resetsAt, capturedAt: capturedAt, source: .clientCache
            )
        ])

        // Inside the window the reading still describes the window it measured.
        clockValue = capturedAt.addingTimeInterval(3_600)
        XCTAssertEqual(store.snapshots(for: .claude).first?.usedPercent, 93)

        // Past the reset it does not, and nothing was read to replace it. The
        // limit keeps its place and its capture stamp but withdraws its value,
        // because "full again" here would be told to a user who may have just
        // exhausted the window.
        clockValue = resetsAt.addingTimeInterval(600)
        let expired = try XCTUnwrap(store.snapshots(for: .claude).first)
        XCTAssertNil(expired.usedPercent)
        XCTAssertNil(expired.remainingPercent)
        XCTAssertTrue(expired.isExpiredReading)
        XCTAssertFalse(expired.locallyReset)
        XCTAssertNil(expired.resetsAt)
        XCTAssertEqual(expired.capturedAt, capturedAt)
        // The raw reading survives on disk, so a later fix or a fresh capture
        // is never working from a value this resolution threw away.
        XCTAssertEqual(store.storedSnapshots().first?.usedPercent, 93)
    }

    func testAnExpiredClaudeReadingLosesItsSlotWithoutDimmingWeeklyGauge() throws {
        let capturedAt = Date().addingTimeInterval(-21 * 3_600)
        let strip = TokenMeteringDashboardLimitsPresentation(
            snapshots: [
                TokenUsageLimitSnapshot(
                    aiTool: .claude, limitKey: "session_5h", label: "5-hour",
                    usedPercent: 44, remainingCredits: nil, windowMinutes: 300,
                    resetsAt: capturedAt.addingTimeInterval(3_600),
                    capturedAt: capturedAt, source: .clientCache
                ).resolved(at: Date()),
                TokenUsageLimitSnapshot(
                    aiTool: .claude, limitKey: "week_all", label: "Weekly",
                    usedPercent: 36, remainingCredits: nil, windowMinutes: 10_080,
                    resetsAt: Date().addingTimeInterval(2 * 24 * 3_600),
                    capturedAt: capturedAt, source: .clientCache
                ),
            ],
            tools: [.claude],
            language: .english
        )

        let group = try XCTUnwrap(strip.toolGroups.first { $0.tool == .claude })
        // The five-hour reading has no value left, so it cannot hold a slot —
        // only the weekly is drawn, and the five-hour falls behind `+1`.
        XCTAssertEqual(group.gauges.map(\.limitKey), ["week_all"])
        XCTAssertEqual(group.extraCount, 1)
        // The hidden, expired five-hour value cannot dim the valid weekly
        // reading. Its age remains available in the detail popover.
        XCTAssertFalse(TokenMeteringDashboardLimitsPresentation.outlivesWindow(
            group.gauges[0], at: Date()
        ))
        XCTAssertNotNil(TokenMeteringDashboardLimitsPresentation.ageLabel(
            for: group.gauges[0], at: Date(), language: .english
        ))
    }

    func testSnapshotFilesWrittenBeforeTheResetFlagStillDecode() throws {
        let fileURL = temporaryDirectory().appendingPathComponent("limit-snapshots.json")
        let capturedAt = Date(timeIntervalSince1970: 1_000_000)
        // Exactly the shape already sitting on users' disks: no locallyReset key.
        let legacy = #"""
        [{"aiTool":"codex","capturedAt":"1970-01-12T13:46:40Z","label":"Weekly","limitKey":"codex:primary","resetsAt":"1970-01-12T14:46:40Z","source":"server_exact","usedPercent":2,"windowMinutes":10080}]
        """#
        try legacy.write(to: fileURL, atomically: true, encoding: .utf8)

        let store = TokenUsageLimitSnapshotStore(
            fileURL: fileURL,
            now: { capturedAt.addingTimeInterval(60) }
        )
        let restored = try XCTUnwrap(store.storedSnapshots().first)
        XCTAssertEqual(restored.limitKey, "codex:primary")
        XCTAssertEqual(restored.usedPercent, 2)
        XCTAssertFalse(restored.locallyReset)
        // And the upgraded reader merges onto it rather than dropping it.
        store.mergeSnapshots(for: .codex, with: [
            snapshot(tool: .codex, key: "codex:secondary", label: "5-hour", usedPercent: 10, capturedAt: capturedAt),
        ])
        XCTAssertEqual(store.snapshots(for: .codex).count, 2)
    }

    func testLimitsFormatStringsResolveInsteadOfRenderingTheirOwnKeys() {
        // These four strings were registered as `format.limits_*` while
        // `localizedFormat` looks them up under the `token_metering.` prefix
        // every other format key uses, so the popover and tooltips rendered
        // raw key names at the user. A failed lookup returns the key itself.
        for language in TokenMeteringLanguage.allCases {
            let rendered = [
                TokenMeteringL10n.limitsPercentLeft("61", language: language),
                TokenMeteringL10n.limitsResetsAt("8/30 15:00", language: language),
                TokenMeteringL10n.limitsCapturedAt("8/30 13:41", language: language),
                TokenMeteringL10n.limitsAge("3h", language: language),
            ]
            for text in rendered {
                XCTAssertFalse(
                    text.contains("token_metering."),
                    "\(language.rawValue) leaked a localization key: \(text)"
                )
                XCTAssertFalse(text.contains("format.limits"), "unresolved key: \(text)")
            }
            // The substituted value must actually appear in the result.
            XCTAssertTrue(rendered[1].contains("8/30 15:00"))
            XCTAssertTrue(rendered[3].contains("3h"))
        }
    }

    func testEveryVisibleToolKeepsAChipEvenWithNoReading() {
        let capturedAt = Date(timeIntervalSince1970: 1_000_000)
        let codex = TokenUsageLimitSnapshot(
            aiTool: .codex, limitKey: "codex:primary", label: "Weekly",
            usedPercent: 43, remainingCredits: nil, windowMinutes: 10_080,
            resetsAt: nil, capturedAt: capturedAt, source: .serverExact
        )
        let strip = TokenMeteringDashboardLimitsPresentation(
            snapshots: [codex],
            tools: [.codex, .claude, .antigravity],
            language: .english
        )

        // A tool that reported nothing still holds its place in the row. Chips
        // that come and go are harder to read than one that is simply blank.
        // Antigravity gets no blank placeholder: it persists no window
        // percentage, so a blank there would mean "never", not "not yet".
        let groups = strip.toolGroups
        XCTAssertEqual(groups.map(\.tool), [.codex, .claude])
        XCTAssertEqual(groups.first { $0.tool == .codex }?.gauges.count, 1)
        XCTAssertTrue(groups.first { $0.tool == .claude }?.gauges.isEmpty ?? false)
        XCTAssertNil(groups.first { $0.tool == .antigravity })

        // But it is not blocked: a real Antigravity reading brings its chip
        // back on its own, so nothing needs editing if that day comes.
        let withAntigravity = TokenMeteringDashboardLimitsPresentation(
            snapshots: [
                codex,
                TokenUsageLimitSnapshot(
                    aiTool: .antigravity, limitKey: "agy_quota:gemini:weekly", label: "Gemini Weekly",
                    usedPercent: 12, remainingCredits: nil, windowMinutes: 10_080,
                    resetsAt: nil, capturedAt: capturedAt, source: .serverExact
                ),
            ],
            tools: [.codex, .claude, .antigravity],
            language: .english
        )
        XCTAssertEqual(withAntigravity.toolGroups.map(\.tool), [.codex, .claude, .antigravity])
        XCTAssertEqual(
            withAntigravity.toolGroups.first { $0.tool == .antigravity }?.gauges.count,
            1
        )
        // An empty group has no gauge whose freshness could be shown.
        XCTAssertTrue(groups.first { $0.tool == .claude }?.gauges.isEmpty ?? false)
        XCTAssertEqual(groups.first { $0.tool == .claude }?.extraCount, 0)
    }

    func testEstimatedSnapshotsAreNeverServedToTheUI() throws {
        let fileURL = temporaryDirectory().appendingPathComponent("limit-snapshots.json")
        let capturedAt = Date(timeIntervalSince1970: 1_000_000)
        let store = TokenUsageLimitSnapshotStore(
            fileURL: fileURL,
            now: { capturedAt.addingTimeInterval(60) }
        )

        // A file written before estimates were retired still holds them.
        store.mergeSnapshots(for: .claude, with: [
            TokenUsageLimitSnapshot(
                aiTool: .claude, limitKey: "week_all", label: "Weekly",
                usedPercent: 78, remainingCredits: nil, windowMinutes: 10_080,
                resetsAt: nil, capturedAt: capturedAt, source: .estimated
            )
        ])

        // It stays on disk but never reaches a surface: a percentage derived
        // from the user's own past burn is not the limit percentage the chip
        // would appear to be reporting.
        XCTAssertEqual(store.storedSnapshots().count, 1)
        XCTAssertTrue(store.allSnapshots().isEmpty)
        XCTAssertTrue(store.snapshots(for: .claude).isEmpty)
    }

    func testABlankChipSaysWhetherAReadingWentStaleOrNeverArrived() {
        let capturedAt = Date(timeIntervalSince1970: 1_000_000)
        func group(_ snapshots: [TokenUsageLimitSnapshot]) -> TokenMeteringDashboardLimitsPresentation.ToolGroup {
            let strip = TokenMeteringDashboardLimitsPresentation(
                snapshots: snapshots,
                tools: [.codex, .claude],
                language: .english
            )
            return strip.toolGroups.first { $0.tool == .claude }!
        }

        // Nothing was ever read for this tool: the value has not arrived yet.
        XCTAssertEqual(
            TokenMeteringDashboardLimitsPresentation.emptyReason(for: group([])),
            .limitsNoReading
        )

        // A reading did arrive, and its window closed before anything replaced
        // it. That is a different sentence: the number went out of date rather
        // than never existing, and only the second wording is true here.
        let closedUnread = TokenUsageLimitSnapshot(
            aiTool: .claude, limitKey: "session_5h", label: "5-hour",
            usedPercent: 93, remainingCredits: nil, windowMinutes: 300,
            resetsAt: capturedAt.addingTimeInterval(3_600),
            capturedAt: capturedAt, source: .clientCache
        ).resolved(at: capturedAt.addingTimeInterval(20 * 3_600))
        XCTAssertTrue(closedUnread.isExpiredReading)

        let expiredGroup = group([closedUnread])
        XCTAssertTrue(expiredGroup.gauges.isEmpty)
        XCTAssertEqual(
            TokenMeteringDashboardLimitsPresentation.emptyReason(for: expiredGroup),
            .limitsWindowClosedUnread
        )
    }

    func testStatuslineReadingIsExactAndSurvivesAClosedWindow() throws {
        let root = temporaryDirectory()
        let readingURL = root.appendingPathComponent("claude-statusline.json")
        let capturedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let reading: [String: Any] = [
            "schema_version": 1,
            "ai_tool": "claude",
            "captured_at": ISO8601DateFormatter.tokenUsage.string(from: capturedAt),
            "windows": [
                ["key": "five_hour", "window_minutes": 300, "used_percent": 31,
                 "resets_at": ISO8601DateFormatter.tokenUsage.string(
                     from: capturedAt.addingTimeInterval(3_600)
                 )],
                ["key": "seven_day", "window_minutes": 10_080, "used_percent": 13],
            ] as [[String: Any]],
        ]
        try JSONSerialization.data(withJSONObject: reading).write(to: readingURL)

        let snapshots = TokenUsageClaudeStatuslineCapture(
            readingURL: readingURL,
            now: { capturedAt }
        ).latestSnapshots().sorted { ($0.windowMinutes ?? 0) < ($1.windowMinutes ?? 0) }

        // The keys match the cached-utilization capture's, so a reading from
        // either source updates the same limit instead of adding a chip.
        XCTAssertEqual(snapshots.map(\.limitKey), ["session_5h", "week_all"])
        XCTAssertEqual(snapshots.first?.usedPercent, 31)
        XCTAssertEqual(snapshots.last?.usedPercent, 13)

        // Tagged as a source that writes while the tool runs, which is what
        // lets a closed window resolve to its post-reset value again instead
        // of withdrawing its number the way an on-demand cache must.
        XCTAssertTrue(snapshots.allSatisfy { $0.source == .serverExact })
        let reset = try XCTUnwrap(snapshots.first)
            .resolved(at: capturedAt.addingTimeInterval(7_200))
        XCTAssertTrue(reset.locallyReset)
        XCTAssertFalse(reset.isExpiredReading)
        XCTAssertEqual(reset.usedPercent, 0)
    }

    func testStatuslineReadingOnlyReplacesAnOlderClaudeReading() throws {
        let root = temporaryDirectory()
        let readingURL = root.appendingPathComponent("claude-statusline.json")
        let store = TokenUsageLimitSnapshotStore(
            fileURL: root.appendingPathComponent("limit-snapshots.json"),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let statuslineAt = Date(timeIntervalSince1970: 1_799_990_000)
        try JSONSerialization.data(withJSONObject: [
            "captured_at": ISO8601DateFormatter.tokenUsage.string(from: statuslineAt),
            "windows": [["window_minutes": 300, "used_percent": 31]] as [[String: Any]],
        ]).write(to: readingURL)

        let capture = TokenUsageClaudeStatuslineCapture(
            readingURL: readingURL,
            now: { statuslineAt }
        )

        // Nothing stored yet: the harvested reading lands.
        XCTAssertTrue(capture.captureLatestSnapshots(into: store))
        XCTAssertEqual(store.snapshots(for: .claude).first?.usedPercent, 31)

        // A newer cache reading must not be overwritten by the same harvested
        // file on the next pass; the fresher source wins, not the later caller.
        store.mergeSnapshots(for: .claude, with: [
            TokenUsageLimitSnapshot(
                aiTool: .claude, limitKey: "session_5h", label: "5-hour",
                usedPercent: 62, remainingCredits: nil, windowMinutes: 300,
                resetsAt: nil, capturedAt: statuslineAt.addingTimeInterval(600),
                source: .clientCache
            )
        ])
        XCTAssertFalse(capture.captureLatestSnapshots(into: store))
        XCTAssertEqual(store.snapshots(for: .claude).first?.usedPercent, 62)
    }

    func testGaugeAgeIgnoresReadingsThatNoLongerCarryAValue() {
        // The strip reads the wall clock, so the fixture hangs off it too.
        let now = Date()
        // A live weekly reading beside a five-hour one whose window closed
        // unread three days ago: exactly what a machine looks like once the
        // status line supersedes the on-demand cache for some windows.
        let liveWeekly = TokenUsageLimitSnapshot(
            aiTool: .claude, limitKey: "week_all", label: "Weekly",
            usedPercent: 7, remainingCredits: nil, windowMinutes: 10_080,
            resetsAt: nil, capturedAt: now.addingTimeInterval(-2 * 3_600),
            source: .serverExact
        )
        let closedUnread = TokenUsageLimitSnapshot(
            aiTool: .claude, limitKey: "session_5h", label: "5-hour",
            usedPercent: 31, remainingCredits: nil, windowMinutes: 300,
            resetsAt: now.addingTimeInterval(-70 * 3_600),
            capturedAt: now.addingTimeInterval(-72 * 3_600), source: .clientCache
        ).resolved(at: now)
        XCTAssertTrue(closedUnread.isExpiredReading)

        let group = TokenMeteringDashboardLimitsPresentation(
            snapshots: [liveWeekly, closedUnread],
            tools: [.claude],
            language: .english
        ).toolGroups.first { $0.tool == .claude }

        // Only the visible weekly reading contributes a chip age. The closed
        // five-hour reading remains available in the detail popover.
        XCTAssertEqual(group?.gauges.map(\.limitKey), ["week_all"])
        XCTAssertEqual(
            TokenMeteringDashboardLimitsPresentation.ageLabel(for: liveWeekly, at: now, language: .english),
            TokenMeteringL10n.limitsAge("2h", language: .english)
        )
        XCTAssertTrue(TokenMeteringDashboardLimitsPresentation.outlivesWindow(closedUnread, at: now))
    }

    func testOverflowLimitDoesNotAgeVisibleGauges() throws {
        let now = Date()
        func claude(_ key: String, _ label: String, _ used: Double, _ minutes: Int, ageHours: Double)
            -> TokenUsageLimitSnapshot {
            TokenUsageLimitSnapshot(
                aiTool: .claude, limitKey: key, label: label, usedPercent: used,
                remainingCredits: nil, windowMinutes: minutes,
                resetsAt: now.addingTimeInterval(2 * 24 * 3_600),
                capturedAt: now.addingTimeInterval(-ageHours * 3_600),
                source: key.hasPrefix("weekly_scoped") ? .clientCache : .serverExact
            )
        }

        // The model-scoped weekly only ever arrives with the on-demand cache,
        // so it lags by however long ago usage was last fetched. It takes the
        // third column and must not make the two live gauges look three days old.
        let group = try XCTUnwrap(TokenMeteringDashboardLimitsPresentation(
            snapshots: [
                claude("session_5h", "5-hour", 8, 300, ageHours: 0),
                claude("week_all", "Weekly", 8, 10_080, ageHours: 0),
                claude("weekly_scoped_fable", "Fable", 4, 10_080, ageHours: 72),
            ],
            tools: [.claude],
            language: .english
        ).toolGroups.first { $0.tool == .claude })

        XCTAssertEqual(group.gauges.map(\.limitKey), ["session_5h", "week_all", "weekly_scoped_fable"])
        XCTAssertEqual(group.extraCount, 0)
        for gauge in group.gauges where gauge.limitKey != "weekly_scoped_fable" {
            XCTAssertNil(TokenMeteringDashboardLimitsPresentation.ageLabel(for: gauge, at: now, language: .english))
            XCTAssertFalse(TokenMeteringDashboardLimitsPresentation.outlivesWindow(gauge, at: now))
        }
        // Age is marked per column: only the older model-scoped weekly
        // carries it, never the live gauges beside it.
        let overflow = try XCTUnwrap(group.snapshots.first { $0.limitKey == "weekly_scoped_fable" })
        XCTAssertNotNil(TokenMeteringDashboardLimitsPresentation.ageLabel(
            for: overflow, at: now, language: .english
        ))
    }

    func testOldCodexModelPoolDoesNotAgeOrDimFreshOverallWeeklyGauge() throws {
        let now = Date()
        let oldSpark = TokenUsageLimitSnapshot(
            aiTool: .codex, limitKey: "codex_bengalfox:primary", label: "GPT-5.3-Codex-Spark",
            usedPercent: 0, remainingCredits: nil, windowMinutes: 300,
            resetsAt: nil, capturedAt: now.addingTimeInterval(-5 * 86_400 - 3_600),
            source: .serverExact, locallyReset: true
        )
        let freshWeekly = TokenUsageLimitSnapshot(
            aiTool: .codex, limitKey: "codex:primary", label: "Weekly",
            usedPercent: 43, remainingCredits: nil, windowMinutes: 10_080,
            resetsAt: now.addingTimeInterval(6 * 86_400),
            capturedAt: now.addingTimeInterval(-120), source: .serverExact
        )
        let group = try XCTUnwrap(TokenMeteringDashboardLimitsPresentation(
            snapshots: [oldSpark, freshWeekly], tools: [.codex], language: .english
        ).toolGroups.first)

        XCTAssertEqual(group.gauges.map(\.limitKey), ["codex_bengalfox:primary", "codex:primary"])
        XCTAssertEqual(freshWeekly.remainingPercent, 57)
        XCTAssertEqual(
            TokenMeteringDashboardLimitsPresentation.ageLabel(for: oldSpark, at: now, language: .english),
            TokenMeteringL10n.limitsAge("5d", language: .english)
        )
        XCTAssertTrue(TokenMeteringDashboardLimitsPresentation.outlivesWindow(oldSpark, at: now))
        XCTAssertNil(TokenMeteringDashboardLimitsPresentation.ageLabel(for: freshWeekly, at: now, language: .english))
        XCTAssertFalse(TokenMeteringDashboardLimitsPresentation.outlivesWindow(freshWeekly, at: now))
    }

    func testLimitInboxMonitorCapturesOnWriteAndAnnouncesOnlyRealChanges() throws {
        let root = temporaryDirectory()
        let inbox = root.appendingPathComponent("limit-inbox", isDirectory: true)
        let store = TokenUsageLimitSnapshotStore(
            fileURL: root.appendingPathComponent("limit-snapshots.json")
        )
        let center = NotificationCenter()
        var captureResults = [true, false]
        var captureCount = 0
        let monitor = TokenUsageLimitInboxMonitor(
            directoryURL: inbox,
            snapshotStore: store,
            notificationCenter: center,
            minimumCaptureInterval: 0,
            capture: { _ in
                captureCount += 1
                return captureResults.isEmpty ? false : captureResults.removeFirst()
            }
        )

        var announced = 0
        let token = center.addObserver(
            forName: TokenUsageLimitInboxMonitor.limitsDidChangeNotification,
            object: nil,
            queue: nil
        ) { _ in announced += 1 }
        defer { center.removeObserver(token) }

        // Starting captures whatever is already waiting, because a reading can
        // predate the process that watches for it.
        monitor.start()
        defer { monitor.stop() }

        let started = Date()
        while captureCount < 1, Date().timeIntervalSince(started) < 2 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertGreaterThanOrEqual(captureCount, 1)
        XCTAssertEqual(announced, 1)

        // A capture that stores nothing must stay silent, so a burst of status
        // line writes carrying the same reading cannot churn the surfaces.
        try "{}".write(
            to: inbox.appendingPathComponent("claude-statusline.json"),
            atomically: true,
            encoding: .utf8
        )
        let secondStarted = Date()
        while captureCount < 2, Date().timeIntervalSince(secondStarted) < 2 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertEqual(announced, 1)

        // The directory is created rather than assumed, so a cold install can
        // watch it before the adapter has ever run.
        XCTAssertTrue(FileManager.default.fileExists(atPath: inbox.path))
    }

    func testLimitInboxMonitorCoalescesABurstOfWritesIntoOneTrailingCapture() throws {
        let root = temporaryDirectory()
        let inbox = root.appendingPathComponent("limit-inbox", isDirectory: true)
        let captureCount = LimitCaptureCounter()
        let monitor = TokenUsageLimitInboxMonitor(
            directoryURL: inbox,
            snapshotStore: TokenUsageLimitSnapshotStore(
                fileURL: root.appendingPathComponent("limit-snapshots.json")
            ),
            notificationCenter: NotificationCenter(),
            minimumCaptureInterval: 0.4,
            capture: { _ in
                captureCount.increment()
                return false
            }
        )
        monitor.start()
        defer { monitor.stop() }

        let reading = inbox.appendingPathComponent("claude-statusline.json")
        for index in 0..<30 {
            try "{\"n\":\(index)}".write(to: reading, atomically: true, encoding: .utf8)
        }
        let started = Date()
        while Date().timeIntervalSince(started) < 1.2 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }

        // The start-up capture, then a single trailing one for the whole burst.
        XCTAssertGreaterThanOrEqual(captureCount.value, 2)
        XCTAssertLessThanOrEqual(captureCount.value, 3)
    }

    func testStatuslineReadingThatRepeatsTheStoredValuesIsNotRewritten() throws {
        let root = temporaryDirectory()
        let readingURL = root.appendingPathComponent("claude-statusline.json")
        let storeURL = root.appendingPathComponent("limit-snapshots.json")
        let store = TokenUsageLimitSnapshotStore(
            fileURL: storeURL,
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let firstAt = Date(timeIntervalSince1970: 1_799_990_000)
        func writeReading(at date: Date, usedPercent: Int) throws {
            try JSONSerialization.data(withJSONObject: [
                "captured_at": ISO8601DateFormatter.tokenUsage.string(from: date),
                "windows": [["window_minutes": 300, "used_percent": usedPercent]] as [[String: Any]],
            ]).write(to: readingURL)
        }
        func capture(at date: Date) -> Bool {
            TokenUsageClaudeStatuslineCapture(readingURL: readingURL, now: { date })
                .captureLatestSnapshots(into: store)
        }

        try writeReading(at: firstAt, usedPercent: 31)
        XCTAssertTrue(capture(at: firstAt))

        // Same numbers a few seconds later: nothing worth a disk write.
        try writeReading(at: firstAt.addingTimeInterval(5), usedPercent: 31)
        XCTAssertFalse(capture(at: firstAt.addingTimeInterval(5)))

        // A changed number lands immediately.
        try writeReading(at: firstAt.addingTimeInterval(6), usedPercent: 32)
        XCTAssertTrue(capture(at: firstAt.addingTimeInterval(6)))

        // Unchanged numbers still refresh the timestamp once it is a minute old.
        try writeReading(at: firstAt.addingTimeInterval(90), usedPercent: 32)
        XCTAssertTrue(capture(at: firstAt.addingTimeInterval(90)))
    }

    func testMostConstrainedPicksTheLowestRemainingPercentage() {
        let snapshots = [
            snapshot(tool: .codex, key: "a", label: "Weekly", usedPercent: 60, capturedAt: Date()),
            snapshot(tool: .codex, key: "b", label: "5-hour", usedPercent: 97, capturedAt: Date()),
        ]
        XCTAssertEqual(TokenUsageLimitSnapshotStore.mostConstrained(in: snapshots)?.limitKey, "b")
    }

    func testCodexCaptureParsesNamedLimitsFromSessionTail() throws {
        let sessionsRoot = temporaryDirectory()
        let dayDirectory = sessionsRoot.appendingPathComponent("2026/08/02", isDirectory: true)
        try FileManager.default.createDirectory(at: dayDirectory, withIntermediateDirectories: true)

        let olderLine = rateLimitLine(
            timestamp: "2026-08-02T07:00:00.000Z",
            limitID: "codex",
            usedPercent: 55.5,
            windowMinutes: 10_080,
            resetsAt: 1_786_160_796
        )
        let newerLine = rateLimitLine(
            timestamp: "2026-08-02T08:09:31.676Z",
            limitID: "codex",
            usedPercent: 69.0,
            windowMinutes: 10_080,
            resetsAt: 1_786_160_796
        )
        let sparkLine = rateLimitLine(
            timestamp: "2026-08-02T08:00:00.000Z",
            limitID: "gpt-5.3-codex-spark",
            usedPercent: 0,
            windowMinutes: 10_080,
            resetsAt: 1_786_253_160
        )
        let noise = #"{"timestamp":"2026-08-02T08:09:32.000Z","type":"event_msg","payload":{"type":"agent_message"}}"#
        let contents = [olderLine, sparkLine, noise, newerLine].joined(separator: "\n") + "\n"
        try contents.write(
            to: dayDirectory.appendingPathComponent("session.jsonl"),
            atomically: true,
            encoding: .utf8
        )

        let fileURL = sessionsRoot.appendingPathComponent("limit-snapshots.json")
        let store = TokenUsageLimitSnapshotStore(
            fileURL: fileURL,
            now: { Date(timeIntervalSince1970: 2_000_000) }
        )
        let capture = TokenUsageCodexLimitCapture(sessionsDirectory: sessionsRoot)
        capture.captureLatestSnapshots(into: store)

        let captured = store.snapshots(for: .codex).sorted { $0.limitKey < $1.limitKey }
        XCTAssertEqual(captured.map(\.limitKey), ["codex:primary", "gpt-5.3-codex-spark:primary"])

        let weekly = try XCTUnwrap(captured.first { $0.limitKey == "codex:primary" })
        // The newest snapshot per limit wins, not the first one encountered.
        XCTAssertEqual(weekly.usedPercent, 69.0)
        XCTAssertEqual(weekly.remainingPercent, 31.0)
        XCTAssertEqual(weekly.label, "Weekly")
        XCTAssertEqual(weekly.windowMinutes, 10_080)
        XCTAssertEqual(weekly.resetsAt, Date(timeIntervalSince1970: 1_786_160_796))
        XCTAssertEqual(weekly.source, .serverExact)
        // capturedAt is the moment the reading was true — the session line's own
        // timestamp — not the moment Spill scanned the file. Stamping the scan
        // time made every Codex gauge look permanently fresh however long ago
        // Codex last ran, defeating the as-of display.
        // The store's ISO-8601 encoding drops sub-second precision, so compare
        // to the second.
        let lineTimestamp = try XCTUnwrap(
            ISO8601DateFormatter.parseTokenUsageDate(from: "2026-08-02T08:09:31.676Z")
        )
        XCTAssertEqual(
            weekly.capturedAt.timeIntervalSince1970,
            lineTimestamp.timeIntervalSince1970,
            accuracy: 1
        )

        let spark = try XCTUnwrap(captured.first { $0.limitKey == "gpt-5.3-codex-spark:primary" })
        XCTAssertEqual(spark.label, "GPT 5.3 Codex Spark")
        XCTAssertEqual(spark.remainingPercent, 100.0)
    }

    func testDisplayLabelPrefersServerNamesAndHumanizesNamelessLimitIDs() {
        // A server-provided limit_name is already the display name.
        XCTAssertEqual(
            TokenUsageCodexLimitCapture.displayLabel(
                limitID: "codex_bengalfox",
                limitName: "GPT-5.3-Codex-Spark",
                windowMinutes: 10_080
            ),
            "GPT-5.3-Codex-Spark"
        )
        XCTAssertEqual(
            TokenUsageCodexLimitCapture.displayLabel(limitID: "codex", limitName: nil, windowMinutes: 10_080),
            "Weekly"
        )
        XCTAssertEqual(
            TokenUsageCodexLimitCapture.displayLabel(limitID: "codex", limitName: nil, windowMinutes: 300),
            "5-hour"
        )
        XCTAssertEqual(
            TokenUsageCodexLimitCapture.displayLabel(
                limitID: "gpt-5.3-codex-spark",
                limitName: nil,
                windowMinutes: 10_080
            ),
            "GPT 5.3 Codex Spark"
        )
    }

    func testCodexCaptureRetiresMissingSiblingInsideACompleteLimitGroup() throws {
        let sessionsRoot = temporaryDirectory()
        let sessionURL = sessionsRoot.appendingPathComponent("session.jsonl")
        let initialOverall = rateLimitLine(
            timestamp: "2026-08-02T08:00:00.000Z",
            limitID: "codex",
            usedPercent: 30,
            windowMinutes: 10_080,
            resetsAt: 1_786_160_796,
            secondaryUsedPercent: 40,
            secondaryWindowMinutes: 300,
            secondaryResetsAt: 1_786_125_196
        )
        let independentNamedPool = rateLimitLine(
            timestamp: "2026-08-02T08:01:00.000Z",
            limitID: "gpt-5.3-codex-spark",
            usedPercent: 10,
            windowMinutes: 10_080,
            resetsAt: 1_786_253_160
        )
        try [initialOverall, independentNamedPool].joined(separator: "\n").write(
            to: sessionURL,
            atomically: true,
            encoding: .utf8
        )

        let now = try XCTUnwrap(
            ISO8601DateFormatter.parseTokenUsageDate(from: "2026-08-02T08:03:00.000Z")
        )
        let store = TokenUsageLimitSnapshotStore(
            fileURL: sessionsRoot.appendingPathComponent("limit-snapshots.json"),
            now: { now }
        )
        let capture = TokenUsageCodexLimitCapture(sessionsDirectory: sessionsRoot)
        capture.captureLatestSnapshots(into: store)
        XCTAssertEqual(
            Set(store.snapshots(for: .codex).map(\.limitKey)),
            ["codex:primary", "codex:secondary", "gpt-5.3-codex-spark:primary"]
        )

        // The next overall payload is complete for `limit_id = codex` and says
        // secondary is absent. That must retire only the old overall sibling;
        // the independent named pool remains untouched.
        let weeklyOnlyOverall = rateLimitLine(
            timestamp: "2026-08-02T08:02:00.000Z",
            limitID: "codex",
            usedPercent: 31,
            windowMinutes: 10_080,
            resetsAt: 1_786_160_796
        )
        try [initialOverall, independentNamedPool, weeklyOnlyOverall].joined(separator: "\n").write(
            to: sessionURL,
            atomically: true,
            encoding: .utf8
        )
        capture.captureLatestSnapshots(into: store)

        XCTAssertEqual(
            Set(store.snapshots(for: .codex).map(\.limitKey)),
            ["codex:primary", "gpt-5.3-codex-spark:primary"]
        )
        XCTAssertEqual(
            store.snapshots(for: .codex).first { $0.limitKey == "codex:primary" }?.usedPercent,
            31
        )
    }

    func testCodexCaptureSurvivesMissingDirectoryAndMalformedLines() throws {
        let root = temporaryDirectory()
        let store = TokenUsageLimitSnapshotStore(
            fileURL: root.appendingPathComponent("limit-snapshots.json")
        )

        // Missing sessions directory: captures nothing, crashes nothing.
        TokenUsageCodexLimitCapture(
            sessionsDirectory: root.appendingPathComponent("missing", isDirectory: true)
        ).captureLatestSnapshots(into: store)
        XCTAssertTrue(store.allSnapshots().isEmpty)

        // Malformed rate-limit lines are skipped.
        let dayDirectory = root.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: dayDirectory, withIntermediateDirectories: true)
        try #"{"broken": "rate_limits""#.write(
            to: dayDirectory.appendingPathComponent("bad.jsonl"),
            atomically: true,
            encoding: .utf8
        )
        TokenUsageCodexLimitCapture(sessionsDirectory: dayDirectory)
            .captureLatestSnapshots(into: store)
        XCTAssertTrue(store.allSnapshots().isEmpty)
    }

    func testDashboardIntegratesTheLimitsStripWithPanelSummaryRefresh() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let dashboardView = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/Spill/TokenMetering/Dashboard/Screen/TokenMeteringDashboardView.swift"
            ),
            encoding: .utf8
        )
        let strip = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/Spill/TokenMetering/Dashboard/Sections/TokenMeteringDashboardLimitsStrip.swift"
            ),
            encoding: .utf8
        )

        XCTAssertTrue(dashboardView.contains("TokenMeteringDashboardLimitsPresentation("))
        // Refresh rides the panel-summary publisher; no dedicated timer.
        XCTAssertTrue(dashboardView.contains(".onReceive(store.$panelSummary)"))
        // The strip honors the tool-hiding setting like every other surface.
        XCTAssertTrue(dashboardView.contains("snapshots: visibleLimitSnapshots"))
        XCTAssertTrue(
            dashboardView.contains(
                "return limitSnapshots.filter { visibleTools.contains($0.aiTool) }"
            )
        )
        XCTAssertFalse(strip.contains("Timer"))
        // Shared ring thresholds: warning at 20% remaining, critical at 5%.
        XCTAssertTrue(strip.contains("remaining <= 5"))
        XCTAssertTrue(strip.contains("remaining <= 20"))
        // Estimated readings carry the mandated tilde prefix.
        XCTAssertTrue(strip.contains(#"source == .estimated ? "~" : """#))
        // Slots come from the windows in the data, never from a hardcoded
        // five-hour/weekly pair, and extras stay behind +n.
        XCTAssertFalse(strip.contains("fiveHourWindowMinutes"))
        XCTAssertFalse(strip.contains("weeklyWindowMinutes"))
        XCTAssertTrue(strip.contains("Dictionary(grouping: windowed) { $0.windowMinutes ?? 0 }"))
        // Limits are spelled out in columns, never squeezed behind a `+n`
        // count the reader has to open to understand.
        let tabLimits = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/Spill/TokenMetering/Dashboard/Navigation/TokenMeteringDashboardSidebarLimits.swift"
            ),
            encoding: .utf8
        )
        XCTAssertFalse(tabLimits.contains(#"Text("+\(group.extraCount)")"#))
        XCTAssertTrue(tabLimits.contains("presentation.columnValue(for: gauge)"))
        XCTAssertTrue(tabLimits.contains("presentation.columnReset(for: gauge, now: now)"))
    }

    func testClaudeCaptureReadsExactCachedUtilization() {
        let now = Date(timeIntervalSince1970: 1_785_852_800)
        let cache: [String: Any] = [
            "fetchedAtMs": 1_785_852_770_507.0,
            "utilization": [
                "limits": [
                    ["kind": "session", "percent": 13.0, "severity": "normal",
                     "resets_at": "2026-08-04T18:10:00.390172+00:00"],
                    ["kind": "weekly_all", "percent": 30.0,
                     "resets_at": "2026-08-07T18:00:00.390204+00:00"],
                    ["kind": "weekly_scoped", "percent": 29.0,
                     "resets_at": "2026-08-07T18:00:00.390666+00:00",
                     "scope": ["model": ["display_name": "Fable"]]],
                    // An already-closed window is kept, not dropped: the store
                    // resolves it to its post-reset value so the gauge stays.
                    ["kind": "session", "percent": 99.0,
                     "resets_at": "2026-08-01T00:00:00+00:00"],
                    // A kind nobody has shipped yet still becomes a gauge, so a
                    // rename degrades to "listed in the popover", not to gone.
                    ["kind": "weekly_burst", "percent": 4.0,
                     "resets_at": "2026-08-07T18:00:00+00:00"],
                    // No reset moment: a spend or credit row, not a window.
                    ["kind": "spend", "percent": 0.0],
                ] as [[String: Any]],
            ] as [String: Any],
        ]

        let snapshots = TokenUsageClaudeLimitCapture.snapshots(
            cachedUsageUtilization: cache,
            now: now
        )
        XCTAssertEqual(snapshots.count, 5)
        XCTAssertTrue(snapshots.allSatisfy { $0.source == .clientCache })
        XCTAssertTrue(snapshots.allSatisfy { $0.aiTool == .claude })
        // capturedAt is the cache's own fetch time, not the read time.
        XCTAssertEqual(
            snapshots.first?.capturedAt.timeIntervalSince1970 ?? 0,
            1_785_852_770.507,
            accuracy: 0.01
        )
        let session = snapshots.first { $0.limitKey == "session_5h" }
        XCTAssertEqual(session?.usedPercent, 13)
        XCTAssertEqual(session?.windowMinutes, 300)
        XCTAssertNotNil(session?.resetsAt)
        let weekly = snapshots.first { $0.limitKey == "week_all" }
        XCTAssertEqual(weekly?.label, "Weekly")
        XCTAssertEqual(weekly?.usedPercent, 30)
        let scoped = snapshots.first { $0.limitKey == "weekly_scoped_fable" }
        XCTAssertEqual(scoped?.label, "Fable")
        XCTAssertEqual(scoped?.windowMinutes, 10_080)
        XCTAssertTrue(scoped?.isScopedVariant ?? false)
        // An unrecognised window claims no window length, so it never takes a
        // chip slot it might not belong in.
        let unknown = snapshots.first { $0.limitKey == "kind_weekly_burst" }
        XCTAssertEqual(unknown?.label, "Weekly Burst")
        XCTAssertNil(unknown?.windowMinutes)
        // The spend row has no reset moment and is not a window gauge.
        XCTAssertNil(snapshots.first { $0.label.lowercased().contains("spend") })

        // Malformed or absent caches produce nothing.
        XCTAssertTrue(
            TokenUsageClaudeLimitCapture.snapshots(cachedUsageUtilization: nil, now: now).isEmpty
        )
        XCTAssertTrue(
            TokenUsageClaudeLimitCapture.snapshots(
                cachedUsageUtilization: ["utilization": ["limits": "nope"]],
                now: now
            ).isEmpty
        )
    }

    func testClaudeCaptureFindsTheUtilizationPayloadAfterAKeyRename() throws {
        let root = temporaryDirectory()
        let stateFileURL = root.appendingPathComponent("state.json")
        let diagnosticsURL = root.appendingPathComponent("claude-limit-capture-last.json")
        let now = Date(timeIntervalSince1970: 1_785_852_800)

        // The client renamed the key and dropped the `utilization` nesting.
        // Nothing about the reading itself changed, so Spill must still find it
        // instead of silently falling back to estimated gauges.
        let state: [String: Any] = [
            "unrelatedCache": ["limits": ["not", "usage"]],
            "renamedUsageCache": [
                "fetchedAtMs": 1_785_852_770_000.0,
                "limits": [
                    ["kind": "session", "percent": 21.0,
                     "resets_at": "2026-08-04T18:10:00+00:00"],
                ] as [[String: Any]],
            ] as [String: Any],
        ]
        try JSONSerialization.data(withJSONObject: state).write(to: stateFileURL)

        let store = TokenUsageLimitSnapshotStore(fileURL: root.appendingPathComponent("snapshots.json"), now: { now })
        let capture = TokenUsageClaudeLimitCapture(
            stateFileURL: stateFileURL,
            diagnostics: TokenUsageLimitCaptureDiagnostics(fileURL: diagnosticsURL, now: { now }),
            now: { now }
        )
        XCTAssertTrue(capture.captureLatestSnapshots(into: store))
        XCTAssertEqual(store.snapshots(for: .claude).first?.usedPercent, 21)

        // The diagnostic records that the payload moved, and carries nothing
        // but fixed booleans, counts, and a timestamp.
        let diagnostic = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: diagnosticsURL)) as? [String: Any]
        )
        XCTAssertEqual(diagnostic["utilization_found"] as? Bool, true)
        XCTAssertEqual(diagnostic["found_by_structural_scan"] as? Bool, true)
        XCTAssertEqual(diagnostic["limit_entry_count"] as? Int, 1)
        XCTAssertEqual(diagnostic["windowed_limit_count"] as? Int, 1)
        XCTAssertEqual(
            Set(diagnostic.keys),
            [
                "schema_version", "ai_tool", "kind", "created_at",
                "state_file_found", "state_file_parsed", "utilization_found",
                "found_by_structural_scan", "limit_entry_count",
                "windowed_limit_count", "privacy",
            ]
        )
    }

    func testClaudeCaptureRecordsAMissingExactSourceInsteadOfFailingSilently() throws {
        let root = temporaryDirectory()
        let stateFileURL = root.appendingPathComponent("state.json")
        let diagnosticsURL = root.appendingPathComponent("claude-limit-capture-last.json")
        let now = Date(timeIntervalSince1970: 1_785_852_800)

        // A real state file with no usage payload anywhere in it: exactly the
        // shape that quietly demoted every Claude gauge to an estimate.
        try JSONSerialization
            .data(withJSONObject: ["clientDataCacheSlots": ["slot": ["data": ["flag": true]]]])
            .write(to: stateFileURL)

        let store = TokenUsageLimitSnapshotStore(fileURL: root.appendingPathComponent("snapshots.json"), now: { now })
        let capture = TokenUsageClaudeLimitCapture(
            stateFileURL: stateFileURL,
            diagnostics: TokenUsageLimitCaptureDiagnostics(fileURL: diagnosticsURL, now: { now }),
            now: { now }
        )
        XCTAssertFalse(capture.captureLatestSnapshots(into: store))
        XCTAssertTrue(store.snapshots(for: .claude).isEmpty)

        let diagnostic = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: diagnosticsURL)) as? [String: Any]
        )
        XCTAssertEqual(diagnostic["state_file_found"] as? Bool, true)
        XCTAssertEqual(diagnostic["state_file_parsed"] as? Bool, true)
        XCTAssertEqual(diagnostic["utilization_found"] as? Bool, false)
        XCTAssertEqual(diagnostic["windowed_limit_count"] as? Int, 0)

        // A missing state file is recorded too, and is not the same finding.
        let missingDiagnosticsURL = root.appendingPathComponent("missing.json")
        _ = TokenUsageClaudeLimitCapture(
            stateFileURL: root.appendingPathComponent("absent.json"),
            diagnostics: TokenUsageLimitCaptureDiagnostics(fileURL: missingDiagnosticsURL, now: { now }),
            now: { now }
        ).captureLatestSnapshots(into: store)
        let missing = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: missingDiagnosticsURL)) as? [String: Any]
        )
        XCTAssertEqual(missing["state_file_found"] as? Bool, false)
    }

    func testChipSlotsFollowTheWindowsPresentInTheData() {
        let capturedAt = Date(timeIntervalSince1970: 1_000_000)
        func gauge(_ key: String, _ label: String, _ used: Double, _ minutes: Int?)
            -> TokenUsageLimitSnapshot {
            TokenUsageLimitSnapshot(
                aiTool: .codex, limitKey: key, label: label, usedPercent: used,
                remainingCredits: nil, windowMinutes: minutes, resetsAt: nil,
                capturedAt: capturedAt, source: .serverExact
            )
        }

        // A plan whose only window is weekly renders one slot, not an empty
        // five-hour placeholder: Codex sends `secondary: null` for those plans.
        let weeklyOnly = [gauge("codex:primary", "Weekly", 2, 10_080)]
        XCTAssertEqual(
            TokenMeteringDashboardLimitsPresentation.slotGauges(in: weeklyOnly).map(\.limitKey),
            ["codex:primary"]
        )

        // Both windows present: shortest first, so chips stay comparable.
        let both = [
            gauge("codex:primary", "5-hour", 40, 300),
            gauge("codex:secondary", "Weekly", 2, 10_080),
        ]
        XCTAssertEqual(
            TokenMeteringDashboardLimitsPresentation.slotGauges(in: both).map(\.limitKey),
            ["codex:primary", "codex:secondary"]
        )

        // A window length nobody hardcoded still takes a slot.
        let daily = [gauge("codex:daily", "Daily", 10, 1_440)]
        XCTAssertEqual(
            TokenMeteringDashboardLimitsPresentation.slotGauges(in: daily).map(\.limitKey),
            ["codex:daily"]
        )

        // Three slots exist; a fourth window stays in the detail popover.
        let four = [
            gauge("a", "5-hour", 10, 300),
            gauge("b", "Daily", 10, 1_440),
            gauge("c", "Weekly", 10, 10_080),
            gauge("d", "Monthly", 10, 43_200),
        ]
        XCTAssertEqual(
            TokenMeteringDashboardLimitsPresentation.slotGauges(in: four).map(\.limitKey),
            ["a", "b", "c"]
        )

        // A free slot goes to a scoped limit sharing a window, tightest first,
        // and columns stay ordered by window with the general limit leading.
        let scoped = [
            gauge("weekly_scoped_opus", "Opus", 70, 10_080),
            gauge("weekly_scoped_sonnet", "Sonnet", 20, 10_080),
            gauge("week_all", "Weekly", 35, 10_080),
            gauge("session_5h", "5-hour", 13, 300),
        ]
        XCTAssertEqual(
            TokenMeteringDashboardLimitsPresentation.slotGauges(in: scoped).map(\.limitKey),
            ["session_5h", "week_all", "weekly_scoped_opus"]
        )

        // A gauge with no window length never takes a slot.
        let unwindowed = [gauge("kind_weekly_burst", "Weekly Burst", 4, nil)]
        XCTAssertTrue(TokenMeteringDashboardLimitsPresentation.slotGauges(in: unwindowed).isEmpty)
    }

    func testSharedWindowPrefersTheUnscopedLimitThenTheTightestOne() {
        let capturedAt = Date(timeIntervalSince1970: 1_000_000)
        func weekly(_ tool: TokenUsageAITool, _ key: String, _ used: Double)
            -> TokenUsageLimitSnapshot {
            TokenUsageLimitSnapshot(
                aiTool: tool, limitKey: key, label: key, usedPercent: used,
                remainingCredits: nil, windowMinutes: 10_080, resetsAt: nil,
                capturedAt: capturedAt, source: .clientCache
            )
        }

        // The model-scoped weekly is tighter, but the plain weekly represents
        // the slot so the chip means the same thing on every tool.
        let claude = [weekly(.claude, "week_all", 30), weekly(.claude, "weekly_scoped_fable", 71)]
        XCTAssertEqual(
            TokenMeteringDashboardLimitsPresentation.representative(of: claude)?.limitKey,
            "week_all"
        )

        // Codex named pools are scoped too. The general account weekly remains
        // the representative even when a separate Spark pool is tighter.
        let codex = [weekly(.codex, "codex:primary", 20), weekly(.codex, "spark:primary", 90)]
        XCTAssertEqual(
            TokenMeteringDashboardLimitsPresentation.representative(of: codex)?.limitKey,
            "codex:primary"
        )
        XCTAssertFalse(codex[0].isScopedVariant)
        XCTAssertTrue(codex[1].isScopedVariant)
    }

    func testCardColumnsSpellOutWindowRemainingAndAbsoluteReset() {
        let now = Date()
        let strip = TokenMeteringDashboardLimitsPresentation(snapshots: [], language: .korean)
        func gauge(_ key: String, _ label: String, used: Double?, minutes: Int?, resetIn: TimeInterval?,
                   source: TokenUsageLimitSnapshot.Source = .serverExact) -> TokenUsageLimitSnapshot {
            TokenUsageLimitSnapshot(
                aiTool: .claude, limitKey: key, label: label, usedPercent: used,
                remainingCredits: nil, windowMinutes: minutes,
                resetsAt: resetIn.map { now.addingTimeInterval($0) },
                capturedAt: now, source: source
            )
        }

        let session = gauge("session_5h", "5-hour", used: 13, minutes: 300, resetIn: 60)
        XCTAssertEqual(strip.columnTitle(for: session), "5시간")
        // "left" is spelled out so it cannot be read as usage or as the share.
        XCTAssertEqual(strip.columnValue(for: session), "87% 남음")

        let scoped = gauge("weekly_scoped_opus", "Opus", used: 76, minutes: 10_080, resetIn: 3 * 86_400)
        XCTAssertEqual(strip.columnTitle(for: scoped), "Opus 주간")
        XCTAssertEqual(strip.columnValue(for: scoped), "24% 남음")
        // Within the week the reset reads as weekday and time, not a date.
        XCTAssertEqual(
            strip.columnReset(for: scoped, now: now),
            TokenUsageLimitSnapshot.weekdayTimeFormatter.string(from: now.addingTimeInterval(3 * 86_400))
        )

        let estimated = gauge("session_5h", "5-hour", used: 28, minutes: 300, resetIn: nil, source: .estimated)
        XCTAssertEqual(strip.columnValue(for: estimated), "~72% 남음")
        XCTAssertNil(strip.columnReset(for: estimated, now: now))

        // A reset already in the past has nothing left to announce.
        let passed = gauge("week_all", "Weekly", used: 10, minutes: 10_080, resetIn: -60)
        XCTAssertNil(strip.columnReset(for: passed, now: now))

        XCTAssertEqual(
            TokenMeteringDashboardLimitsPresentation.remainingSeverityColor(
                for: gauge("a", "5-hour", used: 96, minutes: 300, resetIn: nil)
            ),
            .red
        )
        XCTAssertEqual(
            TokenMeteringDashboardLimitsPresentation.remainingSeverityColor(
                for: gauge("b", "5-hour", used: 85, minutes: 300, resetIn: nil)
            ),
            .orange
        )
        XCTAssertNil(TokenMeteringDashboardLimitsPresentation.remainingSeverityColor(for: session))
        XCTAssertEqual(TokenMeteringL10n.toolShareOfTotal("58.4%", language: .korean), "전체의 58.4%")
        XCTAssertEqual(TokenMeteringL10n.toolShareOfTotal("58.4%", language: .english), "58.4% of total")
    }

    func testChipTextRendersTheValueSourceAndResetAUserActuallyReads() throws {
        let strip = TokenMeteringDashboardLimitsPresentation(snapshots: [], language: .english)
        let resetsAt = Date(timeIntervalSince1970: 1_000_000)

        // Exact server reading: no tilde, window label from the number.
        let exact = TokenUsageLimitSnapshot(
            aiTool: .codex, limitKey: "codex:primary", label: "Weekly",
            usedPercent: 7, remainingCredits: nil, windowMinutes: 10_080,
            resetsAt: resetsAt, capturedAt: resetsAt, source: .serverExact
        )
        XCTAssertTrue(strip.gaugeText(for: exact).hasPrefix("Wk 93%"))

        // Estimated reading carries the mandated tilde.
        let estimated = TokenUsageLimitSnapshot(
            aiTool: .claude, limitKey: "session_5h", label: "5-hour",
            usedPercent: 27.9, remainingCredits: nil, windowMinutes: 300,
            resetsAt: nil, capturedAt: resetsAt, source: .estimated
        )
        XCTAssertEqual(strip.gaugeText(for: estimated), "5h ~72%")

        // Remaining percent floors rather than rounds, so 99.8% never reads 100.
        let nearlyFull = TokenUsageLimitSnapshot(
            aiTool: .claude, limitKey: "week_all", label: "Weekly",
            usedPercent: 0.2, remainingCredits: nil, windowMinutes: 10_080,
            resetsAt: nil, capturedAt: resetsAt, source: .clientCache
        )
        XCTAssertEqual(strip.gaugeText(for: nearlyFull), "Wk 99%")

        // A locally reset window reads as replenished and claims no reset stamp.
        let reset = TokenUsageLimitSnapshot(
            aiTool: .codex, limitKey: "codex:secondary", label: "5-hour",
            usedPercent: 93, remainingCredits: nil, windowMinutes: 300,
            resetsAt: resetsAt, capturedAt: resetsAt.addingTimeInterval(-3_600),
            source: .serverExact
        ).resolved(at: resetsAt.addingTimeInterval(600))
        XCTAssertEqual(strip.gaugeText(for: reset), "5h 100%")

        // The same window read from an on-demand cache states nothing instead:
        // no percentage was measured for the window the user is now in.
        let expired = TokenUsageLimitSnapshot(
            aiTool: .claude, limitKey: "session_5h", label: "5-hour",
            usedPercent: 93, remainingCredits: nil, windowMinutes: 300,
            resetsAt: resetsAt, capturedAt: resetsAt.addingTimeInterval(-3_600),
            source: .clientCache
        ).resolved(at: resetsAt.addingTimeInterval(600))
        XCTAssertEqual(strip.gaugeText(for: expired), "5h —")

        // A limit with no window length falls back to its own label.
        let unwindowed = TokenUsageLimitSnapshot(
            aiTool: .claude, limitKey: "kind_weekly_burst", label: "Weekly Burst",
            usedPercent: 4, remainingCredits: nil, windowMinutes: nil,
            resetsAt: nil, capturedAt: resetsAt, source: .clientCache
        )
        XCTAssertEqual(strip.gaugeText(for: unwindowed), "Weekly Burst 96%")

        // A named Codex pool that is the only weekly reading keeps its identity
        // in the compact slot instead of masquerading as the overall Wk pool.
        let namedCodexPool = TokenUsageLimitSnapshot(
            aiTool: .codex, limitKey: "gpt-5.3-codex-spark:primary",
            label: "GPT-5.3-Codex-Spark", usedPercent: 0,
            remainingCredits: nil, windowMinutes: 10_080, resetsAt: nil,
            capturedAt: resetsAt, source: .serverExact
        )
        XCTAssertEqual(
            strip.gaugeText(for: namedCodexPool),
            "GPT-5.3-Codex-Spark Wk 100%"
        )
    }

    func testWindowAndAgeLabelsAreDerivedFromTheNumbers() {
        XCTAssertEqual(TokenMeteringDashboardLimitsPresentation.windowName(windowMinutes: 300, language: .english), "5-hour")
        XCTAssertEqual(TokenMeteringDashboardLimitsPresentation.windowName(windowMinutes: 300, language: .korean), "5시간")
        XCTAssertEqual(TokenMeteringDashboardLimitsPresentation.windowName(windowMinutes: 10_080, language: .korean), "주간")
        XCTAssertEqual(TokenMeteringDashboardLimitsPresentation.windowName(windowMinutes: 1_440, language: .english), "1-day")
        XCTAssertEqual(TokenMeteringDashboardLimitsPresentation.windowName(windowMinutes: 20_160, language: .japanese), "2週間")
        XCTAssertNil(TokenMeteringDashboardLimitsPresentation.windowName(windowMinutes: nil, language: .english))
        XCTAssertEqual(TokenMeteringDashboardLimitsPresentation.slotLabel(windowMinutes: 300), "5h")
        XCTAssertEqual(TokenMeteringDashboardLimitsPresentation.slotLabel(windowMinutes: 10_080), "Wk")
        XCTAssertEqual(TokenMeteringDashboardLimitsPresentation.slotLabel(windowMinutes: 1_440), "1d")
        XCTAssertEqual(TokenMeteringDashboardLimitsPresentation.slotLabel(windowMinutes: 20_160), "2w")
        XCTAssertEqual(TokenMeteringDashboardLimitsPresentation.slotLabel(windowMinutes: 90), "90m")
        XCTAssertNil(TokenMeteringDashboardLimitsPresentation.slotLabel(windowMinutes: nil))

        XCTAssertEqual(TokenMeteringDashboardLimitsPresentation.compactDuration(30), "1m")
        XCTAssertEqual(TokenMeteringDashboardLimitsPresentation.compactDuration(45 * 60), "45m")
        XCTAssertEqual(TokenMeteringDashboardLimitsPresentation.compactDuration(3 * 3_600), "3h")
        XCTAssertEqual(TokenMeteringDashboardLimitsPresentation.compactDuration(50 * 3_600), "2d")
    }

    private static func claudeEvent(spanID: String, totalTokens: Int) -> TokenUsageEvent {
        TokenUsageEvent(
            schemaVersion: 1,
            deviceID: "device_local_01",
            projectID: "project_global",
            artifactID: "artifact_global",
            runID: "run_local_01",
            spanID: spanID,
            aiTool: .claude,
            taskType: .analysis,
            stage: .implement,
            model: "claude-fable-5",
            inputTokens: totalTokens - 10,
            outputTokens: 10,
            totalTokens: totalTokens,
            tokenBreakdown: TokenUsageBreakdown(
                system: 0, user: 0, history: 0, repoContext: 0,
                toolOutput: 0, generatedOutput: 0, unknown: totalTokens
            ),
            latencyMS: 100,
            createdAt: ISO8601DateFormatter.tokenUsage.string(from: Date())
        )
    }

    private func snapshot(
        tool: TokenUsageAITool,
        key: String,
        label: String,
        usedPercent: Double,
        capturedAt: Date
    ) -> TokenUsageLimitSnapshot {
        TokenUsageLimitSnapshot(
            aiTool: tool,
            limitKey: key,
            label: label,
            usedPercent: usedPercent,
            remainingCredits: nil,
            windowMinutes: 10_080,
            resetsAt: capturedAt.addingTimeInterval(3_600),
            capturedAt: capturedAt,
            source: .serverExact
        )
    }

    private func rateLimitLine(
        timestamp: String,
        limitID: String,
        usedPercent: Double,
        windowMinutes: Int,
        resetsAt: Int,
        secondaryUsedPercent: Double? = nil,
        secondaryWindowMinutes: Int = 300,
        secondaryResetsAt: Int = 0
    ) -> String {
        let secondary = secondaryUsedPercent.map {
            "{\"used_percent\":\($0),\"window_minutes\":\(secondaryWindowMinutes),\"resets_at\":\(secondaryResetsAt)}"
        } ?? "null"
        return """
        {"timestamp":"\(timestamp)","type":"event_msg","payload":{"type":"token_count",\
        "rate_limits":{"limit_id":"\(limitID)","limit_name":null,\
        "primary":{"used_percent":\(usedPercent),"window_minutes":\(windowMinutes),"resets_at":\(resetsAt)},\
        "secondary":\(secondary),"credits":{"has_credits":false,"unlimited":false,"balance":"0"}}}}
        """
    }

    func testToolTabLimitGroupMatchesEachTabTool() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let claudeSession = TokenUsageLimitSnapshot(
            aiTool: .claude, limitKey: "claude:5h", label: "5-hour",
            usedPercent: 29, remainingCredits: nil, windowMinutes: 300,
            resetsAt: now.addingTimeInterval(3_600),
            capturedAt: now.addingTimeInterval(-60), source: .serverExact
        )
        let presentation = TokenMeteringDashboardLimitsPresentation(
            snapshots: [claudeSession],
            tools: [.codex, .claude, .antigravity],
            language: .english
        )

        // Each tab looks up only its own tool's readings.
        XCTAssertEqual(presentation.group(for: .claude)?.gauges.map(\.limitKey), ["claude:5h"])
        // Codex keeps a blank slot so its tab does not change shape when a
        // reading arrives; AGY has no slot until a reading exists.
        XCTAssertEqual(presentation.group(for: .codex)?.gauges.count, 0)
        XCTAssertNil(presentation.group(for: .antigravity))
    }

    func testSidebarToolsCarryLimitsInsteadOfASeparateStrip() throws {
        let toolTab = try Self.source(named: "TokenMeteringDashboardSidebarToolItem.swift")
        let tabLimits = try Self.source(named: "TokenMeteringDashboardSidebarLimits.swift")
        let dashboardView = try Self.source(named: "TokenMeteringDashboardView.swift")

        XCTAssertTrue(toolTab.contains("limitsPresentation.group(for:)"))
        XCTAssertTrue(toolTab.contains("TokenMeteringDashboardSidebarLimits("))
        // Selection and limit detail are sibling buttons, not nested ones.
        XCTAssertTrue(tabLimits.contains(".popover(isPresented: $isPopoverPresented, arrowEdge: .trailing)"))
        XCTAssertFalse(tabLimits.contains("setSelectedTool"))
        // Limits no longer repeat as a scrolling section.
        XCTAssertFalse(dashboardView.contains("limitsStrip"))
    }

    private static func source(named fileName: String) throws -> String {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources/Spill")
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        for case let url as URL in enumerator where url.lastPathComponent == fileName {
            return try String(contentsOf: url, encoding: .utf8)
        }
        throw XCTSkip("Missing source \(fileName)")
    }

    private func temporaryDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("spill-limit-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
