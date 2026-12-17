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
        "when would", "when should", "when do", "where would", "which is", "which one", "which would",
        "how fast", "how much", "how many", "how long", "how come", "what if", "what about", "what made", "what kind",
        "any idea", "do we", "should we", "is it", "does it", "are there", "i want you", "i'd like you", "i would like you",
        "write a", "write an", "write me", "implement a", "implement an", "implement the", "build a", "build me", "create a",
        "design a", "design an", "code a", "show me", "solve this"]  // a spoken coding task is a question too
    // Spoken questions start with these ("So, what is…", "okay so do you…"), and a repeated one is a stammer.
    private static let lead = ["so", "okay", "ok", "and", "then", "now", "well", "but", "because", "yeah", "right",
                               "alright", "cool", "great", "uh", "um", "mm", "hmm"]
    // Checking the screen or the link is not a question about the work.
    private static let logistics = ["able to see", "can you see", "can you hear", "hear me", "hear us", "refresh the",
                                    "share your screen", "screen share", "signed in", "signed into", "you're muted", "you are muted"]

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
        var words = sentence.lowercased().split { !$0.isLetter && $0 != "'" }.map(String.init)
        while let w = words.first, lead.contains(w) { words.removeFirst() }
        guard words.count >= 2 else { return false }
        let s = " " + words.joined(separator: " ")
        if logistics.contains(where: { s.contains(" " + $0) }) { return false }
        // "right?", "does that make sense?" and the like check in, they do not ask anything
        if words.count <= 5, fillers.contains(where: { s.hasSuffix(" " + $0) }) { return false }
        let head = " " + words.prefix(3).joined(separator: " ") + " "
        let opens = words.count >= 3 && openers.contains { head.contains(" " + $0 + " ") }
        // a long sentence that ends ", right?" is the interviewer checking, unless it opens with a real question
        if ["right", "okay", "ok", "correct"].contains(where: { s.hasSuffix(" " + $0) }) { return opens }
        if sentence.trimmingCharacters(in: .whitespaces).hasSuffix("?") { return true }
        return opens
    }
}
