import SwiftUI

struct WidgetGallery: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var noRoom = false
    @State private var confirmReset = false

    private let cols = [GridItem(.adaptive(minimum: 96), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("כפתורים ופקדים").font(.headline).padding(.horizontal)
                    LazyVGrid(columns: cols, spacing: 14) {
                        ForEach(WidgetKind.gallery) { k in
                            Button { add(k) } label: {
                                VStack(spacing: 8) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.button)
                                        Image(systemName: k.symbol)
                                            .font(.system(size: 24, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                    .frame(height: 70)
                                    Text(k.title).font(.caption).foregroundStyle(.white.opacity(0.85))
                                    Text("\(k.defaultSize.w)×\(k.defaultSize.h)").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .padding(.horizontal)

                    if !store.shortcuts.isEmpty {
                        Text("אפליקציה כווידג׳ט נפרד").font(.headline).padding(.horizontal)
                        LazyVGrid(columns: cols, spacing: 14) {
                            ForEach(store.shortcuts) { s in
                                Button { add(.app, appID: s.id) } label: {
                                    AppTile(shortcut: s, size: 60, shape: store.tileShape)
                                        .frame(height: 96)
                                }
                            }
                        }
                        .padding(.horizontal)
                    }

                    Button(role: .destructive) { confirmReset = true } label: {
                        Label("איפוס המסך לברירת המחדל", systemImage: "arrow.counterclockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .padding()
                }
                .padding(.top)
            }
            .navigationTitle("הוספת ווידג׳ט")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("סגירה") { dismiss() } }
            }
            .alert("אין מקום פנוי", isPresented: $noRoom) {
                Button("הבנתי", role: .cancel) {}
            } message: {
                Text("הקטן או מחק ווידג׳ט אחר כדי לפנות מקום.")
            }
            .confirmationDialog("לאפס את סידור המסך?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("איפוס", role: .destructive) {
                    store.layout = Grid.defaultLayout
                    dismiss()
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func add(_ k: WidgetKind, appID: UUID? = nil) {
        guard let item = Grid.place(k, appID: appID, in: store.layout) else {
            noRoom = true
            return
        }
        withAnimation(.spring(response: 0.35)) { store.layout.append(item) }
        Haptics.tap()
        dismiss()
    }
}
