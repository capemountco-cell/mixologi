import SwiftUI
import SwiftData

/// Coach, body, backup and reset settings, opened from Me.
struct ProfileView: View {
    @Environment(\.modelContext) private var context
    @Query private var sessions: [BarSession]
    @AppStorage(SettingsKey.name) private var name = ""
    @AppStorage(SettingsKey.heightCm) private var heightCm = BarDefaults.heightCm
    @AppStorage(SettingsKey.handedness) private var handedness = Handedness.right.rawValue
    @AppStorage(SettingsKey.voiceOn) private var voiceOn = true
    @AppStorage(SettingsKey.aiCoach) private var aiCoach = true
    @AppStorage(SettingsKey.style) private var style = CoachStyle.calm.rawValue
    @AppStorage(SettingsKey.cloudBackup) private var cloudBackup = true
    @State private var status: String?
    @State private var busy = false
    @State private var confirmReset = false
    @State private var voiceTest = CoachVoice()
    @State private var showChallenges = false
    @State private var showTeam = false
    @State private var talking: HopeTalkRequest?

    private var voiceStyleDim: Bool { !voiceOn }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                hopeCard
                GoldHeader(title: "You")
                youCard
                GoldHeader(title: "Coaching")
                coachCard
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lock").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.gold)
                    Text("Hope's voice is ElevenLabs; adaptive lines and recipes are written by OpenAI from your measured technique. Camera analysis runs on your phone and video never leaves it.")
                        .font(.system(size: 13)).foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)
                GoldHeader(title: "Backup")
                backupCard
                eraseCard
                Text("Version \(Bundle.main.appVersion)")
                    .font(.system(size: 12)).foregroundStyle(Theme.textFaint)
                    .frame(maxWidth: .infinity).padding(.top, 4)
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(LuxeBackground())
        .screenTitle("Settings")
        .navigationDestination(isPresented: $showChallenges) { ChallengesView(embedded: true) }
        .navigationDestination(isPresented: $showTeam) { TeamView(embedded: true) }
        .fullScreenCover(item: $talking) { r in TalkToHopeView(request: r) }
    }

    // MARK: Cards

    private var hopeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Theme.gold.opacity(0.5), lineWidth: 1)
                    Image(systemName: "waveform").font(.system(size: 20, weight: .light)).foregroundStyle(Theme.gold)
                }
                .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Hope").font(.display(24)).foregroundStyle(Theme.text)
                    Text("Your bar coach").font(.system(size: 13)).foregroundStyle(Theme.textDim)
                }
                Spacer()
                Button(action: hearHope) {
                    Image(systemName: "speaker.wave.2").font(.system(size: 15, weight: .light))
                        .foregroundStyle(Theme.gold)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Theme.chip))
                        .overlay(Circle().stroke(Theme.stroke))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hear Hope's voice")
            }
            Button { talking = .quiz } label: {
                HStack(spacing: 10) {
                    Image(systemName: "waveform.circle").font(.system(size: 16, weight: .regular))
                    Text("Talk to Hope").font(.caps(13)).tracking(2.5).textCase(.uppercase)
                }
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Capsule().fill(Theme.gold))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            Button {
                UserDefaults.standard.removeObject(forKey: "hope.heard.book")
                UserDefaults.standard.set(false, forKey: SettingsKey.onboarded)
            } label: {
                Text("Replay the walkthrough").font(.system(size: 14)).foregroundStyle(Theme.textDim)
                    .underline(color: Theme.textFaint)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .glass(20)
    }

    private var youCard: some View {
        VStack(spacing: 0) {
            settingRow("Name") {
                TextField("", text: $name, prompt: Text("Your name").foregroundStyle(Theme.textFaint))
                    .textContentType(.givenName)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 16)).foregroundStyle(Theme.text)
            }
            divider
            settingRow("Height") {
                HStack(spacing: 12) {
                    roundStep("minus", "Shorter") { heightCm = max(120, heightCm - 1) }
                    Text("\(Int(heightCm)) cm").font(.system(size: 16).monospacedDigit())
                        .foregroundStyle(Theme.text).frame(minWidth: 62)
                    roundStep("plus", "Taller") { heightCm = min(220, heightCm + 1) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Height \(Int(heightCm)) centimetres")
                .accessibilityAdjustableAction { d in
                    switch d {
                    case .increment: heightCm = min(220, heightCm + 1)
                    case .decrement: heightCm = max(120, heightCm - 1)
                    @unknown default: break
                    }
                }
            }
            divider
            settingRow("Pouring hand") {
                GoldSegments(options: [Handedness.left, .right].map { GoldSegments.Option(id: $0.rawValue, title: $0 == .left ? "Left" : "Right") },
                             selection: $handedness)
                    .frame(width: 150)
            }
        }
        .padding(.horizontal, 16)
        .glass(20)
    }

    private var coachCard: some View {
        VStack(spacing: 0) {
            settingRow("Voice coaching") { Toggle("", isOn: $voiceOn).labelsHidden().tint(Theme.gold) }
            divider
            settingRow("Adaptive coaching") { Toggle("", isOn: $aiCoach).labelsHidden().tint(Theme.gold) }
            divider
            VStack(alignment: .leading, spacing: 10) {
                Text("Style").font(.system(size: 16)).foregroundStyle(Theme.text)
                GoldSegments(options: CoachStyle.allCases.map { GoldSegments.Option(id: $0.rawValue, title: $0.title) }, selection: $style)
                Text(styleHelp).font(.system(size: 13)).foregroundStyle(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 14)
            .opacity(voiceStyleDim ? 0.4 : 1)
            .disabled(voiceStyleDim)
        }
        .padding(.horizontal, 16)
        .glass(20)
    }

    private var backupCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            settingRow("Back up sessions") { Toggle("", isOn: $cloudBackup).labelsHidden().tint(Theme.gold) }
            divider
            HStack(spacing: 10) {
                pillButton("Back up", "icloud.and.arrow.up") { Task { await backupNow() } }
                    .disabled(busy || !cloudBackup).opacity(busy || !cloudBackup ? 0.45 : 1)
                pillButton("Restore", "icloud.and.arrow.down") { Task { await restore() } }
                    .disabled(busy).opacity(busy ? 0.45 : 1)
            }
            .padding(.vertical, 14)
            HStack(spacing: 8) {
                if busy { ProgressView().controlSize(.small).tint(Theme.gold) }
                Text(status ?? "Scores only (no video), tied to this phone's anonymous ID.")
                    .font(.system(size: 13)).foregroundStyle(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 14)
        }
        .padding(.horizontal, 16)
        .glass(20)
    }

    private var eraseCard: some View {
        VStack(spacing: 12) {
            if confirmReset {
                Text("Erase \(sessions.count) sessions from this phone? Backed-up scores stay in the backup.")
                    .font(.system(size: 14)).foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button { withAnimation { confirmReset = false } } label: {
                        Text("Keep").font(.caps(12)).tracking(2).textCase(.uppercase)
                            .foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Capsule().fill(Theme.chip))
                            .overlay(Capsule().stroke(Theme.stroke))
                    }
                    .buttonStyle(.plain)
                    Button {
                        for s in sessions { context.delete(s) }
                        try? context.save()
                        status = "Erased local sessions."
                        withAnimation { confirmReset = false }
                    } label: {
                        Text("Erase").font(.caps(12)).tracking(2).textCase(.uppercase)
                            .foregroundStyle(Color.black)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Capsule().fill(Theme.pink))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Button { withAnimation { confirmReset = true } } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "trash").font(.system(size: 14, weight: .light))
                        Text("Erase sessions on this phone").font(.system(size: 15))
                    }
                    .foregroundStyle(Theme.pink)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(confirmReset ? 16 : 0)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.pink.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.pink.opacity(0.3)))
    }

    // MARK: Pieces

    private var styleHelp: String {
        switch CoachStyle(rawValue: style) ?? .calm {
        case .calm: return "Steady, quiet cues while you pour."
        case .hype: return "Big energy and a push on every rep."
        case .technical: return "Numbers first: angles, timings and counts."
        }
    }

    private var divider: some View { Rectangle().fill(Theme.stroke).frame(height: 1) }

    private func settingRow<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.system(size: 16)).foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            trailing()
        }
        .frame(minHeight: 56)
    }

    private func roundStep(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.gold)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Theme.chip))
                .overlay(Circle().stroke(Theme.gold.opacity(0.35)))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func pillButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 14, weight: .light))
                Text(title).font(.caps(12)).tracking(2).textCase(.uppercase)
            }
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Capsule().fill(Theme.chip))
            .overlay(Capsule().stroke(Theme.gold.opacity(0.34)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func hearHope() {
        CoachVoice.configureAudioSession()
        voiceTest.say("Hi\(name.isEmpty ? "" : " \(name)"), I'm Hope, your Mixology bar coach. Let's make something beautiful.", priority: 3)
    }

    private func backupNow() async {
        busy = true
        defer { busy = false }
        for s in sessions { s.synced = false }
        await CloudSync.pushPending(context)
        let done = sessions.filter(\.synced).count
        status = done == sessions.count ? "Backed up \(done) sessions." : "Backed up \(done) of \(sessions.count). Check your connection."
    }

    private func restore() async {
        busy = true
        defer { busy = false }
        do {
            let n = try await CloudSync.restore(context)
            status = n == 0 ? "Everything is already on this device." : "Restored \(n) sessions."
        } catch {
            status = "Couldn't reach the backup. Try again."
        }
    }
}

/// Gold capsule segmented control, matching the mode picker on Me.
struct GoldSegments: View {
    struct Option: Identifiable { var id: String; var title: String }
    var options: [Option]
    @Binding var selection: String
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { o in
                Button {
                    withAnimation(.easeOut(duration: 0.18)) { selection = o.id }
                } label: {
                    Text(o.title).font(.caps(11)).tracking(1.5).textCase(.uppercase)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(selection == o.id ? Color.black : Theme.textDim)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Capsule().fill(selection == o.id ? Theme.gold : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == o.id ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Theme.panelRaised))
        .overlay(Capsule().stroke(Theme.stroke))
    }
}

extension Bundle {
    var appVersion: String {
        let v = infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}
