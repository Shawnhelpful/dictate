import Foundation

/// Developer words the speech model spells the way they sound: "get ignore" for git ignore, "forward slash videos" for
/// /videos. English only. Each rule needs words around it that ordinary speech wouldn't have, because a wrong fix is worse
/// than a missed one; `Dictate --check-words` holds examples of both. (Giving the model a list of words to expect was tried:
/// it got the words right but left whole sentences out of ordinary dictations.)
enum DevWords {
    static func fix(_ text: String) -> String {
        joinSymbols(rules.reduce(text) { t, r in
            r.0.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: r.1)
        })
    }

    private static let rules: [(NSRegularExpression, String)] = [
        // git, heard as "get" or "JIT". "Get" is only changed where the English verb can't be meant.
        (#"\bjit (?=(ignore[ds]?|status|commit|push|pull|diff|div|stash|rebase|check ?out|clone|branch|merge|log|add|reset|fetch|init|delete|remove|revert|restore|switch|tag|history|repo)\b)"#, "git "),
        (#"\b([Gg])[Ee]t (?=(ignore|stash|rebase|checkout|cherry[- ]pick|bisect|reflog|worktrees?|submodules?)\b)"#, "$1it "),
        // People say "git delete" though git has no such command. "Get delete" is never English, "get delete access" is.
        (#"\b([Gg])[Ee]t (?=(delete|remove|revert|restore|init|amend|squash|unstage)\b(?! (permissions?|access|rights|requests?|buttons?|keys?|points?|endpoint|route|method)\b))"#, "$1it "),
        // These are also things you can get ("get push access"), so look at the word after.
        (#"\b([Gg])[Ee]t (?=(add|commit|push|pull|merge|fetch|tag|blame|show|clone|diff|config|track) (the|that|this|it|those|these|them|everything|main|master|origin|force)\b)"#, "$1it "),
        (#"\b([Gg])[Ee]t (?=(reset (hard|soft)|switch to (main|master|dev))\b)"#, "$1it "),
        (#"\bthe get (?=(log|history|diff|commits?|branch(es)?|repo|stash)\b(?! (endpoint|route|method|requests?)\b))"#, "the git "),
        (#"\b(be|is|are|was|were|been|being|isn't|aren't|is it|are they) get (ignored|tracked|committed)\b"#, "$1 git $2"),
        (#"^get ignored(?=[.!]?$)"#, "Git ignored"),
        (#"\b(an?|run|running|type) get (?=(status|commit|push|pull|diff|clone|log|add|merge|reset|fetch|init|branch)\b(?! (notifications?|requests?|endpoint|route|method)))"#, "$1 git "),
        (#"(?<=^|[.!?] )get check out (?=(an?|the|main|master|dev)\b)"#, "Git checkout "),
        (#"\b(git) check out\b"#, "$1 checkout"),
        (#"\b(git) div\b"#, "$1 diff"),
        (#"\b(and|or|in|the|check|open|edit)\.(?=(git|jit|docker|decare?)ignore\b)"#, "$1 ."),
        (#"(\bdot |\.)(git|jit) ?ignore\b"#, ".gitignore"), (#"(\bdot |\.)(docker|decare?) ?ignore\b"#, ".dockerignore"),
        (#"(\bdot |\.|\b)ht ?access\b"#, ".htaccess"),
        (#"\b(get|git) hub\b"#, "GitHub"),
        // Files and addresses.
        (#"\b([\w-]+) dot (php|js|ts|tsx|jsx|mjs|json|md|py|css|scss|html|sh|yml|yaml|toml|sql|txt|swift|env|local|com|dev|io)\b"#, "$1.$2"),
        (#"\bdot env\b"#, ".env"),
        (#"\b(claude|claw|clawed|cloud|clod)\.md\b"#, "CLAUDE.md"),
        (#"\blocal ?host(?: colon |: ?| )(\d{2,5})\b"#, "localhost:$1"),
        (#"\b(php|node|npm|git|python|composer)-version\b"#, "$1 --version"),
        (#"\b(node|next|vue) js\b"#, "$1.js"),
        (#" open paren[t]?(?:hesis)? close paren[t]?(?:hesis)?\b"#, "()"),
        (#"\bequals equals equals\b"#, "==="), (#"\bequals equals\b"#, "=="),
        // Names.
        (#"\bthe clee\b"#, "the CLI"), (#"\b(?:cube ?ctl|cubecle|cube cuddle)\b"#, "kubectl"), (#"\bcron tab\b"#, "crontab"),
        (#"\bend point(s?)\b"#, "endpoint$1"), (#"\bsuperbase\b"#, "Supabase"), (#"\b(in|open) versus code\b"#, "$1 VS Code"),
        (#"\bes lint\b"#, "ESLint"), (#"\b(to|on|in|via|through|from) test flight\b"#, "$1 TestFlight"),
        (#"\b(an?|the) to[- ]?do comment"#, "$1 TODO comment"), (#"\bmy sequel\b(?= (database|query|table|server|index))"#, "MySQL"),
        (#"\bsequel (?=(query|queries|database|table|server|statement|injection)\b)"#, "SQL "),
        (#"\bjason (?=(file|object|response|data|body|array|string|payload)\b)"#, "JSON "), (#"\.jason\b"#, ".json"),
        (#"\bo auth\b"#, "OAuth"), (#"\bauth middle ?way\b"#, "auth middleware"),
        (#"\b(clawed|clod|claude) code\b"#, "Claude Code"),
        (#"\bnpx\b"#, "npx"), (#"\bnpm\b"#, "npm"),
        (#"\bsq lite\b"#, "SQLite"), (#"\bpost gres\b"#, "Postgres"), (#"\bversal\b"#, "Vercel"),
        (#"\b(?:(?:and|an|en) gin(?:x|ks)|engine x|ginx)\b"#, "nginx"),
        (#"\b(?:chmod|hmod|ch mod)\b"#, "chmod"), (#"\bpytest\b"#, "pytest"),
        (#"\ba sync await\b"#, "async await"), (#"\btype script\b"#, "TypeScript"), (#"\bjava script\b"#, "JavaScript"),
        (#"\btail wind css\b"#, "Tailwind CSS"), (#"\bweb hook(s?)\b"#, "webhook$1"),
        (#"\bmod security\b"#, "ModSecurity"),
        (#"\buse state hook"#, "useState hook"), (#"\buse effect hook"#, "useEffect hook"), (#"\buse ref hook"#, "useRef hook"),
        (#"\buse memo hook"#, "useMemo hook"), (#"\buse callback hook"#, "useCallback hook"), (#"\buse context hook"#, "useContext hook"),
        // One word for joinSymbols.
        (#"\b(?:forward|forwards)[ -]slash\b"#, "forwardslash"),
    ].map { (try! NSRegularExpression(pattern: $0.0, options: .caseInsensitive), $0.1) }

    /// After these, "slash" or "dash" was the word itself: "the slash is missing", "use a dash here".
    private static let ordinary = Set("""
        is was are were be in at and or to on with before after does doesn't should shouldn't can can't will key keys character \
        characters symbol sign here there not isn't if for of that this it it's the a an as by from between then than because but \
        so command commands i i'm you we they he she my our your their his her them prices price costs cost budgets budget rates \
        fees spending jobs taxes everything through into slash dash underscore forwardslash
        """.split(separator: " ").map(String.init))
    private static let articles: Set = ["a", "an", "another", "one", "extra", "leading", "trailing", "every", "each", "no"]
    /// "slash" without "forward" is also a verb, so it needs one of these in front of it ...
    private static let cues: Set = ["run", "type", "page", "route", "endpoint", "command", "folder", "path", "url", "called", "visit", "cd"]
    /// ... or one of these when a second slash follows: "open slash users slash shawn" ...
    private static let places: Set = ["open", "cd", "to", "in", "into", "at", "from", "under", "hit", "call"]
    /// ... or to begin the dictation with a command from Claude Code.
    private static let commands: Set = ["commit", "clear", "compact", "review", "help", "init", "model", "loop", "login", "logout",
                                        "config", "resume", "agents", "mcp", "memory", "ship", "simplify", "context", "usage"]

    /// "forward slash api forward slash users" to /api/users, "dash dash no dash cache" to --no-cache, "user underscore id" to user_id.
    private static func joinSymbols(_ text: String) -> String {
        let words = text.components(separatedBy: " ")
        func bare(_ s: String) -> String { s.trimmingCharacters(in: .punctuationCharacters).lowercased().replacingOccurrences(of: "’", with: "'") }
        /// The word after the symbol, when it can be the start of a name.
        func name(_ i: Int) -> String? {
            guard i < words.count, let c = words[i].unicodeScalars.first, CharacterSet.alphanumerics.contains(c) || c == ".",
                  !ordinary.contains(bare(words[i])), !bare(words[i]).isEmpty else { return nil }
            let w = words[i]
            // Videos and API become lowercase; userId keeps its capitals.
            return w.dropFirst().contains(where: \.isUppercase) && w.contains(where: \.isLowercase) ? w : w.lowercased()
        }
        func open(_ s: String) -> Bool { s.last.map { $0.isLetter || $0.isNumber || $0 == "~" } ?? false }  // no comma or full stop after it
        func path(_ s: String) -> Bool { open(s) && (s.contains("/") || s.contains(".") || s.hasPrefix("@") || s.hasPrefix("~") || s.hasPrefix("localhost")) }

        var out: [String] = [], i = 0
        while i < words.count {
            let word = bare(words[i]), last = out.last ?? "", before = bare(last)
            // The model sometimes puts a comma after the symbol, but a full stop means the sentence ended.
            let ends = words[i].hasSuffix(".") || words[i].hasSuffix("?") || words[i].hasSuffix("!")
            if word == "slash", before == "and", i + 1 < words.count, bare(words[i + 1]) == "or" {
                out[out.count - 1] = last + "/" + words[i + 1]; i += 2; continue
            }
            if !ends, word == "forwardslash" || word == "slash", let next = name(i + 1), !articles.contains(before) {
                if path(last) || before == "tilde" {
                    out[out.count - 1] = (before == "tilde" ? "~" : last) + "/" + next; i += 2; continue
                }
                let chain = places.contains(before) && i + 2 < words.count && bare(words[i + 2]) == "slash" && name(i + 3) != nil
                if word == "forwardslash" || chain || cues.contains(before) && open(last) || out.isEmpty && commands.contains(bare(next)) {
                    out.append("/" + next); i += 2; continue
                }
            }
            if !ends, word == "dash", !articles.contains(before) || last.hasPrefix("--") {
                if i + 1 < words.count, bare(words[i + 1]) == "dash", let next = name(i + 2) {
                    out.append("--" + next); i += 3; continue
                }
                if last.hasPrefix("--") || last.hasPrefix("/"), open(last), let next = name(i + 1) {
                    out[out.count - 1] = last + "-" + next; i += 2; continue
                }
                if let next = name(i + 1), bare(next).count == 1, bare(next).first!.isLetter {
                    out.append("-" + next); i += 2; continue
                }
            }
            if !ends, word == "at", i + 1 < words.count, words[i + 1].lowercased() == "sign", !articles.contains(before), before != "the",
               let next = name(i + 2) {
                out.append("@" + next); i += 3; continue
            }
            if !ends, word == "underscore", open(last), !articles.contains(before), !ordinary.contains(before), let next = name(i + 1) {
                out[out.count - 1] = last + "_" + next; i += 2; continue
            }
            out.append(word == "forwardslash" ? words[i].replacingOccurrences(of: "forwardslash", with: out.isEmpty ? "Forward slash" : "forward slash") : words[i])
            i += 1
        }
        return out.joined(separator: " ")
    }

    // MARK: Dictate --check-words

    static func check() -> Bool {
        let changed = [
            ("Yeah, just get ignore those.", "Yeah, just git ignore those."),
            ("Competitor cuts should be get ignored.", "Competitor cuts should be git ignored."),
            ("Get ignored.", "Git ignored."),
            ("Add that folder to JIT ignore.", "Add that folder to git ignore."),
            ("Those should be JIT ignored.", "Those should be git ignored."),
            ("Put it in the dot git ignore file.", "Put it in the .gitignore file."),
            ("Get stash your changes first.", "Git stash your changes first."),
            ("Get check out a new branch.", "Git checkout a new branch."),
            ("Git check out a new branch.", "Git checkout a new branch."),
            ("Run git status and then git div.", "Run git status and then git diff."),
            ("Do a get commit and a get push.", "Do a git commit and a git push."),
            ("Everything should just go into one page forward slash video.", "Everything should just go into one page /video."),
            ("Go to forward slash videos.", "Go to /videos."),
            ("Go to the forward slash Videos page.", "Go to the /videos page."),
            ("The endpoint is forward slash API forward slash users.", "The endpoint is /api/users."),
            ("Go to forward slash api slash users slash me, then stop.", "Go to /api/users/me, then stop."),
            ("Open forward slash user dash settings.", "Open /user-settings."),
            ("Forward slash videos is broken.", "/videos is broken."),
            ("Go to yapanddone.com slash pricing.", "Go to yapanddone.com/pricing."),
            ("It's in tilde slash documents.", "It's in ~/documents."),
            ("Run slash commit.", "Run /commit."),
            ("Slash review this branch.", "/review this branch."),
            ("Use this and slash or that.", "Use this and/or that."),
            ("Run it with dash dash no dash cache.", "Run it with --no-cache."),
            ("Use dash dash force.", "Use --force."),
            ("Git commit dash m.", "Git commit -m."),
            ("Rename it to user underscore id.", "Rename it to user_id."),
            ("Is it running on localhost colon 3000?", "Is it running on localhost:3000?"),
            ("Read the claw.md file.", "Read the CLAUDE.md file."),
            ("Look at index dot php.", "Look at index.php."),
            ("Run NPX Expo Start.", "Run npx Expo Start."),
            ("Restart and ginks on the server.", "Restart nginx on the server."),
            ("Deploy it to Versal.", "Deploy it to Vercel."),
            ("Add a use state hook in React.", "Add a useState hook in React."),
            ("Use a sync await instead.", "Use async await instead."),
            ("Is it in SQ Lite?", "Is it in SQLite?"),
            ("Get delete that branch.", "Git delete that branch."),
            ("You can get delete those files.", "You can git delete those files."),
            ("Get remove the old folder and get revert it.", "Git remove the old folder and git revert it."),
            ("Get add everything and get commit it.", "Git add everything and git commit it."),
            ("Then get push that to main.", "Then git push that to main."),
            ("Get reset hard to origin main.", "Git reset hard to origin main."),
            ("Get blame that line.", "Git blame that line."),
            ("We should get track that folder.", "We should git track that folder."),
            ("Is it get tracked?", "Is it git tracked?"),
            ("Check the get log.", "Check the git log."),
            ("Check.jitignore and.decareignore.", "Check .gitignore and .dockerignore."),
            ("Check the HT access file.", "Check the .htaccess file."),
            ("Check PHP-version.", "Check PHP --version."),
            ("It's a Next JS app.", "It's a Next.js app."),
            ("Call get user open parent close parent.", "Call get user()."),
            ("Set x equals equals equals y.", "Set x === y."),
            ("Run it in the clee.", "Run it in the CLI."),
            ("Check the pod with Cubectl.", "Check the pod with kubectl."),
            ("Add it to the cron tab.", "Add it to the crontab."),
            ("Curl the end point.", "Curl the endpoint."),
            ("Use Superbase.", "Use Supabase."),
            ("Upload it to test flight.", "Upload it to TestFlight."),
            ("Lint it with ES Lint.", "Lint it with ESLint."),
            ("Open it in Versus Code.", "Open it in VS Code."),
            ("Add a to-do comment.", "Add a TODO comment."),
            ("Write a sequel query.", "Write a SQL query."),
            ("Open the Jason file.", "Open the JSON file."),
            ("Open slash users slash shawn slash documents.", "Open /users/shawn/documents."),
            ("Install at sign types slash node.", "Install @types/node."),
            ("If we added post hog, fine.", "If we added PostHog, fine."),
        ]
        let same = [
            "My emails always get ignored.", "People get ignored when they ask.", "I need to get status updates every week.",
            "Did it get merged yet?", "Let's get pull quotes from the interview.", "I want to get push notifications.",
            "We can get check out at noon.", "Send a get request to the server.", "The get status endpoint is slow.",
            "They want to slash prices by 10%.", "We need to slash the budget.", "Slash prices now.", "He wants to slash jobs.",
            "Use a forward slash here.", "The forward slash is missing.", "Remove the forward slash.", "Forward slash or backslash?",
            "Put a dash of salt in it.", "Add a dash between them.", "Dash to the store.", "The hundred meter dash was fun.",
            "Use an underscore in the name.", "The underscore is wrong.", "I underscore that point.",
            "The dot on the map is wrong.", "She said the period was over.", "The cloud code is old.", "Use state funds for it.",
            "The local host greeted us.", "It's an engine, and gin is a drink.", "Hello there.\nSecond  line.", "",
            "I need to get delete access.", "Can you get push access for me?", "How do I get commit rights?", "Did you get the merge done?",
            "Phones get reset to default settings.", "I get blamed for that.", "We get tagged in photos.", "Get the log from the truck.",
            "Get pull quotes ready.", "They get switched to main.", "I get it.", "Get everything ready.", "Get them out of here.",
            "The sequel was better.", "Jason sent the file.", "It was a test flight for the pilot.", "Design versus code is an old debate.",
            "The at sign is missing.", "He's an actor slash singer.", "I have to do comments today.", "My parents open at nine.",
        ]
        var bad = 0
        let all = changed + AppNames.changed + (same + AppNames.same).map { ($0, $0) }
        func fix(_ t: String) -> String { AppNames.fix(DevWords.fix(t)) }
        for (said, want) in all where fix(said) != want {
            bad += 1
            print("WRONG  \(said)\n  got  \(fix(said))\n  want \(want)")
        }
        // Fixing twice must change nothing more.
        for (_, want) in all where fix(want) != want { bad += 1; print("NOT STABLE  \(want) -> \(fix(want))") }
        print(bad == 0 ? "all \(all.count) fine" : "\(bad) wrong")
        return bad == 0
    }
}
