import SwiftUI

/// Team leads: review each lesson's Seedance clip, re-render one that isn't right (with an optional note for the
/// prompt), and approve the ones the team should see.
struct ShakeStudioView: View {
    /// True when pushed inside another screen's navigation.
    var embedded = false
    @Environment(\.dismiss) private var dismiss
    @State private var store = ShakeSchoolStore.shared
    @State private var previewing: ShakeLesson?
    @State private var noteFor: ShakeLesson?
    @State private var note = ""
    @State private var busy: String?

    var body: some View {
        MaybeStack(embedded: embedded) {
            List {
                Section {
                    Text("Each clip is a 5-second Seedance render of the move, set in your bar. New renders stay hidden from the team until you approve them.")
                        .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                        .listRowBackground(Color.clear)
                }
                if let e = store.error {
                    Section { Text(e).font(.system(size: 14)).foregroundStyle(Theme.pink) }
                }
                ForEach(ShakeCurriculum.units) { unit in
                    Section("Unit \(unit.number) · \(unit.title)") {
                        ForEach(unit.lessons) { lesson in row(lesson) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(LuxeBackground())
            .navigationTitle("Lesson videos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !embedded { ToolbarItem(placement: .topBarLeading) { Button("Done") { dismiss() } } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await store.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                        .accessibilityLabel("Refresh")
                }
            }
            .task {
                // Renders take a minute or two: keep checking while any are running.
                while !Task.isCancelled {
                    await store.refresh()
                    let running = store.clips.values.contains { $0.isRendering }
                    try? await Task.sleep(for: .seconds(running ? 12 : 60))
                }
            }
            .sheet(item: $previewing) { lesson in
                if let url = store.video(for: lesson.id) {
                    ZStack(alignment: .topTrailing) {
                        LoopingVideo(url: url, rate: 1, time: .constant(0)).ignoresSafeArea()
                        IconButton(symbol: "xmark", label: "Close") { previewing = nil }.padding(16)
                    }
                    .presentationDragIndicator(.visible)
                }
            }
            .alert("Re-render \(noteFor?.title ?? "")", isPresented: Binding(get: { noteFor != nil }, set: { if !$0 { noteFor = nil } })) {
                TextField("Optional note, e.g. slower strokes", text: $note)
                Button("Render") {
                    if let l = noteFor { render(l, note: note) }
                    note = ""
                }
                Button("Cancel", role: .cancel) { note = "" }
            } message: {
                Text("A new 5-second clip replaces this one once you approve it.")
            }
        }
        .tint(Theme.gold)
        .preferredColorScheme(.dark)
    }

    private func row(_ lesson: ShakeLesson) -> some View {
        let clip = store.clips[lesson.id]
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(lesson.title).font(.system(size: 15)).foregroundStyle(Theme.text)
                Text(status(clip)).font(.system(size: 12)).foregroundStyle(clip?.status == "failed" ? Theme.pink : Theme.textDim)
            }
            Spacer()
            if busy == lesson.id || clip?.isRendering == true {
                ProgressView().tint(Theme.gold)
            } else {
                if clip?.isReady == true {
                    Button { previewing = lesson } label: { Image(systemName: "play.circle") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Preview \(lesson.title)")
                    Button {
                        Task { await store.approve(lesson.id, !(clip?.approved ?? false)) }
                    } label: {
                        Image(systemName: clip?.approved == true ? "checkmark.seal.fill" : "checkmark.seal")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(clip?.approved == true ? "Hide from team" : "Approve for team")
                }
                Button {
                    if clip == nil || clip?.status == "none" { render(lesson, note: "") } else { noteFor = lesson }
                } label: {
                    Image(systemName: clip == nil ? "sparkles" : "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(clip == nil ? "Render" : "Re-render")
            }
        }
        .font(.system(size: 20, weight: .light))
        .listRowBackground(Theme.panel)
    }

    private func status(_ c: ShakeSchoolStore.Clip?) -> String {
        guard let c else { return "No clip yet" }
        switch c.status {
        case "starting", "processing": return "Rendering…"
        case "ready": return c.approved == true ? "Approved · the team sees this" : "Ready to review"
        case "failed": return "Render failed. Try again."
        default: return "No clip yet"
        }
    }

    private func render(_ lesson: ShakeLesson, note: String) {
        busy = lesson.id
        Task {
            await store.generate(lesson.id, note: note)
            busy = nil
        }
    }
}
