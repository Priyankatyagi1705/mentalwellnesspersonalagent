import Foundation

/// Riya's invented life, placed around the coming Sunday. Nothing here is labelled: what it means is for the agent to find.
struct SampleLife {
    static let chats = ["Sam", "Maya", "Mom", "Friends group"]
    static let homeLat = 37.777, homeLon = -122.499

    let sunday: Date
    let now: Date
    init(now: Date) { self.now = now; sunday = Week.sunday(after: now) }

    /// The demo's clock: the Thursday before the coming Sunday, mid-morning.
    static func thursday(realNow: Date = Date()) -> Date { Week.at(Week.sunday(after: realNow), -3, 10, 30) }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { Week.at(sunday, day, hour, minute) }
    private func day(_ offset: Int) -> String { Week.day(at(offset, 12)) }

    var everything: Signals {
        var s = Signals()
        s.messages = messages(in: "Sam")
        s.sleep = sleep; s.journal = journal; s.notes = notes; s.calendar = calendar
        s.playlists = playlists; s.places = places; s.people = people; s.helps = helps
        return s
    }

    /// Ids match the choices on the Helps screen.
    var helps: [Help] {
        [Help(id: "person-p-maya", title: "Maya", detail: "Easy to be around", kind: "person"),
         Help(id: "place-pl-lands-end", title: "Watching the sunset", detail: "Out at Lands End, by the water", kind: "place"),
         Help(id: "music-m-slow", title: "Slow songs", detail: "Not the ones with Sam", kind: "music"),
         Help(id: "food-pl-little-lime", title: "Thai food", detail: "Pad see ew, extra lime", kind: "food"),
         Help(id: "space", title: "Being left alone sometimes", detail: "No check-ins on those nights", kind: "space")]
    }
    var people: [Person] {
        [Person(id: "p-maya", name: "Maya", relation: "Friend since college", trusted: true, lastSeen: day(-61)),
         Person(id: "p-mom", name: "Mom", relation: "Mother", trusted: true, lastSeen: day(-24)),
         Person(id: "p-sam", name: "Sam", relation: "Ex", trusted: false, lastSeen: day(-33)),
         Person(id: "p-dev", name: "Dev", relation: "Works with me", trusted: false, lastSeen: day(-4))]
    }
    var places: [Place] {
        [Place(id: "pl-lands-end", name: "Lands End", kind: "viewpoint", lat: 37.7799, lon: -122.5116, driveMinutes: 6, walkMinutes: 16),
         Place(id: "pl-ocean-beach", name: "Ocean Beach", kind: "beach", lat: 37.7694, lon: -122.5115, driveMinutes: 7, walkMinutes: 21),
         Place(id: "pl-twin-peaks", name: "Twin Peaks", kind: "viewpoint", lat: 37.7544, lon: -122.4477, driveMinutes: 21, walkMinutes: 98),
         Place(id: "pl-little-lime", name: "Little Lime Thai", kind: "restaurant", lat: 37.7764, lon: -122.4945, driveMinutes: 3, walkMinutes: 6)]
    }
    var playlists: [Playlist] {
        [Playlist(id: "m-us", name: "sunday sauce", sharedWith: "Sam", songs: ["Garlic & Gold", "Your Side of the Couch", "Marigold Street", "Two Forks", "Kitchen Light"]),
         Playlist(id: "m-slow", name: "slow walk home", sharedWith: nil, songs: ["Paper Lanterns", "Low Tide", "Eleven Miles of Fog", "Soft Landing", "Blue Hour Radio", "Leave the Window Open"])]
    }

    var sleep: [SleepNight] {
        // 35 nights ending last night. Index 0 is 38 days before the coming Sunday.
        let usual = [7.1, 6.8, 7.4, 7.0, 6.6, 5.8, 7.2, 6.9, 7.3, 6.7, 7.5, 7.0, 6.4, 7.1, 7.6, 6.9, 7.2, 6.8, 7.0, 7.4, 6.6, 7.3, 7.1, 6.9, 7.7, 6.5, 7.0, 7.2, 6.8, 7.4, 7.1, 6.9, 7.3, 7.0, 6.7]
        // Sundays are the worst. Other nights go badly too, last night among them.
        let short = [-28: 3.9, -21: 3.6, -14: 4.1, -12: 4.7, -9: 4.6, -7: 3.5, -4: 3.8]
        return usual.enumerated().map { i, h in SleepNight(day: day(i - 38), hours: short[i - 38] ?? h) }
    }

    var journal: [JournalEntry] {
        [(-37, 21, 40, "Got the lead on the onboarding project. Called Mom from the bus and she screamed. Good day."),
         (-32, 22, 15, "So that's it, then. Sam took the big blue bowl and the good knife. I kept the plant. I don't know why I keep thinking about the bowl."),
         (-25, 20, 50, "Ran the long way through the park. Legs hurt, head quiet."),
         (-21, 22, 35, "I laid out two plates before I caught myself. Put one back. Ate cereal standing up."),
         (-16, 21, 5, "Dev made me laugh so hard in standup I had to turn my camera off. Forgot I could do that."),
         (-10, 19, 30, "Walked out to the water after work with my headphones in. Didn't fix anything but I could breathe. Should do that more."),
         (-7, 21, 50, "The apartment gets so loud when it's quiet. It's 7 and there's nowhere I have to be and nobody asking what we're eating."),
         (-5, 22, 40, "Deadline moved up again. I said yes to everything and then sat in the stairwell for ten minutes.")]
            .enumerated().map { i, e in JournalEntry(id: "j\(i + 1)", at: at(e.0, e.1, e.2), text: e.3) }
    }
    var notes: [JournalEntry] {
        [(-45, 12, 20, "Sauce: 2 cans san marzano, whole onion, butter not oil. Sam says more salt. Sam is wrong."),
         (-29, 18, 5, "Return Sam's key. Get spare from Mrs. Ortiz. Cancel the shared streaming thing."),
         (-18, 13, 10, "Things to do with a free evening: pottery class? library? call Maya back!!"),
         (-9, 9, 0, "Groceries: rice noodles, limes, eggs, coffee, something green"),
         (-5, 8, 45, "Q1 plan: 3 bets, 1 page each. Ask Dev about numbers.")]
            .enumerated().map { i, e in JournalEntry(id: "n\(i + 1)", at: at(e.0, e.1, e.2), text: e.3) }
    }

    var calendar: [CalendarEvent] {
        var out: [CalendarEvent] = []
        func add(_ d: Int, _ h: Int, _ m: Int, _ minutes: Int, _ title: String) {
            let start = at(d, h, m), p = Week.calendar.dateComponents([.month, .day], from: start)
            // Nobody books work meetings on these.
            if title != "Dinner with Sam", [[12, 24], [12, 25], [1, 1]].contains([p.month!, p.day!]) { return }
            out.append(CalendarEvent(id: "c\(out.count + 1)", start: start, end: start.addingTimeInterval(Double(minutes) * 60), title: title))
        }
        for week in -9 ... 0 {
            let s = week * 7
            if week <= -5 { add(s, 19, 0, 120, "Dinner with Sam") }
            add(s + 1, 9, 30, 30, "Team standup")
            add(s + 2, 11, 0, 45, "1:1 with Dev")
            add(s + 3, 14, 0, 60, "Design review")
            add(s + 4, 9, 30, 30, "Team standup")
            if week % 2 == 0 { add(s + 5, 16, 0, 60, "Sprint demo") }
        }
        add(-61, 18, 30, 120, "Tacos with Maya")
        add(-46, 13, 0, 60, "Dentist")
        add(-37, 15, 0, 30, "Onboarding project kickoff")
        add(-24, 12, 0, 120, "Lunch with Mom")
        add(-19, 18, 0, 60, "Yoga")
        add(-12, 18, 0, 60, "Yoga")
        add(-9, 19, 30, 120, "Work drinks")
        add(-2, 12, 30, 60, "Lunch with Dev")
        return out.sorted { $0.start < $1.start }
    }

    // MARK: Messages

    /// One sitting of texting. Lines start with ">" (Riya) or "<" (the other person).
    private typealias Talk = (day: Int, hour: Int, minute: Int, lines: String)

    /// Several chats, in the order they happened.
    /// The sample moment: up late, chatting with friends, and a name comes up.
    var moment: (messages: [Message], pulse: [Pulse]) {
        func ago(_ m: Double) -> Date { now.addingTimeInterval(-m * 60) }
        return ([Message(id: "live1", at: ago(7), chat: "Friends group", fromMe: false, text: "ok who is still awake"),
                 Message(id: "live2", at: ago(5), chat: "Friends group", fromMe: true, text: "me. unfortunately"),
                 Message(id: "live3", at: ago(2), chat: "Friends group", fromMe: false, text: "also heads up, Sam is coming saturday. is that ok?")],
                [Pulse(at: ago(30), rate: 63, usual: 62), Pulse(at: ago(1), rate: 98, usual: 62)])
    }

    func messages(in chats: [String]) -> [Message] { chats.flatMap { messages(in: $0) }.sorted { $0.at < $1.at } }

    func messages(in chat: String) -> [Message] {
        let talks: [Talk]
        switch chat {
        case "Sam": talks = Self.sam
        case "Maya": talks = Self.maya
        case "Mom": talks = Self.mom
        default: talks = Self.friends
        }
        var out: [Message] = []
        let gaps = [0, 1, 1, 3, 0, 2, 6, 1, 0, 4, 2, 1, 11, 0, 1, 3]
        for talk in talks.sorted(by: { ($0.day, $0.hour) < ($1.day, $1.hour) }) {
            var t = at(talk.day, talk.hour, talk.minute)
            for (i, raw) in talk.lines.split(separator: "\n").enumerated() {
                if i > 0 { t = t.addingTimeInterval(Double(gaps[(out.count + i) % gaps.count]) * 60 + Double((out.count * 17) % 50) + 5) }
                out.append(Message(id: "\(chat.prefix(3).lowercased())\(out.count + 1)", at: t, chat: chat,
                                   fromMe: raw.hasPrefix(">"), text: raw.dropFirst().trimmingCharacters(in: .whitespaces)))
            }
        }
        return out.filter { $0.at <= now }
    }

    private static let sam: [Talk] = [
        (-63, 17, 10, """
        <leaving work now
        <do we need anything
        >basil. and the good parmesan not the shaker
        <the shaker is a classic
        >sam
        <ok ok good parmesan
        >also wine if you see the one with the fox
        <fox acquired
        """),
        (-60, 12, 32, """
        >just saw a dog wearing rain boots
        <all four??
        >ALL FOUR
        <today is saved
        >he hated it so much
        """),
        (-58, 20, 4, """
        <did you eat
        >define eat
        <riya
        >i had pretzels
        <im making you eggs when i get there
        >ok but the soft kind
        <obviously the soft kind
        """),
        (-56, 16, 45, """
        >what are we making tonight
        <i vote the lemon thing
        >we made the lemon thing last week
        <and it was great last week
        >fine. lemon thing. 7?
        <7
        >bring your big pan mine is still weird
        """),
        (-54, 9, 12, """
        <good luck with the presentation
        <you know this stuff cold
        >my hands are freezing does that count
        <counts
        >ok going in
        >IT WENT FINE
        <told you
        """),
        (-52, 22, 18, """
        <you up?
        >barely
        <the show is out, i didnt start without you
        >thats love
        <thats restraint
        >tomorrow?
        <tomorrow
        """),
        (-49, 15, 20, """
        <how many cans of tomatoes is too many
        >how many do you have
        <nine
        >thats not a sauce thats a hobby
        <7 still ok? running behind
        >yep ill start the onion
        <save me the wooden spoon
        >its always yours
        """),
        (-47, 13, 1, """
        >can you grab my package from the lobby
        <which one is yours
        >the one with my name on it
        <bold
        <got it
        >thank youuu
        """),
        (-45, 18, 40, """
        <running late again sorry
        >how late
        <like 8
        >its ok
        <you sure
        >yeah. food will be cold but yeah
        <ill make it up to you
        """),
        (-42, 17, 2, """
        <what can i bring
        >just you. and bread
        <the seeded one?
        >the seeded one
        <im at the store they only have the round one
        >round is fine
        <round it is. see you at 7
        >doors open
        """),
        (-40, 12, 15, """
        >did you call your sister back
        <not yet
        >sam its been a week
        <i know i know
        >just text her a heart or something
        <ok done
        >proud of you
        """),
        (-38, 21, 33, """
        <long day. going to crash at mine tonight
        >ok
        >everything alright?
        <yeah just tired
        >want me to call
        <tomorrow maybe
        >ok sleep well
        """),
        (-37, 18, 12, """
        >GUESS WHO IS LEADING ONBOARDING
        <no way
        >yes way
        <riya thats huge
        >im buying myself the expensive ice cream
        <you should
        """),
        (-35, 16, 30, """
        >still on for 7?
        <yes. can we talk a bit after we eat
        >thats ominous
        <its not. i just want to talk
        >ok
        >im making the sauce
        <ill bring bread
        """),
        (-34, 8, 40, """
        <did you sleep
        >some
        <me neither
        >i keep going over what you said
        <i know. im sorry
        >can we do tuesday
        <tuesday
        """),
        (-33, 23, 2, """
        <home safe?
        >yeah
        <im really sorry riya
        >i know
        >me too
        """),
        (-32, 12, 10, """
        <when is a good time to get my stuff
        >im out till 6 so before that
        <ok. ill leave the key with mrs ortiz
        >the bowl is yours take it
        <you sure
        >its yours sam
        <ok
        """),
        (-30, 10, 25, """
        <i think i have your charger
        >keep it
        <there is also a green scarf
        >thats my moms
        <ill drop it off
        >just leave it with mrs ortiz
        <ok
        """),
        (-28, 23, 41, """
        >made the sauce and there is so much of it
        >i dont know how to cook for one
        """),
        (-27, 10, 5, """
        <hey. saw this just now
        <freeze some?
        >yeah
        >sorry for the late text
        <no its ok
        """),
        (-23, 13, 30, """
        <did the internet bill switch over to you
        >yep all done
        <ok thanks for doing that
        >sure
        """),
        (-21, 24, 24, """
        >are you awake
        >i heard that song from the car and now i cant sleep
        >ignore this
        """),
        (-20, 9, 48, """
        <hey, was asleep. you ok?
        >yeah im fine. sorry
        <ok. take care of yourself
        """),
        (-15, 17, 55, """
        <a letter came here for you, looks like dmv
        >ugh. can you forward it
        <yep
        >thanks
        """),
        (-14, 23, 37, """
        >its so quiet here
        >i miss you. you dont have to answer
        """),
        (-13, 12, 20, """
        <i saw this. i dont really know what to say
        <hope your week is ok
        >its ok. you too
        """),
        (-7, 24, 52, """
        >do you still make the lemon thing
        >i dont know why im asking
        >goodnight sam
        """),
        (-6, 11, 14, """
        <hey. i think maybe we should give it some space
        >yeah. youre right
        """),
    ] + ordinary

    /// Everyday back and forth while they were together.
    private static let ordinary: [Talk] = [
        (-62, 8, 20, """
        <your alarm went off four times
        >five is the charm
        <have a good day
        >you too
        """),
        (-59, 18, 22, """
        >bus is stuck behind a parade??
        <what parade
        >unclear. there are tubas
        <stay there and report back
        >tuba count is 6
        """),
        (-57, 11, 45, """
        <lunch near your office?
        >yes pls
        <12:30 at the corner place
        >order me the soup if i am late
        <you will be late
        """),
        (-55, 7, 58, """
        >you left your badge here
        <noooo
        >i can drop it off
        <you are the best person
        >i know
        """),
        (-51, 19, 5, """
        >yoga was a mistake
        <what hurts
        >the concept of legs
        <bath?
        >bath
        """),
        (-48, 14, 12, """
        <do you want the window seat or aisle for december
        >window
        <figured
        >why did you ask then
        <manners
        """),
        (-44, 12, 50, """
        >mrs ortiz gave us lemons
        <how many
        >a frightening amount
        <lemon thing forever
        """),
    ]

    private static let maya: [Talk] = [
        (-62, 20, 10, """
        <tacos tmrw???
        >YES
        <630, the loud place
        >i love the loud place
        """),
        (-60, 9, 40, """
        <my stomach hurts from laughing still
        >the waiter was so done with us
        <again soon ok
        >again soon
        """),
        (-31, 19, 20, """
        <heard about you and sam. im so sorry
        <im here whenever. no need to be fun
        >thank you. im ok i think
        <you dont have to be ok
        """),
        (-22, 13, 5, """
        <thinking of you! coffee this week?
        >this week is a lot, next week?
        <any time. i mean it
        """),
        (-12, 18, 45, """
        <saw a dog in rain boots and thought of you
        >omg
        >i owe you a call
        <no owing. just call when you want
        """),
    ]
    private static let mom: [Talk] = [
        (-37, 18, 30, """
        >I got the project!!
        <I am telling everyone in this building
        >mom no
        <Too late
        """),
        (-24, 9, 15, """
        <12 today? I will bring the scarf
        >yes see you there
        <Wear a jacket
        """),
        (-9, 8, 5, """
        <Are you eating
        >yes mom
        <Real food
        >mostly
        """),
    ]
    private static let friends: [Talk] = [
        (-16, 12, 28, """
        <trivia thursday, who is in
        >me if i can be the sports person
        <you have never been the sports person
        """),
        (-9, 17, 40, """
        <drinks at 7:30, dev is buying apparently
        >screenshotting this
        <i did not agree to this
        """),
        (-4, 15, 10, """
        <who has the cabin photos
        >me, sending now
        <lifesaver
        """),
    ]
}
