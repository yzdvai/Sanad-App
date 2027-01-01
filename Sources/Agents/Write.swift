// Writes the answer from the facts alone. Then code looks for what a small model often gets wrong.
import Foundation

extension Flow {
    /// The answer from these facts, checked by code. A wrong one is written again, and then mended.
    func finish(_ facts: [Fact], _ notes: [Note]) async throws -> Draft {
        let use = pages.filter { p in facts.contains { $0.n == p.n } }
        return try await turn("write", Two("Writing the answer", "يكتب الجواب")) { meter -> (Draft, Two) in
            var d = try await self.write(facts, notes, use, nil, meter)
            let most = self.clear(notes)
            if let wrong = self.check(&d, use, most) ?? self.against(d, notes) {
                d = try await self.write(facts, notes, use, wrong, meter)
                if let still = self.check(&d, use, most) { self.mend(&d, still, most) }
            }
            // A price of years ago is not the price now.
            if self.file == nil, !self.claim, self.asks("price|cost|how much|\\bfees?\\b|سعر|بكم|رسوم|تكلفة"),
                Self.year(self.question) == 0,
                case let told = d.points.filter({ !Self.numbers($0.text).isDisjoint(with: Self.numbers(d.head)) }).map({
                    Self.year($0.text)
                }), !told.contains(0), let last = told.max(), last < Self.thisYear - 1
            {
                d.tone = .mixed
                d.summary = (self.arabic ? "وجد سند سعرًا من عام \(last) فقط. " : "Sanad only found a price from \(last). ") + d.summary
            }
            // "Three lines are open" from two years ago: the reader should know.
            if self.file == nil, !self.claim, d.tone == .yes, Self.year(self.question) == 0,
                case let days = d.points.map({ self.pages[$0.n - 1].date }), !days.contains(""), let last = days.max()?.prefix(4),
                last < Web.days.string(from: Date().addingTimeInterval(-365 * 86400)).prefix(4), !d.summary.contains(last)
            {
                d.summary += self.arabic ? " أحدث مصدر وجده سند من عام \(last)." : " The newest source Sanad found is from \(last)."
            }
            // "Is he staying?" from a page of seven months ago can have changed. And old news often comes back as new. The headline says when it was.
            let found = d.found && d.tone != .no && !d.head.hasPrefix("No source") && !d.head.hasPrefix("لا مصدر"),
                news = self.claim && self.event && Self.year(self.question) == 0
            // The line that tells the claim itself counts, not a newer one beside it.
            let gaps = d.points.map { p in
                news
                    ? Match.missing(self.meant.isEmpty ? self.question : self.meant, in: p.text + " " + self.pages[p.n - 1].title).count : 0
            }
            if self.file == nil, found, self.asksStill && !self.claim || news,
                let last = zip(d.points, gaps).filter({ $0.1 == gaps.min() }).map({ self.pages[$0.0.n - 1].date }).max(),
                let day = Web.days.date(from: last),
                Date().timeIntervalSince(day) > 60 * 86400
            {
                let date = (self.arabic ? Self.arabicDay : Self.day).string(from: day)
                d.tone = .mixed
                if !d.head.contains(date) { d.head = Self.bare(d.head) + (self.arabic ? " (خبر من \(date))" : " (news from \(date))") }
                d.summary +=
                    news
                    ? self.arabic ? " هذا خبر قديم من \(date)، وليس جديدًا." : " This is old news from \(date)."
                    : self.arabic ? " هذا من \(date)، وقد يكون تغيّر بعده." : " This is from \(date), and it may have changed since."
            }
            // A price from another country is not the price here.
            func has(_ t: String, _ words: String) -> Bool { t.range(of: words, options: [.regularExpression, .caseInsensitive]) != nil }
            if self.file == nil, has(self.question, "saudi|ksa|السعودي"), has(self.question, "price|cost|how much|fee|سعر|بكم|رسوم|تكلفة"),
                has(d.head, "\\$|\\b(usd|aed|dhs?)|dirham|dollar|euro|درهم|دولار|يورو"), !has(d.head, "\\bsar\\b|\\bsr ?[0-9]|riyal|ريال")
            {
                d.tone = .mixed; d.head = self.arabic ? "لم أجد السعر في السعودية" : "No Saudi price found"
            }
            // No source reports the death: the newest story about the person says more than any summary.
            if self.death, d.tone == .mixed,
                let p = use.filter({ !$0.date.isEmpty && Match.share(self.who, Match.words($0.title)) >= 0.5 }).max(by: {
                    $0.date < $1.date
                })
            {
                let day = self.age(p.date).components(separatedBy: ", ")[0]
                d.summary =
                    self.arabic
                    ? "لا يذكر أي مصدر هذه الوفاة. وأحدث خبر وجده سند منشور في \(day)."
                    : "No source reports this death. The newest story Sanad found is from \(day)."
                d.points = [(p.title, p.n, nil)]
            }
            d.summary = Self.fresh(d.summary, after: d.head)
            return (d, Two("Every line has a source", "لكل سطر مصدر"))
        }
    }
    /// The headline is above the summary, so a first sentence that only repeats it goes.
    static func fresh(_ summary: String, after head: String) -> String {
        let all = Match.lines(summary, least: 0), top = Match.words(bare(head))
        guard all.count > 1, let first = all.first, case let words = Match.words(first), !words.isEmpty,
            Match.share(words, top) > 0.7, numbers(first).isSubset(of: numbers(head))
        else { return summary }
        return all.dropFirst().joined(separator: " ")
    }
    static let dead = "\\b(died|dies|dead|death|passed away|توفي|توفى|وفاة|وفاه|مات|موت)\\b"
    /// News of one person's death. Not the Dead Sea, and not how many died.
    static func dies(_ t: String) -> Bool {
        t.range(of: dead, options: [.regularExpression, .caseInsensitive]) != nil
            && t.range(
                of:
                    "\\b(tolls?|sea|penalty|rates?|valley|causes?|people|women|men|children)\\b|\\b[0-9٠-٩]{1,3}\\b|حصيلة|عدد|البحر الميت|قتلى|أسباب|اسباب",
                options: [.regularExpression, .caseInsensitive]) == nil
    }
    /// A headline needs no full stop at its end.
    static func short(_ head: String) -> String {
        let t = head.replacingOccurrences(
            of: ",? according to (one|a|some|multiple|several|the) sources?", with: "", options: [.regularExpression, .caseInsensitive])
        return t.hasSuffix(".") && !t.hasSuffix("..") ? String(t.dropLast()) : t
    }
    /// A summary that was cut off ends at its last full sentence.
    static func whole(_ t: String) -> String {
        guard t.count > 400, let last = t.last, !".!؟?»\"”)".contains(last), let end = t.lastIndex(where: { ".!؟?".contains($0) }) else { return t }
        return String(t[...end])
    }
    /// A headline without its first yes or no.
    static func bare(_ head: String) -> String {
        let t = head.replacingOccurrences(
            of: "^(yes|no|true|false|نعم|لا|صحيح|غير صحيح|كلا)\\s*[,.:،؛–-]+\\s*", with: "", options: [.regularExpression, .caseInsensitive]
        )
        return t.isEmpty ? head : t.prefix(1).uppercased() + t.dropFirst()
    }
    struct Draft { var found = true, head = "", tone = Tone.yes, summary = "", points: [Fact] = [] }
    func asking(_ name: String) -> String {
        "\(name): \(Match.cut(question, 250))\(meant.isEmpty || file != nil ? "" : "\nThey mean: \(meant)")"
    }

    /// In plain words: with "true" and "false", a small model calls everything false that no source mentions.
    enum Verdict {
        static let yes = "the sources say it is true", none = "the sources do not mention it", no = "the sources show it is false"
    }
    func asks(_ words: String) -> Bool { question.range(of: words, options: [.regularExpression, .caseInsensitive]) != nil }
    var asksNumber: Bool { asks("\\b(how (much|many|tall|long|old|far|big)|price|cost)\\b|(^| )(كم|بكم|سعر|اسعار|أسعار)( |$)") }
    var asksStill: Bool {
        asks(
            "\\b(still|staying|remain(s|ing)?)\\b|(^| )(لا يزال|لا تزال|ما زال|مازال|ما زالت|باقي|باق|باقية|مستمر|مستمرة|يستمر|يبقى|بيبقى)( |[؟?]|$)"
        )
    }
    var asksNext: Bool { asks("\\bnext\\b|upcoming|القادم|المقبل") }
    static let most =
        "\\b(biggest|largest|tallest|highest|longest|oldest|smallest|richest)\\b|(^| )(ال)?(أكبر|اكبر|أطول|اطول|أعلى|اعلى|أقدم|اقدم|أصغر|اصغر|أغنى|اغنى|أكثر|اكثر)( |$)"
    var asksHow: Bool {
        asks(
            "^\\s*how (do|can|should) (i|we|you)\\b|^\\s*how to\\b|كيف (يمكن\\w*|[اأ](جدد|حول|نقل|سجل|ستخرج|دفع|سدد|حجز|غير|قدم|قدر|لغي|صدر)\\w*)|(طريقة|خطوات|كيفية) "
        )
    }
    static let step =
        "\\b(click|tap|select|choose|log ?in(to)?|logging in(to)?|sign in|submit|fill (in|out)|enter|pay|upload|apply|go to|visit|through|via|portal|platform|website|online)\\b|عبر |منصة|بوابة|تطبيق|اختر|اختيار|اضغط|الضغط|ادخل|أدخل|الدخول|تسجيل|سداد|ادفع|تعبئة|توجه|التوجه|تقديم"
    var asksWho: Bool { asks("\\b(who is|who's|whos|current)\\b|(^| )(من هو|من هي|مين|الحالي|الحالية)( |$)") }
    static let thisYear = Calendar(identifier: .gregorian).component(.year, from: Date())
    /// The newest year a line names, or 0.
    static func year(_ t: String) -> Int { numbers(t).compactMap { Int($0) }.filter { (1900...thisYear).contains($0) }.max() ?? 0 }
    /// The answer, from the facts alone. A claim is true only if the facts say all of it.
    func write(_ all: [Fact], _ notes: [Note], _ use: [Page], _ wrong: String?, _ meter: Meter) async throws -> Draft {
        // A small model answers from the first fact. For a price, a number or who holds a post, the newest goes first.
        var facts = all
        if file == nil, !claim, asksNumber || asksWho || asksStill {
            let year = Self.year, now = Self.thisYear
            // "The rate is 15%" without a year means now: it comes before "it was 5% in 2018".
            func when(_ t: String) -> Int { let n = year(t); return n == 0 ? now - 1 : n }
            facts = all.enumerated().sorted { a, b in
                let x = when(a.element.text), y = when(b.element.text); return x != y ? x > y : a.offset < b.offset
            }.map(\.element)
            // "Is he staying?" The newest page knows, and a contract from May does not.
            if asksStill {
                facts = facts.enumerated().sorted { a, b in
                    let x = pages[a.element.n - 1].date, y = pages[b.element.n - 1].date; return x != y ? x > y : a.offset < b.offset
                }.map(\.element)
            }
            // "Has been the CEO since 2011" is over when a newer line names someone else.
            if !asksNumber, let top = facts.first(where: { year($0.text) > 0 }), case let last = year(top.text) {
                facts = facts.filter { f in
                    f.text == top.text || (asksStill ? year(f.text) : when(f.text)) >= last
                        || f.text.range(
                            of: "\\bsince\\b|\\bcurrent(ly)?\\b|منذ|حاليا|حالياً|الحالي", options: [.regularExpression, .caseInsensitive])
                            == nil
                }
            }
        }
        if file == nil, asksNumber || asks("rate|percent|نسبة") {
            // A line that breaks off at a number, like "from 5% to 1 …", says the wrong one.
            let whole = facts.filter { $0.text.range(of: "\\.{3,}|…", options: .regularExpression) == nil }
            if !whole.isEmpty { facts = whole }
            // "It was 5% in 2018" is over when a newer line says 15%.
            if Self.year(question) == 0, let last = facts.filter({ $0.text.contains("%") }).map({ Self.year($0.text) }).max(), last > 0 {
                facts = facts.filter { !$0.text.contains("%") || Self.year($0.text) == 0 || Self.year($0.text) == last }
            }
        }
        // A price question needs lines with a price. "How many lines, and what does a ticket cost?" asks for more than that.
        if file == nil, !claim, asks("price|cost|how much|\\bfees?\\b|سعر|أسعار|اسعار|بكم|رسوم|تكلفة"),
            !asks("\\band (what|how|when|where|who|which|is|are|does|do)\\b|(^| )و(كم|ما|متى|هل|أين|اين|من)( |$)")
        {
            let priced = facts.filter {
                $0.text.range(
                    of:
                        "[0-9٠-٩] ?(\\$|usd|sar|sr\\b|riyal|dollar|halala|euro|ريال|ر\\.س|دولار|هللة|يورو)|(\\$|€|£|\\bsar|\\bsr|\\busd) ?[0-9]",
                    options: [.regularExpression, .caseInsensitive]) != nil
            }; if !priced.isEmpty { facts = priced }
        }
        // The next match is one that is still coming.
        if file == nil, !claim, coming, asksNext {
            let ahead = facts.filter { Self.dates($0.text).contains { $0 >= Web.days.string(from: Date()) } }
            if !ahead.isEmpty { facts = ahead }
        }
        // "Expo 2030": a line whose dates are all from other years is about something else.
        let years = Self.numbers(question).filter { $0.count == 4 && $0.hasPrefix("20") }
        if file == nil, years.count == 1, let year = years.first,
            facts.contains(where: { Self.dates($0.text).contains { $0.hasPrefix(year) } })
        {
            facts = facts.filter {
                let days = Self.dates($0.text); return days.isEmpty || days.contains { $0.hasPrefix(year) }
            }
        }
        // A match has one time for every country. The Saudi one is enough.
        let mine = "(mecca|makkah|riyadh|saudi( arabia)?|ksa)( standard)? time|توقيت (مكة|الرياض|السعودية|المملكة)|بتوقيت السعودية"
        func has(_ f: Fact, _ words: String) -> Bool { f.text.range(of: words, options: [.regularExpression, .caseInsensitive]) != nil }
        if asks("\\b(time|when|kick ?off)\\b|متى|موعد|الساعة|توقيت"), facts.contains(where: { has($0, mine) }) {
            facts = facts.filter {
                has($0, mine)
                    || !has(
                        $0,
                        "[0-9]:[0-9]{2}.{0,12}\\b(cairo|egypt|et|est|gmt|utc|bst|cet|uae|dubai|gulf|local)\\b|\\b(cairo|egypt|uae|uk|gulf|eastern)\\b.{0,6}time|توقيت (القاهرة|مصر|المغرب|الإمارات|الامارات|غرينتش|جرينتش|أبوظبي)"
                    )
            }
        }
        // The sites are clearly on one side: then code has decided, and the model only writes it down.
        let parts = Set(notes.map(\.part)).count, side = sided && parts == 1 ? judge(notes) : .mixed, known = side != .mixed
        let told = "\(sites(notes, side == .yes ? .yes : .no).count) of the \(sites(notes, .yes).union(sites(notes, .no)).count) sites that settle it"
        let newest = use.map(\.date).max() ?? "", verdict = yes && !claim, ids = Array(1...facts.count)
        let now =
            recent == 3 && file == nil
            ? "\nThe question is about today. The newest source is from \(newest.isEmpty ? "an unknown date" : age(newest)). If no source from today says that it happened today, the answer is that there is no report of it today, and you must say when it last happened. Never give an older event as today's."
            : ""
        let next =
            coming && file == nil
            ? "\nThe question is about something coming. A date before today is over: never call it scheduled. If the sources only have past dates, say that they don't give the next one, and when the last one was. If times are given for several countries, use only the Saudi time."
            : ""
        let head = Form.text(180), summary = ("summary", Form.text(520)), keep = ("keep", Form.list(Form.number(ids), 1, ids.count))
        let list = facts.enumerated().map { i, f in
            let p = pages[f.n - 1]; return "[\(i + 1)] \(f.text)" + (file == nil ? " (\(p.site), \(age(p.date)))" : "")
        }.joined(separator: "\n")
        let rule =
            "If two sources can't both be right, trust what more sites say, then the newest one, and say so in the summary only.\(asksStill ? " Things change: if the newest source shows that the person or thing is somewhere else now, the answer is no, whatever older ones say." : "") Of numbers from different years, the newest is the answer, and never one that was changed later. If something is only expected, say so."
        let a =
            claim
            ? try await fill(
                """
                You check a claim using only the sources below. Don't add anything from memory.
                \(known ? "The claim is already decided: it is \(side == .yes ? "TRUE" : "FALSE"), by \(told). Write for that result." : """
                claim_event: the exact event in the claim, in a few English words.
                sources_event: what the sources say happened, in a few English words.
                result: does claim_event itself appear in the sources? "\(Verdict.yes)" if they report it, even with more details. "\(Verdict.none)" if they only talk about other or smaller things, or about plans and wishes. "\(Verdict.no)" only if they deny it, or say something that can't be true at the same time\(death ? ", like something the person did after that" : "").
                """)
                keep: the numbers of the sources that show why the result is right, the best first. Leave out the ones about something else.
                summary: \(death ? "say whether any source reports that this person died. Then the last thing the person did or said, with its date" : "2 or 3 short, simple sentences about the claim, only from the sources you keep. Say each thing once. \(rule)")
                headline: \(death ? "say whether there is any report that this person died, with the name, in at most 12 words." : "what \(side == .no ? "is true instead" : "the sources show about the claim itself"), as one full sentence of at most 12 words.")
                \(tongue)
                """, "Claim: \(Match.cut(question, 250))\n\nSources:\n\(list)\(tally(notes))" + again(wrong),
                (known ? [] : [
                    ("claim_event", Form.text(100)), ("sources_event", Form.text(140)),
                    ("result", Form.one([Verdict.yes, Verdict.none, Verdict.no]))
                ]) + [keep, summary, ("headline", head)], 500, meter)
            : try await fill(
                """
                You answer a question using only the sources below. Don't add anything from memory.
                keep: the numbers of the sources that help to answer it, the best first. Leave out the ones about something else.
                summary: the answer in 1 to 3 short, simple sentences, only from the sources you keep. Say each thing once, and don't write "one source says". \(rule)
                \(known ? "The answer is already decided: it is \(side == .yes ? "YES" : "NO"), by \(told). Write for that answer\(side == .no ? ", and say what is true instead" : "").\n" : verdict ? "answer: \"yes\" or \"no\" to the question exactly as it was asked. \"partly\" if it is true only in part. \"unknown\" if the sources don't say.\n" : "")short_answer: one full sentence of at most \(parts > 1 ? 22 : 14) words that answers \(parts > 1 ? "every part of the question, with each" : "the question, with the") name, number or date that was asked for. If the sources don't give it, say that they don't say it.
                found: false only if the sources don't answer the question at all.\(now)\(next)
                \(tongue)
                """, "\(asking("Question"))\n\nSources:\n\(list)\(tally(notes))" + again(wrong),
                [keep, summary] + (verdict && !known ? [("answer", Form.one(["yes", "no", "partly", "unknown"]))] : []) + [
                    ("short_answer", head), ("found", Form.yes)
                ], 400, meter)
        var seen = Set<Int>()
        let best = (a["keep"] as? [NSNumber] ?? []).map(\.intValue).filter { ids.contains($0) && seen.insert($0).inserted }.map {
            facts[$0 - 1]
        }
        var d = Draft(
            head: Self.short(clean(a["headline"] ?? a["short_answer"])), summary: Self.whole(clean(a["summary"])), points: best.isEmpty ? facts : best)
        let bare = Self.bare(d.head)
        if claim {
            let asked = Request(question).asks || question.contains("?") || question.contains("؟")
            var result = known ? side == .yes ? Verdict.yes : Verdict.no : a["result"] as? String
            // A verdict that not one page gave is only the model's own idea.
            if !known, result == Verdict.yes && sites(notes, .yes).isEmpty || result == Verdict.no && sites(notes, .no).isEmpty { result = Verdict.none }
            // "It hit this morning" is not false because it hit three years ago.
            if result == Verdict.no, recent == 3,
                !d.points.contains(where: { pages[$0.n - 1].date > Web.days.string(from: Date().addingTimeInterval(-4 * 86400)) })
            {
                result = Verdict.none
            }
            // A death is false only when a source says so. A story about something else is no proof.
            if result == Verdict.no, death,
                !d.points.contains(where: {
                    $0.text.range(
                        of:
                            "hoax|rumou?r|false|fake|alive|den(y|ied|ies)|شائع|إشاع|اشاع|كاذب|نفى|نفت|نفي|غير صحيح|حيا|حي يرزق|على قيد الحياة",
                        options: [.regularExpression, .caseInsensitive]) != nil
                })
            {
                result = Verdict.none
            }
            // True only when the sources use the claim's own words: dropping plans for one stadium is not dropping the World Cup.
            let proof = d.points.map { f in
                f.text + " " + (Match.quote(f.text, title: pages[f.n - 1].title, text: pages[f.n - 1].text) ?? "")
            }.joined(separator: " ")
            let whole = known || Match.missing(question, in: proof).isEmpty
            switch result {
            case Verdict.yes where !whole: d.tone = .mixed; d.head = (arabic ? "تقول المصادر: " : "Sources say: ") + bare
            case Verdict.yes where asks(Self.most) && narrows(bare + " " + (d.points.first?.text ?? "")):
                d.tone = .mixed; d.head = (arabic ? "جزئيًا. " : "Only in part. ") + bare
            case Verdict.yes: d.tone = .yes; d.head = (asked ? arabic ? "نعم. " : "Yes. " : arabic ? "صحيح. " : "True. ") + bare
            // "False. The wall is visible is false" says it twice.
            case Verdict.no
            where bare.range(
                of: "\\b(false|not true|untrue|a myth|a hoax)$|(غير صحيح|غير صحيحة|كاذب|شائعة)$",
                options: [.regularExpression, .caseInsensitive]) != nil:
                d.tone = .no; d.head = bare
            case Verdict.no: d.tone = .no; d.head = (asked ? arabic ? "لا. " : "No. " : arabic ? "غير صحيح. " : "False. ") + bare
            // Not confirmed is not false, so the headline must not say both.
            case _
            where bare.range(
                of:
                    "\\b(false|untrue|not true|no (source|report|evidence|information)|not (confirmed|mentioned|reported|mention|say|confirm|report))\\b|غير صحيح|كاذب|شائعة|لا (يوجد|توجد|مصدر|دليل|معلومات|تذكر|يذكر|تؤكد|يؤكد)|لم (يذكر|يرد|تذكر|يؤكد|تؤكد)",
                options: [.regularExpression, .caseInsensitive]) != nil:
                d.tone = .mixed; d.head = arabic ? "لا مصدر يؤكد هذا" : "No source confirms this"
            default: d.tone = .mixed; d.head = (arabic ? "لا مصدر يؤكد هذا. " : "No source confirms this. ") + bare
            }
            return d
        }
        // With web pages, a small model sometimes says "not found" beside a clear answer. Its headline decides.
        let
            none =
                d.head.range(
                    of: "\\b(not|no|don't|doesn't|isn't|unknown|unclear|cannot|can't)\\b|(^| )(لا|لم|غير|ليس|لن)( |$)",
                    options: [.regularExpression, .caseInsensitive]) != nil, found = a["found"] as? Bool ?? true
        d.found = found || file == nil && !none
        if let file, !claim {
            // "The file does not name it" is not an answer.
            if d.head.range(
                of:
                    "^(لم|لا) (يذكر|يرد|يوضح|يحدد|يشر)|\\b(does not|doesn't) (say|mention|state|specify|name)|\\bnot (mentioned|specified|stated)\\b",
                options: [.regularExpression, .caseInsensitive]) != nil
            {
                d.found = false; return d
            }
            // None of the question's words are in the file, or not the post it asks about: the reader should look twice.
            let all = file.pieces.map(\.text).joined(separator: "\n"), words = Match.words(question)
            if words.count > 1, arabic == all.mostlyArabic,
                !asks("\\b(main|points?|file|document|page|topic|about|summar\\w+)\\b|ملف|مستند|نقاط|موضوع|يتحدث|[اأ]هم|لخص|ملخص"),
                case let gone = Match.missing(question, in: all), gone.count == words.count || asksWho && !gone.isEmpty
            {
                d.tone = .mixed
                d.summary =
                    (arabic
                        ? "لا يستخدم الملف كلمات السؤال. وهذا أقرب ما فيه: "
                        : "The file doesn't use the words of your question. This is the closest it has: ") + d.summary
                return d
            }
        }
        // "How do I …?" needs a source that tells what to do.
        if file == nil, !claim, asksHow,
            !d.points.contains(where: { f in
                f.text.range(of: Self.step, options: [.regularExpression, .caseInsensitive]) != nil
                    && Match.missing(question, in: f.text).count * 2 <= Match.words(question).count
            })
        {
            d.found = false; d.summary = Self.closest[arabic ? 1 : 0]; return d
        }
        // "The biggest" needs a source that says biggest: "it ranked 54th" is not an answer.
        if file == nil, !claim, asks(Self.most),
            !d.points.contains(where: { $0.text.range(of: Self.most, options: [.regularExpression, .caseInsensitive]) != nil })
        {
            d.found = false; d.summary = Self.closest[arabic ? 1 : 0]; return d
        }
        // The next one needs a date that is still coming.
        if coming, file == nil, asksNext,
            !d.points.contains(where: { Self.dates($0.text).contains { $0 >= Web.days.string(from: Date()) } })
        {
            d.found = false; d.summary = Self.past[arabic ? 1 : 0]; return d
        }
        if verdict {
            // The forecast says itself whether it rains.
            let asked = Self.names(question),
                named =
                    asked.isEmpty
                    || d.points.contains { p in
                        let t = p.text.lowercased(); return t.mostlyArabic || asked.allSatisfy(t.contains)
                    }
            let rains = pages.first?.site == "yr.no" ? wet(d.points.map(\.text)) : nil
            switch rains.map({ $0 ? "yes" : "no" }) ?? (known ? side == .yes ? "yes" : "no" : a["answer"] as? String) {
            // Yes needs one fact about the same thing: breathing oxygen says nothing about breathing on Mars. And a limit is not a plain yes: leaving international football is not leaving football.
            case "yes"
            where pages.first?.site != "yr.no"
                && (!known && (d.points.map { Match.missing(question, in: $0.text).count }.min() ?? 9) * 3 >= max(1, Match.words(question).count)
                    || narrows(d.head)):
                d.tone = .mixed; d.head = bare
            // "It may lower it" is not a plain yes either.
            case "yes"
            where ([d.head] + d.points.prefix(1).map(\.text)).contains(where: {
                $0.range(of: "\\b(may|might|could|possibly|reportedly)\\b|(^| )(قد|ربما) ", options: [.regularExpression, .caseInsensitive])
                    != nil
            }): d.tone = .mixed; d.head = bare
            // No needs a source about the same name: another company's showroom proves nothing.
            case "no" where !named && !known: d.found = false; d.summary = Self.closest[arabic ? 1 : 0]
            // "Still?" is No only when a source says it ended: missing one friendly is not leaving the club.
            case "no"
            where asksStill && file == nil && !known
                && !d.points.contains(where: { $0.text.range(of: Self.over, options: [.regularExpression, .caseInsensitive]) != nil }):
                d.found = false; d.summary = Self.closest[arabic ? 1 : 0]
            case "yes": d.found = true; d.tone = .yes; d.head = (arabic ? "نعم. " : "Yes. ") + bare
            case "no": d.found = true; d.tone = .no; d.head = (arabic ? "لا. " : "No. ") + bare
            case "partly": d.found = true; d.tone = .mixed; d.head = bare
            default: d.tone = .mixed; d.head = bare
            }
        }
        return d
    }
    /// Whether any of these days has the rain, or the thunder, that was asked about. Nil when the question is about something else.
    func wet(_ days: [String]) -> Bool? {
        func has(_ t: String, _ words: String) -> Bool { t.range(of: words, options: [.regularExpression, .caseInsensitive]) != nil }
        let thunder = "thunder|storm|رعد|رطع", rain = "\\brain|\\bwet\\b|umbrella|مطر|امطار|أمطار|ممطر"
        guard let what = has(question, thunder) ? "thunder|رعد" : has(question, rain) ? "rain|مطر|أمطار|امطار" : nil else { return nil }
        let told = days.flatMap { $0.components(separatedBy: CharacterSet(charactersIn: ";؛.")) }.filter { has($0, what) }
        return told.isEmpty ? nil : told.contains { !has($0, "\\b(no|not|without|isn't|won't)\\b|(^| )(لا|لن|بدون|دون|عدم|غير)( |$)") }
    }
    /// The headline limits the answer in a way the question did not.
    func narrows(_ head: String) -> Bool {
        // Each pair is one limit in both languages, so "the longest driverless metro" does not prove "the longest metro".
        let limits = [
            "\\bonly\\b|(^| )فقط( |$)", "\\b(some|certain)\\b|(^| )بعض( |$)", "\\bpart(ly|ially)\\b|جزئي", "\\btemporar\\w+|مؤقت",
            "\\binternational\\b|(^| )(ال)?دولي", "\\b(driverless|automated|autonomous)\\b|(بدون|دون|بلا) سائق|ذاتي|(^| )(ال)?آلي",
            "\\bindoor\\b|مغلق", "\\b(arab world|middle east|region(al)?|gulf|gcc)\\b|العالم العربي|الشرق الأوسط|المنطقة|الخليج", "\\b(one of the|among the)\\b|(^| )(من بين|أحد|إحدى) "
        ]
        func has(_ t: String, _ words: String) -> Bool { t.range(of: words, options: [.regularExpression, .caseInsensitive]) != nil }
        return limits.contains { has(head, $0) && !has(question, $0) }
    }
    func again(_ wrong: String?) -> String { wrong.map { "\n\nYour last answer had a problem: \($0) Write it again." } ?? "" }
    /// The facts in a form. "No source says so" is not a fact.
    func points(_ raw: Any?, _ use: [Page], _ part: String?) -> [Fact] {
        (raw as? [[String: Any]] ?? []).compactMap { p in
            let t = Self.plain(clean(p["text"]))
            guard t.count > 8,
                t.range(of: "\\[(لم|غير|not |unknown|no )[^\\]]*\\]", options: [.regularExpression, .caseInsensitive]) == nil,
                t.range(
                    of:
                        "^(no|none of the|the) sources?\\b.*\\b(states?|mentions?|says?|reports?|not|confirms?)\\b|^(لا يوجد مصدر|لا توجد مصادر|لم تذكر المصادر|لا تذكر المصادر)",
                    options: [.regularExpression, .caseInsensitive]) == nil, let n = (p["source"] as? NSNumber)?.intValue,
                use.contains(where: { $0.n == n })
            else { return nil }; return (t, n, part)
        }
    }
    /// "The source says that it opened" becomes "It opened".
    static func plain(_ t: String) -> String {
        let s = t.replacingOccurrences(
            of: "^(the )?(source|article|page|text)s? ([0-9]+ )?(states?|mentions?|says?|reports?|notes?) that ", with: "",
            options: [.regularExpression, .caseInsensitive])
        return s.prefix(1).uppercased() + s.dropFirst()
    }
    /// Without the source numbers a model sometimes writes in the text.
    func clean(_ raw: Any?) -> String {
        (raw as? String ?? "").replacingOccurrences(
            of: "\\s*[\\[(]((source|sources|المصدر):? ?)?[0-9]{1,2}(, ?[0-9]{1,2})*[\\])]", with: "",
            options: [.regularExpression, .caseInsensitive]
        ).replacingOccurrences(of: "[*_#`]{1,3}", with: "", options: .regularExpression).replacingOccurrences(
            of: "\\s+", with: " ", options: .regularExpression
        ).trimmingCharacters(in: .whitespaces)
    }
}
