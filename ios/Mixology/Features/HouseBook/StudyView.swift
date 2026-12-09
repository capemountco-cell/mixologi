import SwiftUI

enum StudyMode { case full, quiz }

/// One study round. Per drink: recall the spec out loud, reveal and grade yourself, answer a few
/// recall questions, then put the build in order. Results feed the spaced-repetition deck.
struct StudyView: View {
    let drinks: [HouseDrink]
    let mode: StudyMode

    @Environment(\.dismiss) private var dismiss
    @State private var store = MemoryStore.shared
    @State private var voice = CoachVoice()
    @State private var index = 0
    @State private var phase: Phase = .recall
    @State private var selfGrade = true
    @State private var questions: [QuizQuestion] = []
    @State private var qIndex = 0
    @State private var chosen: Int?
    @State private var right = 0
    @State private var asked = 0
    @State private var scrambled: [String] = []
    @State private var placed: [String] = []
    @State private var orderMisses = 0
    @State private var wrongTap: String?
    @State private var results: [(HouseDrink, Bool)] = []
    @State private var seed = UInt64.random(in: 1...UInt64.max / 2)
    @State private var talking: HopeTalkRequest?

    enum Phase { case recall, reveal, question, order, done }

    private var drink: HouseDrink { drinks[min(index, drinks.count - 1)] }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch phase {
                    case .recall: recall
                    case .reveal: reveal
                    case .question: question
                    case .order: order
                    case .done: summary
                    }
                }
                .padding(20)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
                .animation(.easeOut(duration: 0.25), value: phase)
            }
        }
        .background(LuxeBackground())
        .onAppear { start() }
        .fullScreenCover(item: $talking, onDismiss: { phase = .reveal }) { r in TalkToHopeView(request: r) }
        .onDisappear { voice.stop() }
    }

    // MARK: Screens

    private var topBar: some View {
        HStack {
            IconButton(symbol: "xmark", label: "Close") { dismiss() }
            Spacer()
            if phase != .done {
                Text("\(index + 1) of \(drinks.count)").capsLabel(Theme.textDim)
            }
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var recall: some View {
        VStack(alignment: .leading, spacing: 22) {
            DrinkThumb(drink: drink, size: 260).frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 6) {
                Text("Recall").capsLabel(Theme.gold)
                Text(drink.name).font(.display(40)).foregroundStyle(Theme.text)
                Text(drink.menu).font(.system(size: 15, weight: .light)).foregroundStyle(Theme.textDim)
            }
            Text("Say the full spec out loud: every ingredient and amount, the glass, the ice, how it's built and the garnish. Then check yourself.")
                .font(.system(size: 15, weight: .light)).foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
            PrimaryButton(title: "Say it to Hope", symbol: "waveform") { voice.stop(); talking = .recite(drink) }
            Button { phase = .reveal } label: {
                Text("Reveal the spec").font(.caps(12)).tracking(2.6).textCase(.uppercase)
                    .foregroundStyle(Theme.textDim).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
        }
    }

    private var reveal: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(drink.name).font(.display(34)).foregroundStyle(Theme.text)
                Spacer()
                IconButton(symbol: "speaker.wave.2", label: "Hear the spec") {
                    CoachVoice.configureAudioSession()
                    voice.say(drink.spokenSpec, priority: 3)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(drink.ingredients.enumerated()), id: \.offset) { _, i in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(i.amount).font(.system(size: 17, weight: .light, design: .serif)).foregroundStyle(Theme.gold)
                            .frame(width: 74, alignment: .leading)
                        Text(i.item).font(.system(size: 17, weight: .regular)).foregroundStyle(Theme.text)
                    }
                }
            }
            line("Glass", drink.glass)
            line("Ice", drink.ice)
            line("Build", drink.steps.enumerated().map { "\($0 + 1). \($1)" }.joined(separator: "\n"))
            line("Garnish", drink.garnish)
            Text("Did you have it all?").capsLabel(Theme.textDim).padding(.top, 6)
            HStack(spacing: 10) {
                gradeButton("Missed some", good: false)
                gradeButton("Nailed it", good: true)
            }
        }
    }

    private var question: some View {
        let q = questions[qIndex]
        return VStack(alignment: .leading, spacing: 18) {
            // The drink being drilled, so the render anchors every question.
            HStack(spacing: 14) {
                DrinkThumb(drink: drink, size: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(drink.name).font(.brand(18, .medium)).foregroundStyle(Theme.text)
                    Text(drink.style).font(.system(size: 13)).foregroundStyle(Theme.textDim).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .glass()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Question \(qIndex + 1) of \(questions.count)").capsLabel(Theme.gold)
                    Spacer()
                    Button {
                        CoachVoice.configureAudioSession()
                        voice.say(q.prompt, priority: 3)
                    } label: {
                        Label("Hear it", systemImage: "speaker.wave.2")
                            .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.gold)
                            .padding(.horizontal, 12).frame(minHeight: 36)
                            .overlay(Capsule().stroke(Theme.gold.opacity(0.34), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Hear the question")
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08))
                        Capsule().fill(Theme.gold)
                            .frame(width: g.size.width * CGFloat(qIndex + (chosen == nil ? 0 : 1)) / CGFloat(max(questions.count, 1)))
                    }
                }
                .frame(height: 3)
            }

            Text(q.prompt).font(.brand(22, .light)).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                ForEach(Array(q.choices.enumerated()), id: \.offset) { n, c in
                    Button { answer(n) } label: { choice(c, letter: n, state: choiceState(n, q)) }
                        .buttonStyle(.plain)
                        .disabled(chosen != nil)
                }
            }
            if let chosen {
                VStack(alignment: .leading, spacing: 10) {
                    Text(chosen == q.answer ? "Right · the full spec" : "It's \(q.correctText) · the full spec")
                        .capsLabel(chosen == q.answer ? Theme.gold : Theme.pink)
                    ForEach(Array(drink.ingredients.enumerated()), id: \.offset) { _, ing in
                        Text(ing.line).font(.system(size: 15)).foregroundStyle(Theme.text)
                    }
                    Text("\(drink.glass) · \(drink.ice) · \(drink.garnish)")
                        .font(.system(size: 13)).foregroundStyle(Theme.textDim)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .glass()
                PrimaryButton(title: qIndex + 1 < questions.count ? "Next question" : "Continue", symbol: "arrow.right") { nextQuestion() }
            }
        }
    }

    private var order: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Build order").capsLabel(Theme.gold)
            Text("Tap the steps for \(drink.name) in order.").font(.brand(22, .light)).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(placed.enumerated()), id: \.offset) { n, s in
                    HStack(alignment: .top, spacing: 12) {
                        NumberBadge(n: n + 1)
                        Text(s).font(.system(size: 15, weight: .light)).foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            VStack(spacing: 10) {
                ForEach(scrambled.filter { !placed.contains($0) }, id: \.self) { s in
                    Button { tapStep(s) } label: { choice(s, state: wrongTap == s ? .wrong : .idle) }
                        .buttonStyle(.plain)
                }
            }
            if placed.count == drink.steps.count {
                Text(orderMisses == 0 ? "Perfect order." : "Done, with \(orderMisses) slip\(orderMisses == 1 ? "" : "s").")
                    .font(.system(size: 15)).foregroundStyle(orderMisses == 0 ? Theme.gold : Theme.textDim)
                PrimaryButton(title: index + 1 < drinks.count ? "Next drink" : "Finish", symbol: "arrow.right") { finishDrink() }
            }
        }
    }

    private var summary: some View {
        let known = results.filter(\.1).count
        return VStack(alignment: .leading, spacing: 20) {
            Text("Round complete").capsLabel(Theme.gold)
            Text("\(known) of \(results.count) solid").font(.display(40)).foregroundStyle(Theme.text)
            Text("Drinks you knew come back later; the ones you missed come back soon.")
                .font(.system(size: 15, weight: .light)).foregroundStyle(Theme.textDim)
            VStack(spacing: 8) {
                ForEach(Array(results.enumerated()), id: \.offset) { _, r in
                    HStack(spacing: 12) {
                        DrinkThumb(drink: r.0, size: 44)
                        Text(r.0.name).font(.system(size: 16)).foregroundStyle(Theme.text)
                        Spacer()
                        Image(systemName: r.1 ? "checkmark" : "arrow.counterclockwise")
                            .foregroundStyle(r.1 ? Theme.gold : Theme.pink)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.panel))
                }
            }
            Text("\(store.memorised) of \(TeamStore.shared.drinks.count) memorised").capsLabel(Theme.textDim)
            PrimaryButton(title: "Done", symbol: "checkmark") { dismiss() }
        }
    }

    // MARK: Pieces

    private enum ChoiceState { case idle, right, wrong }

    private func choiceState(_ n: Int, _ q: QuizQuestion) -> ChoiceState {
        guard let chosen else { return .idle }
        if n == q.answer { return .right }
        return n == chosen ? .wrong : .idle
    }

    private func choice(_ text: String, letter: Int? = nil, state: ChoiceState) -> some View {
        let edge: Color = state == .right ? Theme.gold : state == .wrong ? Theme.pink : Theme.stroke
        return HStack(spacing: 12) {
            if let letter {
                Text(String(UnicodeScalar(UInt8(65 + min(letter, 25)))))
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(state == .idle ? Theme.textDim : edge)
                    .frame(width: 28, height: 28)
                    .overlay(Circle().stroke(state == .idle ? Theme.stroke : edge, lineWidth: 0.75))
            }
            Text(text)
                .font(.system(size: 16, weight: .regular)).foregroundStyle(Theme.text)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            .fill(state == .right ? Theme.gold.opacity(0.12) : Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).stroke(edge, lineWidth: state == .idle ? 0.5 : 1))
    }

    private func line(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).capsLabel(Theme.textFaint, size: 10)
            Text(value).font(.system(size: 16, weight: .light)).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func gradeButton(_ title: String, good: Bool) -> some View {
        Button {
            selfGrade = good
            voice.stop()
            startQuestions()
        } label: {
            Text(title).font(.caps(12)).tracking(2.4).textCase(.uppercase)
                .foregroundStyle(good ? Theme.text : Theme.textDim)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Capsule().fill(good ? Theme.gold.opacity(0.16) : Theme.panel))
                .overlay(Capsule().stroke(good ? Theme.gold.opacity(0.5) : Theme.stroke, lineWidth: good ? 1 : 0.5))
        }
        .buttonStyle(.plain)
    }

    // MARK: Flow

    private func start() {
        index = 0
        results = []
        beginDrink()
    }

    private func beginDrink() {
        selfGrade = true
        right = 0
        asked = 0
        if mode == .full { phase = .recall } else { startQuestions() }
    }

    private func startQuestions() {
        questions = QuizMaker.questions(for: drink, book: TeamStore.shared.drinks, count: mode == .full ? 3 : 2, seed: seed &+ UInt64(index))
        qIndex = 0
        chosen = nil
        if questions.isEmpty { startOrder() } else { phase = .question }
    }

    private func answer(_ n: Int) {
        chosen = n
        asked += 1
        if n == questions[qIndex].answer { right += 1 }
    }

    private func nextQuestion() {
        chosen = nil
        if qIndex + 1 < questions.count { qIndex += 1 } else { startOrder() }
    }

    private func startOrder() {
        scrambled = QuizMaker.scrambledSteps(drink, seed: seed &+ UInt64(index) &* 31)
        placed = []
        orderMisses = 0
        wrongTap = nil
        if drink.steps.count < 2 { finishDrink() } else { phase = .order }
    }

    private func tapStep(_ s: String) {
        let next = drink.steps[placed.count]
        if s == next {
            placed.append(s)
            wrongTap = nil
        } else {
            orderMisses += 1
            wrongTap = s
        }
    }

    private func finishDrink() {
        let orderOK = orderMisses <= 1
        let passed = MemoryDeck.passed(selfGrade: selfGrade && orderOK, right: right, of: asked)
        store.record(drink.id, correct: passed)
        results.append((drink, passed))
        if index + 1 < drinks.count {
            index += 1
            beginDrink()
        } else {
            phase = .done
        }
    }
}
