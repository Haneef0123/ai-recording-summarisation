import Foundation

/// Decides whether a transcript line holds a real question put to the user.
enum QuestionDetector {
    // shortcut: word lists are a first guess, tune them against real transcripts in ~/Documents/huddle-notes
    private static let fillers = ["right", "ok", "okay", "yeah", "yes", "no", "see", "fine", "clear", "correct",
                                  "got it", "you know", "make sense", "makes sense", "is that ok", "is that okay"]
    // Whisper drops the "?" on a chunk cut mid-sentence and on "tell me..." style prompts, so these count too.
    private static let openers = [
        "can you", "could you", "would you", "will you", "did you", "do you", "have you", "are you", "is there",
        "tell me", "walk me through", "talk me through", "talk about", "explain", "describe", "give me",
        "what is", "what are", "what's", "what does", "what do", "what would", "what happens",
        "how would", "how do", "how does", "how did", "how can", "how should", "how is", "how are",
        "why is", "why are", "why do", "why does", "why would",
        "when would", "when should", "when do", "where would", "which is", "which one", "which would"]

    /// A line can hold several sentences ("Great to meet you. How would you..."), so each is checked.
    static func isQuestion(_ text: String) -> Bool {
        var sentences: [String] = [], current = ""
        for ch in text {
            current.append(ch)
            if ".?!".contains(ch) { sentences.append(current); current = "" }
        }
        sentences.append(current)
        return sentences.contains(where: isQuestionSentence)
    }

    private static func isQuestionSentence(_ sentence: String) -> Bool {
        let words = sentence.lowercased().split { !$0.isLetter && $0 != "'" }.map(String.init)
        guard words.count >= 2 else { return false }
        let s = " " + words.joined(separator: " ")
        // "right?", "does that make sense?" and the like check in, they do not ask anything
        if words.count <= 5, fillers.contains(where: { s.hasSuffix(" " + $0) }) { return false }
        if sentence.trimmingCharacters(in: .whitespaces).hasSuffix("?") { return true }
        return words.count >= 3 && openers.contains { s.hasPrefix(" " + $0 + " ") }
    }
}
