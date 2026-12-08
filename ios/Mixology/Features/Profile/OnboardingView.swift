import SwiftUI

struct OnboardingView: View {
    var onDone: () -> Void
    @AppStorage(SettingsKey.name) private var name = ""
    @AppStorage(SettingsKey.heightCm) private var heightCm = 175.0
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
            PrimaryButton(title: page < 2 ? "Continue" : "Start training", symbol: page < 2 ? "arrow.right" : "play.fill") {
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
        .background(Theme.bg.ignoresSafeArea())
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("MIXOLOGY").font(.display(64)).foregroundStyle(.white)
            Text("A personal coach that watches every rep.").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.lime)
            feature("camera.viewfinder", "Mirrored live view", "See yourself with your joints, angles and bar path tracked in real time.")
            feature("waveform", "Hope talks you through it", "Instant corrections, rep counts and encouragement out loud, adapted to how you move.")
            feature("trophy.fill", "Score every rep", "Form scores, streaks, daily challenges, achievements and levels.")
        }
    }

    private var aboutYou: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("ABOUT YOU").font(.display(44)).foregroundStyle(.white)
            Text("Your height lets Hope turn camera pixels into real centimetres and speeds.")
                .font(.system(size: 16)).foregroundStyle(Theme.textDim)
            TextField("", text: $name, prompt: Text("First name").foregroundStyle(Theme.textFaint))
                .font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 14).frame(minHeight: 52)
                .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.panel))
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Height").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    Spacer()
                    Text("\(Int(heightCm)) cm").font(.displayBold(26)).foregroundStyle(Theme.lime)
                }
                Slider(value: $heightCm, in: 120...220, step: 1).tint(Theme.lime)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.panel))
        }
    }

    private var coachPick: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("PICK HOPE'S STYLE").font(.display(44)).foregroundStyle(.white)
            ForEach(CoachStyle.allCases) { s in
                Button { style = s.rawValue } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.title).font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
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
        case .hype: return "High energy. Let's go!"
        case .technical: return "Angles, joints and precise cues."
        }
    }

    private func feature(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 22, weight: .semibold)).foregroundStyle(.black)
                .frame(width: 44, height: 44).background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.lime))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                Text(detail).font(.system(size: 15)).foregroundStyle(Theme.textDim).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
