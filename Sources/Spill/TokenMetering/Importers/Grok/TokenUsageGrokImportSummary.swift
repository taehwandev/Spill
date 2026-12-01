import Foundation

struct TokenUsageGrokImportSummary: Equatable {
    var scannedSessions = 0
    var changedSessions = 0
    var skippedSubagentSessions = 0
    var parsedTurnRecords = 0
    var unsupportedTurns = 0
    var importedEvents = 0
    var skippedUnchangedRecords = 0
    var skippedInheritedRecords = 0
    var failedToWriteEvents = false
}
