import SwiftUI
import SwiftData

struct ProfileView: View {
    @Environment(\.modelContext) private var context
    @Query private var sessions: [BarSession]
    @AppStorage(SettingsKey.name) private var name = ""
    @AppStorage(SettingsKey.heightCm) private var heightCm = BarDefaults.heightCm
    @AppStorage(SettingsKey.handedness) private var handedness = Handedness.right.rawValue
    @AppStorage(SettingsKey.flowMlPerSec) private var flow = BarDefaults.flowMlPerSec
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

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { showTeam = true } label: {
                        Label(TeamStore.shared.team.map { "Team · \($0.name)" } ?? "Team & recipe alerts", systemImage: "person.2").frame(minHeight: 44)
                    }
                    Button { talking = .quiz } label: {
                        Label("Talk to Hope", systemImage: "waveform.circle").frame(minHeight: 44)
                    }
                    NavigationLink { ShakeSchoolView() } label: {
                        Label("Shake School", systemImage: "figure.strengthtraining.functional").frame(minHeight: 44)
                    }
                    Button { showChallenges = true } label: {
                        Label("Challenges & badges", systemImage: "rosette").frame(minHeight: 44)
                    }
                    Button {
                        UserDefaults.standard.removeObject(forKey: "hope.heard.book")
                        UserDefaults.standard.set(false, forKey: SettingsKey.onboarded)
                    } label: {
                        Label("Replay Hope's walkthrough", systemImage: "waveform").frame(minHeight: 44)
                    }
                }
                Section("You") {
                    TextField("Name", text: $name).textContentType(.givenName).frame(minHeight: 44)
                    Stepper(value: $heightCm, in: 120...220, step: 1) {
                        HStack { Text("Height"); Spacer(); Text("\(Int(heightCm)) cm").foregroundStyle(Theme.textDim) }
                    }
                    .frame(minHeight: 44)
                    Picker("Pouring hand", selection: $handedness) {
                        ForEach(Handedness.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .frame(minHeight: 44)
                }
                Section {
                    Stepper(value: $flow, in: 8...40, step: 0.5) {
                        HStack { Text("Pourer flow"); Spacer(); Text("\(Fmt.one(flow)) ml/s").foregroundStyle(Theme.textDim) }
                    }
                    .frame(minHeight: 44)
                    NavigationLink { FlowCalibrationView(flow: $flow) } label: {
                        Label("Calibrate with a jigger", systemImage: "drop.triangle").frame(minHeight: 44)
                    }
                } header: { Text("Your pourer") } footer: {
                    Text("Pour volume is timed from your bottle tilt. Standard metal pourers run about 20 ml/s; calibrate for yours.")
                }
                Section {
                    Toggle("Voice coaching", isOn: $voiceOn).frame(minHeight: 44)
                    Toggle("AI-adaptive coaching", isOn: $aiCoach).frame(minHeight: 44)
                    Picker("Coaching style", selection: $style) {
                        ForEach(CoachStyle.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .frame(minHeight: 44)
                    Button {
                        CoachVoice.configureAudioSession()
                        voiceTest.say("Hi\(name.isEmpty ? "" : " \(name)"), I'm Hope, your Mixology bar coach. Let's make something beautiful.", priority: 3)
                    } label: {
                        Label("Hear Hope's voice", systemImage: "speaker.wave.2.fill").frame(minHeight: 44)
                    }
                } header: { Text("Coach") } footer: {
                    Text("Hope's voice is ElevenLabs; adaptive lines and recipes are written by OpenAI from your measured technique. Camera analysis runs on your phone and video never leaves it.")
                }
                Section {
                    Toggle("Back up sessions", isOn: $cloudBackup).frame(minHeight: 44)
                    Button { Task { await backupNow() } } label: { Label("Back up now", systemImage: "icloud.and.arrow.up").frame(minHeight: 44) }
                        .disabled(busy || !cloudBackup)
                    Button { Task { await restore() } } label: { Label("Restore from backup", systemImage: "icloud.and.arrow.down").frame(minHeight: 44) }
                        .disabled(busy)
                    if let status { Text(status).font(.footnote).foregroundStyle(Theme.textDim) }
                } header: { Text("Backup") } footer: {
                    Text("Scores only (no video), tied to this device's anonymous ID.")
                }
                Section {
                    Button("Erase all sessions on this device", role: .destructive) { confirmReset = true }.frame(minHeight: 44)
                }
                Section {
                    HStack { Text("Version"); Spacer(); Text(Bundle.main.appVersion).foregroundStyle(Theme.textDim) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(LuxeBackground())
            .navigationTitle("Profile")
            .sheet(isPresented: $showChallenges) { ChallengesView().presentationDragIndicator(.visible) }
            .sheet(isPresented: $showTeam) { TeamView() }
            .fullScreenCover(item: $talking) { r in TalkToHopeView(request: r) }
            .confirmationDialog("Erase \(sessions.count) sessions?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Erase", role: .destructive) {
                    for s in sessions { context.delete(s) }
                    try? context.save()
                    status = "Erased local sessions."
                }
            }
        }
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

/// Times a pour into a jigger to work out the pourer's flow rate.
struct FlowCalibrationView: View {
    @Binding var flow: Double
    @Environment(\.dismiss) private var dismiss
    @State private var jigger = 30.0
    @State private var startedAt: Date?
    @State private var measured: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Hold the button while you pour water into a jigger, and let go the moment it's full.")
                .font(.system(size: 16)).foregroundStyle(Theme.text)
            Picker("Jigger size", selection: $jigger) {
                Text("15 ml").tag(15.0); Text("25 ml").tag(25.0); Text("30 ml").tag(30.0); Text("45 ml").tag(45.0); Text("60 ml").tag(60.0)
            }
            .pickerStyle(.segmented).frame(minHeight: 44)
            Text(startedAt == nil ? "Hold to pour" : "Pouring…")
                .font(.display(34)).foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 140)
                .background(RoundedRectangle(cornerRadius: Theme.sheetRadius).fill(startedAt == nil ? Theme.lime : Theme.cyan))
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { _ in if startedAt == nil { startedAt = Date() } }
                    .onEnded { _ in
                        if let s = startedAt {
                            let t = Date().timeIntervalSince(s)
                            if t > 0.4 { measured = jigger / t }
                        }
                        startedAt = nil
                    })
                .accessibilityLabel("Hold while pouring")
            if let measured {
                HStack {
                    Text("Measured").foregroundStyle(Theme.textDim)
                    Spacer()
                    Text("\(Fmt.one(measured)) ml/s").font(.display(30)).foregroundStyle(Theme.text)
                }
                PrimaryButton(title: "Use \(Fmt.one(measured)) ml/s", symbol: "checkmark") {
                    flow = (min(40, max(8, measured)) * 2).rounded() / 2
                    dismiss()
                }
            }
            Spacer()
        }
        .padding(20)
        .background(LuxeBackground())
        .navigationTitle("Calibrate pourer")
    }
}

extension Bundle {
    var appVersion: String {
        let v = infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}
