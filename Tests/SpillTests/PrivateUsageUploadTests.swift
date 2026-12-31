import XCTest
@testable import Spill

final class PrivateUsageUploadTests: XCTestCase {
    private let testWrappingSecret = String(repeating: "A", count: 43)

    func testPrivateUsageFeatureAvailabilityReadsExplicitBuildFlag() {
        XCTAssertFalse(
            PrivateUsageUploadFeatureAvailability.isEnabled(
                processEnvironment: [:],
                bundleInfo: [:]
            )
        )
        XCTAssertTrue(
            PrivateUsageUploadFeatureAvailability.isEnabled(
                processEnvironment: [
                    PrivateUsageUploadFeatureAvailability.featureEnabledEnvironmentKey: "1"
                ],
                bundleInfo: [:]
            )
        )
        XCTAssertTrue(
            PrivateUsageUploadFeatureAvailability.isEnabled(
                processEnvironment: [:],
                bundleInfo: [
                    PrivateUsageUploadFeatureAvailability.featureEnabledInfoDictionaryKey: true
                ]
            )
        )
        XCTAssertFalse(
            PrivateUsageUploadFeatureAvailability.isEnabled(
                processEnvironment: [
                    PrivateUsageUploadFeatureAvailability.featureEnabledEnvironmentKey: "0"
                ],
                bundleInfo: [
                    PrivateUsageUploadFeatureAvailability.featureEnabledInfoDictionaryKey: true
                ]
            )
        )
    }

    func testConnectionDeepLinkExtractsConnectionCode() throws {
        let url = try XCTUnwrap(URL(string: "spill://private-usage/connect?code=spill-v1%3Agrant_opaque%3A\(testWrappingSecret)"))

        XCTAssertEqual(
            PrivateUsageConnectionDeepLink.connectionCode(from: url),
            "spill-v1:grant_opaque:\(testWrappingSecret)"
        )
    }

    func testConnectionDeepLinkExtractsConnectionCodeFromFragment() throws {
        let fragmentURL = try XCTUnwrap(URL(string: "spill://private-usage/connect#code=spill-v1%3Agrant_opaque%3A\(testWrappingSecret)"))
        let routedFragmentURL = try XCTUnwrap(URL(string: "spill://private-usage/connect#/done?connection_code=spill-v1%3Agrant_opaque%3A\(testWrappingSecret)"))

        XCTAssertEqual(
            PrivateUsageConnectionDeepLink.connectionCode(from: fragmentURL),
            "spill-v1:grant_opaque:\(testWrappingSecret)"
        )
        XCTAssertEqual(
            PrivateUsageConnectionDeepLink.connectionCode(from: routedFragmentURL),
            "spill-v1:grant_opaque:\(testWrappingSecret)"
        )
    }

    func testConnectionDeepLinkRejectsUnrelatedURLs() throws {
        XCTAssertNil(PrivateUsageConnectionDeepLink.connectionCode(from: URL(string: "spill://private-usage/other?code=value")!))
        XCTAssertNil(PrivateUsageConnectionDeepLink.connectionCode(from: URL(string: "https://spill.thdev.app/settings?code=value")!))
    }

    func testDailyBucketBuilderCreatesPreviousDayAggregateWithoutRawEventIDs() throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9)))
        let yesterdayNoon = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12)))
        let todayNoon = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 12)))
        let sealer = RecordingPrivateUsageSealer()
        let builder = PrivateUsageDailyBucketBuilder(
            calendar: calendar,
            timeZone: timeZone,
            sealer: sealer
        )

        let buckets = try builder.makeDirtyDailyBuckets(
            events: [
                makeEvent(
                    spanID: "span_a1",
                    runID: "run_a1",
                    aiTool: .codex,
                    taskType: "code_generation",
                    stage: "implement",
                    model: "gpt-5",
                    input: 120,
                    output: 80,
                    tokenAccounting: TokenUsageAccounting(
                        uncachedInputTokens: 40,
                        cacheReadInputTokens: 80,
                        reasoningOutputTokens: 10
                    ),
                    createdAt: yesterdayNoon
                ),
                makeEvent(
                    spanID: "span_b1",
                    runID: "run_b1",
                    aiTool: .claude,
                    taskType: "testing",
                    stage: "verify",
                    model: "claude-opus-4",
                    input: 50,
                    output: 25,
                    createdAt: yesterdayNoon
                ),
                makeEvent(
                    spanID: "span_c1",
                    runID: "run_c1",
                    aiTool: .codex,
                    taskType: .uncategorized,
                    stage: .summarize,
                    model: "gpt-5",
                    input: 9,
                    output: 1,
                    createdAt: yesterdayNoon
                ),
                makeEvent(
                    spanID: "span_today",
                    runID: "run_today",
                    aiTool: .codex,
                    taskType: "analysis",
                    stage: "plan",
                    model: "gpt-5",
                    input: 10,
                    output: 10,
                    createdAt: todayNoon
                )
            ],
            acknowledgedHashesByBucketKey: [:],
            now: now
        )

        XCTAssertEqual(buckets.count, 1)
        XCTAssertEqual(buckets[0].bucketKey, "2026-06-07:daily")
        XCTAssertEqual(buckets[0].bucketStartAt, "2026-06-07T00:00:00.000+09:00")
        XCTAssertEqual(buckets[0].bucketEndAt, "2026-06-08T00:00:00.000+09:00")
        XCTAssertEqual(buckets[0].timezone, "Asia/Seoul")

        let plaintext = try XCTUnwrap(sealer.plaintexts.first)
        let aggregate = try JSONDecoder().decode(PrivateUsageDailyAggregate.self, from: plaintext)
        XCTAssertEqual(aggregate.totals.eventCount, 3)
        XCTAssertEqual(aggregate.totals.totalTokens, 285)
        XCTAssertEqual(aggregate.totals.accounting.accountedEventCount, 1)
        XCTAssertEqual(aggregate.totals.accounting.unclassifiedEventCount, 2)
        XCTAssertEqual(aggregate.totals.accounting.uncachedInputTokens, 40)
        XCTAssertEqual(aggregate.totals.accounting.cacheReadInputTokens, 80)
        XCTAssertEqual(aggregate.totals.accounting.unclassifiedInputTokens, 59)
        XCTAssertEqual(aggregate.totals.accounting.reasoningOutputTokens, 10)
        XCTAssertEqual(aggregate.modelTotals["gpt-5"]?.accounting.cacheReadInputTokens, 80)
        XCTAssertEqual(aggregate.toolTotals["codex"]?.totalTokens, 210)
        XCTAssertEqual(aggregate.toolTotals["claude"]?.totalTokens, 75)
        XCTAssertEqual(aggregate.modelTotals["gpt-5"]?.totalTokens, 210)
        XCTAssertEqual(aggregate.taskTypeTotals["testing"]?.totalTokens, 75)
        XCTAssertEqual(aggregate.stageTotals["implement"]?.totalTokens, 200)
        XCTAssertEqual(aggregate.workflowUsageTotals.assisted.eventCount, 2)
        XCTAssertEqual(aggregate.workflowUsageTotals.assisted.totalTokens, 275)
        XCTAssertEqual(aggregate.workflowUsageTotals.untracked.eventCount, 1)
        XCTAssertEqual(aggregate.workflowUsageTotals.untracked.totalTokens, 10)
        XCTAssertEqual(aggregate.sourceTotals["unknown"], 285)
        XCTAssertEqual(aggregate.workItems.count, 3)
        XCTAssertEqual(
            aggregate.workItems.first { $0.id == "work__codex__code_generation__implement__gpt_5__2026_06_07" }?.totals.totalTokens,
            200
        )
        XCTAssertEqual(
            aggregate.workItems.first { $0.id == "work__claude__testing__verify__claude_opus_4__2026_06_07" }?.totals.totalTokens,
            75
        )
        XCTAssertEqual(
            aggregate.workItems.first { $0.id == "work__codex__uncategorized__summarize__gpt_5__2026_06_07" }?.totals.totalTokens,
            10
        )

        let plaintextString = try XCTUnwrap(String(data: plaintext, encoding: .utf8))
        XCTAssertFalse(plaintextString.contains("span_a1"))
        XCTAssertFalse(plaintextString.contains("run_a1"))
        XCTAssertFalse(plaintextString.contains("span_c1"))
        XCTAssertFalse(plaintextString.contains("span_today"))
    }

    func testTokenAccountingTotalsPreserveMeasuredInputRemainderAsUnclassified() {
        let event = makeEvent(
            spanID: "span_partial_accounting",
            runID: "run_partial_accounting",
            aiTool: .codex,
            taskType: "analysis",
            stage: "implement",
            model: "gpt-5",
            input: 120,
            output: 10,
            tokenAccounting: TokenUsageAccounting(
                uncachedInputTokens: 20,
                cacheReadInputTokens: 80
            ),
            createdAt: Date(timeIntervalSince1970: 0)
        )
        var totals = PrivateUsageTokenAccountingTotals.zero

        totals.add(event)

        XCTAssertEqual(totals.accountedEventCount, 1)
        XCTAssertEqual(totals.unclassifiedEventCount, 0)
        XCTAssertEqual(totals.uncachedInputTokens, 20)
        XCTAssertEqual(totals.cacheReadInputTokens, 80)
        XCTAssertEqual(totals.unclassifiedInputTokens, 20)
    }

    func testSharedSummaryBuilderPublishesOnlyAllowlistedAggregateFields() throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 9, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 12)))
        let builder = PrivateUsageDailyBucketBuilder(
            calendar: calendar,
            timeZone: timeZone,
            sealer: RecordingPrivateUsageSealer()
        )

        let summaries = try builder.makeDirtySharedSummaries(
            events: [
                makeEvent(
                    spanID: "span_shared",
                    runID: "run_shared",
                    aiTool: .codex,
                    taskType: "code_generation",
                    stage: "implement",
                    model: "gpt-5",
                    input: 10,
                    output: 15,
                    createdAt: yesterday
                )
            ],
            acknowledgedHashesByBucketKey: [:],
            now: now
        )

        let summary = try XCTUnwrap(summaries.first)
        XCTAssertEqual(summary.bucketKey, "2026-06-08:daily")
        XCTAssertEqual(summary.summaryVersion, 1)
        XCTAssertEqual(summary.totals.totalTokens, 25)
        XCTAssertEqual(summary.toolTotals["codex"]?.eventCount, 1)
        XCTAssertEqual(summary.workItems.count, 1)
        XCTAssertEqual(summary.workItems.first?.id, "work__codex__code_generation__implement__gpt_5__2026_06_08")
        XCTAssertEqual(summary.workItems.first?.totals.totalTokens, 25)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let payload = try encoder.encode(summary)
        let payloadString = try XCTUnwrap(String(data: payload, encoding: .utf8))

        XCTAssertTrue(payloadString.contains("work_items"))
        XCTAssertFalse(payloadString.contains("span_shared"))
        XCTAssertFalse(payloadString.contains("run_shared"))
        XCTAssertFalse(payloadString.contains("ciphertext"))
        XCTAssertFalse(payloadString.contains("wrapped_key"))
    }

    func testSharedSummaryBuilderCompactsRelayBoundedDimensions() throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 9, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 12)))
        let builder = PrivateUsageDailyBucketBuilder(
            calendar: calendar,
            timeZone: timeZone,
            sealer: RecordingPrivateUsageSealer()
        )
        let events = try (1...260).map { index in
            let createdAt = try XCTUnwrap(calendar.date(byAdding: .second, value: index, to: yesterday))
            return makeEvent(
                spanID: "span_\(index)",
                runID: "run_\(index)",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: String(format: "model%03d", index),
                input: 1,
                output: 0,
                createdAt: createdAt
            )
        }

        let summaries = try builder.makeDirtySharedSummaries(
            events: events,
            acknowledgedHashesByBucketKey: [:],
            now: now
        )

        let summary = try XCTUnwrap(summaries.first)
        XCTAssertEqual(summary.totals.eventCount, 260)
        XCTAssertEqual(summary.totals.totalTokens, 260)
        XCTAssertEqual(summary.modelTotals.count, 128)
        XCTAssertEqual(summary.modelTotals["other"]?.eventCount, 133)
        XCTAssertEqual(summary.modelTotals["other"]?.totalTokens, 133)
        XCTAssertEqual(summary.workItems.count, 256)

        let overflowItem = try XCTUnwrap(summary.workItems.first { $0.id == "work__codex__other__2026_06_08" })
        XCTAssertEqual(overflowItem.aiTool, "codex")
        XCTAssertEqual(overflowItem.taskType, "uncategorized")
        XCTAssertEqual(overflowItem.stage, "summarize")
        XCTAssertEqual(overflowItem.model, "other")
        XCTAssertEqual(overflowItem.totals.eventCount, 5)
        XCTAssertEqual(overflowItem.totals.totalTokens, 5)
        XCTAssertEqual(try summary.canonicalHash().count, 64)
    }

    func testDailyBucketBuilderKeepsDistinctWorkItemsWhenLabelsContainUnderscores() throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 9, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 12)))
        let sealer = RecordingPrivateUsageSealer()
        let builder = PrivateUsageDailyBucketBuilder(
            calendar: calendar,
            timeZone: timeZone,
            sealer: sealer
        )

        _ = try builder.makeDirtyDailyBuckets(
            events: [
                makeEvent(
                    spanID: "span_component_a",
                    runID: "run_component_a",
                    aiTool: .codex,
                    taskType: "code_generation",
                    stage: "implement",
                    model: "gpt-5",
                    input: 10,
                    output: 1,
                    createdAt: yesterday
                ),
                makeEvent(
                    spanID: "span_component_b",
                    runID: "run_component_b",
                    aiTool: .codex,
                    taskType: "code",
                    stage: "generation_implement",
                    model: "gpt-5",
                    input: 20,
                    output: 2,
                    createdAt: yesterday
                )
            ],
            acknowledgedHashesByBucketKey: [:],
            now: now
        )

        let plaintext = try XCTUnwrap(sealer.plaintexts.first)
        let aggregate = try JSONDecoder().decode(PrivateUsageDailyAggregate.self, from: plaintext)

        XCTAssertEqual(aggregate.workItems.count, 2)
        XCTAssertNotEqual(aggregate.workItems[0].id, aggregate.workItems[1].id)
        XCTAssertEqual(aggregate.workItems.map(\.totals.totalTokens).sorted(), [11, 22])
    }

    func testDailyBucketBuilderKeepsDistinctTurnsWithSameTokenCountWithinThirtySeconds() throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 9, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 12)))
        let later = try XCTUnwrap(calendar.date(byAdding: .second, value: 20, to: yesterday))
        let sealer = RecordingPrivateUsageSealer()
        let builder = PrivateUsageDailyBucketBuilder(
            calendar: calendar,
            timeZone: timeZone,
            sealer: sealer
        )

        _ = try builder.makeDirtyDailyBuckets(
            events: [
                makeEvent(
                    spanID: "span-turn-one",
                    runID: "run_same",
                    aiTool: .claude,
                    taskType: "analysis",
                    stage: "plan",
                    model: "claude-sonnet-4",
                    input: 10,
                    output: 2,
                    createdAt: yesterday
                ),
                makeEvent(
                    spanID: "span-turn-two",
                    runID: "run_same",
                    aiTool: .claude,
                    taskType: "analysis",
                    stage: "plan",
                    model: "claude-sonnet-4",
                    input: 10,
                    output: 2,
                    createdAt: later
                )
            ],
            acknowledgedHashesByBucketKey: [:],
            now: now
        )

        let plaintext = try XCTUnwrap(sealer.plaintexts.first)
        let aggregate = try JSONDecoder().decode(PrivateUsageDailyAggregate.self, from: plaintext)

        // Distinct timestamps mean distinct turns — even identical token counts should not be merged.
        XCTAssertEqual(aggregate.totals.eventCount, 2)
        XCTAssertEqual(aggregate.totals.totalTokens, 24)
    }

    func testDailyBucketBuilderKeepsDistinctSpansWithIdenticalUsageAndTimestamp() throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 9, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 12)))
        let sealer = RecordingPrivateUsageSealer()
        let builder = PrivateUsageDailyBucketBuilder(calendar: calendar, timeZone: timeZone, sealer: sealer)
        let events = ["span-distinct-one", "span-distinct-two"].map { spanID in
            makeEvent(
                spanID: spanID,
                runID: "run_identical_usage",
                aiTool: .claude,
                taskType: "analysis",
                stage: "plan",
                model: "claude-sonnet-4",
                input: 10,
                output: 2,
                createdAt: yesterday
            )
        }

        _ = try builder.makeDirtyDailyBuckets(events: events, acknowledgedHashesByBucketKey: [:], now: now)
        let plaintext = try XCTUnwrap(sealer.plaintexts.first)
        let aggregate = try JSONDecoder().decode(PrivateUsageDailyAggregate.self, from: plaintext)
        let summary = try XCTUnwrap(builder.makeDirtySharedSummaries(
            events: events,
            acknowledgedHashesByBucketKey: [:],
            now: now
        ).first)

        XCTAssertEqual(aggregate.totals.eventCount, 2)
        XCTAssertEqual(aggregate.totals.inputTokens, 20)
        XCTAssertEqual(aggregate.totals.outputTokens, 4)
        XCTAssertEqual(aggregate.totals.totalTokens, 24)
        XCTAssertEqual(summary.totals, aggregate.totals)
    }

    func testDailyBucketBuilderKeepsDistinctToolAndStageEventsAtSameTimestamp() throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 9, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 12)))
        let sealer = RecordingPrivateUsageSealer()
        let builder = PrivateUsageDailyBucketBuilder(calendar: calendar, timeZone: timeZone, sealer: sealer)
        let labels: [(String, TokenUsageAITool, TokenUsageStage)] = [
            ("span-codex-implement", .codex, "implement"),
            ("span-claude-implement", .claude, "implement"),
            ("span-codex-verify", .codex, "verify")
        ]
        let events = labels.map { spanID, tool, stage in
            makeEvent(
                spanID: spanID,
                runID: "run_same_timestamp",
                aiTool: tool,
                taskType: "analysis",
                stage: stage,
                model: "model-v1",
                input: 10,
                output: 2,
                createdAt: yesterday
            )
        }

        _ = try builder.makeDirtyDailyBuckets(events: events, acknowledgedHashesByBucketKey: [:], now: now)
        let plaintext = try XCTUnwrap(sealer.plaintexts.first)
        let aggregate = try JSONDecoder().decode(PrivateUsageDailyAggregate.self, from: plaintext)

        XCTAssertEqual(aggregate.totals.eventCount, 3)
        XCTAssertEqual(aggregate.totals.totalTokens, 36)
        XCTAssertEqual(aggregate.toolTotals["codex"]?.totalTokens, 24)
        XCTAssertEqual(aggregate.toolTotals["claude"]?.totalTokens, 12)
        XCTAssertEqual(aggregate.stageTotals["implement"]?.totalTokens, 24)
        XCTAssertEqual(aggregate.stageTotals["verify"]?.totalTokens, 12)
    }

    func testDailyBucketBuilderDropsRepeatedSameSpanEvent() throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 9, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 12)))
        let sealer = RecordingPrivateUsageSealer()
        let builder = PrivateUsageDailyBucketBuilder(
            calendar: calendar,
            timeZone: timeZone,
            sealer: sealer
        )

        _ = try builder.makeDirtyDailyBuckets(
            events: [
                makeEvent(
                    spanID: "span-repeated",
                    runID: "run_duplicate",
                    aiTool: .claude,
                    taskType: "analysis",
                    stage: "plan",
                    model: "claude-sonnet-4",
                    input: 10,
                    output: 2,
                    createdAt: yesterday
                ),
                makeEvent(
                    spanID: "span-repeated",
                    runID: "run_duplicate",
                    aiTool: .claude,
                    taskType: "analysis",
                    stage: "plan",
                    model: "claude-sonnet-4",
                    input: 10,
                    output: 2,
                    createdAt: yesterday
                )
            ],
            acknowledgedHashesByBucketKey: [:],
            now: now
        )

        let plaintext = try XCTUnwrap(sealer.plaintexts.first)
        let aggregate = try JSONDecoder().decode(PrivateUsageDailyAggregate.self, from: plaintext)

        // Repeated delivery of the same exact span is one usage event.
        XCTAssertEqual(aggregate.totals.eventCount, 1)
        XCTAssertEqual(aggregate.totals.totalTokens, 12)
    }

    func testDailyBucketBuilderOrdersFractionalAndWholeSecondTimestampsByDate() throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 9, hour: 9)))
        let sealer = RecordingPrivateUsageSealer()
        let builder = PrivateUsageDailyBucketBuilder(
            calendar: calendar,
            timeZone: timeZone,
            sealer: sealer
        )

        _ = try builder.makeDirtyDailyBuckets(
            events: [
                makeEvent(
                    spanID: "span_whole_second",
                    runID: "run_whole_second",
                    aiTool: .codex,
                    taskType: "testing",
                    stage: "verify",
                    model: "gpt-5",
                    input: 10,
                    output: 0,
                    createdAtString: "2026-06-08T10:30:00Z"
                ),
                makeEvent(
                    spanID: "span_fractional",
                    runID: "run_fractional",
                    aiTool: .codex,
                    taskType: "testing",
                    stage: "verify",
                    model: "gpt-5",
                    input: 20,
                    output: 0,
                    createdAtString: "2026-06-08T10:30:00.001Z"
                )
            ],
            acknowledgedHashesByBucketKey: [:],
            now: now
        )

        let plaintext = try XCTUnwrap(sealer.plaintexts.first)
        let aggregate = try JSONDecoder().decode(PrivateUsageDailyAggregate.self, from: plaintext)
        let workItem = try XCTUnwrap(aggregate.workItems.first)

        XCTAssertEqual(workItem.firstEventAt, "2026-06-08T10:30:00Z")
        XCTAssertEqual(workItem.lastEventAt, "2026-06-08T10:30:00.001Z")
    }

    func testDailyAggregateDecodesLegacyPayloadWithoutWorkflowUsageTotals() throws {
        let payload = Data("""
        {
          "schema_version": 1,
          "bucket_kind": "daily",
          "bucket_key": "2026-06-07:daily",
          "bucket_start_at": "2026-06-07T00:00:00.000Z",
          "bucket_end_at": "2026-06-08T00:00:00.000Z",
          "timezone": "UTC",
          "generated_at": "2026-06-08T00:00:00.000Z",
          "totals": {
            "event_count": 0,
            "input_tokens": 0,
            "output_tokens": 0,
            "total_tokens": 0,
            "latency_ms": 0
          },
          "source_totals": {},
          "tool_totals": {},
          "model_totals": {},
          "task_type_totals": {},
          "stage_totals": {}
        }
        """.utf8)

        let aggregate = try JSONDecoder().decode(PrivateUsageDailyAggregate.self, from: payload)

        XCTAssertEqual(aggregate.workflowUsageTotals, .zero)
        XCTAssertEqual(aggregate.workItems, [])
    }

    func testDailyBucketBuilderSkipsAcknowledgedUnchangedBucket() throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12)))
        let sealer = RecordingPrivateUsageSealer()
        let builder = PrivateUsageDailyBucketBuilder(
            calendar: calendar,
            timeZone: timeZone,
            sealer: sealer
        )
        let event = makeEvent(
            spanID: "span_ack",
            runID: "run_ack",
            aiTool: .codex,
            taskType: "code_generation",
            stage: "implement",
            model: "gpt-5",
            input: 1,
            output: 2,
            createdAt: yesterday
        )

        let firstBuckets = try builder.makeDirtyDailyBuckets(
            events: [event],
            acknowledgedHashesByBucketKey: [:],
            now: now
        )
        let firstBucket = try XCTUnwrap(firstBuckets.first)

        let secondBuckets = try builder.makeDirtyDailyBuckets(
            events: [event],
            acknowledgedHashesByBucketKey: [firstBucket.bucketKey: firstBucket.ciphertextHash],
            now: now.addingTimeInterval(86_400)
        )

        XCTAssertTrue(secondBuckets.isEmpty)
    }

    func testLocalDayIntervalUsesGregorianCalendarRegardlessOfUserCalendar() throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        var buddhistCalendar = Calendar(identifier: .buddhist)
        buddhistCalendar.timeZone = timeZone
        let builder = PrivateUsageDailyBucketBuilder(
            calendar: buddhistCalendar,
            timeZone: timeZone,
            sealer: RecordingPrivateUsageSealer()
        )
        let interval = try XCTUnwrap(builder.localDayInterval(for: "2026-07-12"))
        var gregorianCalendar = Calendar(identifier: .gregorian)
        gregorianCalendar.timeZone = timeZone

        XCTAssertEqual(
            interval.start,
            gregorianCalendar.date(from: DateComponents(year: 2026, month: 7, day: 12))
        )
        XCTAssertEqual(
            interval.end,
            gregorianCalendar.date(from: DateComponents(year: 2026, month: 7, day: 13))
        )
    }

    func testDailyBucketBuilderReuploadsLegacyAcknowledgedBucketWhenWorkItemsAreAdded() throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12)))
        let sealer = RecordingPrivateUsageSealer()
        let builder = PrivateUsageDailyBucketBuilder(
            calendar: calendar,
            timeZone: timeZone,
            sealer: sealer
        )
        let event = makeEvent(
            spanID: "span_legacy_ack",
            runID: "run_legacy_ack",
            aiTool: .codex,
            taskType: "code_generation",
            stage: "implement",
            model: "gpt-5",
            input: 11,
            output: 13,
            createdAt: yesterday
        )
        let legacyPlaintext = Data("""
        {
          "bucket_end_at":"2026-06-08T00:00:00.000Z",
          "bucket_key":"2026-06-07:daily",
          "bucket_kind":"daily",
          "bucket_start_at":"2026-06-07T00:00:00.000Z",
          "generated_at":"2026-06-08T09:00:00.000Z",
          "model_totals":{"gpt-5":{"event_count":1,"input_tokens":11,"latency_ms":0,"output_tokens":13,"total_tokens":24}},
          "schema_version":1,
          "source_totals":{"generated_output":0,"history":0,"repo_context":0,"system":0,"tool_output":0,"unknown":24,"user":0},
          "stage_totals":{"implement":{"event_count":1,"input_tokens":11,"latency_ms":0,"output_tokens":13,"total_tokens":24}},
          "task_type_totals":{"code_generation":{"event_count":1,"input_tokens":11,"latency_ms":0,"output_tokens":13,"total_tokens":24}},
          "timezone":"UTC",
          "tool_totals":{"codex":{"event_count":1,"input_tokens":11,"latency_ms":0,"output_tokens":13,"total_tokens":24}},
          "totals":{"event_count":1,"input_tokens":11,"latency_ms":0,"output_tokens":13,"total_tokens":24},
          "workflow_usage_totals":{"assisted":{"event_count":1,"input_tokens":11,"latency_ms":0,"output_tokens":13,"total_tokens":24},"untracked":{"event_count":0,"input_tokens":0,"latency_ms":0,"output_tokens":0,"total_tokens":0}}
        }
        """.utf8)
        let legacySealed = try sealer.seal(legacyPlaintext, bucketKey: "2026-06-07:daily")
        let legacyHash = PrivateUsageDailyBucketBuilder.sha256Hex(Data(legacySealed.ciphertext.utf8))

        let buckets = try builder.makeDirtyDailyBuckets(
            events: [event],
            acknowledgedHashesByBucketKey: ["2026-06-07:daily": legacyHash],
            now: now
        )

        XCTAssertEqual(buckets.count, 1)
        XCTAssertEqual(buckets.first?.bucketKey, "2026-06-07:daily")
        let plaintext = try XCTUnwrap(sealer.plaintexts.last)
        let aggregate = try JSONDecoder().decode(PrivateUsageDailyAggregate.self, from: plaintext)
        XCTAssertEqual(aggregate.workItems.count, 1)
        XCTAssertEqual(
            aggregate.workItems.first?.id,
            "work__codex__code_generation__implement__gpt_5__2026_06_07"
        )
    }

    func testRelayClientExchangesGrantAndUploadsWithDeviceBearer() async throws {
        let requestRecorder = PrivateUsageRequestRecorder()
        let wrappingSecret = try PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        let transport = PrivateUsageRelayTransport { request in
            requestRecorder.append(request)
            let path = request.url?.path ?? ""
            let body: String
            if path.hasSuffix("/exchange-device-grant") {
                body = #"{"device_id":"device_server","credential":"spill_device_v1_secret","token_type":"spill_device_v1"}"#
            } else {
                body = #"{"accepted":1,"uploaded_at":"2026-06-08T00:00:00.000Z"}"#
            }
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (Data(body.utf8), response)
        }
        let client = PrivateUsageRelayClient(
            relayURL: URL(string: "http://localhost:54321/functions/v1/private-usage-relay")!,
            transport: transport
        )

        let credential = try await client.exchangeDeviceGrant(
            grantCode: "grant_secret",
            installID: "install-safe",
            deviceName: "Work MacBook",
            deviceKeyFingerprint: "fingerprint"
        )
        let upload = try await client.uploadBuckets(
            credential: credential,
            buckets: [
                PrivateUsageEncryptedBucket(
                    bucketKey: "2026-06-07:daily",
                    bucketKind: "daily",
                    bucketStartAt: "2026-06-07T00:00:00.000Z",
                    bucketEndAt: "2026-06-08T00:00:00.000Z",
                    timezone: "UTC",
                    schemaVersion: 1,
                    keyVersion: 1,
                    ciphertext: "sealed",
                    ciphertextHash: String(repeating: "a", count: 64)
                )
            ],
            sharedSummaries: [],
            keyEnvelopes: [
                PrivateUsageKeyEnvelope(
                    keyVersion: 1,
                    wrappingKeyID: wrappingSecret.keyID,
                    algorithm: PrivateUsageKeyEnvelope.algorithm,
                    wrappedKey: "wrapped"
                )
            ]
        )

        let requests = requestRecorder.requests
        XCTAssertEqual(credential.authorizationToken, "spill_device_v1_secret")
        XCTAssertEqual(upload.accepted, 1)
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].url?.path, "/functions/v1/private-usage-relay/exchange-device-grant")
        XCTAssertEqual(requests[1].value(forHTTPHeaderField: "Authorization"), "Bearer spill_device_v1_secret")

        let exchangeBody = try XCTUnwrap(requests[0].httpBody)
        let exchangeJSON = try JSONSerialization.jsonObject(with: exchangeBody) as? [String: Any]
        XCTAssertEqual(exchangeJSON?["grant_code"] as? String, "grant_secret")
        XCTAssertEqual(exchangeJSON?["install_id"] as? String, "install-safe")
        XCTAssertEqual(exchangeJSON?["device_name"] as? String, "Work MacBook")
        XCTAssertEqual(exchangeJSON?["device_key_fingerprint"] as? String, "fingerprint")

        let uploadBody = try XCTUnwrap(requests[1].httpBody)
        let uploadBodyString = try XCTUnwrap(String(data: uploadBody, encoding: .utf8))
        XCTAssertFalse(uploadBodyString.contains(testWrappingSecret))
        let uploadJSON = try JSONSerialization.jsonObject(with: uploadBody) as? [String: Any]
        XCTAssertEqual((uploadJSON?["key_envelopes"] as? [[String: Any]])?.count, 1)
        XCTAssertEqual((uploadJSON?["shared_summaries"] as? [[String: Any]])?.count, 0)
    }

    func testRelayClientMapsTransportFailuresToTypedRelayError() async throws {
        let transport = PrivateUsageRelayTransport { _ in
            throw URLError(.timedOut)
        }
        let client = PrivateUsageRelayClient(
            relayURL: URL(string: "http://localhost:54321/functions/v1/private-usage-relay")!,
            transport: transport
        )

        do {
            _ = try await client.uploadBuckets(
                credential: PrivateUsageDeviceCredential(
                    deviceID: "device_server",
                    credential: "spill_device_v1_secret",
                    tokenType: "spill_device_v1",
                    createdAt: Date()
                ),
                buckets: [],
                sharedSummaries: [],
                keyEnvelopes: []
            )
            XCTFail("Expected transport failure to be mapped")
        } catch {
            XCTAssertEqual(error as? PrivateUsageUploadError, .relayTransportFailed)
        }
    }

    func testRelayClientPreservesCancellationErrors() async throws {
        let transport = PrivateUsageRelayTransport { _ in
            throw CancellationError()
        }
        let client = PrivateUsageRelayClient(
            relayURL: URL(string: "http://localhost:54321/functions/v1/private-usage-relay")!,
            transport: transport
        )

        do {
            _ = try await client.uploadBuckets(
                credential: PrivateUsageDeviceCredential(
                    deviceID: "device_server",
                    credential: "spill_device_v1_secret",
                    tokenType: "spill_device_v1",
                    createdAt: Date()
                ),
                buckets: [],
                sharedSummaries: [],
                keyEnvelopes: []
            )
            XCTFail("Expected cancellation to be preserved")
        } catch {
            XCTAssertTrue(error is CancellationError)
            XCTAssertNil(error as? PrivateUsageUploadError)
        }
    }

    func testRelayClientTreatsURLSessionCancellationAsCancellation() async throws {
        let transport = PrivateUsageRelayTransport { _ in
            throw URLError(.cancelled)
        }
        let client = PrivateUsageRelayClient(
            relayURL: URL(string: "http://localhost:54321/functions/v1/private-usage-relay")!,
            transport: transport
        )

        do {
            _ = try await client.uploadBuckets(
                credential: PrivateUsageDeviceCredential(
                    deviceID: "device_server",
                    credential: "spill_device_v1_secret",
                    tokenType: "spill_device_v1",
                    createdAt: Date()
                ),
                buckets: [],
                sharedSummaries: [],
                keyEnvelopes: []
            )
            XCTFail("Expected URLSession cancellation to be preserved")
        } catch {
            XCTAssertTrue(error is CancellationError)
            XCTAssertNil(error as? PrivateUsageUploadError)
        }
    }

    func testConnectionCodeRequiresLocalWrappingSecret() {
        XCTAssertThrowsError(try PrivateUsageConnectionCode(rawValue: "grant_secret")) { error in
            XCTAssertEqual(error as? PrivateUsageUploadError, .invalidConnectionCode)
        }
    }

    func testCoordinatorSplitsConnectionCodeAndStoresWrappingSecretLocally() async throws {
        let usageStore = makeUsageStore()
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        let relayClient = FakePrivateUsageRelayClient()
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: PrivateUsageUploadStateStore(defaults: makeDefaults()),
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(sealer: sealer),
            sealer: sealer
        )
        let code = "spill-v1:grant_secret:\(testWrappingSecret)"

        _ = try await coordinator.exchangeGrantCode(code)

        let storedSecret = try XCTUnwrap(credentialStore.loadKeyWrappingSecret())
        XCTAssertEqual(storedSecret.rawValue, testWrappingSecret)
        XCTAssertEqual(relayClient.exchangedGrantCodes, ["grant_secret"])
        XCTAssertEqual(relayClient.exchangedKeyFingerprints, [storedSecret.keyID])
        XCTAssertFalse(relayClient.exchangedGrantCodes.contains { $0.contains(testWrappingSecret) })
        XCTAssertEqual(credentialStore.saveConnectionCallCount(), 1)
        XCTAssertEqual(credentialStore.saveCredentialCallCount(), 0)
        XCTAssertEqual(credentialStore.saveKeyWrappingSecretCallCount(), 0)
    }

    @MainActor
    func testUploadStoreShowsSavedConnectionBeforeAsyncRefreshCompletes() async throws {
        let now = try XCTUnwrap(ISO8601DateFormatter.parseTokenUsageDate(from: "2026-06-08T10:00:00.000Z"))
        let credentialStore = InMemoryPrivateUsageCredentialStore(credentialLoadDelay: 0.05)
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: now
            )
        )
        let relayClient = FakePrivateUsageRelayClient()
        let stateStore = PrivateUsageUploadStateStore(
            defaults: makeDefaults(),
            environment: .production
        )
        var persistedState = PrivateUsageUploadPersistence.empty
        persistedState.hasSavedConnection = true
        stateStore.save(persistedState)
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: makeUsageStore(),
            credentialStore: credentialStore,
            stateStore: stateStore,
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(sealer: sealer),
            sealer: sealer
        )
        let settings = SpillSettings(defaults: makeDefaults())
        settings.privateUsageUploadEnvironment = .production
        settings.privateUsageUploadEnabled = true

        let store = PrivateUsageUploadStore(
            settings: settings,
            usageStore: makeUsageStore(),
            coordinator: coordinator
        )

        XCTAssertTrue(store.status.isConnected)
        XCTAssertTrue(store.status.isEnabled)
        try await waitForPrivateUsageStore(store) { _ in
            relayClient.checkedConnectionDeviceIDs.contains("device_server")
        }
        XCTAssertTrue(store.status.isConnected)
        XCTAssertTrue(store.status.isEnabled)

        store.disconnect()

        XCTAssertFalse(store.status.isConnected)
        XCTAssertFalse(settings.privateUsageUploadEnabled)
        XCTAssertEqual(store.message, TokenMeteringL10n.text(.privateUsageUploadDisconnectedMessage))
        XCTAssertEqual(stateStore.load().hasSavedConnection, false)
        XCTAssertNil(try credentialStore.loadCredential())
    }

    @MainActor
    func testUploadStoreShowsConnectedStateImmediatelyAfterGrantExchange() async throws {
        let credentialStore = InMemoryPrivateUsageCredentialStore(credentialLoadDelay: 0.2)
        let relayClient = FakePrivateUsageRelayClient()
        let stateStore = PrivateUsageUploadStateStore(
            defaults: makeDefaults(),
            environment: .production
        )
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: makeUsageStore(),
            credentialStore: credentialStore,
            stateStore: stateStore,
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(sealer: sealer),
            sealer: sealer
        )
        let settings = SpillSettings(defaults: makeDefaults())
        settings.privateUsageUploadEnvironment = .production
        let store = PrivateUsageUploadStore(
            settings: settings,
            usageStore: makeUsageStore(),
            coordinator: coordinator
        )

        XCTAssertFalse(store.status.isConnected)

        await store.connect(grantCode: "spill-v1:grant_secret:\(testWrappingSecret)")

        XCTAssertTrue(store.status.isConnected)
        XCTAssertTrue(store.status.isEnabled)
        XCTAssertTrue(settings.privateUsageUploadEnabled)
        XCTAssertEqual(stateStore.load().hasSavedConnection, true)
        XCTAssertEqual(relayClient.exchangedGrantCodes, ["grant_secret"])
    }

    @MainActor
    func testUploadStoreDowngradesRememberedConnectionWhenRefreshFindsRevokedConnection() async throws {
        let now = try XCTUnwrap(ISO8601DateFormatter.parseTokenUsageDate(from: "2026-06-08T10:00:00.000Z"))
        let credentialStore = InMemoryPrivateUsageCredentialStore(credentialLoadDelay: 0.05)
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: now
            )
        )
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let relayClient = FakePrivateUsageRelayClient()
        relayClient.connectionCheckError = PrivateUsageUploadError.relay(
            status: 403,
            reason: "device_forbidden"
        )
        let stateStore = PrivateUsageUploadStateStore(
            defaults: makeDefaults(),
            environment: .production
        )
        var persistedState = PrivateUsageUploadPersistence.empty
        persistedState.hasSavedConnection = true
        stateStore.save(persistedState)
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: makeUsageStore(),
            credentialStore: credentialStore,
            stateStore: stateStore,
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(sealer: sealer),
            sealer: sealer
        )
        let settings = SpillSettings(defaults: makeDefaults())
        settings.privateUsageUploadEnvironment = .production
        settings.privateUsageUploadEnabled = true

        let store = PrivateUsageUploadStore(
            settings: settings,
            usageStore: makeUsageStore(),
            coordinator: coordinator
        )

        XCTAssertTrue(store.status.isConnected)
        try await waitForPrivateUsageStore(store) {
            !$0.status.isConnected &&
                !$0.settings.privateUsageUploadEnabled &&
                relayClient.checkedConnectionDeviceIDs.contains("device_server")
        }
        XCTAssertFalse(stateStore.load().hasSavedConnection ?? true)
        XCTAssertNil(try credentialStore.loadCredential())
        XCTAssertNil(try credentialStore.loadKeyWrappingSecret())
    }

    @MainActor
    func testUploadStoreReflectsDeepLinkConnectionSuccessNotification() async throws {
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        let relayClient = FakePrivateUsageRelayClient()
        let coordinator = makeCoordinator(
            credentialStore: credentialStore,
            relayClient: relayClient,
            environment: .production
        )
        let settings = SpillSettings(defaults: makeDefaults())
        settings.privateUsageUploadEnvironment = .production
        let store = PrivateUsageUploadStore(
            settings: settings,
            usageStore: makeUsageStore(),
            coordinator: coordinator
        )

        store.beginWebConnectionAttempt(timeout: 30)
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: Date()
            )
        )
        PrivateUsageConnectionResultNotification.postSuccess(environment: .production)

        try await waitForPrivateUsageStore(store) {
            $0.status.isConnected && !$0.isConnecting &&
                relayClient.checkedConnectionDeviceIDs.contains("device_server")
        }
        XCTAssertTrue(settings.privateUsageUploadEnabled)
        XCTAssertEqual(store.message, TokenMeteringL10n.text(.privateUsageUploadConnectedMessage))
        XCTAssertNil(store.errorMessage)
        XCTAssertTrue(relayClient.checkedConnectionDeviceIDs.contains("device_server"))
    }

    @MainActor
    func testUploadStoreClearsConnectedMessageWhenRefreshFindsRevokedConnection() async throws {
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        let relayClient = FakePrivateUsageRelayClient()
        relayClient.connectionCheckError = PrivateUsageUploadError.relay(
            status: 403,
            reason: "device_forbidden"
        )
        let coordinator = makeCoordinator(
            credentialStore: credentialStore,
            relayClient: relayClient,
            environment: .production
        )
        let settings = SpillSettings(defaults: makeDefaults())
        settings.privateUsageUploadEnvironment = .production
        let store = PrivateUsageUploadStore(
            settings: settings,
            usageStore: makeUsageStore(),
            coordinator: coordinator
        )

        store.beginWebConnectionAttempt(timeout: 30)
        _ = try await coordinator.exchangeGrantCode("spill-v1:grant_secret:\(testWrappingSecret)")
        PrivateUsageConnectionResultNotification.postSuccess(environment: .production)

        try await waitForPrivateUsageStore(store) {
            !$0.status.isConnected &&
                !$0.settings.privateUsageUploadEnabled &&
                $0.message == nil &&
                relayClient.checkedConnectionDeviceIDs.contains("device_server")
        }

        XCTAssertNil(store.message)
        XCTAssertNil(try credentialStore.loadCredential())
        XCTAssertNil(try credentialStore.loadKeyWrappingSecret())
    }

    func testStatusAsyncReportsDisconnectedWhenCredentialIsClearedAfterLocalRead() async throws {
        let credentialStore = InMemoryPrivateUsageCredentialStore(clearsCredentialAfterFirstLoad: true)
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: Date()
            )
        )
        let coordinator = makeCoordinator(credentialStore: credentialStore, environment: .production)

        let status = await coordinator.statusAsync(isEnabled: true)

        XCTAssertFalse(status.isConnected)
    }

    @MainActor
    func testUploadStoreReflectsDeepLinkConnectionFailureNotification() async throws {
        let coordinator = makeCoordinator(environment: .production)
        let settings = SpillSettings(defaults: makeDefaults())
        settings.privateUsageUploadEnvironment = .production
        let store = PrivateUsageUploadStore(
            settings: settings,
            usageStore: makeUsageStore(),
            coordinator: coordinator
        )

        store.beginWebConnectionAttempt(timeout: 30)
        PrivateUsageConnectionResultNotification.postFailure(
            environment: .production,
            errorMessage: "Connection expired."
        )

        try await waitForPrivateUsageStore(store) { !$0.isConnecting && $0.errorMessage == "Connection expired." }
        XCTAssertFalse(settings.privateUsageUploadEnabled)
        XCTAssertFalse(store.status.isConnected)
        XCTAssertNil(store.message)
    }

    @MainActor
    func testUploadStoreRunsLocalFreshnessPassBeforeManualSync() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = Date()
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: now))
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents([
            makeEvent(
                spanID: "span_manual_prepare",
                runID: "run_manual_prepare",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: "gpt-5",
                input: 11,
                output: 13,
                createdAt: yesterday
            )
        ])
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: now
            )
        )
        try credentialStore.saveKeyWrappingSecret(try PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret))
        let relayClient = FakePrivateUsageRelayClient()
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: PrivateUsageUploadStateStore(defaults: makeDefaults()),
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar,
                timeZone: timeZone,
                sealer: sealer
            ),
            sealer: sealer
        )
        let settings = SpillSettings(defaults: makeDefaults())
        settings.privateUsageUploadEnabled = true
        var didPrepare = false
        let store = PrivateUsageUploadStore(
            settings: settings,
            usageStore: usageStore,
            coordinator: coordinator,
            prepareForUpload: {
                didPrepare = true
            }
        )

        await store.syncNow()

        XCTAssertTrue(didPrepare)
        XCTAssertEqual(relayClient.uploadedBucketCounts, [1])
        XCTAssertEqual(store.message, TokenMeteringL10n.text(.privateUsageUploadUploadedMessage))
    }

    @MainActor
    func testUploadStoreIgnoresSyncNowWhileSyncIsAlreadyRunning() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = Date()
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: now))
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents([
            makeEvent(
                spanID: "span_manual_reentry",
                runID: "run_manual_reentry",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: "gpt-5",
                input: 11,
                output: 13,
                createdAt: yesterday
            )
        ])
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: now
            )
        )
        try credentialStore.saveKeyWrappingSecret(try PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret))
        let relayClient = FakePrivateUsageRelayClient()
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: PrivateUsageUploadStateStore(defaults: makeDefaults()),
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar,
                timeZone: timeZone,
                sealer: sealer
            ),
            sealer: sealer
        )
        let settings = SpillSettings(defaults: makeDefaults())
        settings.privateUsageUploadEnabled = true
        var prepareCallCount = 0
        let store = PrivateUsageUploadStore(
            settings: settings,
            usageStore: usageStore,
            coordinator: coordinator,
            prepareForUpload: {
                prepareCallCount += 1
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
        )

        let firstSync = Task { @MainActor in
            await store.syncNow()
        }
        try await waitForPrivateUsageStore(store) { $0.isSyncing }
        await store.syncNow()
        await firstSync.value

        XCTAssertEqual(prepareCallCount, 1)
        XCTAssertEqual(relayClient.uploadedBucketCounts, [1])
    }

    func testCoordinatorAcksUploadedBucketsAndAvoidsReupload() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12)))
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents([
            makeEvent(
                spanID: "span_sync",
                runID: "run_sync",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: "gpt-5",
                input: 11,
                output: 13,
                createdAt: yesterday
            )
        ])
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        let credential = PrivateUsageDeviceCredential(
            deviceID: "device_server",
            credential: "spill_device_v1_secret",
            tokenType: "spill_device_v1",
            createdAt: now
        )
        try credentialStore.saveCredential(credential)
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let relayClient = FakePrivateUsageRelayClient()
        let sealer = RecordingPrivateUsageSealer()
        let stateStore = PrivateUsageUploadStateStore(defaults: makeDefaults())
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: stateStore,
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar,
                timeZone: timeZone,
                sealer: sealer
            ),
            sealer: sealer
        )

        let firstResult = try await coordinator.syncNow(isEnabled: true, now: now)
        let secondResult = try await coordinator.syncNow(
            isEnabled: true,
            now: now.addingTimeInterval(3_600)
        )

        try usageStore.appendEvent(
            makeEvent(
                spanID: "span_sync",
                runID: "run_sync",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: "gpt-5",
                input: 17,
                output: 19,
                createdAt: yesterday
            )
        )
        let changedResult = try await coordinator.syncNow(
            isEnabled: true,
            now: now.addingTimeInterval(7_200)
        )

        XCTAssertEqual(firstResult.accepted, 1)
        XCTAssertEqual(firstResult.attemptedBucketCount, 1)
        XCTAssertEqual(secondResult.accepted, 0)
        XCTAssertEqual(changedResult.accepted, 1)
        XCTAssertEqual(changedResult.attemptedBucketCount, 1)
        XCTAssertEqual(relayClient.uploadedBucketCounts, [1, 1])
        XCTAssertEqual(relayClient.uploadedBucketKeys, [["2026-06-07:daily"], ["2026-06-07:daily"]])
        XCTAssertEqual(relayClient.uploadedSharedSummaryCounts, [1, 1])
        XCTAssertEqual(relayClient.uploadedKeyEnvelopeCounts, [1, 1])
        XCTAssertEqual(coordinator.status(isEnabled: true, now: now).queuedBucketCount, 0)
        XCTAssertTrue(usageStore.loadPrivateUsageEventChanges(afterChangeID: 0).changes.isEmpty)
    }

    func testQuotaOnlyDayUploadsAndReuploadsWhenItsReadingChanges() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9)))
        let first = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12)))
        let second = first.addingTimeInterval(3_600)
        let third = second.addingTimeInterval(3_600)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpillQuotaUploadTests-\(UUID().uuidString)", isDirectory: true)
        let limitStore = TokenUsageLimitSnapshotStore(
            fileURL: directory.appendingPathComponent("limit-snapshots.json"),
            timeZone: timeZone,
            now: { now }
        )
        func reading(_ percent: Double, at date: Date) -> TokenUsageLimitSnapshot {
            TokenUsageLimitSnapshot(
                aiTool: .codex, limitKey: "codex:primary", label: "Weekly",
                usedPercent: percent, remainingCredits: nil, windowMinutes: 10_080,
                resetsAt: now.addingTimeInterval(10_000), capturedAt: date,
                source: .serverExact
            )
        }
        limitStore.mergeSnapshots(for: .codex, with: [reading(10, at: first)])
        limitStore.mergeSnapshots(for: .codex, with: [reading(30, at: second)])

        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(PrivateUsageDeviceCredential(
            deviceID: "device_server", credential: "spill_device_v1_secret",
            tokenType: "spill_device_v1", createdAt: now
        ))
        try credentialStore.saveKeyWrappingSecret(PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret))
        let relayClient = FakePrivateUsageRelayClient()
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: makeUsageStore(), credentialStore: credentialStore,
            stateStore: PrivateUsageUploadStateStore(defaults: makeDefaults()),
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar, timeZone: timeZone,
                dailyLimitUsageStore: limitStore, sealer: sealer
            ),
            sealer: sealer
        )

        let firstResult = try await coordinator.performUpload(isEnabled: true, now: now)
        XCTAssertEqual(firstResult.accepted, 1)
        let firstAggregate = try JSONDecoder().decode(
            PrivateUsageDailyAggregate.self, from: XCTUnwrap(sealer.plaintexts.last)
        )
        XCTAssertEqual(firstAggregate.totals.eventCount, 0)
        XCTAssertEqual(firstAggregate.dailyLimitUsage?.first?.consumedDeltaPercent, 20)
        let sharedSummary = PrivateUsageSharedSummary(aggregate: firstAggregate)
        XCTAssertEqual(sharedSummary.dailyLimitUsage, firstAggregate.dailyLimitUsage)
        let sharedJSON = try XCTUnwrap(String(data: JSONEncoder().encode(sharedSummary), encoding: .utf8))
        XCTAssertTrue(sharedJSON.contains("daily_limit_usage"))
        XCTAssertFalse(sharedJSON.contains("remaining_credits"))
        let noChange = try await coordinator.performUpload(isEnabled: true, now: now)
        XCTAssertEqual(noChange.accepted, 0)

        limitStore.mergeSnapshots(for: .codex, with: [reading(50, at: third)])
        let changed = try await coordinator.performUpload(isEnabled: true, now: now)
        XCTAssertEqual(changed.accepted, 1)
        let updated = try JSONDecoder().decode(
            PrivateUsageDailyAggregate.self, from: XCTUnwrap(sealer.plaintexts.last)
        )
        XCTAssertEqual(updated.dailyLimitUsage?.first?.endPercent, 50)
        XCTAssertEqual(updated.dailyLimitUsage?.first?.consumedDeltaPercent, 40)
        XCTAssertEqual(relayClient.uploadedBucketKeys,
                       [["2026-06-07:daily"], ["2026-06-07:daily"]])
    }

    func testCoordinatorUploadsZeroAggregateAfterLastEventForDayIsDeleted() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12)))
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents([
            makeEvent(
                spanID: "span_deleted_day",
                runID: "run_deleted_day",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: "gpt-5",
                input: 11,
                output: 13,
                createdAt: yesterday
            )
        ])
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: yesterday
            )
        )
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let relayClient = FakePrivateUsageRelayClient()
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: PrivateUsageUploadStateStore(defaults: makeDefaults()),
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar,
                timeZone: timeZone,
                sealer: sealer
            ),
            sealer: sealer
        )

        _ = try await coordinator.syncNow(isEnabled: true, now: now)
        try usageStore.clearEvents()
        let deletionResult = try await coordinator.syncNow(
            isEnabled: true,
            now: now.addingTimeInterval(3_600)
        )

        XCTAssertEqual(deletionResult.accepted, 1)
        XCTAssertEqual(deletionResult.acceptedSharedSummaryCount, 1)
        XCTAssertEqual(relayClient.uploadedBucketKeys, [
            ["2026-06-07:daily"],
            ["2026-06-07:daily"]
        ])
        let zeroPlaintext = try XCTUnwrap(sealer.plaintexts.last)
        let zeroAggregate = try JSONDecoder().decode(PrivateUsageDailyAggregate.self, from: zeroPlaintext)
        XCTAssertEqual(zeroAggregate.totals, .zero)
        XCTAssertTrue(zeroAggregate.toolTotals.isEmpty)
        XCTAssertTrue(zeroAggregate.workItems.isEmpty)
        XCTAssertEqual(zeroAggregate.generatedAt, "2026-06-07T00:00:00.000Z")
    }

    func testPrivateUsageChangeJournalTracksOnlyEffectiveEventChanges() throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let createdAt = try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12))
        )
        let usageStore = makeUsageStore()
        let baseline = usageStore.loadPrivateUsageEventChanges(afterChangeID: 0).maxChangeID
        let event = makeEvent(
            spanID: "span_change_journal",
            runID: "run_change_journal",
            aiTool: .codex,
            taskType: "code_generation",
            stage: "implement",
            model: "gpt-5",
            input: 11,
            output: 13,
            createdAt: createdAt
        )

        try usageStore.appendEvent(event)
        let inserted = usageStore.loadPrivateUsageEventChanges(afterChangeID: baseline)
        XCTAssertEqual(inserted.changes.count, 1)

        try usageStore.appendEvent(event)
        let unchanged = usageStore.loadPrivateUsageEventChanges(afterChangeID: inserted.maxChangeID)
        XCTAssertTrue(unchanged.changes.isEmpty)

        try usageStore.appendEvent(
            makeEvent(
                spanID: "span_change_journal",
                runID: "run_change_journal",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: "gpt-5",
                input: 17,
                output: 19,
                createdAt: createdAt
            )
        )
        let updated = usageStore.loadPrivateUsageEventChanges(afterChangeID: inserted.maxChangeID)
        XCTAssertEqual(updated.changes.count, 1)

        try usageStore.clearEvents()
        let deleted = usageStore.loadPrivateUsageEventChanges(afterChangeID: updated.maxChangeID)
        XCTAssertEqual(deleted.changes.count, 1)
        XCTAssertEqual(deleted.changes.first?.eventCreatedAt, event.createdAt)
    }

    func testPrivateUsageChangeJournalPrunesOnlyConsumedChanges() throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let firstDate = try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12))
        )
        let secondDate = try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 12))
        )
        let usageStore = makeUsageStore()
        try usageStore.appendEvent(makeEvent(
            spanID: "span_prune_first",
            runID: "run_prune_first",
            aiTool: .codex,
            taskType: "code_generation",
            stage: "implement",
            model: "gpt-5",
            input: 11,
            output: 13,
            createdAt: firstDate
        ))
        let firstChange = try XCTUnwrap(
            usageStore.loadPrivateUsageEventChanges(afterChangeID: 0).changes.last
        )
        try usageStore.appendEvent(makeEvent(
            spanID: "span_prune_second",
            runID: "run_prune_second",
            aiTool: .codex,
            taskType: "code_generation",
            stage: "implement",
            model: "gpt-5",
            input: 17,
            output: 19,
            createdAt: secondDate
        ))

        usageStore.prunePrivateUsageEventChanges(throughChangeID: firstChange.changeID)

        let remaining = usageStore.loadPrivateUsageEventChanges(afterChangeID: 0).changes
        XCTAssertEqual(remaining.count, 1)
        XCTAssertEqual(remaining.first?.eventCreatedAt, ISO8601DateFormatter.tokenUsage.string(from: secondDate))
    }

    func testCoordinatorUploadsSharedSummaryWhenEncryptedBucketWasAlreadyAcknowledged() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12)))
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents([
            makeEvent(
                spanID: "span_legacy_ack",
                runID: "run_legacy_ack",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: "gpt-5",
                input: 11,
                output: 13,
                createdAt: yesterday
            )
        ])
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: now
            )
        )
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let sealer = RecordingPrivateUsageSealer()
        let bucketBuilder = PrivateUsageDailyBucketBuilder(
            calendar: calendar,
            timeZone: timeZone,
            sealer: sealer
        )
        let alreadyUploadedBucket = try XCTUnwrap(
            try bucketBuilder.makeDirtyDailyBuckets(
                events: usageStore.loadEvents(),
                acknowledgedHashesByBucketKey: [:],
                now: now
            ).first
        )
        let stateStore = PrivateUsageUploadStateStore(defaults: makeDefaults())
        stateStore.save(
            PrivateUsageUploadPersistence(
                acknowledgedCiphertextHashesByBucketKey: [
                    alreadyUploadedBucket.bucketKey: alreadyUploadedBucket.ciphertextHash
                ]
            )
        )
        let relayClient = FakePrivateUsageRelayClient()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: stateStore,
            relayClient: relayClient,
            bucketBuilder: bucketBuilder,
            sealer: sealer
        )

        let result = try await coordinator.syncNow(isEnabled: true, now: now)

        XCTAssertEqual(result.accepted, 0)
        XCTAssertEqual(result.acceptedSharedSummaryCount, 1)
        XCTAssertEqual(result.attemptedBucketCount, 0)
        XCTAssertEqual(result.attemptedSharedSummaryCount, 1)
        XCTAssertEqual(relayClient.uploadedBucketCounts, [0])
        XCTAssertEqual(relayClient.uploadedSharedSummaryKeys, [["2026-06-07:daily"]])
        XCTAssertEqual(relayClient.uploadedKeyEnvelopeCounts, [0])
        XCTAssertEqual(coordinator.status(isEnabled: true, now: now).queuedBucketCount, 0)
    }

    func testManualSyncUploadsCurrentDayPartialBucketWithWorkItems() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9)))
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 8)))
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents([
            makeEvent(
                spanID: "span_current_manual",
                runID: "run_current_manual",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: "gpt-5",
                input: 11,
                output: 13,
                createdAt: today
            )
        ])
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: now
            )
        )
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let relayClient = FakePrivateUsageRelayClient()
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: PrivateUsageUploadStateStore(defaults: makeDefaults()),
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar,
                timeZone: timeZone,
                sealer: sealer
            ),
            sealer: sealer
        )

        let result = try await coordinator.syncNow(isEnabled: true, now: now)

        XCTAssertEqual(result.accepted, 1)
        XCTAssertEqual(relayClient.uploadedBucketKeys, [["2026-06-08:daily"]])
        let plaintext = try XCTUnwrap(sealer.plaintexts.last)
        let aggregate = try JSONDecoder().decode(PrivateUsageDailyAggregate.self, from: plaintext)
        XCTAssertEqual(aggregate.workItems.count, 1)
        XCTAssertEqual(
            aggregate.workItems.first?.id,
            "work__codex__code_generation__implement__gpt_5__2026_06_08"
        )
    }

    func testAutomaticUploadKeepsCurrentDayForNextDailyWindow() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9)))
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 8)))
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents([
            makeEvent(
                spanID: "span_current_auto",
                runID: "run_current_auto",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: "gpt-5",
                input: 11,
                output: 13,
                createdAt: today
            )
        ])
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: today
            )
        )
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let relayClient = FakePrivateUsageRelayClient()
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: PrivateUsageUploadStateStore(defaults: makeDefaults()),
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar,
                timeZone: timeZone,
                sealer: sealer
            ),
            sealer: sealer
        )

        let result = await coordinator.runAutomaticUploadIfNeeded(isEnabled: true, now: now)

        XCTAssertEqual(result?.accepted, 0)
        XCTAssertTrue(relayClient.uploadedBucketCounts.isEmpty)
        XCTAssertTrue(sealer.plaintexts.isEmpty)
    }

    func testCoordinatorRejectsPartialRelayAcceptanceWithoutAcknowledgingBuckets() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12)))
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents([
            makeEvent(
                spanID: "span_partial",
                runID: "run_partial",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: "gpt-5",
                input: 11,
                output: 13,
                createdAt: yesterday
            )
        ])
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: now
            )
        )
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let relayClient = FakePrivateUsageRelayClient()
        relayClient.acceptedOverride = 0
        let sealer = RecordingPrivateUsageSealer()
        let stateStore = PrivateUsageUploadStateStore(defaults: makeDefaults())
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: stateStore,
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar,
                timeZone: timeZone,
                sealer: sealer
            ),
            sealer: sealer
        )

        do {
            _ = try await coordinator.syncNow(isEnabled: true, now: now)
            XCTFail("Expected partial relay acceptance to fail")
        } catch {
            XCTAssertEqual(error as? PrivateUsageUploadError, .invalidRelayResponse)
        }

        XCTAssertTrue(stateStore.load().acknowledgedCiphertextHashesByBucketKey.isEmpty)
        let sealCountBeforeStatus = sealer.plaintexts.count
        XCTAssertEqual(coordinator.status(isEnabled: true, now: now).queuedBucketCount, 1)
        XCTAssertEqual(sealer.plaintexts.count, sealCountBeforeStatus + 1)
        XCTAssertNotNil(stateStore.load().lastFailedUploadAt)
    }

    func testAutomaticUploadAttemptsOnlyOncePerLocalDay() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12)))
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents([
            makeEvent(
                spanID: "span_auto",
                runID: "run_auto",
                aiTool: .codex,
                taskType: "testing",
                stage: "verify",
                model: "gpt-5",
                input: 3,
                output: 4,
                createdAt: yesterday
            )
        ])
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: yesterday
            )
        )
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let relayClient = FakePrivateUsageRelayClient()
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: PrivateUsageUploadStateStore(defaults: makeDefaults()),
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar,
                timeZone: timeZone,
                sealer: sealer
            ),
            sealer: sealer
        )

        let firstResult = await coordinator.runAutomaticUploadIfNeeded(isEnabled: true, now: now)
        let secondResult = await coordinator.runAutomaticUploadIfNeeded(isEnabled: true, now: now)

        XCTAssertEqual(firstResult?.accepted, 1)
        XCTAssertNil(secondResult)
        XCTAssertEqual(relayClient.uploadedBucketCounts, [1])
        XCTAssertEqual(relayClient.uploadedKeyEnvelopeCounts, [1])
    }

    func testAutomaticUploadCancellationDoesNotRecordFailureOrAttempt() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12)))
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents([
            makeEvent(
                spanID: "span_auto_cancel",
                runID: "run_auto_cancel",
                aiTool: .codex,
                taskType: "testing",
                stage: "verify",
                model: "gpt-5",
                input: 3,
                output: 4,
                createdAt: yesterday
            )
        ])
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: yesterday
            )
        )
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let relayClient = FakePrivateUsageRelayClient()
        relayClient.uploadError = CancellationError()
        let sealer = RecordingPrivateUsageSealer()
        let stateStore = PrivateUsageUploadStateStore(defaults: makeDefaults())
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: stateStore,
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar,
                timeZone: timeZone,
                sealer: sealer
            ),
            sealer: sealer
        )

        let result = await coordinator.runAutomaticUploadIfNeeded(isEnabled: true, now: now)
        let state = stateStore.load()

        XCTAssertNil(result)
        XCTAssertNil(state.lastFailedUploadAt)
        XCTAssertNil(state.lastFailureReason)
        XCTAssertNil(state.lastAutomaticAttemptDayID)
        XCTAssertTrue(relayClient.uploadedBucketCounts.isEmpty)
    }

    func testAutomaticUploadURLSessionCancellationDoesNotRecordFailureOrAttempt() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12)))
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents([
            makeEvent(
                spanID: "span_auto_url_cancel",
                runID: "run_auto_url_cancel",
                aiTool: .codex,
                taskType: "testing",
                stage: "verify",
                model: "gpt-5",
                input: 3,
                output: 4,
                createdAt: yesterday
            )
        ])
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: yesterday
            )
        )
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let relayClient = FakePrivateUsageRelayClient()
        relayClient.uploadError = URLError(.cancelled)
        let sealer = RecordingPrivateUsageSealer()
        let stateStore = PrivateUsageUploadStateStore(defaults: makeDefaults())
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: stateStore,
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar,
                timeZone: timeZone,
                sealer: sealer
            ),
            sealer: sealer
        )

        let result = await coordinator.runAutomaticUploadIfNeeded(isEnabled: true, now: now)
        let state = stateStore.load()

        XCTAssertNil(result)
        XCTAssertNil(state.lastFailedUploadAt)
        XCTAssertNil(state.lastFailureReason)
        XCTAssertNil(state.lastAutomaticAttemptDayID)
        XCTAssertTrue(relayClient.uploadedBucketCounts.isEmpty)
    }

    func testAutomaticUploadDoesNotDrainHistoryFromBeforeDeviceConnection() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 9)))
        let historicalDay = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12)))
        let connectedDay = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 9, hour: 12)))
        let connectedAt = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 9, hour: 9)))
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents([
            makeEvent(
                spanID: "span_history",
                runID: "run_history",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: "gpt-5",
                input: 30,
                output: 10,
                createdAt: historicalDay
            ),
            makeEvent(
                spanID: "span_connected",
                runID: "run_connected",
                aiTool: .claude,
                taskType: "testing",
                stage: "verify",
                model: "claude-opus-4",
                input: 3,
                output: 4,
                createdAt: connectedDay
            )
        ])
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: connectedAt
            )
        )
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let relayClient = FakePrivateUsageRelayClient()
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: PrivateUsageUploadStateStore(defaults: makeDefaults()),
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar,
                timeZone: timeZone,
                sealer: sealer
            ),
            sealer: sealer
        )

        let result = await coordinator.runAutomaticUploadIfNeeded(isEnabled: true, now: now)

        XCTAssertEqual(result?.accepted, 1)
        XCTAssertEqual(relayClient.uploadedBucketKeys, [["2026-06-09:daily"]])
    }

    func testManualSyncBoundsHistoricalBackfillWithoutDeletingLocalHistory() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 9)))
        let usageStore = makeUsageStore()
        let events = try (1...35).map { offset in
            makeEvent(
                spanID: "span_manual_\(offset)",
                runID: "run_manual_\(offset)",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: "gpt-5",
                input: 1,
                output: 1,
                createdAt: try XCTUnwrap(calendar.date(byAdding: .day, value: -offset, to: now))
            )
        }
        try usageStore.replaceEvents(events)
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: now
            )
        )
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let relayClient = FakePrivateUsageRelayClient()
        let sealer = RecordingPrivateUsageSealer()
        let stateStore = PrivateUsageUploadStateStore(defaults: makeDefaults())
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: stateStore,
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar,
                timeZone: timeZone,
                sealer: sealer
            ),
            sealer: sealer
        )

        let result = try await coordinator.syncNow(isEnabled: true, now: now)

        XCTAssertEqual(result.accepted, 6)
        XCTAssertEqual(result.attemptedBucketCount, 6)
        XCTAssertEqual(relayClient.uploadedBucketCounts, [6])
        XCTAssertEqual(relayClient.uploadedBucketKeys, [(4...9).map { "2026-06-0\($0):daily" }])
        XCTAssertEqual(usageStore.loadEvents().count, 35)
        XCTAssertEqual(stateStore.load().pendingDirtyDayIDs, [])
        XCTAssertTrue(usageStore.loadPrivateUsageEventChanges(afterChangeID: 0).changes.isEmpty)
    }

    func testAutomaticUploadRetriesSameDayAfterTransientFailure() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12)))
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents([
            makeEvent(
                spanID: "span_retry",
                runID: "run_retry",
                aiTool: .codex,
                taskType: "testing",
                stage: "verify",
                model: "gpt-5",
                input: 3,
                output: 4,
                createdAt: yesterday
            )
        ])
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: yesterday
            )
        )
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let relayClient = FakePrivateUsageRelayClient()
        relayClient.uploadError = PrivateUsageUploadError.relay(status: 503, reason: nil)
        let sealer = RecordingPrivateUsageSealer()
        let stateStore = PrivateUsageUploadStateStore(defaults: makeDefaults())
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: stateStore,
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar,
                timeZone: timeZone,
                sealer: sealer
            ),
            sealer: sealer
        )

        let failedResult = await coordinator.runAutomaticUploadIfNeeded(isEnabled: true, now: now)
        relayClient.uploadError = nil
        let retryResult = await coordinator.runAutomaticUploadIfNeeded(isEnabled: true, now: now)
        let afterSuccessResult = await coordinator.runAutomaticUploadIfNeeded(isEnabled: true, now: now)

        XCTAssertNil(failedResult)
        XCTAssertEqual(retryResult?.accepted, 1)
        XCTAssertNil(afterSuccessResult)
        XCTAssertEqual(relayClient.uploadedBucketCounts, [1])
        XCTAssertNil(stateStore.load().lastFailedUploadAt)
        XCTAssertEqual(stateStore.load().lastAutomaticAttemptDayID, "2026-06-08")
    }

    func testEnvironmentSeparatesRelayKeychainAndLocalUploadState() {
        let defaults = makeDefaults()
        let productionState = PrivateUsageUploadStateStore(
            defaults: defaults,
            environment: .production
        )
        let developmentState = PrivateUsageUploadStateStore(
            defaults: defaults,
            environment: .development
        )
        var state = PrivateUsageUploadPersistence.empty
        state.acknowledgedCiphertextHashesByBucketKey = ["2026-06-07:daily": String(repeating: "a", count: 64)]

        productionState.save(state)

        XCTAssertEqual(
            productionState.load().acknowledgedCiphertextHashesByBucketKey["2026-06-07:daily"],
            String(repeating: "a", count: 64)
        )
        XCTAssertTrue(developmentState.load().acknowledgedCiphertextHashesByBucketKey.isEmpty)
        XCTAssertNotEqual(productionState.installID(), developmentState.installID())
        XCTAssertNotEqual(
            PrivateUsageUploadEnvironment.production.keychainService,
            PrivateUsageUploadEnvironment.development.keychainService
        )
    }

    func testStateStorePrunesOnlyThroughMinimumConnectedEnvironmentCursor() {
        let defaults = makeDefaults()
        let productionStateStore = PrivateUsageUploadStateStore(
            defaults: defaults,
            environment: .production
        )
        let developmentStateStore = PrivateUsageUploadStateStore(
            defaults: defaults,
            environment: .development
        )
        var productionState = PrivateUsageUploadPersistence.empty
        productionState.hasSavedConnection = true
        productionState.lastProcessedEventChangeID = 12
        productionStateStore.save(productionState)
        var developmentState = PrivateUsageUploadPersistence.empty
        developmentState.hasSavedConnection = true
        developmentState.lastProcessedEventChangeID = 5
        developmentStateStore.save(developmentState)

        XCTAssertEqual(
            productionStateStore.minimumPrunableChangeID(including: 12),
            5
        )

        developmentState.hasSavedConnection = false
        developmentStateStore.save(developmentState)
        XCTAssertEqual(
            productionStateStore.minimumPrunableChangeID(including: 12),
            12
        )
    }

    /// Builds without upload prune the whole change journal unless a connection saved by an
    /// earlier build still holds a cursor, in which case rows after that cursor survive.
    func testUnavailableUploadPrunesChangeJournalBeyondSavedCursors() throws {
        let usageStore = makeUsageStore()
        for index in 0..<3 {
            try usageStore.appendEvent(makeEvent(
                spanID: "span_unavailable_\(index)",
                runID: "run_unavailable_\(index)",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: "gpt-5",
                input: 11,
                output: 13,
                createdAt: Date(timeIntervalSince1970: 1_780_000_000 + Double(index))
            ))
        }
        let changes = usageStore.loadPrivateUsageEventChanges(afterChangeID: 0).changes
        XCTAssertEqual(changes.count, 3)

        let defaults = makeDefaults()
        let stateStore = PrivateUsageUploadStateStore(defaults: defaults, environment: .production)
        var savedState = PrivateUsageUploadPersistence.empty
        savedState.hasSavedConnection = true
        savedState.lastProcessedEventChangeID = changes[0].changeID
        stateStore.save(savedState)

        usageStore.prunePrivateUsageEventChanges(throughChangeID: stateStore.minimumPrunableChangeID(including: .max))
        XCTAssertEqual(usageStore.loadPrivateUsageEventChanges(afterChangeID: 0).changes.count, 2)

        savedState.hasSavedConnection = false
        stateStore.save(savedState)
        usageStore.prunePrivateUsageEventChanges(throughChangeID: stateStore.minimumPrunableChangeID(including: .max))
        XCTAssertTrue(usageStore.loadPrivateUsageEventChanges(afterChangeID: 0).changes.isEmpty)
    }

    func testGrantExchangeResetsAcknowledgementsForChangedSyncTarget() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let eventDate = try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12))
        )
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents([
            makeEvent(
                spanID: "span_target_reset",
                runID: "run_target_reset",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: "gpt-5",
                input: 11,
                output: 13,
                createdAt: eventDate
            )
        ])
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveConnection(
            credential: PrivateUsageDeviceCredential(
                deviceID: "device_old",
                credential: "spill_device_v1_old",
                tokenType: "spill_device_v1",
                createdAt: eventDate
            ),
            keyWrappingSecret: PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let stateStore = PrivateUsageUploadStateStore(defaults: makeDefaults())
        var state = PrivateUsageUploadPersistence.empty
        state.hasSavedConnection = true
        state.acknowledgedCiphertextHashesByBucketKey = ["2026-06-07:daily": String(repeating: "a", count: 64)]
        state.acknowledgedSharedSummaryHashesByBucketKey = ["2026-06-07:daily": String(repeating: "b", count: 64)]
        state.lastProcessedEventChangeID = 1
        stateStore.save(state)
        let relayClient = FakePrivateUsageRelayClient()
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: stateStore,
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar,
                timeZone: timeZone,
                sealer: sealer
            ),
            sealer: sealer
        )

        _ = try await coordinator.exchangeGrantCode(
            "spill-v1:grant_secret:\(testWrappingSecret)"
        )

        let reboundState = stateStore.load()
        XCTAssertTrue(reboundState.acknowledgedCiphertextHashesByBucketKey.isEmpty)
        XCTAssertTrue(reboundState.acknowledgedSharedSummaryHashesByBucketKey.isEmpty)
        XCTAssertEqual(reboundState.pendingDirtyDayIDs, ["2026-06-07"])
        XCTAssertEqual(
            reboundState.lastProcessedEventChangeID,
            usageStore.loadPrivateUsageEventChanges(afterChangeID: 0).maxChangeID
        )
        XCTAssertEqual(reboundState.syncTargetFingerprint?.count, 64)
        XCTAssertEqual(reboundState.hasSavedConnection, true)
    }

    func testReconnectSeedsAcknowledgedDeletedDaysAfterJournalWasPruned() async throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let calendar = fixedCalendar(timeZone: timeZone)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9)))
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 7, hour: 12)))
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents([
            makeEvent(
                spanID: "span_reconnect_deleted",
                runID: "run_reconnect_deleted",
                aiTool: .codex,
                taskType: "code_generation",
                stage: "implement",
                model: "gpt-5",
                input: 11,
                output: 13,
                createdAt: yesterday
            )
        ])
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        let stateStore = PrivateUsageUploadStateStore(defaults: makeDefaults())
        let relayClient = FakePrivateUsageRelayClient()
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore,
            credentialStore: credentialStore,
            stateStore: stateStore,
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar,
                timeZone: timeZone,
                sealer: sealer
            ),
            sealer: sealer
        )
        let connectionCode = "spill-v1:grant_secret:\(testWrappingSecret)"

        _ = try await coordinator.exchangeGrantCode(connectionCode)
        _ = try await coordinator.syncNow(isEnabled: true, now: now)
        try coordinator.clearConnection()
        try usageStore.clearEvents()
        let deletionCursor = usageStore.loadPrivateUsageEventChanges(afterChangeID: 0).maxChangeID
        usageStore.prunePrivateUsageEventChanges(throughChangeID: deletionCursor)

        _ = try await coordinator.exchangeGrantCode(connectionCode)

        let reconnectState = stateStore.load()
        XCTAssertEqual(reconnectState.pendingDirtyDayIDs, ["2026-06-07"])
        XCTAssertTrue(reconnectState.acknowledgedCiphertextHashesByBucketKey.isEmpty)
        XCTAssertTrue(reconnectState.acknowledgedSharedSummaryHashesByBucketKey.isEmpty)
    }

    func testStatusCheckClearsRevokedDeviceCredential() async throws {
        let now = try XCTUnwrap(ISO8601DateFormatter.parseTokenUsageDate(from: "2026-06-08T10:00:00.000Z"))
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: now
            )
        )
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let relayClient = FakePrivateUsageRelayClient()
        relayClient.connectionCheckError = PrivateUsageUploadError.relay(
            status: 403,
            reason: "device_forbidden"
        )
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: makeUsageStore(),
            credentialStore: credentialStore,
            stateStore: PrivateUsageUploadStateStore(defaults: makeDefaults()),
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(sealer: sealer),
            sealer: sealer
        )

        let status = await coordinator.statusAsync(isEnabled: true, now: now)

        XCTAssertFalse(status.isConnected)
        XCTAssertNil(try credentialStore.loadCredential())
        XCTAssertNil(try credentialStore.loadKeyWrappingSecret())
    }

    func testStatusCheckClearsGrantForbiddenCredential() async throws {
        let now = try XCTUnwrap(ISO8601DateFormatter.parseTokenUsageDate(from: "2026-06-08T10:00:00.000Z"))
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: now
            )
        )
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let relayClient = FakePrivateUsageRelayClient()
        relayClient.connectionCheckError = PrivateUsageUploadError.relay(
            status: 200,
            reason: "grant_forbidden"
        )
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: makeUsageStore(),
            credentialStore: credentialStore,
            stateStore: PrivateUsageUploadStateStore(defaults: makeDefaults()),
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(sealer: sealer),
            sealer: sealer
        )

        let status = await coordinator.statusAsync(isEnabled: true, now: now)

        XCTAssertFalse(status.isConnected)
        XCTAssertNil(try credentialStore.loadCredential())
        XCTAssertNil(try credentialStore.loadKeyWrappingSecret())
    }

    func testSyncNowChecksRevokedDeviceEvenWhenNoBucketsAreQueued() async throws {
        let now = try XCTUnwrap(ISO8601DateFormatter.parseTokenUsageDate(from: "2026-06-08T10:00:00.000Z"))
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveCredential(
            PrivateUsageDeviceCredential(
                deviceID: "device_server",
                credential: "spill_device_v1_secret",
                tokenType: "spill_device_v1",
                createdAt: now
            )
        )
        try credentialStore.saveKeyWrappingSecret(
            PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let relayClient = FakePrivateUsageRelayClient()
        relayClient.connectionCheckError = PrivateUsageUploadError.relay(
            status: 403,
            reason: "device_forbidden"
        )
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: makeUsageStore(),
            credentialStore: credentialStore,
            stateStore: PrivateUsageUploadStateStore(defaults: makeDefaults()),
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(sealer: sealer),
            sealer: sealer
        )

        do {
            _ = try await coordinator.syncNow(isEnabled: true, now: now)
            XCTFail("Expected revoked device check to fail")
        } catch {
            XCTAssertEqual(error as? PrivateUsageUploadError, .relay(status: 403, reason: "device_forbidden"))
        }

        XCTAssertEqual(relayClient.checkedConnectionDeviceIDs, ["device_server"])
        XCTAssertTrue(relayClient.uploadedBucketCounts.isEmpty)
        XCTAssertNil(try credentialStore.loadCredential())
        XCTAssertNil(try credentialStore.loadKeyWrappingSecret())
    }

    func testWebConnectionURLRequiresConfiguredSafeURL() {
        XCTAssertNil(PrivateUsageWebConnection.connectDeviceURL(processEnvironment: [:], bundleInfo: nil))
        XCTAssertEqual(
            PrivateUsageWebConnection.connectDeviceURL(
                processEnvironment: [
                    PrivateUsageWebConnection.webURLOverrideEnvironmentKey: "http://localhost/#/connect-device"
                ]
            )?.absoluteString,
            Optional("http://127.0.0.1/connect-device?source=macos&callback_url=spill://private-usage/connect")
        )
        XCTAssertEqual(
            PrivateUsageWebConnection.connectDeviceURL(
                processEnvironment: [:],
                bundleInfo: [
                    PrivateUsageWebConnection.webURLInfoDictionaryKey: "https://web.example.test/#/connect-device"
                ]
            )?.absoluteString,
            Optional("https://web.example.test/connect-device?source=macos&callback_url=spill://private-usage/connect")
        )
        XCTAssertNil(
            PrivateUsageWebConnection.connectDeviceURL(
                processEnvironment: [
                    PrivateUsageWebConnection.webURLOverrideEnvironmentKey: "file:///tmp/unsafe"
                ]
            )
        )
        XCTAssertNil(
            PrivateUsageWebConnection.connectDeviceURL(
                processEnvironment: [
                    PrivateUsageWebConnection.webURLOverrideEnvironmentKey: "http://example.com/#/connect-device"
                ]
            )
        )
        XCTAssertNil(
            PrivateUsageWebConnection.connectDeviceURL(
                processEnvironment: [
                    PrivateUsageWebConnection.webURLOverrideEnvironmentKey: "ftp://localhost/#/connect-device"
                ]
            )
        )
    }

    func testWebConnectionURLUsesAppCallbackOverConfiguredCallback() {
        XCTAssertEqual(
            PrivateUsageWebConnection.connectDeviceURL(
                processEnvironment: [
                    PrivateUsageWebConnection.webURLOverrideEnvironmentKey: "https://web.example.test/#/connect-device?source=browser&callback_url=https%3A%2F%2Fexample.test%2Fdone"
                ]
            )?.absoluteString,
            Optional("https://web.example.test/connect-device?source=macos&callback_url=spill://private-usage/connect")
        )
    }

    func testWebDashboardURLUsesConfiguredSafeWebOrigin() {
        XCTAssertNil(PrivateUsageWebConnection.dashboardURL(processEnvironment: [:], bundleInfo: nil))
        XCTAssertEqual(
            PrivateUsageWebConnection.dashboardURL(
                processEnvironment: [
                    PrivateUsageWebConnection.webURLOverrideEnvironmentKey: "https://web.example.test/#/connect-device"
                ]
            )?.absoluteString,
            Optional("https://web.example.test/spill/dashboard")
        )
        XCTAssertEqual(
            PrivateUsageWebConnection.dashboardURL(
                processEnvironment: [
                    PrivateUsageWebConnection.webURLOverrideEnvironmentKey: "http://localhost:5173/"
                ]
            )?.absoluteString,
            Optional("http://127.0.0.1:5173/spill/dashboard")
        )
        XCTAssertNil(
            PrivateUsageWebConnection.dashboardURL(
                processEnvironment: [
                    PrivateUsageWebConnection.webURLOverrideEnvironmentKey: "http://example.com/#/dashboard"
                ]
            )
        )
    }

    func testPrivateUsageEnvironmentUsesRuntimeEnvBeforeBundleInfo() {
        XCTAssertEqual(
            PrivateUsageUploadEnvironment.resolvedFromConfiguration(
                processEnvironment: [
                    PrivateUsageUploadEnvironment.environmentOverrideEnvironmentKey: "development"
                ],
                bundleInfo: [
                    PrivateUsageUploadEnvironment.environmentInfoDictionaryKey: "production"
                ]
            ),
            .development
        )
        XCTAssertEqual(
            PrivateUsageUploadEnvironment.resolvedFromConfiguration(
                processEnvironment: [:],
                bundleInfo: [
                    PrivateUsageUploadEnvironment.environmentInfoDictionaryKey: "production"
                ]
            ),
            .production
        )
        XCTAssertNil(
            PrivateUsageUploadEnvironment.resolvedFromConfiguration(
                processEnvironment: [:],
                bundleInfo: [
                    PrivateUsageUploadEnvironment.environmentInfoDictionaryKey: "preview"
                ]
            )
        )
    }

    func testPrivateUsageURLsUseConfiguredWebOriginOnly() {
        let bundleInfo: [String: Any] = [
            PrivateUsageWebConnection.webURLInfoDictionaryKey: "https://preview.example.com/#/connect-device"
        ]

        XCTAssertEqual(
            PrivateUsageWebConnection.connectDeviceURL(
                processEnvironment: [:],
                bundleInfo: bundleInfo
            )?.absoluteString,
            Optional("https://preview.example.com/connect-device?source=macos&callback_url=spill://private-usage/connect")
        )
        XCTAssertEqual(
            PrivateUsageRelayEndpoint.relayURL(
                environment: .production,
                processEnvironment: [:],
                bundleInfo: bundleInfo
            )?.absoluteString,
            Optional("https://preview.example.com/api/private-usage-relay")
        )
        XCTAssertEqual(
            PrivateUsageWebConnection.connectDeviceURL(
                processEnvironment: [
                    PrivateUsageWebConnection.webURLOverrideEnvironmentKey: "http://localhost/#/connect-device"
                ],
                bundleInfo: bundleInfo
            )?.absoluteString,
            Optional("http://127.0.0.1/connect-device?source=macos&callback_url=spill://private-usage/connect")
        )
        XCTAssertEqual(
            PrivateUsageRelayEndpoint.relayURL(
                environment: .production,
                processEnvironment: [
                    PrivateUsageWebConnection.webURLOverrideEnvironmentKey: "http://localhost/#/connect-device"
                ],
                bundleInfo: bundleInfo
            )?.absoluteString,
            Optional("http://127.0.0.1/api/private-usage-relay")
        )
    }

    func testPrivateUsageRelayURLDerivesFromConfiguredWebOrigin() {
        XCTAssertEqual(
            PrivateUsageRelayEndpoint.relayURL(
                environment: .production,
                processEnvironment: [:],
                bundleInfo: [
                    PrivateUsageWebConnection.webURLInfoDictionaryKey: "https://spill.example.test/#/connect-device"
                ]
            )?.absoluteString,
            Optional("https://spill.example.test/api/private-usage-relay")
        )
        XCTAssertEqual(
            PrivateUsageRelayEndpoint.relayURL(
                environment: .development,
                processEnvironment: [
                    PrivateUsageWebConnection.webURLOverrideEnvironmentKey: "http://localhost:5173/"
                ],
                bundleInfo: nil
            )?.absoluteString,
            Optional("http://127.0.0.1:5173/api/private-usage-relay")
        )
    }

    func testPrivateUsageDeviceNameUsesComputerNameWhenSafe() {
        XCTAssertEqual(
            PrivateUsageDeviceName.current(
                copyComputerName: { "Work MacBook" },
                fallbackHostName: "fallback"
            ),
            "Work MacBook"
        )
        XCTAssertEqual(
            PrivateUsageDeviceName.current(
                copyComputerName: { "  " },
                fallbackHostName: "Fallback Mac"
            ),
            "Fallback Mac"
        )
        XCTAssertNil(
            PrivateUsageDeviceName.current(
                copyComputerName: { "Bad\nName" },
                fallbackHostName: nil
            )
        )
    }

    func testPrivateUsageRelayURLRejectsSupabaseDerivedOrigin() {
        XCTAssertNil(
            PrivateUsageRelayEndpoint.relayURL(
                environment: .production,
                processEnvironment: [
                    PrivateUsageWebConnection.webURLOverrideEnvironmentKey: "https://otggbleddlmzamgpqxjm.supabase.co"
                ]
            )
        )
    }

    func testAESGCMSealerRotatesKeyVersionsAndRetainsKeyRing() throws {
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        let clock = MutableClock(
            date: Date(timeIntervalSince1970: 1_000)
        )
        let sealer = PrivateUsageAESGCMBucketSealer(
            credentialStore: credentialStore,
            rotationInterval: 10,
            now: { clock.date }
        )

        let first = try sealer.seal(Data("first".utf8), bucketKey: "2026-06-07:daily")
        clock.date = Date(timeIntervalSince1970: 1_005)
        let second = try sealer.seal(Data("second".utf8), bucketKey: "2026-06-08:daily")
        clock.date = Date(timeIntervalSince1970: 1_011)
        let third = try sealer.seal(Data("third".utf8), bucketKey: "2026-06-09:daily")

        XCTAssertEqual(first.keyVersion, 1)
        XCTAssertEqual(second.keyVersion, 1)
        XCTAssertEqual(third.keyVersion, 2)

        let keyRing = try XCTUnwrap(credentialStore.storedKeyRing())
        XCTAssertEqual(keyRing["current_version"] as? Int, 2)
        XCTAssertEqual((keyRing["keys"] as? [[String: Any]])?.count, 2)
    }

    func testAESGCMSealerProducesStableCiphertextForStableContent() throws {
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveSealingKeyData(Data(repeating: 7, count: 32))
        let sealer = PrivateUsageAESGCMBucketSealer(
            credentialStore: credentialStore,
            rotationInterval: 60,
            now: { Date(timeIntervalSince1970: 1_000) }
        )
        let plaintext = Data("stable aggregate".utf8)

        let first = try sealer.seal(plaintext, bucketKey: "2026-07-12:daily")
        let second = try sealer.seal(plaintext, bucketKey: "2026-07-12:daily")

        XCTAssertEqual(first, second)
    }

    func testAESGCMSealerMigratesLegacySingleKeyToVersionOneKeyRing() throws {
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveSealingKeyData(Data(repeating: 7, count: 32))
        let sealer = PrivateUsageAESGCMBucketSealer(
            credentialStore: credentialStore,
            rotationInterval: 60,
            now: { Date(timeIntervalSince1970: 1_000) }
        )

        let sealed = try sealer.seal(Data("legacy".utf8), bucketKey: "2026-06-07:daily")

        XCTAssertEqual(sealed.keyVersion, 1)
        let keyRing = try XCTUnwrap(credentialStore.storedKeyRing())
        XCTAssertEqual(keyRing["current_version"] as? Int, 1)
        XCTAssertEqual((keyRing["keys"] as? [[String: Any]])?.count, 1)
    }

    func testAESGCMSealerWrapsSealingKeysForBrowserOnlySecret() throws {
        let credentialStore = InMemoryPrivateUsageCredentialStore()
        try credentialStore.saveSealingKeyData(Data(repeating: 9, count: 32))
        let wrappingSecret = try PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        let sealer = PrivateUsageAESGCMBucketSealer(
            credentialStore: credentialStore,
            rotationInterval: 60,
            now: { Date(timeIntervalSince1970: 1_000) }
        )

        _ = try sealer.seal(Data("daily aggregate".utf8), bucketKey: "2026-06-07:daily")
        let envelopes = try sealer.keyEnvelopes(for: wrappingSecret)

        XCTAssertEqual(envelopes.count, 1)
        XCTAssertEqual(envelopes[0].keyVersion, 1)
        XCTAssertEqual(envelopes[0].wrappingKeyID, wrappingSecret.keyID)
        XCTAssertEqual(envelopes[0].algorithm, PrivateUsageKeyEnvelope.algorithm)
        XCTAssertFalse(envelopes[0].wrappedKey.contains(testWrappingSecret))

        let unwrappedKey = try PrivateUsageAESGCMBucketSealer.unwrapKeyEnvelope(
            envelopes[0],
            using: wrappingSecret
        )
        XCTAssertEqual(unwrappedKey, Data(repeating: 9, count: 32))
    }

    func testUploadRetentionUsesLocalCalendarDaysAcrossDSTAndMidnight() async throws {
        for identifier in ["America/New_York", "Asia/Seoul"] {
            let timeZone = try XCTUnwrap(TimeZone(identifier: identifier))
            let calendar = fixedCalendar(timeZone: timeZone)
            let now = try XCTUnwrap(calendar.date(from: DateComponents(
                year: 2026, month: 3, day: 10, hour: 0, minute: 5
            )))
            let cutoff = try XCTUnwrap(calendar.date(from: DateComponents(
                year: 2026, month: 3, day: 4
            )))
            let fixture = try makeRetentionFixture(
                calendar: calendar, now: now,
                dates: [cutoff.addingTimeInterval(-1), cutoff, now.addingTimeInterval(-60)]
            )

            let result = try await fixture.coordinator.syncNow(isEnabled: true, now: now)

            XCTAssertEqual(result.accepted, 2, identifier)
            XCTAssertEqual(fixture.relay.uploadedBucketKeys, [["2026-03-04:daily", "2026-03-10:daily"]], identifier)
            XCTAssertEqual(fixture.relay.uploadedSharedSummaryKeys, fixture.relay.uploadedBucketKeys, identifier)
            XCTAssertEqual(fixture.usageStore.loadEvents().count, 3, identifier)
            XCTAssertEqual(fixture.stateStore.load().pendingDirtyDayIDs, [], identifier)
        }
    }

    func testAutomaticUploadRetentionLeavesOnlyTodayPending() async throws {
        let calendar = fixedCalendar(timeZone: try XCTUnwrap(TimeZone(identifier: "UTC")))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 12)))
        let dates = try (0...9).map { offset in
            try XCTUnwrap(calendar.date(byAdding: .day, value: -offset, to: now.addingTimeInterval(-60)))
        }
        let fixture = try makeRetentionFixture(calendar: calendar, now: now, dates: dates)

        let result = await fixture.coordinator.runAutomaticUploadIfNeeded(isEnabled: true, now: now)

        XCTAssertEqual(result?.accepted, 6)
        XCTAssertEqual(fixture.relay.uploadedBucketKeys, [(4...9).map { "2026-06-0\($0):daily" }])
        XCTAssertEqual(fixture.stateStore.load().pendingDirtyDayIDs, ["2026-06-10"])
        XCTAssertEqual(fixture.usageStore.loadEvents().count, 10)

        let manualResult = try await fixture.coordinator.syncNow(isEnabled: true, now: now)
        XCTAssertEqual(manualResult.accepted, 1)
        XCTAssertEqual(fixture.relay.uploadedBucketKeys.last, ["2026-06-10:daily"])
        XCTAssertEqual(fixture.stateStore.load().pendingDirtyDayIDs, [])
    }

    func testUploadRetentionClampsPermissiveAndHonorsStricterCallerBounds() throws {
        let calendar = fixedCalendar(timeZone: try XCTUnwrap(TimeZone(identifier: "UTC")))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 12)))
        let dates = try [3, 4, 7, 9].map { day in
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: 12)))
        }
        let fixture = try makeRetentionFixture(calendar: calendar, now: now, dates: dates)
        let permissive = try fixture.coordinator.makeUploadPlan(
            state: .empty, now: now, limit: 31,
            earliestBucketStart: now.addingTimeInterval(-40 * 86_400), includeCurrentDay: true
        )
        XCTAssertEqual(permissive.processedDayIDs, ["2026-06-04", "2026-06-07", "2026-06-09"])

        let stricter = try fixture.coordinator.makeUploadPlan(
            state: .empty, now: now, limit: 31,
            earliestBucketStart: try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 8))),
            includeCurrentDay: true
        )
        XCTAssertEqual(stricter.processedDayIDs, ["2026-06-09"])
        XCTAssertEqual(stricter.remainingPendingDayIDs, ["2026-06-04", "2026-06-07"])
    }

    func testExpiredUploadRetentionAdvancesCursorWithoutUploadOrLocalDeletion() async throws {
        let calendar = fixedCalendar(timeZone: try XCTUnwrap(TimeZone(identifier: "UTC")))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 12)))
        var state = PrivateUsageUploadPersistence.empty
        state.pendingDirtyDayIDs = ["2026-05-01", "2026-06-03"]
        let fixture = try makeRetentionFixture(
            calendar: calendar, now: now, dates: [now.addingTimeInterval(-20 * 86_400)], state: state
        )
        let expectedCursor = fixture.usageStore.loadPrivateUsageEventChanges(afterChangeID: 0).maxChangeID
        XCTAssertGreaterThan(expectedCursor, 0)

        let result = try await fixture.coordinator.syncNow(isEnabled: true, now: now)

        XCTAssertEqual(result.accepted, 0)
        XCTAssertEqual(result.processedDayCount, 0)
        XCTAssertTrue(fixture.relay.uploadedBucketCounts.isEmpty)
        XCTAssertEqual(fixture.stateStore.load().lastProcessedEventChangeID, expectedCursor)
        XCTAssertEqual(fixture.stateStore.load().pendingDirtyDayIDs, [])
        XCTAssertTrue(fixture.usageStore.loadPrivateUsageEventChanges(afterChangeID: 0).changes.isEmpty)
        XCTAssertEqual(fixture.usageStore.loadEvents().count, 1)
    }

    func testUploadRetentionFailurePreservesStateAndReevaluatesExpiryOnRetry() async throws {
        let calendar = fixedCalendar(timeZone: try XCTUnwrap(TimeZone(identifier: "UTC")))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 12)))
        let dates = try [3, 4, 9].map { day in
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: 12)))
        }
        var state = PrivateUsageUploadPersistence.empty
        state.pendingDirtyDayIDs = ["2026-06-03", "2026-06-04"]
        state.lastProcessedEventChangeID = 0
        let fixture = try makeRetentionFixture(calendar: calendar, now: now, dates: dates, state: state)
        fixture.relay.uploadError = PrivateUsageUploadError.relay(status: 503, reason: nil)

        do {
            _ = try await fixture.coordinator.syncNow(isEnabled: true, now: now)
            XCTFail("Expected the simulated transport failure")
        } catch {
            XCTAssertNotNil(error as? PrivateUsageUploadError)
        }
        XCTAssertEqual(fixture.stateStore.load().pendingDirtyDayIDs, state.pendingDirtyDayIDs)
        XCTAssertEqual(fixture.stateStore.load().lastProcessedEventChangeID, 0)
        XCTAssertTrue(fixture.stateStore.load().acknowledgedCiphertextHashesByBucketKey.isEmpty)
        XCTAssertFalse(fixture.usageStore.loadPrivateUsageEventChanges(afterChangeID: 0).changes.isEmpty)

        fixture.relay.uploadError = nil
        let nextDay = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: now))
        let result = try await fixture.coordinator.syncNow(isEnabled: true, now: nextDay)
        XCTAssertEqual(result.accepted, 1)
        XCTAssertEqual(fixture.relay.uploadedBucketKeys, [["2026-06-09:daily"]])
        XCTAssertEqual(fixture.stateStore.load().pendingDirtyDayIDs, [])
        XCTAssertEqual(fixture.usageStore.loadEvents().count, 3)
    }

    func testQuotaOnlyUploadRetentionSkipsExpiredReadingsWithoutDeletingHistory() async throws {
        let calendar = fixedCalendar(timeZone: try XCTUnwrap(TimeZone(identifier: "UTC")))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 12)))
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpillQuotaRetentionTests-\(UUID().uuidString)", isDirectory: true)
        let limitStore = TokenUsageLimitSnapshotStore(
            fileURL: directory.appendingPathComponent("limits.json"), timeZone: calendar.timeZone, now: { now }
        )
        for day in [3, 4] {
            let capturedAt = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: 12)))
            limitStore.mergeSnapshots(for: .codex, with: [TokenUsageLimitSnapshot(
                aiTool: .codex, limitKey: "codex:primary", label: "Weekly", usedPercent: Double(day * 10),
                remainingCredits: nil, windowMinutes: 10_080, resetsAt: now.addingTimeInterval(86_400),
                capturedAt: capturedAt, source: .serverExact
            )])
        }
        let fixture = try makeRetentionFixture(
            calendar: calendar, now: now, dates: [], dailyLimitUsageStore: limitStore
        )

        let result = try await fixture.coordinator.syncNow(isEnabled: true, now: now)

        XCTAssertEqual(result.accepted, 1)
        XCTAssertEqual(fixture.relay.uploadedBucketKeys, [["2026-06-04:daily"]])
        XCTAssertEqual(fixture.relay.uploadedSharedSummaryKeys, fixture.relay.uploadedBucketKeys)
        XCTAssertEqual(Set(fixture.stateStore.load().acknowledgedLimitUsageHashesByDay?.keys.map { $0 } ?? []), ["2026-06-04"])
        XCTAssertEqual(Set(limitStore.allDailyUsage().map(\.bucketKey)), ["2026-06-03", "2026-06-04"])
        XCTAssertEqual(fixture.stateStore.load().pendingDirtyDayIDs, [])
    }

    func testReconnectUploadRetentionDoesNotResendExpiredHistory() async throws {
        let calendar = fixedCalendar(timeZone: try XCTUnwrap(TimeZone(identifier: "UTC")))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 12)))
        let dates = try [3, 4, 9].map { day in
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: 12)))
        }
        let fixture = try makeRetentionFixture(calendar: calendar, now: now, dates: dates)
        let connectionCode = "spill-v1:grant_secret:\(testWrappingSecret)"
        _ = try await fixture.coordinator.exchangeGrantCode(connectionCode)
        _ = try await fixture.coordinator.syncNow(isEnabled: true, now: now)
        try fixture.coordinator.clearConnection()

        _ = try await fixture.coordinator.exchangeGrantCode(connectionCode)
        let result = try await fixture.coordinator.syncNow(isEnabled: true, now: now)

        XCTAssertEqual(result.accepted, 2)
        XCTAssertEqual(fixture.relay.uploadedBucketKeys, [
            ["2026-06-04:daily", "2026-06-09:daily"],
            ["2026-06-04:daily", "2026-06-09:daily"]
        ])
        XCTAssertEqual(fixture.stateStore.load().pendingDirtyDayIDs, [])
        XCTAssertEqual(fixture.usageStore.loadEvents().count, 3)
    }

    private func makeRetentionFixture(
        calendar: Calendar,
        now: Date,
        dates: [Date],
        state: PrivateUsageUploadPersistence = .empty,
        dailyLimitUsageStore: TokenUsageLimitSnapshotStore? = nil
    ) throws -> (
        coordinator: PrivateUsageUploadCoordinator,
        usageStore: TokenUsageStore,
        stateStore: PrivateUsageUploadStateStore,
        relay: FakePrivateUsageRelayClient
    ) {
        let usageStore = makeUsageStore()
        try usageStore.replaceEvents(dates.enumerated().map { index, date in
            makeEvent(
                spanID: "span_retention_\(index)", runID: "run_retention_\(index)", aiTool: .codex,
                taskType: "testing", stage: "verify", model: "gpt-5", input: 3, output: 4, createdAt: date
            )
        })
        let credentials = InMemoryPrivateUsageCredentialStore()
        try credentials.saveConnection(
            credential: PrivateUsageDeviceCredential(
                deviceID: "device_retention", credential: "spill_device_v1_secret", tokenType: "spill_device_v1",
                createdAt: now.addingTimeInterval(-40 * 86_400)
            ),
            keyWrappingSecret: PrivateUsageKeyWrappingSecret(rawValue: testWrappingSecret)
        )
        let stateStore = PrivateUsageUploadStateStore(defaults: makeDefaults())
        var state = state
        state.hasSavedConnection = true
        stateStore.save(state)
        let relay = FakePrivateUsageRelayClient()
        let sealer = RecordingPrivateUsageSealer()
        let coordinator = PrivateUsageUploadCoordinator(
            usageStore: usageStore, credentialStore: credentials, stateStore: stateStore, relayClient: relay,
            bucketBuilder: PrivateUsageDailyBucketBuilder(
                calendar: calendar, timeZone: calendar.timeZone, dailyLimitUsageStore: dailyLimitUsageStore, sealer: sealer
            ),
            sealer: sealer
        )
        return (coordinator, usageStore, stateStore, relay)
    }

    private func fixedCalendar(timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private func makeUsageStore() -> TokenUsageStore {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpillPrivateUsageUploadTests-\(UUID().uuidString)", isDirectory: true)
        return TokenUsageStore(
            fileURL: directory.appendingPathComponent("events.json"),
            inboxURL: directory.appendingPathComponent("inbox", isDirectory: true)
        )
    }

    private func makeDefaults() -> UserDefaults {
        let suiteName = "PrivateUsageUploadTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    private func makeCoordinator(
        credentialStore: InMemoryPrivateUsageCredentialStore = InMemoryPrivateUsageCredentialStore(),
        relayClient: FakePrivateUsageRelayClient = FakePrivateUsageRelayClient(),
        environment: PrivateUsageUploadEnvironment = .development
    ) -> PrivateUsageUploadCoordinator {
        let sealer = RecordingPrivateUsageSealer()
        return PrivateUsageUploadCoordinator(
            usageStore: makeUsageStore(),
            credentialStore: credentialStore,
            stateStore: PrivateUsageUploadStateStore(
                defaults: makeDefaults(),
                environment: environment
            ),
            relayClient: relayClient,
            bucketBuilder: PrivateUsageDailyBucketBuilder(sealer: sealer),
            sealer: sealer
        )
    }

    @MainActor
    private func waitForPrivateUsageStore(
        _ store: PrivateUsageUploadStore,
        timeout: TimeInterval = 1,
        predicate: @escaping @MainActor (PrivateUsageUploadStore) -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if predicate(store) {
                return
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("Timed out waiting for private usage store state.", file: file, line: line)
    }

    private func makeEvent(
        spanID: String,
        runID: String,
        aiTool: TokenUsageAITool,
        taskType: TokenUsageTaskType,
        stage: TokenUsageStage,
        model: String,
        input: Int,
        output: Int,
        tokenAccounting: TokenUsageAccounting? = nil,
        createdAt: Date
    ) -> TokenUsageEvent {
        TokenUsageEvent(
            schemaVersion: 1,
            deviceID: "device_local",
            projectID: "project_global",
            artifactID: "artifact_global",
            runID: runID,
            spanID: spanID,
            aiTool: aiTool,
            taskType: taskType,
            stage: stage,
            model: model,
            inputTokens: input,
            outputTokens: output,
            totalTokens: input + output,
            tokenBreakdown: TokenUsageBreakdown(
                system: 0,
                user: 0,
                history: 0,
                repoContext: 0,
                toolOutput: 0,
                generatedOutput: 0,
                unknown: input + output
            ),
            tokenAccounting: tokenAccounting,
            latencyMS: 0,
            createdAt: ISO8601DateFormatter.tokenUsage.string(from: createdAt)
        )
    }

    private func makeEvent(
        spanID: String,
        runID: String,
        aiTool: TokenUsageAITool,
        taskType: TokenUsageTaskType,
        stage: TokenUsageStage,
        model: String,
        input: Int,
        output: Int,
        tokenAccounting: TokenUsageAccounting? = nil,
        createdAtString: String
    ) -> TokenUsageEvent {
        TokenUsageEvent(
            schemaVersion: 1,
            deviceID: "device_local",
            projectID: "project_global",
            artifactID: "artifact_global",
            runID: runID,
            spanID: spanID,
            aiTool: aiTool,
            taskType: taskType,
            stage: stage,
            model: model,
            inputTokens: input,
            outputTokens: output,
            totalTokens: input + output,
            tokenBreakdown: TokenUsageBreakdown(
                system: 0,
                user: 0,
                history: 0,
                repoContext: 0,
                toolOutput: 0,
                generatedOutput: 0,
                unknown: input + output
            ),
            tokenAccounting: tokenAccounting,
            latencyMS: 0,
            createdAt: createdAtString
        )
    }
}

private final class RecordingPrivateUsageSealer: PrivateUsageBucketSealing, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var plaintexts = [Data]()

    func seal(_ plaintext: Data, bucketKey: String) throws -> PrivateUsageSealedPayload {
        lock.withLock {
            plaintexts.append(plaintext)
        }
        let digest = PrivateUsageDailyBucketBuilder.sha256Hex(plaintext)
        return PrivateUsageSealedPayload(
            ciphertext: "sealed-\(bucketKey)-\(digest)",
            keyVersion: 1
        )
    }

    func keyEnvelopes(for wrappingSecret: PrivateUsageKeyWrappingSecret) throws -> [PrivateUsageKeyEnvelope] {
        [
            PrivateUsageKeyEnvelope(
                keyVersion: 1,
                wrappingKeyID: wrappingSecret.keyID,
                algorithm: PrivateUsageKeyEnvelope.algorithm,
                wrappedKey: "wrapped"
            )
        ]
    }
}

private final class MutableClock: @unchecked Sendable {
    private let lock = NSLock()
    private var storedDate: Date

    init(date: Date) {
        storedDate = date
    }

    var date: Date {
        get {
            lock.withLock { storedDate }
        }
        set {
            lock.withLock {
                storedDate = newValue
            }
        }
    }
}

private final class PrivateUsageRequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recordedRequests = [URLRequest]()

    var requests: [URLRequest] {
        lock.withLock { recordedRequests }
    }

    func append(_ request: URLRequest) {
        lock.withLock {
            recordedRequests.append(request)
        }
    }
}

private final class InMemoryPrivateUsageCredentialStore: PrivateUsageCredentialStoring, @unchecked Sendable {
    private let lock = NSLock()
    private let credentialLoadDelay: TimeInterval
    /// Stands in for a concurrent revocation check clearing the connection between two reads.
    private let clearsCredentialAfterFirstLoad: Bool
    private var credential: PrivateUsageDeviceCredential?
    private var keyWrappingSecret: PrivateUsageKeyWrappingSecret?
    private var sealingKeyData: Data? = Data(repeating: 1, count: 32)
    private var credentialSaveCount = 0
    private var keyWrappingSecretSaveCount = 0
    private var connectionSaveCount = 0

    init(credentialLoadDelay: TimeInterval = 0, clearsCredentialAfterFirstLoad: Bool = false) {
        self.credentialLoadDelay = credentialLoadDelay
        self.clearsCredentialAfterFirstLoad = clearsCredentialAfterFirstLoad
    }

    func loadCredential() throws -> PrivateUsageDeviceCredential? {
        if credentialLoadDelay > 0 {
            Thread.sleep(forTimeInterval: credentialLoadDelay)
        }
        return lock.withLock {
            defer {
                if clearsCredentialAfterFirstLoad {
                    credential = nil
                }
            }
            return credential
        }
    }

    func saveCredential(_ credential: PrivateUsageDeviceCredential) throws {
        lock.withLock {
            credentialSaveCount += 1
            self.credential = credential
        }
    }

    func clearCredential() throws {
        lock.withLock {
            credential = nil
        }
    }

    func loadKeyWrappingSecret() throws -> PrivateUsageKeyWrappingSecret? {
        lock.withLock { keyWrappingSecret }
    }

    func saveKeyWrappingSecret(_ secret: PrivateUsageKeyWrappingSecret) throws {
        lock.withLock {
            keyWrappingSecretSaveCount += 1
            keyWrappingSecret = secret
        }
    }

    func clearKeyWrappingSecret() throws {
        lock.withLock {
            keyWrappingSecret = nil
        }
    }

    func loadSealingKeyData() throws -> Data? {
        lock.withLock { sealingKeyData }
    }

    func saveSealingKeyData(_ data: Data) throws {
        lock.withLock {
            sealingKeyData = data
        }
    }

    func saveConnection(credential: PrivateUsageDeviceCredential, keyWrappingSecret: PrivateUsageKeyWrappingSecret) throws {
        lock.withLock {
            connectionSaveCount += 1
            self.credential = credential
            self.keyWrappingSecret = keyWrappingSecret
        }
    }

    func saveCredentialCallCount() -> Int {
        lock.withLock { credentialSaveCount }
    }

    func saveKeyWrappingSecretCallCount() -> Int {
        lock.withLock { keyWrappingSecretSaveCount }
    }

    func saveConnectionCallCount() -> Int {
        lock.withLock { connectionSaveCount }
    }

    func storedKeyRing() throws -> [String: Any]? {
        guard let data = lock.withLock({ sealingKeyData }) else {
            return nil
        }

        return try JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}

private final class FakePrivateUsageRelayClient: PrivateUsageRelayClienting, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var uploadedBucketCounts = [Int]()
    private(set) var uploadedBucketKeys = [[String]]()
    private(set) var uploadedSharedSummaryCounts = [Int]()
    private(set) var uploadedSharedSummaryKeys = [[String]]()
    private(set) var uploadedKeyEnvelopeCounts = [Int]()
    private(set) var exchangedGrantCodes = [String]()
    private(set) var exchangedDeviceNames = [String?]()
    private(set) var exchangedKeyFingerprints = [String?]()
    private(set) var checkedConnectionDeviceIDs = [String]()
    var uploadError: Error?
    var connectionCheckError: Error?
    var acceptedOverride: Int?

    func exchangeDeviceGrant(
        grantCode: String,
        installID: String,
        deviceName: String?,
        deviceKeyFingerprint: String?
    ) async throws -> PrivateUsageDeviceCredential {
        lock.withLock {
            exchangedGrantCodes.append(grantCode)
            exchangedDeviceNames.append(deviceName)
            exchangedKeyFingerprints.append(deviceKeyFingerprint)
        }
        return PrivateUsageDeviceCredential(
            deviceID: "device_server",
            credential: "spill_device_v1_secret",
            tokenType: "spill_device_v1",
            createdAt: Date()
        )
    }

    func uploadBuckets(
        credential: PrivateUsageDeviceCredential,
        buckets: [PrivateUsageEncryptedBucket],
        sharedSummaries: [PrivateUsageSharedSummary],
        keyEnvelopes: [PrivateUsageKeyEnvelope]
    ) async throws -> PrivateUsageUploadResponse {
        if let uploadError {
            throw uploadError
        }
        lock.withLock {
            uploadedBucketCounts.append(buckets.count)
            uploadedBucketKeys.append(buckets.map(\.bucketKey))
            uploadedSharedSummaryCounts.append(sharedSummaries.count)
            uploadedSharedSummaryKeys.append(sharedSummaries.map(\.bucketKey))
            uploadedKeyEnvelopeCounts.append(keyEnvelopes.count)
        }
        return PrivateUsageUploadResponse(
            accepted: acceptedOverride ?? buckets.count,
            acceptedSharedSummaries: sharedSummaries.count,
            uploadedAt: "2026-06-08T00:00:00.000Z"
        )
    }

    func checkDeviceConnection(
        credential: PrivateUsageDeviceCredential
    ) async throws {
        lock.withLock {
            checkedConnectionDeviceIDs.append(credential.deviceID)
        }
        if let connectionCheckError {
            throw connectionCheckError
        }
    }
}
