import Testing
@testable import KurnCore

/// OF3: whatever produces an outcome, a result that asks something of the
/// person carries a reason, a finished result is never `running`, and nothing is
/// "skipped" or "failed" without a code.
struct OperationOutcomeContractTests {
    private func check(_ outcome: OperationOutcome?, _ label: String) {
        guard let outcome else { return }
        #expect(!outcome.isRunning || label.contains("running"), "\(label) finished as running")
        let presentation = OperationOutcomePresentation(outcome)
        switch outcome.state {
        case .skipped(let code), .failed(let code):
            #expect(!code.isEmpty, "\(label) has an empty code")
            #expect(presentation.detailCode == code)
        case .partial(let tally):
            #expect(tally.done + tally.skipped + tally.failed > 0, "\(label) is an empty partial")
            #expect(presentation.staysOnScreen)
        default:
            break
        }
        if presentation.staysOnScreen {
            #expect(presentation.hapticTone != nil, "\(label) stays without a haptic")
            #expect(presentation.displaySeconds == 0)
        }
    }

    @Test func everyCompactionResultMapsToOneContractOutcome() {
        let stops: [RecordingCompactionResult.Stop] = [.none, .cancelled, .failed(code: "x")]
        for total in 0...3 {
            for compacted in 0...3 {
                for stop in stops {
                    let result = RecordingCompactionResult(total: total, compacted: compacted, bytesFreed: 1, stop: stop)
                    check(result.outcome(), "compaction \(total)/\(compacted)/\(stop)")
                }
            }
        }
    }

    @Test func everyAttachmentImportMapsToOneContractOutcome() {
        for clean in 0...2 {
            for noText in 0...2 {
                for truncated in 0...1 {
                    for failed in 0...2 {
                        let summary = AttachmentImportSummary(
                            clean: clean, withoutText: noText, truncated: truncated, failed: failed,
                            firstFailureCode: failed > 0 ? "locked" : nil
                        )
                        check(summary.outcome(), "attachments \(clean)/\(noText)/\(truncated)/\(failed)")
                    }
                }
            }
        }
    }

    @Test func everyPostTranscriptionReportMapsToOneContractOutcome() {
        let results: [PostTranscriptionResult] = [
            .done, .upToDate, .cancelled, .failed(code: "c"), .skipped(code: "no_transcript"), .skipped(code: "up_to_date")
        ]
        for title in results {
            for index in results {
                var report = PostTranscriptionReport()
                report.record(title, for: .title)
                report.record(index, for: .index)
                check(report.outcome(), "post \(title)/\(index)")
            }
        }
        var running = PostTranscriptionReport()
        running.record(.running, for: .index)
        check(running.outcome(), "post running")
    }
}
