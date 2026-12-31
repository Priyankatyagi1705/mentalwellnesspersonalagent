import Foundation
import Compression

/// Reads a WhatsApp "Export chat" file, from iPhone or Android, as .txt or the .zip the iPhone makes.
enum ChatImport {
    struct Result { var chat: String; var messages: [Message] }
    enum Failure: LocalizedError {
        case notAChat, whichIsYou([String]), unreadable
        var errorDescription: String? {
            switch self {
            case .notAChat: "That doesn't look like a WhatsApp chat. In WhatsApp, open the chat, tap its name, then Export Chat, Without Media."
            case .whichIsYou(let names): "I can't tell which person is you in this chat (\(names.prefix(4).joined(separator: ", "))). Use the same name here as in WhatsApp."
            case .unreadable: "I couldn't open that file. Try exporting the chat again without media."
            }
        }
    }

    static func load(_ url: URL, me: String, now: Date) throws -> Result {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard var data = try? Data(contentsOf: url) else { throw Failure.unreadable }
        if data.starts(with: [0x50, 0x4B]) {
            guard let inner = Zip.firstText(in: data) else { throw Failure.unreadable }
            data = inner
        }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else { throw Failure.unreadable }
        return try parse(text, fileName: url.deletingPathExtension().lastPathComponent, me: me, now: now)
    }

    private struct Raw { var a: Int, b: Int, c: Int, hour: Int, minute: Int, second: Int; var author: String; var text: String }
    private static let head = try! NSRegularExpression(
        pattern: #"^\[?(\d{1,4})[./-](\d{1,2})[./-](\d{1,4}),?\s+(\d{1,2})[:.](\d{2})(?:[:.](\d{2}))?\s*([AaPp])?\.?\s?(?:[Mm]\.?)?\]?\s*(?:[-\u2013]\s)?(.*)$"#)
    private static let mediaNotes = ["<media omitted>", "image omitted", "video omitted", "audio omitted", "sticker omitted", "gif omitted", "document omitted",
                                     "this message was deleted", "you deleted this message", "missed voice call", "missed video call", "null"]

    static func parse(_ text: String, fileName: String = "", me: String, now: Date) throws -> Result {
        var raws: [Raw] = [], lastWasMessage = false
        let clean = text.replacingOccurrences(of: "[\u{200E}\u{200F}\u{202A}-\u{202E}\u{FEFF}]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\r\n", with: "\n")
        for line in clean.components(separatedBy: "\n") {
            let s = line as NSString
            if let m = head.firstMatch(in: line, range: NSRange(location: 0, length: s.length)) {
                func group(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : s.substring(with: m.range(at: i)) }
                let rest = group(8) ?? ""
                // Lines without "Name: " are WhatsApp's own notices.
                guard let colon = rest.range(of: ": ") ?? (rest.hasSuffix(":") ? rest.range(of: ":", options: .backwards) : nil) else { lastWasMessage = false; continue }
                var hour = Int(group(4)!)!
                if let half = group(7)?.lowercased() { hour = hour % 12 + (half == "p" ? 12 : 0) }
                raws.append(Raw(a: Int(group(1)!)!, b: Int(group(2)!)!, c: Int(group(3)!)!, hour: hour, minute: Int(group(5)!)!, second: Int(group(6) ?? "0")!,
                                author: String(rest[..<colon.lowerBound]), text: String(rest[colon.upperBound...])))
                lastWasMessage = true
            } else if lastWasMessage, !raws.isEmpty { raws[raws.count - 1].text += "\n" + line }
        }
        raws = raws.compactMap {
            var r = $0
            r.text = r.text.replacingOccurrences(of: " <This message was edited>", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            let low = r.text.lowercased()
            if low.isEmpty || low.contains("end-to-end encrypted") || mediaNotes.contains(where: { low == $0 || low == $0 + "." }) { return nil }
            return r
        }
        guard !raws.isEmpty else { throw Failure.notAChat }

        let dated = dates(raws, now: now)
        var authors: [String] = []
        for r in raws where !authors.contains(r.author) { authors.append(r.author) }
        let title = fileName.replacingOccurrences(of: #"^_?(WhatsApp )?Chat( with)?( - )?"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #" \(\d+\)$"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)

        func same(_ x: String, _ y: String) -> Bool {
            let x = x.lowercased().trimmingCharacters(in: .whitespaces), y = y.lowercased().trimmingCharacters(in: .whitespaces)
            return !x.isEmpty && !y.isEmpty && (x == y || x.split(separator: " ").first == y.split(separator: " ").first)
        }
        let mine: String
        if let hit = authors.first(where: { same($0, me) }) ?? authors.first(where: { $0.lowercased() == "you" }) { mine = hit }
        else if authors.count == 2, let other = authors.firstIndex(where: { same($0, title) }) { mine = authors[1 - other] }
        else if authors.count == 1, same(authors[0], title) { mine = "" }
        else { throw Failure.whichIsYou(authors) }

        let others = authors.filter { $0 != mine }
        let chat = others.count == 1 ? others[0] : (title.isEmpty ? others.prefix(3).joined(separator: ", ") : title)
        // The last four months are enough to see a pattern. Older texts stay on the phone.
        let start = Week.calendar.date(byAdding: .month, value: -4, to: now)!
        let messages = zip(raws, dated).enumerated().compactMap { i, pair -> Message? in
            guard let at = pair.1, at >= start, at <= now.addingTimeInterval(86400) else { return nil }
            return Message(id: "w\(i + 1)", at: at, chat: chat, fromMe: pair.0.author == mine, text: String(pair.0.text.prefix(600)))
        }
        // Newest first, up to what one upload can hold.
        var room = 400_000
        let recent = messages.suffix(3000).reversed().prefix { room -= $0.text.utf8.count + 120; return room > 0 }
        return Result(chat: chat, messages: recent.reversed())
    }

    private enum Order { case dayFirst, monthFirst, yearFirst }
    /// The export doesn't say whether 3/4 is March or April, so the whole file decides.
    private static func dates(_ raws: [Raw], now: Date) -> [Date?] {
        func all(_ o: Order) -> [Date?] {
            raws.map { r in
                var (y, m, d) = switch o {
                case .dayFirst: (r.c, r.b, r.a)
                case .monthFirst: (r.c, r.a, r.b)
                case .yearFirst: (r.a, r.b, r.c)
                }
                if y < 100 { y += 2000 }
                guard (1 ... 12).contains(m), (1 ... 31).contains(d) else { return nil }
                return Week.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: r.hour, minute: r.minute, second: r.second))
            }
        }
        if raws.contains(where: { $0.a > 31 }) { return all(.yearFirst) }
        func faults(_ list: [Date?]) -> Int {
            var n = 0, last = Date.distantPast
            for d in list {
                guard let d else { n += 100; continue }
                if d < last.addingTimeInterval(-3600) { n += 1 }
                if d > now.addingTimeInterval(86400) { n += 10 }
                last = d
            }
            return n
        }
        let day = all(.dayFirst), month = all(.monthFirst), a = faults(day), b = faults(month)
        if a != b { return a < b ? day : month }
        let localIsMonthFirst = (DateFormatter.dateFormat(fromTemplate: "Md", options: 0, locale: .current) ?? "M/d").hasPrefix("M")
        return localIsMonthFirst ? month : day
    }
}

/// Just enough zip to take one text file out of a chat export.
enum Zip {
    static func firstText(in data: Data) -> Data? {
        let b = [UInt8](data)
        func u16(_ i: Int) -> Int { i + 1 < b.count ? Int(b[i]) | Int(b[i + 1]) << 8 : 0 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        guard b.count > 22, let end = stride(from: b.count - 22, through: max(0, b.count - 66000), by: -1).first(where: { u32($0) == 0x06054B50 }) else { return nil }
        var p = u32(end + 16)
        for _ in 0 ..< u16(end + 10) {
            guard p + 46 <= b.count, u32(p) == 0x02014B50 else { return nil }
            let method = u16(p + 10), packed = u32(p + 20), size = u32(p + 24), nameLength = u16(p + 28), local = u32(p + 42)
            guard p + 46 + nameLength <= b.count else { return nil }
            let name = String(decoding: b[(p + 46) ..< (p + 46 + nameLength)], as: UTF8.self)
            if name.lowercased().hasSuffix(".txt") {
                let start = local + 30 + u16(local + 26) + u16(local + 28)
                guard start + packed <= b.count, size > 0, size < 60_000_000 else { return nil }
                let body = Array(b[start ..< start + packed])
                if method == 0 { return Data(body) }
                guard method == 8 else { return nil }
                var out = [UInt8](repeating: 0, count: size)
                let n = compression_decode_buffer(&out, size, body, body.count, nil, COMPRESSION_ZLIB)
                return n == size ? Data(out) : nil
            }
            p += 46 + nameLength + u16(p + 30) + u16(p + 32)
        }
        return nil
    }
}
