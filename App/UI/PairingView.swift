import SwiftUI

struct PairingView: View {
    let device: TVDevice
    var onSuccess: (() -> Void)? = nil

    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    @Environment(\.dismiss) private var dismiss

    enum Phase: Equatable { case starting, enterCode, verifying, wrong, failed(String), success }

    @State private var phase: Phase = .starting
    @State private var code = ""
    @State private var pairing: Pairing?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Image(systemName: phase == .success ? "checkmark.circle.fill" : "tv.and.mediabox")
                    .font(.system(size: 54))
                    .foregroundStyle(phase == .success ? .green : .white.opacity(0.85))
                    .padding(.top, 24)

                Text("צימוד ל\(device.name)")
                    .font(.title3.bold())

                Group {
                    switch phase {
                    case .starting:
                        HStack(spacing: 10) { ProgressView(); Text("שולח בקשה לטלוויזיה…") }
                            .foregroundStyle(.secondary)
                    case .enterCode, .verifying, .wrong:
                        Text("הקלד את הקוד בן 6 התווים שמופיע עכשיו על מסך הטלוויזיה")
                            .foregroundStyle(.secondary)
                    case .failed(let msg):
                        Text(msg).foregroundStyle(.red)
                    case .success:
                        Text("מעולה! מעכשיו השלט יתחבר אוטומטית.").foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)

                if [.enterCode, .verifying, .wrong].contains(phase) {
                    codeBoxes
                    if phase == .wrong {
                        Text("הקוד לא נכון, נסה שוב").foregroundStyle(.red).font(.footnote)
                    }
                    Button {
                        submit()
                    } label: {
                        Group {
                            if phase == .verifying { ProgressView().tint(.black) } else { Text("צימוד") }
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.white)
                    .foregroundStyle(.black)
                    .disabled(code.count != 6 || phase == .verifying)
                    .padding(.horizontal, 30)
                }

                if isFailed {
                    Button("נסה שוב") { restart() }
                        .buttonStyle(.borderedProminent)
                }

                Spacer()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("ביטול") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { restart() }
        .onDisappear { pairing?.cancel() }
        .interactiveDismissDisabled(phase == .verifying)
    }

    private var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    private var codeBoxes: some View {
        ZStack {
            TextField("", text: $code)
                .keyboardType(.asciiCapable)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($focused)
                .opacity(0.01)
                .onChange(of: code) { _, new in
                    let filtered = String(new.uppercased().filter { "0123456789ABCDEF".contains($0) }.prefix(6))
                    if filtered != new { code = filtered }
                    if phase == .wrong { phase = .enterCode }
                    if filtered.count == 6 { submit() }
                }
            HStack(spacing: 10) {
                ForEach(0..<6, id: \.self) { i in
                    let chars = Array(code)
                    Text(i < chars.count ? String(chars[i]) : "")
                        .font(.system(size: 28, weight: .bold, design: .monospaced))
                        .frame(width: 44, height: 56)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color.white.opacity(0.08))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(i == chars.count ? Color.white.opacity(0.6) : (phase == .wrong ? Color.red : Color.white.opacity(0.12)),
                                              lineWidth: 1.5)
                        )
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
    }

    private func restart() {
        pairing?.cancel()
        code = ""
        phase = .starting
        let p = Pairing(host: device.host)
        p.onEvent = { ev in
            switch ev {
            case .showCode:
                phase = .enterCode
                focused = true
            case .wrongCode:
                if phase == .verifying || phase == .enterCode {
                    phase = .wrong
                    code = ""
                }
            case .success:
                phase = .success
                var d = device
                d.paired = true
                store.makeDefault(d)
                store.setPaired(d.host, true)
                remote.connect(to: store.defaultDevice)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
                    dismiss()
                    onSuccess?()
                }
            case .failed(let msg):
                if phase != .success { phase = .failed(msg) }
            }
        }
        pairing = p
        p.start()
    }

    private func submit() {
        guard code.count == 6, phase != .verifying else { return }
        phase = .verifying
        pairing?.submit(code: code)
    }
}
