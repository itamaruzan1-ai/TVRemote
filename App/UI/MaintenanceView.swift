import SwiftUI

struct MaintenanceView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var m = Maintenance.shared
    @ObservedObject private var adb = ADB.shared
    @State private var confirmReboot = false
    @State private var shot: UIImage?
    @State private var shooting = false
    @State private var showShot = false

    var body: some View {
        Form {
            if !store.useADB {
                Section {
                    Text("כדי להשתמש בתחזוקה צריך להפעיל ADB.")
                    NavigationLink("הגדרות ADB") { ADBSettings() }
                }
            } else {
                statusSection

                Section {
                    Button {
                        Task { await m.clean() }
                    } label: {
                        HStack {
                            Label("ניקוי מטמון וזיכרון", systemImage: "sparkles")
                            Spacer()
                            if m.busy { ProgressView() }
                        }
                    }
                    .disabled(m.busy)

                    Button {
                        shooting = true
                        Task {
                            shot = await m.screenshot()
                            shooting = false
                            showShot = shot != nil
                            if shot == nil { m.lastResult = "צילום המסך נכשל" }
                        }
                    } label: {
                        HStack {
                            Label("צילום מסך מהטלוויזיה", systemImage: "camera.viewfinder")
                            Spacer()
                            if shooting { ProgressView() }
                        }
                    }
                    .disabled(shooting)

                    Button {
                        if m.recording { m.stopRecording() } else { m.startRecording() }
                    } label: {
                        HStack {
                            Label(m.recording ? "עצור הקלטה" : "הקלטת מסך מהטלוויזיה",
                                  systemImage: m.recording ? "stop.circle.fill" : "record.circle")
                                .foregroundStyle(m.recording ? .red : Color.accentColor)
                            Spacer()
                            if let start = m.recordStart {
                                TimelineView(.periodic(from: .now, by: 1)) { tl in
                                    Text(elapsed(start, tl.date)).monospacedDigit().foregroundStyle(.red)
                                }
                            } else if m.fetchingVideo {
                                ProgressView()
                                Text("מעביר לטלפון…").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(m.fetchingVideo)

                    NavigationLink {
                        AppsManagerView()
                    } label: {
                        Label("אפליקציות ואחסון", systemImage: "internaldrive")
                    }

                    Button(role: .destructive) { confirmReboot = true } label: {
                        Label("הפעלה מחדש של הסטרימר", systemImage: "arrow.clockwise.circle")
                    }

                    if let r = m.lastResult {
                        Text(r).font(.footnote).foregroundStyle(.green)
                    }
                } header: {
                    Text("פעולות")
                } footer: {
                    Text("הקלטה: עד 3 דקות. תוכן מוגן (נטפליקס, דיסני+) יוצא שחור – זו הגבלה של אנדרואיד. הניקוי מוחק קבצים זמניים של כל האפליקציות וסוגר אפליקציות שרצות ברקע. האפליקציה שפתוחה על המסך ממשיכה לרוץ. לא נמחקים נתונים, התחברויות או הגדרות.")
                }

                Section {
                    Toggle("הדלקה מהאייפון", isOn: Binding(
                        get: { store.keepNetwork },
                        set: { on in
                            store.keepNetwork = on
                            Task {
                                if !(await m.setKeepNetwork(on)) {
                                    store.keepNetwork = !on
                                    m.wakeReport = "לא הצליח – ה-ADB לא ענה או שהסטרימר חוסם את זה"
                                }
                            }
                        }))
                    Button {
                        Task { await m.testWake() }
                    } label: {
                        HStack {
                            Label("בדיקת כיבוי והדלקה (דקה)", systemImage: "power")
                            if m.wakeTesting { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(m.wakeTesting)
                    if let r = m.wakeReport {
                        Text(r).font(.footnote).foregroundStyle(.secondary)
                        if !m.wakeTesting {
                            Button("העתקת התוצאה") { UIPasteboard.general.string = r }
                        }
                    }
                } footer: {
                    Text("כשמכבים מהשלט, קובץ עזר קטן משאיר את הסטרימר ברשת כדי שאפשר יהיה להדליק אותו מכאן. הוא רץ רק כשהסטרימר כבוי, אז הצפייה לא מושפעת, אבל הסטרימר צורך יותר חשמל בכיבוי. בכיבוי מהשלט הרגיל זה לא פועל.")
                }

                Section {
                    Toggle("ניקוי אוטומטי כשהשלט מתחבר", isOn: $store.autoClean)
                    if store.autoClean {
                        Picker("לכל היותר פעם ב-", selection: $store.autoCleanHours) {
                            Text("שעה").tag(1)
                            Text("3 שעות").tag(3)
                            Text("6 שעות").tag(6)
                            Text("12 שעות").tag(12)
                            Text("יום").tag(24)
                        }
                    }
                    Toggle("שחרור זיכרון לפני פתיחת אפליקציה", isOn: $store.boostBeforeLaunch)
                    Toggle("אנימציות מהירות (0.5x)", isOn: $store.fastAnimations)
                        .onChange(of: store.fastAnimations) { _, on in
                            Task { await m.applyAnimations(fast: on) }
                        }
                } header: {
                    Text("מיטוב אוטומטי")
                } footer: {
                    Text("הכול אפשר לכבות בכל רגע. כיבוי \"אנימציות מהירות\" מחזיר את ההגדרה המקורית. \"שחרור זיכרון לפני פתיחה\" עובד בפתיחה מהגישה המהירה דרך ADB; אם אפליקציות שרצות ברקע (למשל מוזיקה) נסגרות לך – כבה אותו.")
                }
            }
        }
        .navigationTitle("תחזוקת הסטרימר")
        .navigationBarTitleDisplayMode(.inline)
        .task { if store.useADB { await m.refreshInfo() } }
        .confirmationDialog("להפעיל מחדש את הסטרימר?", isPresented: $confirmReboot, titleVisibility: .visible) {
            Button("הפעלה מחדש", role: .destructive) { Task { await m.reboot() } }
        } message: {
            Text("זה לוקח בערך דקה. השלט יתחבר שוב לבד.")
        }
        .sheet(isPresented: $showShot) {
            if let shot { ScreenshotView(image: shot) }
        }
        .sheet(item: Binding(get: { m.recordedVideo.map(VideoItem.init) },
                             set: { if $0 == nil { m.recordedVideo = nil } })) { v in
            VideoResultView(url: v.url)
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        Section {
            if let i = m.info {
                LabeledContent("דגם", value: i.model)
                LabeledContent("Android", value: i.android)
                gauge("זיכרון (RAM)", i.ramUsedFraction,
                      "\(i.ramAvailMB) MB פנויים מתוך \(i.ramTotalMB) MB")
                gauge("אחסון", i.storageUsedFraction,
                      String(format: "%.1f GB פנויים מתוך %.1f GB", Double(i.storageFreeMB) / 1024, Double(i.storageTotalMB) / 1024))
                LabeledContent("זמן מאז הדלקה", value: uptimeText(i.uptime))
                if let t = i.tempC {
                    LabeledContent("טמפרטורה", value: String(format: "%.0f°C", t))
                }
            } else {
                HStack { ProgressView(); Text(adb.state == .waitingApproval ? "אשר את ההודעה בטלוויזיה" : "טוען…") }
            }
            Button("רענון") { Task { await m.refreshInfo() } }
        } header: {
            Text("מצב הסטרימר")
        }
    }

    private func gauge(_ title: String, _ frac: Double, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(frac * 100))%").foregroundStyle(.secondary).monospacedDigit()
            }
            ProgressView(value: min(1, max(0, frac)))
                .tint(frac > 0.85 ? .red : frac > 0.7 ? .orange : .green)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private func elapsed(_ start: Date, _ now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(start)))
        return String(format: "%d:%02d / 3:00", s / 60, s % 60)
    }

    private func uptimeText(_ t: TimeInterval) -> String {
        let h = Int(t) / 3600, d = h / 24
        if d > 0 { return "\(d) ימים ו-\(h % 24) שעות" }
        return "\(h) שעות ו-\(Int(t) % 3600 / 60) דקות"
    }
}

struct ScreenshotView: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var saved = false

    var body: some View {
        NavigationStack {
            VStack {
                Spacer()
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .padding()
                Spacer()
            }
            .background(Color.black)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("סגירה") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: Image(uiImage: image), preview: SharePreview("צילום מסך", image: Image(uiImage: image)))
                }
                ToolbarItem(placement: .bottomBar) {
                    Button(saved ? "נשמר בתמונות ✓" : "שמירה בתמונות") {
                        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                        saved = true
                    }
                    .disabled(saved)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct VideoItem: Identifiable {
    let url: URL
    var id: String { url.path }
}
