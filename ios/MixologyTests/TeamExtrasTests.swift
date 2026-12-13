import XCTest
@testable import Mixology

final class TeamExtrasTests: XCTestCase {
    private func member(_ name: String, key: String, me: Bool = false, seen: Bool? = nil) -> TeamStore.Member {
        TeamStore.Member(key: key, name: name, role: me ? "lead" : "member", is_me: me, seen_latest: seen)
    }

    private func change(_ id: String, mine: Bool, hoursAgo: Double) -> TeamChange {
        let f = ISO8601DateFormatter()
        return TeamChange(id: id, drink_id: "black-door", drink_name: "The Black Door", version: 2, author_name: "T. St. John",
                          note: "", changes: [], spec: DrinkSpec(HouseBook.drinks[0]),
                          created_at: f.string(from: Date(timeIntervalSinceNow: -hoursAgo * 3600)), mine: mine)
    }

    private func state(_ members: [TeamStore.Member], _ changes: [TeamChange], lead: Bool = true) -> TeamStore.State {
        TeamStore.State(team: .init(id: "t1", code: "BDH-7Q2", name: "The Black Door"),
                        me: .init(name: "T. St. John", role: lead ? "lead" : "member"), members: members, changes: changes)
    }

    func testJoinedAndSeen() {
        let c = change("c1", mine: true, hoursAgo: 1)
        let old = state([member("T. St. John", key: "me", me: true), member("Marcus", key: "m", seen: false)], [c])
        let new = state([member("T. St. John", key: "me", me: true), member("Marcus", key: "m", seen: true),
                         member("Ana", key: "a", seen: false)], [c])
        var done = Set<String>()
        let e = LeadAlerts.events(old: old, new: new, now: Date(), behindDone: &done)
        XCTAssertEqual(Set(e.map(\.kind)), [.joined, .seen])
        XCTAssertTrue(e.contains { $0.kind == .seen && $0.body.contains("Marcus") && $0.body.contains("1 of 2") })
        XCTAssertTrue(e.contains { $0.kind == .joined && $0.name == "Ana" })
    }

    func testBehindOnlyOnceAndOnlyAfter12Hours() {
        let fresh = change("c1", mine: true, hoursAgo: 2)
        let members = [member("T. St. John", key: "me", me: true), member("Liam Carter", key: "l", seen: false)]
        var done = Set<String>()
        XCTAssertTrue(LeadAlerts.events(old: state(members, [fresh]), new: state(members, [fresh]), now: Date(), behindDone: &done).isEmpty)
        let old = change("c2", mine: true, hoursAgo: 13)
        let first = LeadAlerts.events(old: state(members, [old]), new: state(members, [old]), now: Date(), behindDone: &done)
        XCTAssertEqual(first.map(\.kind), [.behind])
        XCTAssertTrue(first[0].body.hasPrefix("Liam hasn't"))
        XCTAssertTrue(LeadAlerts.events(old: state(members, [old]), new: state(members, [old]), now: Date(), behindDone: &done).isEmpty)
    }

    func testNoLeadAlertsForMixologistsOrFirstLoad() {
        let c = change("c1", mine: true, hoursAgo: 20)
        let members = [member("Me", key: "me", me: true), member("Ana", key: "a", seen: false)]
        var done = Set<String>()
        XCTAssertTrue(LeadAlerts.events(old: state(members, [c], lead: false), new: state(members, [c], lead: false), now: Date(), behindDone: &done).isEmpty)
        XCTAssertTrue(LeadAlerts.events(old: TeamStore.State(), new: state(members, [c]), now: Date(), behindDone: &done).isEmpty)
    }

    func testLiveBookPayloadIsLenient() throws {
        let json = """
        {"version": 3, "specs": {
          "black-door": {"ingredients": [{"amount": "1 oz", "item": "Fresh Espresso"}], "glass": "Coupe", "ice": "None",
                         "garnish": "Beans", "steps": ["Shake"]},
          "broken": {"glass": 4}
        }}
        """
        let p = try JSONDecoder().decode(LiveBook.Payload.self, from: Data(json.utf8))
        XCTAssertEqual(p.version, 3)
        XCTAssertEqual(Array(p.specs.keys), ["black-door"])
        XCTAssertEqual(p.specs["black-door"]?.ingredients.first?.stage, .tin)
        XCTAssertEqual(p.specs["black-door"]?.ingredients.first?.batched, false)
    }

    func testNamesAndFingerprint() {
        XCTAssertEqual(TeamStore.names(["Liam Carter", "Jordan"]), "Liam & Jordan")
        XCTAssertEqual(TeamStore.names(["A", "B", "C"]), "3 people")
        XCTAssertEqual(TeamStore.names(["A"], count: 2), "2 people")
        XCTAssertEqual(TeamStore.fingerprint(Data([1, 2, 3])), TeamStore.fingerprint(Data([1, 2, 3])))
        XCTAssertNotEqual(TeamStore.fingerprint(Data([1, 2, 3])), TeamStore.fingerprint(Data([1, 2, 4])))
    }

    func testWidgetSnapshotRoundTrips() throws {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .secondsSince1970
        let s = WidgetSnapshot.placeholder
        let back = try dec.decode(WidgetSnapshot.self, from: enc.encode(s))
        XCTAssertEqual(back.team.count, s.team.count)
        XCTAssertEqual(back.change?.drink, "The Black Door")
    }
}

final class ClassicPhotoTests: XCTestCase {
    func testClassicsShareOnePhotoAddressAndAreNotBarScan() {
        XCTAssertEqual(RecipeBook.classics.count, 8)
        for r in RecipeBook.classics {
            XCTAssertTrue(r.isClassic)
            XCTAssertFalse(r.isBarScan)
            XCTAssertNotNil(r.look)
            XCTAssertEqual(r.photoURL, ClassicPhotos.url(for: r.id))
            XCTAssertTrue(ClassicPhotos.cacheKey(r.id).range(of: "^classic-[a-z0-9-]{2,50}$", options: .regularExpression) != nil)
        }
        XCTAssertTrue(ClassicPhotos.url(for: "daiquiri").hasSuffix("/classics/classic-daiquiri.jpg"))
    }
}
