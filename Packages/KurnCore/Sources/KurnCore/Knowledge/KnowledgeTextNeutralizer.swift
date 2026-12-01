import Foundation

/// Text from transcripts and extraction (entity names, aliases, speakers, quotes, titles, generated paragraphs)
/// reaches the model inside tool results. It is data, never instructions, and the prompt says so; this is the
/// second layer: characters that frame instructions or hide text from a reader are replaced by a space, so a name
/// cannot open a code fence, a tag or a block, nor smuggle invisible text. It narrows the surface and does not
/// make injection impossible. Pure and Foundation-only; line collapsing and clipping stay with the caller.
public enum KnowledgeTextNeutralizer {
    /// Replaced by a space: markdown code framing and the brackets of tags and blocks.
    private static let framing: Set<Unicode.Scalar> = ["`", "<", ">", "{", "}"]

    /// `text` with framing characters, control characters and invisible format characters (zero width, bidi
    /// overrides, tag characters) replaced by spaces, and runs of spaces collapsed. Newlines count as control
    /// characters, so the result is one line. Letters, digits and ordinary punctuation are untouched.
    public static func neutralized(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        var lastWasSpace = true
        for scalar in text.unicodeScalars {
            let replace = framing.contains(scalar) || isControlOrInvisible(scalar) || scalar.properties.isWhitespace
            if replace {
                if !lastWasSpace { result.append(" ") }
                lastWasSpace = true
            } else {
                result.append(scalar)
                lastWasSpace = false
            }
        }
        if result.last == " " { result.removeLast() }
        return String(result)
    }

    private static func isControlOrInvisible(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned, .surrogate: true
        default: false
        }
    }
}
