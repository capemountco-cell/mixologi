import SwiftUI

struct OnboardingView: View {
    var onDone: () -> Void
    @AppStorage(SettingsKey.name) private var name = ""
    @AppStorage(SettingsKey.heightCm) private var heightCm = BarDefaults.heightCm
    @AppStorage(SettingsKey.handedness) private var handedness = Handedness.right.rawValue
    @AppStorage(SettingsKey.style) private var style = CoachStyle.calm.rawValue
    @State private var page = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { i in Rectangle().fill(i <= page ? Theme.lime : Theme.chip).frame(height: 4) }
            }
            .padding(.top, 12)
            Group {
                switch page {
                case 0: intro
                case 1: aboutYou
                default: coachPick
                }
            }
            .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
            Spacer()
            PrimaryButton(title: page < 2 ? "Continue" : "Open the bar", symbol: page < 2 ? "arrow.right" : "play.fill") {
                if page < 2 { withAnimation { page += 1 } }
                else {
                    Task {
                        _ = await CameraPoseService.requestAccess()
                        onDone()
                    }
                }
            }
        }
        .padding(24)
        .background(LuxeBackground())
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 14) {
            Wordmark(width: 300).padding(.top, 24)
            Rectangle().fill(Theme.cyan).frame(width: 40, height: 2)
            Text("A bar coach that watches every pour.").font(.system(size: 28, weight: .regular, design: .serif)).foregroundStyle(Theme.lime)
            feature("camera.viewfinder", "Mirrored live view", "See yourself with your arm, hand, bottle tilt and tin travel tracked in real time.")
            feature("waveform", "Hope talks you through it", "Pour numbers, corrections and encouragement out loud, adapted to how you work.")
            feature("trophy.fill", "Score every pour, shake and stir", "Technique scores, recipes, streaks, daily challenges, achievements and levels.")
        }
    }

    private var aboutYou: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("ABOUT YOU").font(.display(44)).foregroundStyle(Theme.text)
            Text("Your height lets Hope turn camera pixels into real centimetres. Your pouring hand tells her which arm to watch.")
                .font(.system(size: 16)).foregroundStyle(Theme.textDim)
            TextField("", text: $name, prompt: Text("First name").foregroundStyle(Theme.textFaint))
                .font(.system(size: 20, weight: .regular)).foregroundStyle(Theme.text)
                .padding(.horizontal, 14).frame(minHeight: 52)
                .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.panel))
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Height").font(.system(size: 16, weight: .regular)).foregroundStyle(Theme.text)
                    Spacer()
                    Text("\(Int(heightCm)) cm").font(.displayBold(26)).foregroundStyle(Theme.lime)
                }
                Slider(value: $heightCm, in: 120...220, step: 1).tint(Theme.lime)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.panel))
            Picker("Pouring hand", selection: $handedness) {
                ForEach(Handedness.allCases) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.segmented).frame(minHeight: 44)
        }
    }

    private var coachPick: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("PICK HOPE'S STYLE").font(.display(44)).foregroundStyle(Theme.text)
            ForEach(CoachStyle.allCases) { s in
                Button { style = s.rawValue } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.title).font(.system(size: 18, weight: .regular)).foregroundStyle(Theme.text)
                            Text(blurb(s)).font(.system(size: 14)).foregroundStyle(Theme.textDim)
                        }
                        Spacer()
                        Image(systemName: style == s.rawValue ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22)).foregroundStyle(style == s.rawValue ? Theme.lime : Theme.textFaint)
                    }
                    .padding(14).frame(minHeight: 64)
                    .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.panel))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(style == s.rawValue ? Theme.lime : Theme.stroke, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
            }
            Text("Next, allow camera access. Video is analysed on your phone and never uploaded.")
                .font(.system(size: 14)).foregroundStyle(Theme.textDim)
        }
    }

    private func blurb(_ s: CoachStyle) -> String {
        switch s {
        case .calm: return "Warm, steady encouragement."
        case .hype: return "Big energy, service-rush pace."
        case .technical: return "Numbers, timings and precise bar cues."
        }
    }

    private func feature(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 22, weight: .regular)).foregroundStyle(.black)
                .frame(width: 44, height: 44).background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.lime))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 17, weight: .regular)).foregroundStyle(Theme.text)
                Text(detail).font(.system(size: 15)).foregroundStyle(Theme.textDim).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
