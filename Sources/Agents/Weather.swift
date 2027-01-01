// The weather of the next days, from the Norwegian weather service. Plain code reads it and writes the answer: no model can get a number wrong.
import Foundation

/// The forecast for one place, day by day.
struct Forecast {
    /// Hours are kept as from and to: 12 to 17.
    struct Day { var low = 99.0, high = -99.0, rain = 0.0, wet: [Range<Int>] = [], thunder: [Range<Int>] = [], until = Date.distantPast }
    private static func add(_ hour: Int, _ long: Int, to all: inout [Range<Int>]) {
        if let last = all.last, last.upperBound == hour { all[all.count - 1] = last.lowerBound..<hour + long } else { all.append(hour..<hour + long) }
    }
    let place: String, url: String, zone: TimeZone, days: [Int: Day]

    static func find(_ place: String, arabic: Bool) async throws -> Forecast? {
        let found = try await Web.json(
            "https://geocoding-api.open-meteo.com/v1/search", [("name", place), ("count", "5"), ("language", arabic ? "ar" : "en")])
        guard let spots = found["results"] as? [[String: Any]],
            let spot = spots.max(by: { ($0["population"] as? Int ?? 0) < ($1["population"] as? Int ?? 0) }),
            let lat = spot["latitude"] as? Double, let lon = spot["longitude"] as? Double
        else { return nil }
        let all = try await Web.json(
            "https://api.met.no/weatherapi/locationforecast/2.0/complete",
            [("lat", String(format: "%.3f", lat)), ("lon", String(format: "%.3f", lon))])
        guard let times = (all["properties"] as? [String: Any])?["timeseries"] as? [[String: Any]] else { return nil }
        let zone = TimeZone(identifier: spot["timezone"] as? String ?? "") ?? .current
        var here = Calendar(identifier: .gregorian); here.timeZone = zone
        let read = ISO8601DateFormatter(), today = here.startOfDay(for: Date())
        var list: [Int: Day] = [:]
        for t in times {
            guard let at = (t["time"] as? String).flatMap(read.date(from:)), let data = t["data"] as? [String: Any] else { continue }
            let n = here.dateComponents([.day], from: today, to: here.startOfDay(for: at)).day ?? 0, hour = here.component(.hour, from: at)
            guard n >= 0, n <= 9 else { continue }
            var d = list[n] ?? Day()
            if let now = ((data["instant"] as? [String: Any])?["details"] as? [String: Any])?["air_temperature"] as? Double {
                d.low = min(d.low, now); d.high = max(d.high, now)
            }
            // Hours for the next two days, then blocks of six hours. Each part of the day is counted once.
            for (part, long) in [("next_1_hours", 1), ("next_6_hours", 6)] {
                guard at >= d.until, let next = data[part] as? [String: Any] else { continue }
                let mm = (next["details"] as? [String: Any])?["precipitation_amount"] as? Double ?? 0,
                    sky = (next["summary"] as? [String: Any])?["symbol_code"] as? String ?? ""
                d.rain += mm; d.until = at.addingTimeInterval(Double(long) * 3600)
                if mm >= 0.1 || sky.contains("rain") { add(hour, long, to: &d.wet) }
                if sky.contains("thunder") { add(hour, long, to: &d.thunder) }
                break
            }
            list[n] = d
        }
        guard !list.isEmpty else { return nil }
        return Forecast(
            place: spot["name"] as? String ?? place,
            url: (spot["id"] as? Int).map { "https://www.yr.no/en/forecast/daily-table/2-\($0)" } ?? "https://www.yr.no/en", zone: zone, days: list)
    }

    private func date(_ n: Int, _ form: String, _ arabic: Bool) -> String {
        var here = Calendar(identifier: .gregorian); here.timeZone = zone
        let f = DateFormatter(); f.locale = Locale(identifier: arabic ? "ar_SA@numbers=latn;calendar=gregorian" : "en_GB")
        f.calendar = here; f.timeZone = zone; f.dateFormat = form
        return f.string(from: here.date(byAdding: .day, value: n, to: here.startOfDay(for: Date()))!)
    }
    private func hours(_ all: [Range<Int>], _ arabic: Bool) -> String {
        all.prefix(3).map { String(format: arabic ? "من %02d:00 إلى %02d:00" : "%02d:00 to %02d:00", $0.lowerBound, $0.upperBound % 24) }.joined(separator: arabic ? "، و" : ", ")
    }
    /// "9 to 16°C"
    private func warm(_ d: Day, _ arabic: Bool) -> String {
        let low = Int(d.low.rounded()), high = Int(d.high.rounded()); return arabic ? "من \(low) إلى \(high) درجة" : "\(low) to \(high)°C"
    }
    /// One line for each day.
    func line(_ n: Int, _ arabic: Bool) -> String? {
        guard let d = days[n], d.high > -99 else { return nil }
        let day = date(n, "EEEE d MMMM", arabic), when = n == 0 ? (arabic ? "اليوم، \(day)" : "Today, \(day)") : n == 1 ? (arabic ? "غدًا، \(day)" : "Tomorrow, \(day)") : day,
            mm = String(format: "%.1f", d.rain)
        let wet =
            !d.thunder.isEmpty
            ? arabic ? "أمطار رعدية متوقعة \(hours(d.thunder, arabic)) (\(mm) ملم)" : "thunderstorms expected from \(hours(d.thunder, arabic)) (\(mm) mm)"
            : !d.wet.isEmpty
                ? arabic ? "أمطار متوقعة \(hours(d.wet, arabic)) (\(mm) ملم)" : "rain expected from \(hours(d.wet, arabic)) (\(mm) mm)"
                : arabic ? "لا أمطار متوقعة" : "no rain expected"
        return "\(when): \(warm(d, arabic))\(arabic ? "، " : ", ")\(wet)."
    }
    /// The answer to "how is the weather?", "will it rain tomorrow?" and "any storms this week?".
    func answer(_ asked: Request, ahead: Int, arabic: Bool) -> (head: String, tone: Tone, lines: [String]) {
        let week = asked.has(["week", "next days", "coming days", "اسبوع", "الايام", "ايام"]), all = (week ? Array(0...max(ahead, 6)) : [ahead]).filter { days[$0] != nil }
        let lines = all.compactMap { line($0, arabic) }, some = all.compactMap { days[$0] }
        let storm = asked.has(["thunder", "storm", "رعد", "عواصف", "عاصف"]), rain = asked.has([" rain", "umbrella", "مطر", "امطار"])
        func named(_ n: Int) -> String {
            n == 0 ? (arabic ? "اليوم" : "today") : n == 1 ? (arabic ? "غدًا" : "tomorrow") : arabic ? "يوم \(date(n, "EEEE", true))" : "on \(date(n, "EEEE", false))"
        }
        /// "on Monday and Friday", or "on 5 of 7 days"
        func list(_ some: [Int]) -> String {
            if some.count > 3 { return arabic ? "في \(some.count) من \(all.count) أيام" : "on \(some.count) of \(all.count) days" }
            return some.enumerated().map { i, n in i > 0 ? named(n).replacingOccurrences(of: "^(on |يوم )", with: "", options: .regularExpression) : named(n) }.joined(separator: arabic ? " و" : " and ")
        }
        let when = week ? (arabic ? "هذا الأسبوع" : "this week") : named(all.first ?? ahead)
        if storm || rain {
            let hit = all.filter { storm ? !days[$0]!.thunder.isEmpty : !days[$0]!.wet.isEmpty }, what = storm ? Two("Thunderstorms", "أمطار رعدية") : Two("Rain", "أمطار")
            if hit.isEmpty {
                return (arabic ? "لا. لا \(storm ? "أمطار رعدية" : "أمطار") متوقعة في \(place) \(when)" : "No. No \(storm ? "thunderstorms are" : "rain is") expected in \(place) \(when)", .no, lines)
            }
            let on = list(hit)
            return (arabic ? "نعم. \(what.ar) متوقعة في \(place) \(on)" : "Yes. \(what.en) \(storm ? "are" : "is") expected in \(place) \(on)", .yes, lines)
        }
        let low = some.map(\.low).min() ?? 0, high = some.map(\.high).max() ?? 0, wet = all.filter { !days[$0]!.wet.isEmpty || !days[$0]!.thunder.isEmpty },
            heat = warm(Day(low: low, high: high), arabic)
        let sky = wet.isEmpty ? (arabic ? "بلا أمطار" : "no rain") : week ? (arabic ? "مع أمطار \(list(wet))" : "with rain \(list(wet))") : arabic ? "مع أمطار متوقعة" : "with some rain"
        return (arabic ? "\(heat) في \(place) \(when)، \(sky)" : "\(heat) in \(place) \(when), \(sky)", .none, lines)
    }
}

extension Flow {
    func weather(_ place: String, ahead: Int) async throws -> Answer? {
        let found = try await turn("search", Two("Getting the forecast", "يجلب التوقعات")) { _ in
            let f = try await Forecast.find(place, arabic: self.arabic); return (f, f.map { Two($0.place) } ?? Two("Not found", "لم يوجد"))
        }
        guard let found, case let said = found.answer(Request(question), ahead: ahead, arabic: arabic), !said.lines.isEmpty else { return nil }
        let source = Source(title: arabic ? Two("توقعات الطقس في \(found.place)") : Two("Weather forecast for \(found.place)"), place: Two("yr.no"), date: Web.days.string(from: Date()), url: found.url)
        return Answer(
            way: .fact, head: said.head, tone: said.tone, summary: said.lines.count == 1 ? said.lines[0] : "",
            points: said.lines.count == 1 ? [] : said.lines.map { Point(text: Two($0), from: 1, quote: nil, part: nil, tone: nil) }, sources: [source])
    }
}
