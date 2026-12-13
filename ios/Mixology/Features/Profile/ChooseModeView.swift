import SwiftUI

/// First run: pick how this phone is used. It sets the tabs and alerts; it can change any time in Me.
struct ChooseModeView: View {
    var onDone: (AppMode) -> Void
    @State private var picked: AppMode = TeamStore.shared.isLead ? .lead : .mixologist

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Wordmark(width: 150).frame(maxWidth: .infinity).padding(.top, 24)
            Spacer(minLength: 12)
            Text("Welcome").capsLabel(Theme.gold)
            Text("How are you using Mixology?").font(.display(30)).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("Pick one. It sets your tabs and alerts. You can switch any time in Me.")
                .font(.system(size: 15)).foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
            option(.mixologist, "wineglass", "I'm a mixologist",
                   "Learn the house book, practise builds, and get told when a spec changes.")
            option(.lead, "person.2", "I run the team",
                   "Everything a mixologist gets, plus changing specs, inviting people and seeing who has read each change.")
            Spacer(minLength: 12)
            Button { onDone(picked) } label: {
                Text("Continue as \(picked.title.lowercased())")
                    .font(.caps(13)).tracking(2.6).textCase(.uppercase).foregroundStyle(Color.black)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Capsule().fill(Theme.gold))
            }
            .buttonStyle(.plain)
            if picked == .lead {
                Text("Next you'll create your team, or join one with a code from the owner.")
                    .font(.system(size: 13)).foregroundStyle(Theme.textDim)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(20)
        .background(LuxeBackground())
    }

    private func option(_ mode: AppMode, _ symbol: String, _ title: String, _ sub: String) -> some View {
        let on = picked == mode
        return Button { withAnimation(.easeOut(duration: 0.15)) { picked = mode } } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: symbol).font(.system(size: 18, weight: .light)).foregroundStyle(Theme.gold)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panelRaised))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 17)).foregroundStyle(Theme.text)
                    Text(sub).font(.system(size: 14)).foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: on ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 20, weight: .light)).foregroundStyle(on ? Theme.gold : Theme.textFaint)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(on ? Theme.panelRaised : Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(on ? Theme.gold.opacity(0.6) : Theme.stroke, lineWidth: on ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
