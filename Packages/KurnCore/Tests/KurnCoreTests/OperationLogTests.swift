import Foundation
import Testing
@testable import KurnCore

struct OperationLogTests {
    @Test func sanitizeKeepsOneShortLine() {
        let text = "a\nb\t c\u{0}  d" + String(repeating: "x", count: 500)
        let clean = OperationLogRecord.sanitize(text, limit: 300)
        #expect(!clean.contains("\n"))
        #expect(!clean.contains("\t"))
        #expect(clean.hasPrefix("a b c d"))
        #expect(clean.count == 300)
    }

    @Test func recordSanitizesEveryField() {
        let record = OperationLogRecord(category: "Wiki\nX", run: "r 1\n", message: "line1\nline2")
        #expect(record.category == "Wiki X")
        #expect(record.run == "r 1")
        #expect(record.message == "line1 line2")
    }

    @Test func recordRoundTripsThroughJSON() throws {
        let record = OperationLogRecord(at: Date(timeIntervalSince1970: 1_000), category: "Wiki", level: .error, run: "ab12", message: "failed code=x")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        #expect(try decoder.decode(OperationLogRecord.self, from: encoder.encode(record)) == record)
    }

    @Test func reliabilityEventBecomesALine() {
        let failed = ReliabilityEvent(operationID: OperationID("abcd1234"), operation: "wiki_generation", outcome: .failed, code: "timeout")
        let record = OperationLogRecord(event: failed)
        #expect(record.level == .error)
        #expect(record.run == "abcd1234")
        #expect(record.message.contains("wiki_generation: failed"))
        let started = OperationLogRecord(event: ReliabilityEvent(operationID: OperationID("x"), operation: "o", outcome: .started))
        #expect(started.level == .notice)
    }

    @Test func referenceIsStableSaltedAndShort() {
        let id = UUID()
        let first = LogReference.make(id, salt: "s1")
        #expect(first == LogReference.make(id, salt: "s1"))
        #expect(first != LogReference.make(id, salt: "s2"))
        #expect(first != LogReference.make(UUID(), salt: "s1"))
        #expect(first.count == 8)
        #expect(first.allSatisfy { $0.isHexDigit })
        #expect(!first.contains(id.uuidString.prefix(8)))
    }

    @Test func saltsAreFreshAndChangeTheReference() {
        let first = LogReference.makeSalt()
        let second = LogReference.makeSalt()
        #expect(first != second)
        #expect(!first.isEmpty)
        let id = UUID()
        #expect(LogReference.make(id, salt: first) != LogReference.make(id, salt: second))
    }

    @Test func retentionKeepsNewestAndCurrent() {
        let files = (1...10).map { OperationLogFileInfo(name: "launch-\($0 < 10 ? "0" : "")\($0)", bytes: 100) }
        let doomed = OperationLogRetention.filesToDelete(files, keeping: "launch-10")
        #expect(doomed == ["launch-01", "launch-02", "launch-03"])
    }

    @Test func retentionHonoursBytesButNeverDeletesCurrent() {
        let big = OperationLogRetention.maxTotalBytes
        let files = [
            OperationLogFileInfo(name: "launch-1", bytes: big),
            OperationLogFileInfo(name: "launch-2", bytes: big)
        ]
        #expect(OperationLogRetention.filesToDelete(files, keeping: "launch-2") == ["launch-1"])
        #expect(OperationLogRetention.filesToDelete(files, keeping: "launch-1") == ["launch-2"])
        #expect(OperationLogRetention.filesToDelete([files[1]], keeping: "launch-2").isEmpty)
    }

    @Test func unexpectedEndReadsTheLastLifecycleMarker() {
        let launch = OperationLogRecord.lifecycle("launch")
        let note = OperationLogRecord(category: "Wiki", message: "m")
        #expect(OperationLogLaunch(name: "a", records: [launch, note]).endedUnexpectedly)
        #expect(!OperationLogLaunch(name: "a", records: [launch, .lifecycle("background")]).endedUnexpectedly)
        #expect(OperationLogLaunch(name: "a", records: [launch, .lifecycle("background"), .lifecycle("foreground")]).endedUnexpectedly)
        #expect(!OperationLogLaunch(name: "a", records: []).endedUnexpectedly)
        #expect(OperationLogLaunch(name: "a", records: [note]).endedUnexpectedly)
    }

    @Test func exportOrdersLaunchesAndFlagsACrash() {
        let crashed = OperationLogLaunch(name: "launch-1", records: [.lifecycle("launch"), OperationLogRecord(category: "Wiki", level: .error, run: "r1", message: "failed")])
        let current = OperationLogLaunch(name: "launch-2", records: [.lifecycle("launch")])
        let text = OperationLogExport.render(launches: [current, crashed], currentName: "launch-2")
        let first = text.range(of: "## launch-1")
        let second = text.range(of: "## launch-2")
        #expect(first != nil && second != nil && first!.lowerBound < second!.lowerBound)
        #expect(text.contains("## launch-1 (ended while in the foreground)"))
        #expect(text.contains("## launch-2 (this launch)"))
        #expect(text.contains("[Wiki] [error] run=r1 failed"))
        #expect(OperationLogExport.render(launches: [], currentName: nil) == "No operation log recorded.\n")
    }

    /// The whole export, byte for byte: a report is read by people and tools, so
    /// its layout is a contract. One crashed launch, one clean one, a scope's
    /// run and subject, an error, and hostile text collapsed to one line.
    @Test func goldenExportKeepsItsExactLayout() {
        let at = Date(timeIntervalSince1970: 1_700_000_000)
        let event = ReliabilityEvent(
            operationID: OperationID("abcd1234"), operation: "wiki_generation", outcome: .failed,
            code: "provider_unavailable", recordedAt: at, subject: "ab12cd34"
        )
        let crashed = OperationLogLaunch(name: "launch-1", records: [
            .lifecycle("launch", at: at),
            .lifecycle("foreground", at: at),
            OperationLogRecord(event: event),
            OperationLogRecord(at: at, category: "Wiki\nInjected", message: "line one\nline two   spaced")
        ])
        let clean = OperationLogLaunch(name: "launch-2", records: [
            .lifecycle("launch", at: at),
            .lifecycle("background", at: at)
        ])
        let expected = """
        ## launch-1 (ended while in the foreground)
        [2023-11-14T22:13:20Z] [Lifecycle] [notice] launch
        [2023-11-14T22:13:20Z] [Lifecycle] [notice] foreground
        [2023-11-14T22:13:20Z] [Reliability] [error] run=abcd1234 wiki_generation: failed run=abcd1234 subject=ab12cd34 code=provider_unavailable
        [2023-11-14T22:13:20Z] [Wiki Injected] [notice] line one line two spaced

        ## launch-2 (this launch)
        [2023-11-14T22:13:20Z] [Lifecycle] [notice] launch
        [2023-11-14T22:13:20Z] [Lifecycle] [notice] background


        """
        #expect(OperationLogExport.render(launches: [clean, crashed], currentName: "launch-2") == expected)
    }
}
