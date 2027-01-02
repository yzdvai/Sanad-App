// Reads the request: what kind it is, what it asks for, and what to search.
import Foundation

extension Flow {
    struct Route {
        var way = Way.fact, claim = false, place = "", ahead = 0, searches: [String] = []
        /// The questions in it, when it asks more than one.
        var parts: [String] = []
    }
    static let rules = """
        You decide how to handle a request. Don't answer it.
        kind: "report" if they want an overview, a summary, a comparison or the latest news about a topic. "fact" if they want one answer. "claim" if it says that something happened or is true, like "Al Ahli signed a new player" or "Water is free in Paris", and is not a question or a request. "talk" if it is small talk.
        time: "today" if it is about today, tonight or this moment. "week" if it is about the last days or the latest news. "future" if it is about a coming date. "any" for everything else.
        weather_place: the city in English, only if they ask for a weather forecast. Otherwise an empty text.
        weather_days: how many days from today the forecast is for. Today is 0, tomorrow is 1.
        search_english: what to type in a search engine to find the answer, in English, 3 to 8 words. Fix spelling mistakes. If they ask about the last, the latest or the current one, add the year.
        search_arabic: the same in Arabic.
        statement: only if yes or no answers the request: the same words as a statement, without answering it. "Did it rain in Taif?" becomes "It rained in Taif." Never add "not". Otherwise an empty text.
        parts: most requests ask one thing, and then this list is empty. Only if the request asks two or three different things, like "when did it open and what does it cost", write each as its own full question.
        """
    static let fields = [
        ("kind", Form.one(["fact", "report", "claim", "talk"])), ("time", Form.one(["today", "week", "future", "any"])),
        ("weather_place", Form.text(40)), ("weather_days", Form.number(Array(0...8))), ("search_english", Form.text(90)),
        ("search_arabic", Form.text(90)), ("statement", Form.text(200)), ("parts", Form.list(Form.text(160), 0, 3))
    ]
    /// Loads the model and lets it read the Router's rules while the person is still typing, so the first step starts at once.
    static func warm(_ tag: String) async {
        _ = try? await Brain.say(tag, system: "\(today)\n\(rules)", user: "", schema: Form.object(fields), tokens: 1, meter: Meter())
    }

    func route(_ words: Request, _ meter: Meter) async throws -> Route {
        // A long text that someone pasted: the first part says what it is about.
        let a = try await fill(
            Self.rules, Match.cut(question, 250) + (file.map { "\n(They added a file: \($0.name))" } ?? ""), Self.fields, 260, meter)
        var r = Route()
        // "The death of …" is news to check, not a topic.
        let death = !words.asks && !words.report && Self.dies(question)
        // So is "Postponement of the final exams": typed like a headline, it asks whether that happened.
        let unsure = question.contains("?") || question.contains("؟")
        event = !words.asks && !words.report && !unsure && words.event
        var kind = death || event ? "claim" : a["kind"] as? String ?? "fact"
        if kind == "fact", words.states { kind = "claim" }
        r.way = aim == .sum || aim == .auto && (words.report || kind == "report" && !words.asks && !words.small) ? .report : .fact
        r.claim = r.way == .fact && (heard || words.checks || kind == "claim" && !words.asks && !unsure)
        yes = words.yes; happened = words.happened; claim = r.claim
        if yes, !claim { stated = Request.stated(question, clean(a["statement"])) }
        let time = a["time"] as? String ?? "any"
        // "The last final" is not news. A question is about the last days only when its words say so; otherwise the second search looks at the last month.
        recent = words.now ? 3 : words.week || r.way == .report && ["today", "week"].contains(time) ? 7 : nil
        // Who holds a post changes, and old pages without a date still name the one before.
        lately = recent == nil && (["today", "week"].contains(time) || asksWho && r.way == .fact)
        // A small model can leave the city out, so the words "in Jeddah" are enough.
        if words.weather, let p = [(a["weather_place"] as? String)?.trimmingCharacters(in: .whitespaces), words.ahead ? Request.city(question) : nil]
            .compactMap({ $0 }).first(where: { $0.count > 1 }) {
            r.place = p
            r.ahead = max(
                (a["weather_days"] as? NSNumber)?.intValue ?? 0,
                words.has(["tomorrow", "غدا", "بكره"]) ? 1 : words.has(["week", "اسبوع"]) ? 6 : 0)
        }
        var seen = Set<String>()
        let mine = [a[arabic ? "search_arabic" : "search_english"], a[arabic ? "search_english" : "search_arabic"]].compactMap {
            ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        r.searches = mine.filter { $0.count > 2 && seen.insert($0.lowercased()).inserted }
        if r.way == .fact, !r.claim, r.place.isEmpty {
            let some = (a["parts"] as? [String] ?? []).map(clean).filter { $0.count > 8 && $0.mostlyArabic == arabic }
            // "When is it, and which year does it mark?" A small model can miss that this asks two things.
            if some.count > 1 { r.parts = some } else if let two = Request.two(question) { r.parts = two }
        }
        coming = r.place.isEmpty && r.way == .fact && !r.claim && recent == nil && words.coming && (time == "future" || words.next)
        meant = r.searches.first { $0.isArabic == arabic } ?? ""
        asked = r.searches
        wanted = Match.words(question.count > 400 ? "" : question).union(
            r.searches.reduce(into: Set<String>()) { $0.formUnion(Match.words($1)) })
        return r
    }
}

/// What the words of a request say by themselves, whatever a small model thinks.
struct Request {
    let text: String, first: String
    /// Where the question itself starts: "can" in "Now that it is open, can I visit?", and "هل" in "صحيح تأجل؟".
    let lead: String
    init(_ s: String) {
        text = " " + s.plain.replacingOccurrences(of: "[أإآ]", with: "ا", options: .regularExpression) + " "
        first = text.split(separator: " ").first.map(String.init) ?? ""
        var start = first
        if let end = s.trimmingCharacters(in: .whitespaces).last, "?؟".contains(end) {
            if ["صحيح", "صدق"].contains(first) { start = "هل" }
            if let part = s.components(separatedBy: CharacterSet(charactersIn: ",،")).dropFirst().last, part.split(separator: " ").count > 2,
                part.range(of: "true|real|right|correct|fake|صحيح|صدق|حقيق", options: [.regularExpression, .caseInsensitive]) == nil
            { start = part.plain.split(separator: " ").first.map(String.init) ?? first }
        }
        lead = Self.opens.contains(start) ? start : first
    }
    func has(_ some: [String]) -> Bool { some.contains { text.contains($0) } }
    /// "Is he staying or not? Yes or no?" asks it once.
    static func short(_ s: String) -> String {
        let t = s.replacingOccurrences(
            of: "[،,؟?.]?\\s*(yes or no|or not|(نعم|اي|أي|ايه) (أم|ام|أو|او|ولا|والا) لا|(أم|ام|أو|او|ولا|والا) لا)\\s*[؟?.!]*\\s*$",
            with: "?",
            options: [.regularExpression, .caseInsensitive])
        return t.count < 8 ? s : t == s ? s : s.isArabic ? t.dropLast() + "؟" : t
    }
    /// "Someone told me that Jeddah Tower is open. True?" is a claim, and the words around it say nothing.
    static func heard(_ s: String) -> String? {
        let before =
            "^\\s*((i|we) ('ve |have |just )*(heard|read|saw|was told|got told)( (on|in|from) [a-z]+)?|(someone|somebody|a friend|my [a-z]+|people|they|everyone)( (keeps?|are|is|have|has))? (told me|sa(id|ys?|ying)|claims?|sent me)|(انا )?(سمعت|قريت|قرأت|شفت|وصلني|وصلتني|يقولون|يقال|قالوا( لي)?|(واحد|صديقي|زميلي|الناس) (قال|يقول|يقولون)( لي)?))( that| [إاأ]ن| [إاأ]نه)?[,:،]?\\s+",
            after =
            "[\\s,.،!؟?-]*(((is|isn't|are) (that|this|it|they) |really |so )?(true|real|right|correct|legit)( or (not|false|fake))?|(هل )?(هذا|هذي|هذه|الكلام|الخبر|هالكلام)* ?(صحيح|صح|صدق|حقيقي|حقيقة|صادق)( (أم|ام|ولا|أو|او) (لا|كذب|مبالغة|مبالغه|[إا]شاعة|خرافة|خيال))?)\\s*[?؟]+\\s*$"
        guard let end = s.range(of: after, options: [.regularExpression, .caseInsensitive]), end.lowerBound > s.startIndex else { return nil }
        var t = String(s[..<end.lowerBound])
        if let start = t.range(of: before, options: [.regularExpression, .caseInsensitive]) { t.removeSubrange(start) }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " .,،!-\n"))
        // "Is the metro open, is that true?" is a question already.
        return t.split(separator: " ").count > 1 && !Request(t).asks ? t.prefix(1).uppercased() + t.dropFirst() : nil
    }
    /// A yes or no question as a statement. In Arabic it is the same words without "هل". In English the model writes it, and a "not" that the question does not have is thrown away.
    static func stated(_ s: String, _ told: String) -> String {
        let plain = s.trimmingCharacters(in: CharacterSet(charactersIn: " ?؟\n"))
        if s.mostlyArabic {
            return plain.replacingOccurrences(of: "^(هل|أ?صحيح)\\s+((صحيح|حقا|حقًا|فعلا|فعلًا)\\s+)?([أا]ن(ه)?\\s+)?", with: "", options: .regularExpression)
        }
        func not(_ t: String) -> Bool { t.range(of: "\\b(not|never|no)\\b|n['’]t\\b", options: [.regularExpression, .caseInsensitive]) != nil }
        let good = told.count > 8 && !told.contains("?") && not(told) == not(s) && Match.missing(told, in: s).count < 2 && Match.missing(s, in: told).count < 2
        return good ? told : plain + "? Yes."
    }
    /// Two questions in one, where the words show it. The second one keeps the first beside it, because "it" means something there.
    static func two(_ s: String) -> [String]? {
        guard Request(s).asks,
            let cut = s.range(
                of: "[,،]?\\s+and (what|how|when|where|who|which|why)\\b|[,،]?\\s+و(كم|ما هو|ما هي|ماهو|متى|أين|اين|كيف|لماذا|في أي|من هو)(?= )",
                options: [.regularExpression, .caseInsensitive])
        else { return nil }
        func trim(_ t: some StringProtocol) -> String { t.trimmingCharacters(in: CharacterSet(charactersIn: " ,،?؟.")) }
        let mark = s.isArabic ? "؟" : "?", first = trim(s[..<cut.lowerBound])
        let second = trim(s[cut.lowerBound...]).replacingOccurrences(of: "^(and |و)", with: "", options: [.regularExpression, .caseInsensitive])
        guard first.split(separator: " ").count > 2, second.split(separator: " ").count > 1 else { return nil }
        return [first + mark, second + mark + " (" + first + mark + ")"]
    }
    /// "Is this news true?", with a file: nothing else is asked, so the file's own news is in doubt.
    static func doubts(_ s: String) -> Bool {
        func has(_ words: String) -> Bool { s.range(of: words, options: [.regularExpression, .caseInsensitive]) != nil }
        guard
            has(
                "\\b(true|real|fake|false|correct|right|accurate|legit|verify|fact|check)\\b|صحيح|صحّ|صحة|صحه|حقيق|كذب|كاذب|صدق|صادق|[إا]شاع|شائع|مزيف|مفبرك|تحقق|ت[أا]كد"
            )
        else { return false }
        let about: Set<String> = [
            "this", "these", "news", "photo", "picture", "image", "pic", "screenshot", "post", "tweet", "file", "story", "claim", "article",
            "information", "info", "real", "fake", "false", "correct", "right", "accurate", "legit", "verify", "fact", "check", "please",
            "here", "say", "said", "text", "actually", "really", "you", "if", "there"
        ]
        let left = s.plain.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { w in
            w.count > 1 && !Match.words(w).isEmpty && !about.contains(w)
                && w.range(
                    of:
                        "^(و|ب|ل|ف|ال|لل|بال)*(خبر|اخبار|صور|ملف|منشور|بوست|تغريد|تويت|كلام|معلوم|مكتوب|موجود|محتو|مقال|لقط|نص|هذ|هاذ|ذا|ذي|صح|حقيق|كذب|كاذب|صدق|صادق|[اإ]شاع|شائع|مزيف|مفبرك|تحقق|ت[اأ]كد|لي|لو|سمحت|فضل|ممكن|هنا|اللي|الي|عليه|كله|فعل|ام|او|لا|نعم)",
                    options: .regularExpression) == nil
        }
        return left.isEmpty
    }
    /// A question with one answer.
    var asks: Bool {
        [
            "how", "when", "did", "is", "are", "was", "were", "will", "does", "do", "who", "where", "can", "has", "have", "which", "why",
            "what", "whats", "كم", "متي", "هل", "اين", "من", "ما", "ماهي", "ماهو", "ماذا", "لماذا", "ليش", "وش", "وين", "مين", "كيف"
        ].contains(first) || yes
    }
    private static let opens = ["did", "is", "are", "was", "were", "will", "does", "do", "can", "has", "have", "هل"]
    /// Yes or no answers it.
    var yes: Bool { Self.opens.contains(lead) }
    /// About a place where Arabic pages know more.
    var local: Bool {
        has([
            "saudi", "riyadh", "jedda", "mecca", "makkah", "medina", "madinah", "dammam", "khobar", "abha", "taif", "tabuk", "alula",
            "neom", " ksa", "kingdom", "iqama", "absher", "gulf", "arab", "hilal", "nassr", "ittihad", "ahli"
        ])
    }
    /// A few search words that ask for one small thing.
    var small: Bool {
        coming || weather || has([" price", " cost", " time", " date", " number", " age ", "سعر", " عمر ", "رقم", " وقت ", "تاريخ"])
    }
    /// Did it happen?
    var happened: Bool { ["did", "was", "were", "has", "have", "هل"].contains(first) }
    /// "Is it true that …?" checks a claim.
    var checks: Bool {
        has([
            " is it true", " is it real", " true that ", " fact check", " هل صحيح", " هل حقا", " صحيح ان ", " هل فعلا", " حقيقه خبر",
            " تحقق من ", " is that true", " is this true", " is that real", " is that right", " is that correct", " صحيح الكلام", " هذا صحيح",
            " الكلام صحيح", " الخبر صحيح", " صدق ان "
        ])
    }
    /// Arabic headlines start with what happened: "تأجيل", "استهداف".
    var event: Bool {
        text.split(separator: " ").count > 2
            && [
                "استهداف", "تاجيل", "تعليق", "الغاء", "استقاله", "اقاله", "اغتيال", "انفجار", "قصف", "هجوم", "ضرب", "ضربه", "سقوط", "حظر",
                "منع", "ايقاف", "وقف", "اغلاق", "تدشين", "افتتاح", "توقيع", "انتقال", "اعتقال", "القبض",
                "فرض", "اطلاق", "اندلاع", "تمديد", "اصابه", "حريق", "زلزال", "غرق", "اعتزال", "فوز", "خساره", "تعيين", "اقرار", "الموافقه",
                "انهيار", "حادث", "مقتل", "اختراق", "تسريب", "سحب", "ترحيل"
            ].contains(first)
    }
    var report: Bool {
        has([
            " report ", " summary of", " summarize ", " summarise ", " overview", "latest developments", "latest news", " compare ",
            " comparison", " news about", " news on", "تقرير", "ملخص", " لخص ", "اخر الاخبار", "اخر اخبار", "اخر التطورات", "احدث التطورات",
            "مستجدات", " قارن ", "مقارنه"
        ])
    }
    /// A greeting, thanks, a sum, or work on a text of their own. No sources are needed.
    var talk: Bool {
        let n = text.split(separator: " ").count
        if n <= 4,
            ["hi", "hello", "hey", "thanks", "thank", "salam", "مرحبا", "السلام", "شكرا", "هلا", "اهلا", "صباح", "مساء"].contains(first)
        {
            return true
        }
        // All of it must be a sum: "90% of Saudis own their homes" is not one.
        if text.range(
            of:
                "^ (what is |whats |calculate |كم |احسب |ما ناتج )?[0-9٠-٩.,()]+( ?(%|x|×|\\*|/|÷|\\+|-|−|of|من|في|زائد|ناقص|ضرب|plus|minus|times) ?[0-9٠-٩.,()]*)+ ?[=?؟]* ?$",
            options: .regularExpression) != nil
        {
            return true
        }
        if has([
            "how are you", "who are you", "what can you do", "tell me a joke", "tell me a story", "good morning", "good evening",
            "كيف حالك", "من انت", "مين انت", "وش تسوي", "قل نكته", "قل لي نكته"
        ]), n <= 7 {
            return true
        }
        if report { return false }
        return ["translate", "rewrite", "rephrase", "proofread", "ترجم", "ترجمه"].contains(first)
            || ["write", "draft", "compose", "اكتب", "صغ"].contains(first)
                && has(["poem", "email", "message", "letter", "story", "joke", "caption", "قصيده", "رساله", "ايميل", "قصه", "نكته", "بريد"])
    }
    var weather: Bool {
        has([
            "weather", " rain", "forecast", "thunder", " storm", "temperature", "umbrella", "طقس", "مطر", "امطار", "حراره", " الجو ", "رعد", "عواصف"
        ]) && !has(["yesterday", " last ", "امس", "الماضي", "dust", "wind", "humid", "غبار", "رياح", "رطوبه"])
    }
    /// Weather that is still to come, not the flood of 2009.
    var ahead: Bool {
        has([" will ", "forecast", "weather", "tomorrow", " today", "tonight", "week", "طقس", "ستمطر", "بتمطر", "توقعات", "غدا", "بكره", "اليوم", "اسبوع", " الجو "])
            && !["did", "was", "were"].contains(first) && text.range(of: "[0-9]{4}", options: .regularExpression) == nil
    }
    /// The city after "in".
    static func city(_ s: String) -> String? {
        for find in ["\\bin (?:[A-Z][\\p{L}'-]+ ?){1,3}", "(?:^| )في (?!هذا|الايام|الأيام|الاسبوع|الأسبوع)[\\p{Arabic}]{3,}"] {
            guard let r = s.range(of: find, options: .regularExpression) else { continue }
            let hit = s[r].trimmingCharacters(in: .whitespaces)
            return String(hit.dropFirst(3)).trimmingCharacters(in: CharacterSet(charactersIn: " ?؟.،,"))
        }
        return nil
    }
    var now: Bool { has([" today", "tonight", "right now", "breaking", "اليوم", "الليله", " الان "]) && !has(["اليوم الوطني"]) }
    var week: Bool {
        has([
            "this week", "latest news", "latest develop", "latest on ", " news ", "recently", "هذا الاسبوع", "اخر الاخبار", "اخر اخبار",
            "اخر التطورات", "احدث", " اخبار ", "مستجدات", "موخرا", "مؤخرا"
        ]) || report && has(["latest", " اخر "])
    }
    var next: Bool { has([" next ", "upcoming", "القادم", "المقبل", "when will", "when is the"]) }
    var coming: Bool {
        has(["what time", "when is", "when does", "when will", " next ", "upcoming", " متي ", "موعد", "القادم", "المقبل"])
            // "متى افتتح؟" asks about the past.
            && text.range(
                of:
                    " متي (تم|كان|صار|بدا|افتتح|فتح|تاسس|ولد|توفي|مات|فاز|اصبح|سمح|اقيم|انتهي?|دخل|انضم|وقع|حدث|حصل|اعلن|استضاف|انطلق|اطلق|بني|تولي?|تزوج|رفع|الغي|تاجل|نشر|صدر|تاهل|وصل|خرج|ترك|رحل|اكتشف|استقل|توحد)(ت|وا)? ",
                options: .regularExpression) == nil
    }
    /// An English sentence that says something, like "Saudi Arabia hosted the G20 in 2020". It asks nothing and orders nothing.
    var states: Bool {
        !asks && !text.contains("?") && !text.contains("؟") && text.split(separator: " ").count > 3
            && ![
                "tell", "give", "show", "write", "find", "list", "explain", "compare", "summarize", "summarise", "make", "get", "search", "look",
                "please", "i", "we", "help", "check", "translate", "describe", "let", "provide", "create", "prepare", "my", "latest", "news"
            ].contains(first)
            && text.range(
                of:
                    "\\b(is|are|was|were|has|have|had|will|can|cannot|can't|does|doesn't|did|didn't|won|beat|lost|left|became|made|gave|took|died|bans?|wins?|hosts?|joins?|cancels?|closes?|opens?|withdraws?|withdrew|runs?|works?|costs|cures?|causes?|lives?|owns?|makes|gives|plays|pays|needs|stops|starts|gets|goes|comes|sells|says|allows?|uses|contains?|belongs?|[a-z]{3,}ed)\\b",
                options: .regularExpression) != nil
    }
}
