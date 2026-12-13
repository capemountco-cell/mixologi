import SwiftUI

/// Shake School: a path of short lessons (watch the clip, then practise on camera), with stars, XP, a streak
/// and a daily goal.
struct ShakeSchoolView: View {
    @State private var store = ShakeSchoolStore.shared
    @State private var picked: String?
    @State private var open: ShakeLesson?
    @State private var showStudio = false

    private var progress: ShakeProgress { store.progress }
    private var selected: ShakeLesson? {
        picked.flatMap(ShakeCurriculum.lesson) ?? progress.current ?? ShakeCurriculum.all.last
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    goalCard
                    ForEach(ShakeCurriculum.units) { unit in unitSection(unit) }
                    Color.clear.frame(height: 210)
                }
                .padding(16)
            }
            if let s = selected { detailCard(s).padding(12) }
        }
        .background(LuxeBackground())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if store.canGenerate {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showStudio = true } label: { Image(systemName: "film.stack") }
                        .tint(Theme.gold)
                        .accessibilityLabel("Lesson video studio")
                }
            }
        }
        .task { await store.refresh() }
        .fullScreenCover(item: $open) { lesson in
            ShakeLessonView(lesson: lesson) { next in
                open = nil
                if let next { picked = next }
            }
        }
        .navigationDestination(isPresented: $showStudio) { ShakeStudioView(embedded: true) }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Shake School").capsLabel(Theme.gold)
                Text("Your path").font(.display(34)).foregroundStyle(Theme.text)
            }
            Spacer()
            HStack(spacing: 14) {
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill").foregroundStyle(progress.liveStreak() > 0 ? Theme.amber : Theme.textFaint)
                    Text("\(progress.liveStreak())").font(.display(24)).foregroundStyle(Theme.text)
                }
                Text("\(progress.xp) XP").font(.caps(12)).tracking(2).foregroundStyle(Theme.gold)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(progress.liveStreak()) day streak, \(progress.xp) XP")
        }
    }

    private var goalCard: some View {
        let done = min(progress.lessonsToday(), ShakeProgress.dailyGoal)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Today's goal").font(.system(size: 15)).foregroundStyle(Theme.text)
                Spacer()
                Text("\(done) of \(ShakeProgress.dailyGoal) lessons").font(.system(size: 14)).foregroundStyle(Theme.textDim)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule().fill(Theme.gold).frame(width: g.size.width * Double(done) / Double(ShakeProgress.dailyGoal))
                }
            }
            .frame(height: 6)
        }
        .padding(16)
        .glass(20)
    }

    private func unitSection(_ unit: ShakeUnit) -> some View {
        let finished = unit.lessons.filter { (progress.stars[$0.id] ?? 0) > 0 }.count
        return VStack(spacing: 18) {
            HStack {
                Text("Unit \(unit.number) · \(unit.title)").capsLabel(Theme.textDim)
                Spacer()
                Text("\(finished)/\(unit.lessons.count)").font(.caps(11)).foregroundStyle(Theme.textFaint)
            }
            ForEach(Array(unit.lessons.enumerated()), id: \.element.id) { i, lesson in
                node(lesson)
                    .offset(x: i == 1 ? 44 : (i == 2 ? -20 : -44))
            }
        }
    }

    private func node(_ lesson: ShakeLesson) -> some View {
        let status = progress.status(of: lesson.id)
        let isSelected = selected?.id == lesson.id
        let hasClip = store.video(for: lesson.id) != nil
        return Button {
            Haptics.tap()
            picked = lesson.id
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    switch status {
                    case .done(let s):
                        Circle().fill(Theme.gold)
                        Text(String(repeating: "★", count: s)).font(.system(size: 15)).foregroundStyle(Color(hex: 0x0A0A0A))
                    case .current:
                        Circle().fill(Theme.panelRaised)
                        Circle().stroke(Theme.gold, lineWidth: 2)
                        Text("GO").font(.caps(14)).tracking(2).foregroundStyle(Theme.gold)
                    case .locked:
                        Circle().fill(Theme.panel)
                        Circle().stroke(Color.white.opacity(0.1), lineWidth: 1)
                        Image(systemName: "lock.fill").font(.system(size: 14)).foregroundStyle(Theme.textFaint)
                    }
                    if isSelected { Circle().stroke(Theme.text, lineWidth: 2).padding(-5) }
                }
                .frame(width: 70, height: 70)
                .shadow(color: status == .current ? Theme.gold.opacity(0.25) : .clear, radius: 12)
                HStack(spacing: 4) {
                    Text(lesson.title).font(.system(size: 13)).foregroundStyle(status == .locked ? Theme.textFaint : Theme.text)
                    if hasClip { Image(systemName: "play.rectangle.fill").font(.system(size: 9)).foregroundStyle(Theme.textFaint) }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibility(lesson, status))
    }

    private func accessibility(_ l: ShakeLesson, _ s: ShakeProgress.Status) -> String {
        switch s {
        case .done(let n): return "\(l.title), done, \(n) of 3 stars"
        case .current: return "\(l.title), up next"
        case .locked: return "\(l.title), locked"
        }
    }

    private func detailCard(_ lesson: ShakeLesson) -> some View {
        let status = progress.status(of: lesson.id)
        let unit = ShakeCurriculum.unit(lesson.unitID)
        let meta: String = {
            switch status {
            case .done(let s): return "Done · \(s) star\(s == 1 ? "" : "s")"
            case .current: return "Up next · \(lesson.minutes) min · +\(lesson.xp) XP"
            case .locked: return "Locked"
            }
        }()
        let previous = ShakeCurriculum.all.firstIndex(of: lesson).flatMap { $0 > 0 ? ShakeCurriculum.all[$0 - 1] : nil }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Unit \(unit?.number ?? 1) · \(unit?.title ?? "")").capsLabel(Theme.textDim, size: 10)
                Spacer()
                Text(meta).font(.system(size: 12)).foregroundStyle(status == .locked ? Theme.textFaint : Theme.gold)
            }
            Text(lesson.title).font(.display(24)).foregroundStyle(Theme.text)
            Text(lesson.blurb).font(.system(size: 14)).foregroundStyle(Theme.textDim).fixedSize(horizontal: false, vertical: true)
            if status == .locked {
                Text("Finish \(previous?.title ?? "the lesson before") first")
                    .font(.system(size: 13)).foregroundStyle(Theme.textFaint)
                    .frame(maxWidth: .infinity, minHeight: 50)
            } else {
                PrimaryButton(title: status == .current ? "Start lesson" : "Replay",
                              symbol: status == .current ? "play.fill" : "arrow.counterclockwise") { open = lesson }
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.panelRaised.opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Theme.stroke))
        .shadow(color: .black.opacity(0.6), radius: 20, y: 8)
    }
}

/// The Shake School card on the Craft tab.
struct ShakeSchoolCard: View {
    @State private var store = ShakeSchoolStore.shared

    var body: some View {
        let p = store.progress
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(Theme.panelRaised)
                Circle().stroke(Theme.gold.opacity(0.6), lineWidth: 1.5)
                Image(systemName: "figure.strengthtraining.functional").font(.system(size: 20, weight: .light)).foregroundStyle(Theme.gold)
            }
            .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text("Shake School").font(.system(size: 16)).foregroundStyle(Theme.text)
                Text(p.current.map { "Up next: \($0.title)" } ?? "All lessons done. Go for three stars.")
                    .font(.system(size: 13)).foregroundStyle(Theme.textDim)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(p.finishedCount)/\(ShakeCurriculum.all.count)").font(.display(20)).foregroundStyle(Theme.text)
                Text("\(p.totalStars) ★").font(.caps(10)).foregroundStyle(Theme.gold)
            }
            Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(Theme.textFaint)
        }
        .padding(16)
        .glass(20)
    }
}
