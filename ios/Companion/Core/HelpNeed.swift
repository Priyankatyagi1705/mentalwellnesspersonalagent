import Foundation

/// A kind of help that fits most people. The details are theirs: who, where, which.
struct HelpNeed: Identifiable, Equatable {
    var id: String
    var title: String
    var kind: String
    /// Asked once it is turned on. Empty when there is nothing to add.
    var ask = ""
    var examples: [String] = []

    /// Used as it is when they add no details.
    var plain: Help { Help(id: id, title: title, detail: "", kind: kind) }

    static let groups: [(title: String, needs: [HelpNeed])] = [
        ("With someone", [
            .init(id: "person", title: "Catching up with a friend", kind: "person", ask: "Who's easy to be around?", examples: ["My best friend", "My neighbor"]),
            .init(id: "family", title: "Talking to someone I love", kind: "person", ask: "Who?", examples: ["My sister", "My dad"]),
        ]),
        ("Out of the house", [
            .init(id: "place", title: "Getting outdoors", kind: "place", ask: "Where do you like to go?", examples: ["The park", "By the water", "Around the block"]),
            .init(id: "food", title: "My favorite food", kind: "food", ask: "What kind?", examples: ["Ramen", "Pizza", "Something sweet"]),
            .init(id: "move", title: "Moving my body", kind: "move", ask: "How?", examples: ["A run", "Swimming"]),
        ]),
        ("On my own", [
            .init(id: "music", title: "Music", kind: "music", ask: "What do you put on?", examples: ["Old favorites", "Something loud"]),
            .init(id: "write", title: "Writing it down", kind: "write"),
            .init(id: "show", title: "A show I know by heart", kind: "show"),
            .init(id: "rest", title: "An early night", kind: "rest"),
            .init(id: "space", title: "Being left alone", kind: "space"),
            other,
        ]),
    ]
    static let other = HelpNeed(id: "other", title: "Something else", kind: "custom", ask: "What helps you?", examples: ["Cooking", "A long shower", "My dog"])
    static var all: [HelpNeed] { groups.flatMap(\.needs) }

    /// Ideas for the details, from what they connected. Nothing here is chosen for them.
    func options(_ s: Signals) -> [Help] {
        func away(_ p: Place) -> String { "\(p.name) is \(p.driveMinutes) minutes away" }
        let eats = s.places.filter { p in ["food", "restaurant", "cafe"].contains { p.kind.lowercased().contains($0) } }
        switch id {
        case "person": return s.people.filter { $0.trusted && Self.isFriend($0) }.prefix(3).map { .init(id: "person-\($0.id)", title: $0.name, detail: $0.relation, kind: "person") }
        case "family": return s.people.filter { $0.trusted && !Self.isFriend($0) }.prefix(3).map { .init(id: "person-\($0.id)", title: $0.name, detail: $0.relation, kind: "person") }
        case "place": return s.places.filter { !eats.contains($0) }.prefix(2).map { .init(id: "place-\($0.id)", title: $0.name, detail: away($0), kind: "place") }
        case "food": return ["Thai", "Indian", "Italian", "Mexican"].map { kind in
            // The food is theirs to name. A place for it nearby is ours to find.
            let near = eats.first { ($0.name + " " + $0.kind).localizedCaseInsensitiveContains(kind) }
            return .init(id: near.map { "food-\($0.id)" } ?? "food-\(kind.lowercased())", title: "\(kind) food", detail: near.map(away) ?? "", kind: "food")
        }
        case "move": return ["A walk", "Yoga", "The gym", "Dancing"].map { .init(id: "move-\($0.lowercased().replacingOccurrences(of: " ", with: "-"))", title: $0, detail: "", kind: $0 == "A walk" ? "walk" : "move") }
        case "music": return s.playlists.filter { $0.sharedWith == nil }.prefix(2).map { .init(id: "music-\($0.id)", title: $0.name, detail: "Your playlist", kind: "music") }
        default: return []
        }
    }
    private static func isFriend(_ p: Person) -> Bool { ["friend", "neighbor", "roommate"].contains { p.relation.lowercased().contains($0) } }
}

/// A moment they shared, what they tried right after, and whether it helped.
struct Moment: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var at: Date
    var text: String
    var did: Ease?
    var helped: Bool?
}

/// Something small to do right now.
enum Ease: String, Codable, CaseIterable, Identifiable {
    case recall, outside, reach, write, breathe
    var id: String { rawValue }
}

extension Store {
    /// The last thing they said, for Home.
    var note: Moment? { moments.last { !$0.text.isEmpty } }

    /// Who to offer on a hard day: the person they said is easy to be around.
    var someone: Person? {
        let trusted = signals.people.filter(\.trusted)
        return trusted.first { p in signals.helps.contains { $0.kind == "person" && $0.title.contains(p.name) } }
    }
    /// Small things for this minute, from what they said helps. What helped before comes first.
    var rightNow: [Ease] {
        let hour = Week.calendar.component(.hour, from: now), late = hour >= 21 || hour < 8
        let kinds = Set(signals.helps.map(\.kind))
        // What is theirs comes first. Breathing is always there, last.
        var out: [Ease] = goodDays.isEmpty ? [] : [.recall]
        // Nobody is sent outside, or asked to wake a friend, in the middle of the night.
        if !late, !kinds.isDisjoint(with: ["place", "walk", "move"]) { out.append(.outside) }
        if !late, someone != nil { out.append(.reach) }
        if late || out.count < 3 { out.append(.write) }
        out.append(.breathe)
        func score(_ e: Ease) -> Int { switch moments.last(where: { $0.did == e && $0.helped != nil })?.helped { case true?: 0; case false?: 2; case nil: 1 } }
        return out.enumerated().sorted { (score($0.element), $0.offset) < (score($1.element), $1.offset) }.map(\.element)
    }
    /// Better days, in their own journal words, newest first. Never one about somebody they are trying to get over.
    var goodDays: [JournalEntry] {
        let signs = ["good day", "laugh", "could breathe", "head quiet", "proud", "happy", "so much fun", "best day", "grateful"]
        let apart = signals.people.filter { $0.relation.lowercased().hasPrefix("ex") }.map(\.name)
        return signals.journal.filter { e in
            signs.contains { e.text.lowercased().contains($0) } && !apart.contains { e.text.contains($0) } && !SafetyWords.found(in: e.text)
        }.sorted { $0.at > $1.at }
    }
    func helpedBefore(_ e: Ease) -> Bool { moments.last { $0.did == e && $0.helped != nil }?.helped == true }

    func keepMoment(_ words: String) { moments.append(Moment(at: now, text: words)) }
    func tried(_ e: Ease, helped: Bool) {
        if let i = moments.indices.last, moments[i].did == nil { moments[i].did = e; moments[i].helped = helped }
        else { moments.append(Moment(at: now, text: "", did: e, helped: helped)) }
        save()
    }
}
