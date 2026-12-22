import Foundation

/// Every fix for English speech, in order. The user's own words come after it.
func fixSpeech(_ text: String, developer: Bool = true) -> String {
    Quotes.fix(AppNames.fix(developer ? DevWords.fix(text) : text))
}

/// Spoken quotation marks: "quote unquote fail" to "fail", "quote start now end quote" to "start now".
enum Quotes {
    static func fix(_ text: String) -> String {
        rules.reduce(text) { t, r in
            r.0.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: r.1)
        }
    }

    private static let rules: [(NSRegularExpression, String)] = {
        let end = #"(?:unquote|un-quote|end[ -]quote|close[ -]quote)\b"#
        let both = #"\bquote[, -]+(?:unquote|un-quote|end[ -]quote)[, ]+"#
        // Up to 25 words of one sentence, with no other spoken quote in between.
        let phrase = #"((?:(?!(?:un|\b)quote)[^\s.?!]+(?:[.][^\s.?!]+)*[ ]+){0,24}?(?!(?:un|\b)quote)[^\s.?!,]+(?:[.][^\s.?!,]+)*)"#
        return [
            // "quote unquote best practice end quote": the end was said, so all of it.
            (both + phrase + #",? "# + end, "\"$1\""),
            // Otherwise nobody can hear where it ends, so just the next word; "a", "an" and "the" stay outside.
            (both + #"((?:an?|the) )?([^\s,.?!;:"]+(?:[.][^\s,.?!;:"]+)*)"#, "$1\"$2\""),
            // "a quote" and "the quote" are the thing itself.
            (#"(?<!\ba )(?<!\bthe )(?<!\bthis )(?<!\bthat )(?<!\bmy )(?<!\byour )\b(?:open )?quote,? "# + phrase + #",? "# + end, "\"$1\""),
        ].map { (try! NSRegularExpression(pattern: $0.0, options: .caseInsensitive), $0.1) }
    }()

    static let changed = [
        ("The test did a quote-unquote fail.", "The test did a \"fail\"."),
        ("Why did it quote unquote fail?", "Why did it \"fail\"?"),
        ("It's a quote unquote fail, so we stop there.", "It's a \"fail\", so we stop there."),
        ("They call it quote, unquote, free.", "They call it \"free\"."),
        ("Quote unquote experts said so.", "\"experts\" said so."),
        ("He is quote unquote the expert.", "He is the \"expert\"."),
        ("Ask quote unquote chat GPT.", "Ask \"ChatGPT\"."),
        ("It's the quote unquote best practice end quote for this.", "It's the \"best practice\" for this."),
        ("The button should say quote start now unquote.", "The button should say \"start now\"."),
        ("It should say quote start now end quote and be blue.", "It should say \"start now\" and be blue."),
        ("Open quote Hello world close quote.", "\"Hello world\"."),
        ("Say quote yes unquote or quote no unquote.", "Say \"yes\" or \"no\"."),
        ("Rename quote index.php unquote.", "Rename \"index.php\"."),
        ("One quote unquote fail and one quote unquote pass.", "One \"fail\" and one \"pass\"."),
    ]
    static let same = [
        "Put it in quotes.", "Send me a quote for the job.", "It was quote unquote.", "I got a quote. They unquote it.",
        "Quote me on that.", "The quote is too high.", "Add a quote and an end quote.", "He said \"fine\" and left.",
    ]
}
