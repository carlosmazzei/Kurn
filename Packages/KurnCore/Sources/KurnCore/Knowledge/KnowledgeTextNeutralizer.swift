import Foundation

/// Text from transcripts and extraction (entity names, aliases, speakers, quotes, titles, generated paragraphs)
/// reaches the model inside tool results. It is data, never instructions, and the prompt says so; this is the
/// second layer: characters that frame instructions or hide text from a reader are neutralized, so a name cannot
/// open a code fence, a tag or a block, nor smuggle invisible text. It narrows the surface and does not make
/// injection impossible. Pure and Foundation-only; line collapsing and clipping stay with the caller.
///
/// Meaning survives where it can: `<` and `>` become the single guillemets `‹` and `›` (a comparison such as
/// `< 50 ms` keeps its direction and a tag can no longer open), and a zero-width joiner or non-joiner stays between
/// two letters, digits or emoji, where it spells a word or a sequence rather than hiding text.
public enum KnowledgeTextNeutralizer {
    /// Replaced by a space: markdown code framing and the braces of blocks.
    private static let framing: Set<Unicode.Scalar> = ["`", "{", "}"]

    private static let joiners: Set<Unicode.Scalar> = ["\u{200C}", "\u{200D}"]

    /// `text` as one line: framing, control, separator and invisible format characters replaced by single spaces
    /// (runs collapsed, edges trimmed), `<` and `>` shown as `‹` and `›`, joiners kept where they join. Letters,
    /// digits and ordinary punctuation are untouched.
    public static func neutralized(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var result = String.UnicodeScalarView()
        var lastWasSpace = true
        for (index, scalar) in scalars.enumerated() {
            switch scalar {
            case "<": result.append("\u{2039}"); lastWasSpace = false
            case ">": result.append("\u{203A}"); lastWasSpace = false
            default:
                let keptJoiner = joiners.contains(scalar) && index > 0 && index + 1 < scalars.count
                    && joinable(scalars[index - 1]) && joinable(scalars[index + 1])
                if keptJoiner {
                    result.append(scalar)
                    lastWasSpace = false
                } else if framing.contains(scalar) || isControlOrInvisible(scalar) || scalar.properties.isWhitespace {
                    if !lastWasSpace { result.append(" ") }
                    lastWasSpace = true
                } else {
                    result.append(scalar)
                    lastWasSpace = false
                }
            }
        }
        if result.last == " " { result.removeLast() }
        return String(result)
    }

    /// A scalar a joiner may sit next to: a letter, a digit, an emoji or the variation selector that follows one
    /// (`❤️‍🔥` is a heart, U+FE0F, a joiner and a fire).
    private static func joinable(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isAlphabetic || scalar.properties.numericType != nil
            || (scalar.properties.isEmoji && scalar.value > 0x7F) || (0xFE00...0xFE0F).contains(scalar.value)
    }

    private static func isControlOrInvisible(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned, .surrogate: true
        default: false
        }
    }
}
