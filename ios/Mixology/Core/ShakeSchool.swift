import Foundation

// MARK: - Curriculum

/// How a lesson is practised on camera.
enum ShakeStyle: String, Codable, Hashable {
    /// One shaker, both hands on it: the tin's up-and-down strokes are counted.
    case single
    /// One tin in each hand, left up as right comes down.
    case alternating
    /// One tin in each hand, both moving together.
    case matched
    /// No stroke counting: tick off each step (grip, breaking the seal, straining).
    case drill
}

struct ShakeCue: Hashable {
    /// Seconds into the lesson clip where this cue is shown.
    var at: Double
    var text: String
}

struct ShakeLesson: Identifiable, Hashable {
    let id: String
    let unitID: String
    let title: String
    let blurb: String
    let minutes: Int
    let xp: Int
    let style: ShakeStyle
    /// Strokes to finish the practice round (0 for drills).
    let strokes: Int
    /// Target strokes per second, counted across both tins.
    let tempo: Double
    /// Paced lessons want a steady beat near `tempo`; unpaced ones just need to be at least that fast.
    let paced: Bool
    let cues: [ShakeCue]
    /// What Hope says when the lesson opens.
    let hope: String
}

struct ShakeUnit: Identifiable, Hashable {
    let id: String
    let number: Int
    let title: String
    let lessons: [ShakeLesson]
}

enum ShakeCurriculum {
    static let units: [ShakeUnit] = [
        ShakeUnit(id: "foundations", number: 1, title: "Foundations", lessons: [
            ShakeLesson(id: "f-1", unitID: "foundations", title: "Grip and stance",
                        blurb: "Seal the tins, hands on both ends, elbows in.", minutes: 2, xp: 10,
                        style: .drill, strokes: 0, tempo: 0, paced: false,
                        cues: [.init(at: 0, text: "Seat the small tin in the big tin at a slight angle"),
                               .init(at: 1.5, text: "Tap it down to seal"),
                               .init(at: 3, text: "Small tin towards you, one hand capping each end"),
                               .init(at: 4, text: "Elbows in, tin at shoulder height")],
                        hope: "Let's start with the grip. A good seal and both hands on the ends, and nothing leaks."),
            ShakeLesson(id: "f-2", unitID: "foundations", title: "The basic shake",
                        blurb: "Long, even strokes over the shoulder. Ten seconds.", minutes: 3, xp: 15,
                        style: .single, strokes: 12, tempo: 2, paced: true,
                        cues: [.init(at: 0, text: "Tin over your shoulder, small tin towards you"),
                               .init(at: 1.5, text: "Long strokes, out and back"),
                               .init(at: 3, text: "Snap at each end so the ice travels the full tin")],
                        hope: "Now the basic shake. Long, even strokes over your shoulder, and keep it on the beat."),
            ShakeLesson(id: "f-3", unitID: "foundations", title: "Dry shake",
                        blurb: "No ice first to build the foam, then shake again with ice.", minutes: 3, xp: 15,
                        style: .single, strokes: 16, tempo: 2.5, paced: true,
                        cues: [.init(at: 0, text: "Seal the tins with no ice"),
                               .init(at: 1.5, text: "Shake hard to whip the egg white"),
                               .init(at: 3, text: "Open, add ice, seal and shake again")],
                        hope: "Dry shake. No ice first so the foam builds, then ice and shake again."),
        ]),
        ShakeUnit(id: "one", number: 2, title: "One shaker", lessons: [
            ShakeLesson(id: "one-1", unitID: "one", title: "Short hard shake",
                        blurb: "Five hard seconds for a cold, bright drink.", minutes: 3, xp: 20,
                        style: .single, strokes: 12, tempo: 3, paced: false,
                        cues: [.init(at: 0, text: "Full tin of ice, sealed tight"),
                               .init(at: 1.5, text: "Drive it hard over the shoulder"),
                               .init(at: 3, text: "Fast and powerful for five seconds")],
                        hope: "Short and hard. Drive the tin and snap it, as fast as you can keep it clean."),
            ShakeLesson(id: "one-2", unitID: "one", title: "Whip shake",
                        blurb: "A few pellets of ice, fast and short, for a light mix.", minutes: 3, xp: 20,
                        style: .single, strokes: 14, tempo: 3.5, paced: false,
                        cues: [.init(at: 0, text: "Two or three pellets of ice"),
                               .init(at: 1.5, text: "Short, tight strokes close to the chest"),
                               .init(at: 3, text: "Fast until the tin frosts")],
                        hope: "Whip shake. Just a few pellets, short and quick, close to your chest."),
            ShakeLesson(id: "one-3", unitID: "one", title: "Seal, break, double strain",
                        blurb: "Crack the seal one-handed, then fine strain.", minutes: 2, xp: 20,
                        style: .drill, strokes: 0, tempo: 0, paced: false,
                        cues: [.init(at: 0, text: "Big tin in your weak hand, small tin up"),
                               .init(at: 1.5, text: "Strike the big tin with the heel of your hand where the tins meet"),
                               .init(at: 3, text: "Lift off the small tin"),
                               .init(at: 4, text: "Hawthorne strainer on the tin, fine strainer over the glass")],
                        hope: "Breaking the seal is all in the heel of your hand. Strike where the tins meet, then double strain."),
        ]),
        ShakeUnit(id: "two", number: 3, title: "Two shakers", lessons: [
            ShakeLesson(id: "two-1", unitID: "two", title: "Two-tin rhythm",
                        blurb: "One tin in each hand, alternating strokes on a steady beat.", minutes: 4, xp: 20,
                        style: .alternating, strokes: 12, tempo: 2, paced: true,
                        cues: [.init(at: 0, text: "Seal both tins, one in each hand"),
                               .init(at: 2, text: "Left up as right comes down"),
                               .init(at: 4, text: "Snap at the top of each stroke")],
                        hope: "Two tins now. Left goes up as right comes down. Find the beat and stay on it."),
            ShakeLesson(id: "two-2", unitID: "two", title: "Matched pair",
                        blurb: "Both tins together, same arc, same snap.", minutes: 4, xp: 25,
                        style: .matched, strokes: 12, tempo: 1.5, paced: true,
                        cues: [.init(at: 0, text: "One tin in each hand at shoulder height"),
                               .init(at: 2, text: "Both tins move together"),
                               .init(at: 4, text: "Same height, same snap at the top")],
                        hope: "Matched pair. Both tins move together, like one big shake."),
            ShakeLesson(id: "two-3", unitID: "two", title: "Two-drink ticket",
                        blurb: "Build and shake two drinks against the clock.", minutes: 5, xp: 30,
                        style: .matched, strokes: 20, tempo: 2, paced: true,
                        cues: [.init(at: 0, text: "Build both drinks side by side"),
                               .init(at: 2, text: "Seal both tins"),
                               .init(at: 3, text: "Shake together, then strain both")],
                        hope: "A two-drink ticket. Build both, seal both, and shake them together."),
        ]),
    ]

    static let all: [ShakeLesson] = units.flatMap(\.lessons)

    static func lesson(_ id: String) -> ShakeLesson? { all.first { $0.id == id } }
    static func unit(_ id: String) -> ShakeUnit? { units.first { $0.id == id } }

    static func next(after id: String) -> ShakeLesson? {
        guard let i = all.firstIndex(where: { $0.id == id }), i + 1 < all.count else { return nil }
        return all[i + 1]
    }
}

// MARK: - Progress (stars, XP, streak, daily goal)

struct ShakeReward: Equatable {
    var xp: Int
    var stars: Int
    var bestStars: Int
    var improved: Bool
    var streak: Int
    var todayCount: Int
    var goalMetNow: Bool
    var unlocked: String?
}

struct ShakeProgress: Codable, Equatable {
    var stars: [String: Int] = [:]
    var xp = 0
    var streak = 0
    var lastDay: String?
    var todayDay: String?
    var todayCount = 0

    static let dailyGoal = 3

    enum Status: Equatable { case done(Int), current, locked }

    /// Lessons unlock in order: each one opens when the one before has at least one star.
    func status(of lessonID: String) -> Status {
        if let s = stars[lessonID], s > 0 { return .done(s) }
        return current?.id == lessonID ? .current : .locked
    }

    var current: ShakeLesson? { ShakeCurriculum.all.first { (stars[$0.id] ?? 0) == 0 } }

    var finishedCount: Int { stars.values.filter { $0 > 0 }.count }
    var totalStars: Int { stars.values.reduce(0, +) }

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    func lessonsToday(_ date: Date = Date(), calendar: Calendar = .current) -> Int {
        todayDay == Self.dayKey(date, calendar: calendar) ? todayCount : 0
    }

    /// The streak as it stands today: it lapses once a whole day passes without a lesson.
    func liveStreak(_ date: Date = Date(), calendar: Calendar = .current) -> Int {
        guard let last = lastDay else { return 0 }
        let today = Self.dayKey(date, calendar: calendar)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: date).map { Self.dayKey($0, calendar: calendar) }
        return last == today || last == yesterday ? streak : 0
    }

    /// Records a finished practice round. Zero stars counts as not finished.
    @discardableResult
    mutating func record(_ lesson: ShakeLesson, stars earned: Int, on date: Date = Date(), calendar: Calendar = .current) -> ShakeReward {
        let earned = max(0, min(3, earned))
        let before = stars[lesson.id] ?? 0
        let today = Self.dayKey(date, calendar: calendar)
        guard earned > 0 else {
            return ShakeReward(xp: 0, stars: 0, bestStars: before, improved: false, streak: liveStreak(date, calendar: calendar),
                               todayCount: lessonsToday(date, calendar: calendar), goalMetNow: false, unlocked: nil)
        }
        let wasCurrent = current?.id == lesson.id
        var gained = before == 0 ? lesson.xp : 5
        if earned > before && before > 0 { gained += (earned - before) * 5 }
        stars[lesson.id] = max(before, earned)
        xp += gained

        if lastDay != today {
            let yesterday = calendar.date(byAdding: .day, value: -1, to: date).map { Self.dayKey($0, calendar: calendar) }
            streak = lastDay == yesterday ? streak + 1 : 1
            lastDay = today
        }
        if todayDay != today { todayDay = today; todayCount = 0 }
        todayCount += 1

        let unlocked = wasCurrent ? ShakeCurriculum.next(after: lesson.id)?.id : nil
        return ShakeReward(xp: gained, stars: earned, bestStars: stars[lesson.id] ?? earned, improved: earned > before,
                           streak: streak, todayCount: todayCount, goalMetNow: todayCount == Self.dailyGoal, unlocked: unlocked)
    }
}

// MARK: - Grading

struct StrokeTally: Equatable {
    var strokes: Int
    var onBeat: Int
    var target: Int

    static func needed(_ fraction: Double, of target: Int) -> Int { Int((Double(target) * fraction - 1e-9).rounded(.up)) }

    var stars: Int {
        guard target > 0 else { return 0 }
        if onBeat >= Self.needed(0.9, of: target) { return 3 }
        if onBeat >= Self.needed(0.7, of: target) { return 2 }
        return strokes * 2 >= target ? 1 : 0
    }

    var percentOnBeat: Int { strokes == 0 ? 0 : Int((Double(onBeat) / Double(strokes) * 100).rounded()) }

    /// "Hit 11 for the third star." or nil at three stars.
    var nextStarHint: String? {
        switch stars {
        case 3: return nil
        case 2: return "Hit \(Self.needed(0.9, of: target)) on the beat for the third star."
        default: return "Hit \(Self.needed(0.7, of: target)) on the beat for two stars."
        }
    }

    var summary: String { "\(strokes) strokes, \(onBeat) on the beat." }
}

// MARK: - Stroke counting from wrist motion

enum ShakeHand: Equatable { case left, right, both }

struct StrokeEvent: Equatable {
    var t: Double
    var hand: ShakeHand
    var onBeat: Bool
}

/// Finds strokes in one vertical position signal (centimetres, up positive): an upward crossing of the
/// recent midline with hysteresis, once the motion is big enough to be a shake.
struct StrokeDetector {
    var minAmplitude = 5.0
    private var buf: [(t: Double, y: Double)] = []
    private var sign = 0

    mutating func reset() { buf = []; sign = 0 }

    /// Returns true on the frame a new stroke is detected.
    mutating func feed(t: Double, y: Double) -> Bool {
        buf.append((t, y))
        buf.removeAll { t - $0.t > 1.2 }
        guard buf.count >= 4 else { return false }
        let ys = buf.map(\.y)
        let mid = ((ys.max() ?? 0) + (ys.min() ?? 0)) / 2
        let amplitude = (ys.max() ?? 0) - (ys.min() ?? 0)
        guard amplitude >= minAmplitude else { sign = 0; return false }
        let h = max(1.0, amplitude * 0.2)
        let s = y - mid
        var stroke = false
        if s > h && sign <= 0 { stroke = sign < 0; sign = 1 }
        else if s < -h && sign >= 0 { sign = -1 }
        return stroke
    }
}

/// Counts strokes for a lesson and judges each against the beat.
final class StrokeCounter {
    let style: ShakeStyle
    let tempo: Double
    let paced: Bool
    let target: Int
    /// How far a stroke interval may drift from the beat and still count (fraction of the beat).
    var tolerance = 0.35
    /// How close two tins' strokes must be to count as matched.
    var matchWindow = 0.22

    private(set) var events: [StrokeEvent] = []
    private var left = StrokeDetector(), right = StrokeDetector(), tin = StrokeDetector()
    private var pending: (t: Double, hand: ShakeHand)?

    init(style: ShakeStyle, tempo: Double, paced: Bool, target: Int) {
        self.style = style
        self.tempo = tempo
        self.paced = paced
        self.target = target
    }

    convenience init(lesson: ShakeLesson) {
        self.init(style: lesson.style, tempo: lesson.tempo, paced: lesson.paced, target: lesson.strokes)
    }

    var tally: StrokeTally { StrokeTally(strokes: events.count, onBeat: events.filter(\.onBeat).count, target: target) }
    var finished: Bool { events.count >= target && target > 0 }

    func reset() { events = []; left.reset(); right.reset(); tin.reset(); pending = nil }

    /// Feed one frame of wrist heights (cm, up positive; nil when a wrist isn't visible).
    /// Returns any strokes counted on this frame.
    @discardableResult
    func feed(t: Double, left l: Double?, right r: Double?) -> [StrokeEvent] {
        guard !finished else { return [] }
        var out: [StrokeEvent] = []
        switch style {
        case .drill:
            return []
        case .single:
            let y: Double? = (l != nil && r != nil) ? (l! + r!) / 2 : (l ?? r)
            if let y, tin.feed(t: t, y: y) { out.append(add(t: t, hand: .both)) }
        case .alternating:
            if let l, left.feed(t: t, y: l) { out.append(add(t: t, hand: .left)) }
            if let r, right.feed(t: t, y: r) { out.append(add(t: t, hand: .right)) }
        case .matched:
            if let p = pending, t - p.t > matchWindow {
                out.append(add(t: p.t, hand: p.hand, forceOff: true))
                pending = nil
            }
            var hits: [ShakeHand] = []
            if let l, left.feed(t: t, y: l) { hits.append(.left) }
            if let r, right.feed(t: t, y: r) { hits.append(.right) }
            if hits.count == 2 {
                if let p = pending { out.append(add(t: p.t, hand: p.hand, forceOff: true)); pending = nil }
                out.append(add(t: t, hand: .both))
            } else if let h = hits.first {
                if let p = pending, p.hand != h {
                    pending = nil
                    out.append(add(t: t, hand: .both))
                } else {
                    if let p = pending { out.append(add(t: p.t, hand: p.hand, forceOff: true)) }
                    pending = (t, h)
                }
            }
        }
        return out
    }

    private func add(t: Double, hand: ShakeHand, forceOff: Bool = false) -> StrokeEvent {
        let prev = events.last
        var ok = !forceOff
        if ok, let prev {
            let dt = t - prev.t
            let beat = 1 / max(tempo, 0.1)
            if paced {
                ok = abs(dt / beat - 1) <= tolerance
            } else {
                ok = dt <= beat * (1 + tolerance) && dt >= beat * 0.4
            }
            if style == .alternating && hand == prev.hand { ok = false }
        }
        let e = StrokeEvent(t: t, hand: hand, onBeat: ok)
        if events.count < target { events.append(e) }
        return e
    }
}
