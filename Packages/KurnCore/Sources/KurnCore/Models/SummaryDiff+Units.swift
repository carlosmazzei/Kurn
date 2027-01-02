//
//  SummaryDiff+Units.swift
//  KurnCore
//
//  Splits a summary section into the units `SummaryDiff` compares. Each unit
//  is a self-contained Markdown snippet, so the comparison can draw it with
//  the same renderer as the summary itself. Splitting the body on newlines
//  instead would leave raw markers on screen and break tables and code fences.
//

import Foundation

public extension SummaryDiff {
    /// One section's bullet items, then its body, as Markdown snippets.
    static func input(for section: SummarySection) -> SectionInput {
        let items = section.items.map(MarkdownBlockParser.listMarkdown(forItem:))
        let body = MarkdownBlockParser.parse(section.body).flatMap(units(of:))
        return (title: section.title, lines: items + body)
    }

    private static func units(of block: MarkdownBlock) -> [String] {
        switch block {
        case .heading(let level, let text):
            return [String(repeating: "#", count: level) + " " + text]
        case .paragraph(let text):
            return [text]
        case .list(let items):
            // Nesting is dropped: a sub-item can be unique while its parent is not.
            return items.map(markdown(for:))
        case .blockquote(let inner):
            return inner.flatMap(units(of:)).map { unit in
                unit.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n")
            }
        case .codeBlock(let language, let code):
            return ["```\(language ?? "")\n\(code)\n```"]
        case .table(let headers, let rows):
            // Every row carries the header, so it stays a table on its own.
            let head = tableRow(headers) + "\n" + tableRow(headers.map { _ in "---" })
            return rows.isEmpty ? [head] : rows.map { head + "\n" + tableRow($0) }
        case .horizontalRule:
            return []
        }
    }

    private static func markdown(for item: MarkdownListItem) -> String {
        switch item.marker {
        case .bullet: return "- " + item.text
        case .ordered(let number): return "\(number). \(item.text)"
        case .task(let checked): return (checked ? "- [x] " : "- [ ] ") + item.text
        }
    }

    private static func tableRow(_ cells: [String]) -> String {
        "| " + cells.joined(separator: " | ") + " |"
    }
}
