import XCTest
@testable import Mixology

final class HouseBookTests: XCTestCase {
    func testBookHasEveryDrinkWithUniqueIDs() {
        XCTAssertEqual(HouseBook.drinks.count, 15)
        XCTAssertEqual(Set(HouseBook.drinks.map(\.id)).count, 15)
        XCTAssertEqual(HouseBook.drinks.filter { $0.flight != nil }.count, 4)
        for d in HouseBook.drinks {
            XCTAssertFalse(d.ingredients.isEmpty, d.name)
            XCTAssertFalse(d.steps.isEmpty, d.name)
            XCTAssertFalse(d.glass.isEmpty, d.name)
            XCTAssertFalse(d.ice.isEmpty, d.name)
            XCTAssertEqual(d.photo, "drink-" + d.id, d.name)
        }
    }

    func testEmeraldIslandMatchesTheBook() {
        let d = HouseBook.drink("emerald-island")!
        let amounts = Dictionary(uniqueKeysWithValues: d.ingredients.map { ($0.item, $0.amount) })
        XCTAssertEqual(amounts["Mt. Gay Silver Rum"], "1.5 oz")
        XCTAssertEqual(amounts["Vanilla Syrup"], "1 oz")
        XCTAssertEqual(amounts["Coco Real"], "1 oz")
        XCTAssertEqual(amounts["Coconut Milk"], "1 oz")
    }

    func testOuncesParseAndConvert() {
        let i = HouseIngredient(amount: ".75 oz", item: "Lime")
        XCTAssertEqual(i.ounces, 0.75)
        XCTAssertEqual(i.ml, 22.18, accuracy: 0.01)
        XCTAssertTrue(i.pourable)
        XCTAssertNil(HouseIngredient(amount: "2 dashes", item: "Bitters").ounces)
        XCTAssertEqual(HouseIngredient(amount: "1.5 oz", item: "Tequila").ml, 44.36, accuracy: 0.01)
    }

    func testSpokenAmounts() {
        XCTAssertEqual(SpokenAmount.say(".75 oz"), "three quarters of an ounce")
        XCTAssertTrue(SpokenAmount.say("1.5 oz").contains("one and a half"))
    }

    func testEveryDrinkBecomesAGuidedRecipe() {
        for d in HouseBook.drinks {
            let r = d.recipe()
            XCTAssertEqual(r.id, "house-" + d.id)
            XCTAssertFalse(r.steps.isEmpty, d.name)
            let pourable = d.ingredients.filter(\.pourable).count
            XCTAssertEqual(r.steps.filter { $0.kind == .pour }.count, pourable, d.name)
            for s in r.steps where s.kind == .pour {
                XCTAssertNotNil(s.display)
                XCTAssertTrue(s.shortLabel.contains("oz"), s.shortLabel)
                XCTAssertGreaterThan(s.ml, 0)
            }
        }
    }

    func testOldSavedStepsStillDecode() throws {
        let json = #"{"id":"\#(UUID().uuidString)","kind":"pour","ingredient":"Gin","ml":50,"seconds":0,"text":""}"#
        let s = try JSONDecoder().decode(RecipeStep.self, from: Data(json.utf8))
        XCTAssertNil(s.display)
        XCTAssertEqual(s.shortLabel, "1.75 oz Gin") // old ml steps now read in ounces
    }

    func testQuizQuestionsAreWellFormed() {
        for d in HouseBook.drinks {
            for seed in UInt64(1)...UInt64(12) {
                let qs = QuizMaker.questions(for: d, count: 3, seed: seed)
                XCTAssertFalse(qs.isEmpty, d.name)
                for q in qs {
                    XCTAssertGreaterThanOrEqual(q.choices.count, 3, q.prompt)
                    XCTAssertEqual(Set(q.choices).count, q.choices.count, q.prompt)
                    XCTAssertTrue(q.choices.indices.contains(q.answer))
                }
            }
        }
    }

    func testAmountQuestionHasTheBookAnswer() {
        let d = HouseBook.drinks[0]
        var rng = SeededRandom(seed: 7)
        let q = QuizMaker.make(.amount, d, HouseBook.drinks, &rng)!
        let item = d.ingredients.first { q.prompt.contains($0.item) }!
        XCTAssertEqual(q.correctText, item.amount)
    }

    func testQuizIsDeterministicForASeed() {
        let d = HouseBook.drinks[3]
        XCTAssertEqual(QuizMaker.questions(for: d, seed: 42), QuizMaker.questions(for: d, seed: 42))
    }

    func testScrambledStepsAreAPermutation() {
        for d in HouseBook.drinks where d.steps.count > 1 {
            let s = QuizMaker.scrambledSteps(d, seed: 3)
            XCTAssertEqual(s.sorted(), d.steps.sorted())
            if Set(d.steps).count == d.steps.count { XCTAssertNotEqual(s, d.steps) }
        }
    }

    func testDeckClimbsAndResets() {
        var deck = MemoryDeck()
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(deck.due(["a", "b"], now: t0), ["a", "b"])
        for n in 0..<4 { deck.record("a", correct: true, now: t0.addingTimeInterval(Double(n))) }
        XCTAssertTrue(deck.isMemorised("a"))
        XCTAssertEqual(deck.due(["a", "b"], now: t0.addingTimeInterval(10)), ["b"])
        XCTAssertEqual(deck.due(["a", "b"], now: t0.addingTimeInterval(86400 + 10)), ["b", "a"])
        deck.record("a", correct: false, now: t0)
        XCTAssertEqual(deck.card("a").box, 0)
        XCTAssertFalse(deck.isMemorised("a"))
        XCTAssertEqual(deck.memorisedCount(["a", "b"]), 0)
    }

    func testDeckRoundTripsThroughJSON() throws {
        var deck = MemoryDeck()
        deck.record("black-door", correct: true)
        let back = try JSONDecoder().decode(MemoryDeck.self, from: JSONEncoder().encode(deck))
        XCTAssertEqual(back, deck)
    }

    func testPassRule() {
        XCTAssertTrue(MemoryDeck.passed(selfGrade: true, right: 2, of: 3))
        XCTAssertFalse(MemoryDeck.passed(selfGrade: true, right: 1, of: 3))
        XCTAssertFalse(MemoryDeck.passed(selfGrade: false, right: 3, of: 3))
    }
}
