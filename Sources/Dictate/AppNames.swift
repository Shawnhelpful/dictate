import Foundation

/// App and company names the speech model splits or leaves in small letters: "Chat GPT" for ChatGPT, "To doist" for Todoist.
/// English only, for everyone, whatever the developer words setting. Tested by `Dictate --check-words`.
enum AppNames {
    static func fix(_ text: String) -> String {
        rules.reduce(text) { t, r in
            r.0.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: r.1)
        }
    }

    /// Nobody means anything else by these words, so they are always joined. A space here may be a space, a hyphen or nothing.
    private static let always: [(String, String)] = [
        ("(?:chat|chad) g ?[pb] ?t", "ChatGPT"), ("to do ist", "Todoist"), ("open ai(?! (?:models?|tools?|systems?|research|source)\\b)", "OpenAI"),
        ("deep seek", "DeepSeek"), ("(?:eleven|11) labs", "ElevenLabs"), ("notebook l ?m", "NotebookLM"), ("mid journey", "Midjourney"),
        ("hugging face", "Hugging Face"), ("hey gen", "HeyGen"), ("higgs field", "Higgsfield"), ("(?:whisper|wispr) flow", "Wispr Flow"),
        ("you tube", "YouTube"), ("face book", "Facebook"), ("tik tok", "TikTok"), ("whats app", "WhatsApp"), ("sound cloud", "SoundCloud"), ("cap cut", "CapCut"),
        ("i cloud", "iCloud"), ("pay pal", "PayPal"), ("word press", "WordPress"), ("woo commerce", "WooCommerce"), ("hub spot", "HubSpot"),
        ("mail chimp", "Mailchimp"), ("send grid", "SendGrid"), ("clavio", "Klaviyo"), ("post hog", "PostHog"), ("mix panel", "Mixpanel"),
        ("revenue cat", "RevenueCat"), ("apps flyer", "AppsFlyer"), ("cloud flare", "Cloudflare"), ("mongo d ?b", "MongoDB"),
        ("photo shop", "Photoshop"), ("my fitness pal", "MyFitnessPal"), ("door dash", "DoorDash"), ("repl it", "Replit"),
        ("sub stack", "Substack"), ("air bnb", "Airbnb"), ("duo lingo", "Duolingo"), ("test flighter(s?)", "TestFlighter$1"),
        ("app store connect", "App Store Connect"),
    ]

    /// Ordinary words too ("click up", "one password"), so only where an app is clearly meant: "open click up", "the click up app".
    private static let sometimes: [(String, String)] = [
        ("click up", "ClickUp"), ("air table", "Airtable"), ("one password|1 password", "1Password"), ("drop box", "Dropbox"),
        ("one drive", "OneDrive"), ("face time", "FaceTime"), ("i message", "iMessage"), ("linked in", "LinkedIn"),
        ("quick books", "QuickBooks"), ("clean shot", "CleanShot"), ("text edit", "TextEdit"), ("up work", "Upwork"),
        ("light room", "Lightroom"), ("digital ocean", "DigitalOcean"), ("base camp", "Basecamp"), ("product hunt", "Product Hunt"),
        ("perplexity", "Perplexity"), ("linear", "Linear"), ("cursor", "Cursor"), ("windsurf", "Windsurf"), ("notion", "Notion"),
        ("slack", "Slack"), ("superhuman", "Superhuman"), ("warp", "Warp"), ("amplitude", "Amplitude"), ("lovable", "Lovable"),
    ]

    /// Of those, the ones that make no sense as ordinary words after "in" or "on": "put it in click up".
    private static let afterIn: Set = ["ClickUp", "LinkedIn", "QuickBooks", "CleanShot", "Upwork", "Product Hunt"]

    /// Claude Code, as it is misheard. "Claude Co" is what's left when the key is let go before the last sound.
    /// "Cloud code" and "close code" are real words too, so those need something around them.
    private static let claude: [(String, String)] = [
        (#"\b(?:claude?|clawed|clawd|clod|clyde|klaude?|clock) (?:code|coe|cole|co(?![-'’]| ?work| ?found))\b"#, "Claude Code"),
        (#"\b(ask|tell|open|use|using|in|with|via|through|into|and|like) (?:cloud|closed?) code\b"#, "$1 Claude Code"),
        (#"^(?:cloud|closed?) code(?=[.,!?]?$)"#, "Claude Code"),
        (#"\b(?:cloud|closed?) code (?=(?:sessions?|agents?|terminal|cli|skills?|plugins?|hooks?|extension)\b)"#, "Claude Code "),
        (#"\b(?:cloud|clock|clod|clawed|close) (?=(?:opus|sonnet|haiku)\b)"#, "Claude "),
        (#"\b(ask|tell) (?:cloud|clock|clod|clawed) (?=(?:to|if|for|about|why|how|what|that)\b)"#, "$1 Claude "),
    ]

    /// The first rule is house style: Ok, not Okay.
    private static let rules: [(NSRegularExpression, String)] = {
        func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
        func loose(_ p: String) -> String { "(?:" + p.replacingOccurrences(of: " ?", with: " ").replacingOccurrences(of: " ", with: "[ -]?") + ")" }
        return [(re("\\b(o)kay\\b(?!['’]d)"), "$1k")] + claude.map { (re($0.0), $0.1) } + always.map { (re("\\b" + loose($0.0) + "\\b"), $0.1) } + sometimes.flatMap { said, name in [
            // "Open linear and ...", "open cursor.", but not "open linear equations".
            (re("\\b(open|launch|download|install|reopen) " + loose(said) + "\\b(?=[.,?!]|$| (?:and|then|on|in|for|to|again|app|so|or|from)\\b)"), "$1 " + name),
            (re("\\b" + loose(said) + "(?= app\\b)"), name),
        ] } + sometimes.filter { afterIn.contains($0.1) }.map { said, name in
            (re("\\b(in|into|on|from|via|using) " + loose(said) + "\\b"), "$1 " + name)
        }
    }()

    static let changed = [
        ("Okay, that works.", "Ok, that works."), ("Is that okay?", "Is that ok?"), ("It's okay-ish.", "It's ok-ish."),
        ("Claude Co.", "Claude Code."), ("When I say Claude Co, it works.", "When I say Claude Code, it works."), ("Clock code.", "Claude Code."),
        ("Make sure check if clock code is updated.", "Make sure check if Claude Code is updated."), ("Open Claude Coe.", "Open Claude Code."),
        ("In Claude code, run it.", "In Claude Code, run it."), ("Ask close code to fix it.", "Ask Claude Code to fix it."),
        ("I built it with cloud code today.", "I built it with Claude Code today."), ("Cloud code.", "Claude Code."),
        ("Start a new closed code session.", "Start a new Claude Code session."), ("It uses cloud Opus.", "It uses Claude Opus."),
        ("Ask cloud to fix it.", "Ask Claude to fix it."), ("Clawed code is great.", "Claude Code is great."),
        ("Open Chat GPT and add it there.", "Open ChatGPT and add it there."), ("I asked chat-gpt.", "I asked ChatGPT."),
        ("Chat GPT's answer was wrong.", "ChatGPT's answer was wrong."), ("Ask Chat GBT.", "Ask ChatGPT."),
        ("To doist.", "Todoist."), ("Add it to To-doist.", "Add it to Todoist."), ("Put it in to do ist.", "Put it in Todoist."),
        ("It's just like whisper flow.", "It's just like Wispr Flow."), ("I use 11 labs every day.", "I use ElevenLabs every day."),
        ("Check revenue cat and post hog.", "Check RevenueCat and PostHog."), ("Post it on Tik Tok and You Tube.", "Post it on TikTok and YouTube."),
        ("They are test flighters.", "They are TestFlighters."), ("Edit it in cap cut.", "Edit it in CapCut."),
        ("Open click up and add it there.", "Open ClickUp and add it there."), ("Open one password.", "Open 1Password."),
        ("Open cursor and run it.", "Open Cursor and run it."), ("The linked in app is slow.", "The LinkedIn app is slow."),
        ("Put it in click up.", "Put it in ClickUp."), ("Post it on linked in and face book.", "Post it on LinkedIn and Facebook."),
        ("Use Notebook LM.", "Use NotebookLM."), ("Open AI released it.", "OpenAI released it."),
    ]
    static let same = [
        "They okayed it.", "OK, fine.",
        "Claude co-founded it.", "Claude Cowork is new.", "Claude co-wrote it.", "Claude coded it.", "The cloud code is old.",
        "The WebSocket close code was 1006.", "Rebuild the v2 cloud image.", "The clock is wrong.", "Close the window.", "Claude Code works.",
        "Put it in the cloud.", "The cloud versions are images.",
        "It's on my to do list.", "What do I have to do is the question.", "I don't know what to do.", "Let's chat about GPT.",
        "Click up there.", "Use one password for everything.", "I need some face time with the team.", "I message her daily.",
        "He linked in the document.", "Text edit the caption.", "It needs up work on the roof.", "Open linear equations are hard.",
        "Move the cursor to the left.", "Cut me some slack.", "The mail came.", "Whisper something.", "I have no notion of it.",
        "Leave the door open and wait.", "ChatGPT, Todoist and OpenAI.", "There are open AI models too.", "The drop box is outside.", "Post it to the wall.",
    ]
}
