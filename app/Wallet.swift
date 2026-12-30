import SwiftUI
import AVFAudio

@MainActor @objc(WalletRoot) final class WalletRoot: NSObject {
    private static let shortcutPrefix = "com.feiyehua.uidemulator.emulate."
    private static let requests = CardRequests()

    @objc static func makeController() -> UIViewController {
        updateShortcuts(Card.savedCards)
        return UIHostingController(rootView: Wallet().environmentObject(requests))
    }

    fileprivate static func updateShortcuts(_ cards: [Card]) {
        for slot in WidgetSlot.all {
            if let id = slot.cardID, !cards.contains(where: { $0.id == id }) {
                slot.assign(nil, name: nil)
            }
        }
        UIApplication.shared.shortcutItems = cards.prefix(3).map { card in
            UIApplicationShortcutItem(type: shortcutPrefix + card.id.uuidString, localizedTitle: card.name,
                                      localizedSubtitle: "Start Emulation", icon: UIApplicationShortcutIcon(systemImageName: "creditcard"))
        }
    }

    @objc static func openShortcut(_ item: UIApplicationShortcutItem) -> Bool {
        guard item.type.hasPrefix(shortcutPrefix) else { return false }
        return request(String(item.type.dropFirst(shortcutPrefix.count)))
    }

    @objc(openURL:) static func openURL(_ url: URL) -> Bool {
        if url.absoluteString == "uidemulator://widgets" {
            requests.showWidgets = true
            return true
        }
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "uidemulator", parts.host?.lowercased() == "emulate",
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.query == nil, parts.fragment == nil, parts.path.hasPrefix("/") else { return false }
        return request(String(parts.path.dropFirst()))
    }

    private static func request(_ value: String) -> Bool {
        guard let id = UUID(uuidString: value), Card.savedCards.contains(where: { $0.id == id }) else { return false }
        requests.showWidgets = false
        requests.pending = id
        return true
    }
}

private final class CardRequests: ObservableObject {
    @Published var showWidgets = false
    @Published var pending: UUID?
}

private struct Card: Identifiable, Codable {
    let id: UUID
    let name: String
    let uid: Data
    let ink: Ink

    var link: URL { URL(string: "uidemulator://emulate/\(id.uuidString)")! }

    static let storageKey = "wallet.cards"
    static var savedCards: [Card] {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return [] }
        return (try? JSONDecoder().decode([Card].self, from: data)) ?? []
    }

    var number: String { Self.format(uid) }
    static func format(_ data: Data) -> String { data.map { String(format: "%02X", $0) }.joined(separator: " ") }

    static func parse(_ input: String) -> Data? {
        var digits = Array(input.utf8.filter { !" :-_\t\r\n".utf8.contains($0) })
        if digits.starts(with: "0x".utf8) || digits.starts(with: "0X".utf8) { digits.removeFirst(2) }
        guard [8, 14, 20].contains(digits.count), digits.allSatisfy({
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }) else { return nil }
        var bytes = Data()
        for i in stride(from: 0, to: digits.count, by: 2) {
            guard let byte = UInt8(String(decoding: digits[i...i+1], as: UTF8.self), radix: 16) else { return nil }
            bytes.append(byte)
        }
        return bytes
    }
}

private enum Ink: String, Codable, CaseIterable {
    case ocean = "Ocean", pine = "Pine", violet = "Violet", ember = "Ember", graphite = "Graphite"

    var gradient: LinearGradient {
        let colors: [Color]
        switch self {
        case .ocean: colors = [Color(red: 0.05, green: 0.13, blue: 0.38), .blue, .cyan]
        case .pine: colors = [Color(red: 0.01, green: 0.2, blue: 0.22), .teal, .mint]
        case .violet: colors = [.indigo, .purple, .pink]
        case .ember: colors = [Color(red: 0.48, green: 0.07, blue: 0.18), .red, .orange]
        case .graphite: colors = [.black, Color(white: 0.25), Color(white: 0.6)]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

private struct CardFace: View {
    let name: String
    let number: String
    let ink: Ink

    init(_ card: Card) {
        name = card.name
        number = card.number
        ink = card.ink
    }

    init(name: String, number: String, ink: Ink) {
        self.name = name
        self.number = number
        self.ink = ink
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 21, style: .continuous)
        ink.gradient
            .aspectRatio(1.586, contentMode: .fit)
            .overlay {
                Canvas { context, size in
                    for i in 0..<34 {
                        let t = CGFloat(i) / 33
                        let rect = CGRect(x: size.width * (0.28 + t * 0.43), y: size.height * (0.24 - t * 0.43),
                                          width: size.width * 0.88, height: size.height * (1.35 - t * 0.54))
                        context.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.24)), lineWidth: 0.8)
                    }
                }
            }
            .overlay(LinearGradient(colors: [.clear, .black.opacity(0.32)], startPoint: .center, endPoint: .bottom))
            .overlay {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(name).font(.title3.bold()).lineLimit(1)
                        Spacer()
                        Image(systemName: "wave.3.right").font(.title2).accessibilityHidden(true)
                    }
                    Spacer()
                    Text("UID").font(.caption.bold()).tracking(2).opacity(0.8)
                    Text(number).font(.system(.headline, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.55)
                }
                .foregroundColor(.white).padding(22)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.18)))
            .shadow(color: .black.opacity(0.19), radius: 9, y: 4)
            .accessibilityElement(children: .combine)
    }
}

private struct Wallet: View {
    @EnvironmentObject private var requests: CardRequests
    @State private var cards = Card.savedCards
    @State private var adding = false
    @State private var debugging = false

    private func save(_ cards: [Card]) {
        guard let data = try? JSONEncoder().encode(cards) else { return }
        UserDefaults.standard.set(data, forKey: Card.storageKey)
        self.cards = cards
        WalletRoot.updateShortcuts(cards)
    }

    var body: some View {
        NavigationStack {
            Group {
                if cards.isEmpty {
                    ScrollView {
                    VStack(spacing: 14) {
                        ZStack {
                            ForEach(0..<3) { i in
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .fill([Ink.ember, .violet, .ocean][i].gradient)
                                    .frame(width: 152, height: 96)
                                    .overlay(alignment: .topTrailing) {
                                        Image(systemName: "wave.3.right").foregroundColor(.white).padding()
                                    }
                                    .shadow(color: .black.opacity(0.16), radius: 7, y: 4)
                                    .rotationEffect(.degrees(Double(i - 1) * 12))
                                    .offset(x: CGFloat(i - 1) * 23, y: CGFloat(i) * 17)
                            }
                        }.padding(.bottom, 52).accessibilityHidden(true)
                        Text("Add your first card").font(.title2.bold())
                        Text("Save a UID, then tap the card to start emulation.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button { adding = true } label: { Label("Add Card", systemImage: "plus") }
                            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).padding(.top, 12)
                    }.padding(.horizontal, 32).padding(.top, 90)
                    }
                } else {
                    CardDeck(cards: cards, adding: $adding, debugging: $debugging) { id in
                        save(cards.filter { $0.id != id })
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Wallet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { requests.showWidgets = true } label: { Label("Lock Screen Widgets", systemImage: "lock.rectangle.stack") }
                }
                if cards.isEmpty {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button { debugging = true } label: { Label("Debug", systemImage: "wrench.and.screwdriver") }
                    }
                }
            }
            .sheet(isPresented: $requests.showWidgets) {
                WidgetSettings(cards: cards)
            }
            .sheet(isPresented: $adding) {
                AddCard(cards: cards) { save([$0] + cards) }
            }
            .sheet(isPresented: $debugging) {
                NavigationStack {
                    DebugPage().navigationTitle("Debug").navigationBarTitleDisplayMode(.inline)
                        .toolbar { Button("Done") { debugging = false } }
                }
            }
        }
    }
}

private struct WidgetSettings: View {
    let cards: [Card]
    @Environment(\.dismiss) private var dismiss
    @State private var selections = WidgetSlot.all.map(\.cardID)

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(WidgetSlot.all) { slot in
                        Picker(slot.title, selection: Binding<UUID?>(
                            get: { selections[slot.id - 1] },
                            set: { id in
                                selections[slot.id - 1] = id
                                slot.assign(id, name: cards.first { $0.id == id }?.name)
                            }
                        )) {
                            Text("Unassigned").tag(nil as UUID?)
                            ForEach(cards) { card in
                                Text(card.name).tag(Optional(card.id))
                            }
                        }
                    }
                } footer: {
                    Text(cards.isEmpty ? "Add a card to your wallet first." : "Touch and hold the Lock Screen, tap Customize, then add the matching UID Emulator widget. Tap it to open the app and start emulation.")
                }
            }
            .navigationTitle("Lock Screen Widgets").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

private struct DebugPage: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> ViewController { ViewController() }
    func updateUIViewController(_ controller: ViewController, context: Context) {}
}

private struct AddCard: View {
    let cards: [Card]
    let add: (Card) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var input = ""
    @State private var ink = Ink.ocean
    private var uid: Data? { Card.parse(input) }
    private var duplicate: Bool { cards.contains { $0.uid == uid } }
    private var title: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Card \(cards.count + 1)" : trimmed
    }

    var body: some View {
        NavigationStack {
            Form {
                CardFace(name: title, number: uid.map(Card.format) ?? "•• •• •• ••", ink: ink)
                    .frame(maxWidth: 420).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                Section {
                    TextField("Card name (optional)", text: $name)
                    TextField("UID, e.g. 04 A1 B2 C3 D4 E5 F6", text: $input)
                        .keyboardType(.asciiCapable).textInputAutocapitalization(.characters).autocorrectionDisabled()
                } footer: {
                    if duplicate { Text("This UID is already in your wallet.").foregroundColor(.red) }
                    else if let uid { Text("\(uid.count) bytes") }
                    else { Text("Enter 8, 14 or 20 hexadecimal digits. Spaces and colons are optional.") }
                }
                Section("Card Color") {
                    HStack {
                        ForEach(Ink.allCases, id: \.self) { color in
                            Button { ink = color } label: {
                                Circle().fill(color.gradient).frame(width: 36, height: 36)
                                    .overlay { if ink == color { Image(systemName: "checkmark").foregroundColor(.white).bold() } }
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }.buttonStyle(.plain).accessibilityLabel(color.rawValue)
                                .accessibilityAddTraits(ink == color ? .isSelected : [])
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Add Card").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let uid, !duplicate else { return }
                        add(Card(id: UUID(), name: title, uid: uid, ink: ink))
                        dismiss()
                    }.disabled(uid == nil || duplicate)
                }
            }
        }
    }
}

@MainActor private final class CardFeedback: ObservableObject {
    private let impact = UIImpactFeedbackGenerator(style: .light)
    private let ping: AVAudioPlayer?

    init() {
        // A short bell that respects silent mode and mixes with other audio.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        let rate = 44100
        let frames = rate / 4
        var wave = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { wave.append(contentsOf: $0) }
        }
        wave.append(contentsOf: "RIFF".utf8)
        append(UInt32(36 + frames * 2))
        wave.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1)) // PCM
        append(UInt16(1)) // Mono
        append(UInt32(rate))
        append(UInt32(rate * 2))
        append(UInt16(2))
        append(UInt16(16))
        wave.append(contentsOf: "data".utf8)
        append(UInt32(frames * 2))
        for i in 0..<frames {
            let t = Double(i) / Double(rate)
            let phase = 2 * Double.pi * 1175 * t
            let envelope = min(1, t * 250) * exp(-23 * t)
            let tone = sin(phase) + 0.24 * sin(phase * 2.04) * exp(-18 * t)
            append(Int16(9000 * envelope * tone))
        }
        ping = try? AVAudioPlayer(data: wave)
    }

    func switching() {
        impact.impactOccurred(intensity: 0.45)
        impact.prepare()
    }

    func started() {
        impact.impactOccurred(intensity: 0.65)
        ping?.currentTime = 0
        ping?.play()
    }
}

private struct DeckButtonStyle: ButtonStyle {
    let canSwitch: Bool
    @Binding var handledHold: Bool
    let onHold: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? -0.16 : 0)
            .animation(.easeOut(duration: 0.09), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { pressed in
                if pressed { handledHold = false }
            }
            .task(id: configuration.isPressed && canSwitch) {
                guard configuration.isPressed, canSwitch else { return }
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard !Task.isCancelled else { return }
                // Consume the release even if this card has already moved to the top.
                handledHold = true
                onHold()
            }
    }
}

private struct DeckButton: View {
    let card: Card
    let canSwitch: Bool
    let tap: () -> Void
    let onHold: () -> Void
    @State private var handledHold = false

    var body: some View {
        Button {
            defer { handledHold = false }
            if !handledHold { tap() }
        } label: {
            CardFace(card).contentShape(Rectangle())
        }
        .buttonStyle(DeckButtonStyle(canSwitch: canSwitch, handledHold: $handledHold, onHold: onHold))
        .accessibilityActions {
            if canSwitch { Button("Switch to this card", action: onHold) }
        }
    }
}

private struct CardDeck: View {
    @StateObject private var feedback = CardFeedback()
    @EnvironmentObject private var requests: CardRequests
    let cards: [Card]
    @Binding var adding: Bool
    @Binding var debugging: Bool
    let remove: (UUID) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selected: Card?
    @State private var busy = false
    @State private var active = false
    @State private var error: String?
    @State private var deleting = false
    @State private var shortcutHelp = false

    private func handleRequest() {
        guard let id = requests.pending, !busy else { return }
        guard let card = cards.first(where: { $0.id == id }) else { requests.pending = nil; return }
        adding = false
        debugging = false
        deleting = false
        shortcutHelp = false
        if active && selected?.id != id {
            stop {}
            return
        }
        requests.pending = nil
        if !active { start(card) }
    }

    private var motion: Animation? {
        reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.87)
    }

    private func start(_ card: Card) {
        withAnimation(motion) { selected = card }
        busy = true
        error = nil
        UIDNFCDClient.shared().start(uid: card.uid) { success, message in
            busy = false
            active = success
            if selected == nil {
                if success { stop {} } else { handleRequest() }
                return
            }
            if success {
                Task { @MainActor in
                    guard active, !busy, selected?.id == card.id,
                          requests.pending == nil || requests.pending == card.id else { return }
                    feedback.started()
                }
            } else { error = message }
            handleRequest()
        }
    }

    private func stop(then action: @escaping () -> Void) {
        guard active else { action(); return }
        busy = true
        error = nil
        UIDNFCDClient.shared().stop { success, message in
            busy = false
            if success {
                active = false
                action()
                handleRequest()
            } else {
                requests.pending = nil
                error = message
            }
        }
    }

    private func spread() {
        requests.pending = nil
        withAnimation(motion) { selected = nil }
        if !busy { stop {} }
    }

    private func switchTo(_ card: Card) {
        guard active, !busy, let selected, selected.id != card.id else { return }
        feedback.switching()
        requests.pending = card.id
    }

    @ViewBuilder private func deckCard(_ card: Card, width: CGFloat) -> some View {
        let tucked = selected != nil && selected?.id != card.id
        DeckButton(card: card, canSwitch: tucked && active && !busy) {
            if selected != nil { spread() } else if !busy { start(card) }
        } onHold: {
            switchTo(card)
        }
        .frame(width: width, height: width / 1.586)
        .accessibilityHint(selected != nil ? "Show all cards" : "Start emulation")
    }

    var body: some View {
        GeometryReader { viewport in
            let width = min(480, viewport.size.width - 36)
            let height = width / 1.586
            let available = viewport.size.height
            let step = min(112, max(76, (available - height - 76) / CGFloat(max(1, cards.count - 1))))
            let end = 16 + CGFloat(cards.count - 1) * step + height
            let selectedIndex = cards.firstIndex { $0.id == selected?.id } ?? -1
            let layers = min(3, max(0, cards.count - 2))
            let reveal = min(54, max(8, (available - height - 290) / CGFloat(max(1, layers))))
            let stackHeight: CGFloat = cards.count > 1 ? 62 + CGFloat(layers) * reveal : 0
            ScrollView(showsIndicators: false) {
                // Keep the scroll extent constant so returning to a long deck preserves its position.
                GeometryReader { content in
                    let top = -content.frame(in: .named("deck")).minY
                    ZStack(alignment: .top) {
                        ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                            let focused = selected?.id == card.id
                            let depth = min(layers, cards.count - index - 1 - (selectedIndex > index ? 1 : 0))
                            let resting = 16 + CGFloat(index) * step
                            let tucked = available - 62 - CGFloat(depth) * reveal
                            deckCard(card, width: width)
                            .scaleEffect(selected == nil || focused ? 1 : 1 - CGFloat(depth) * 0.035, anchor: .top)
                            .offset(y: selected == nil ? resting : top + (focused ? 16 : tucked))
                            .zIndex(focused ? Double(cards.count) : Double(index))
                        }
                        if selected == nil {
                            Text(busy ? "Finishing session…" : "Tap a card to start emulation")
                                .font(.footnote).foregroundStyle(.secondary).offset(y: end + 18)
                        }
                    }.frame(maxWidth: .infinity, alignment: .top)
                }.frame(height: max(available, end + 64))
            }
            .coordinateSpace(name: "deck")
            .scrollDisabled(selected != nil)
            .overlay(alignment: .top) {
                if let card = selected {
                    ScrollView {
                        status(card).padding(.vertical, 16).padding(.horizontal, 20)
                            .frame(maxWidth: .infinity, minHeight: max(0, available - height - 20 - stackHeight))
                    }
                    .padding(.top, height + 20)
                    .padding(.bottom, stackHeight)
                    .transition(.opacity)
                }
            }
        }
        .toolbar {
            if let card = selected {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Menu {
                        Button { UIPasteboard.general.string = card.link.absoluteString } label: {
                            Label("Copy Card Link", systemImage: "doc.on.doc")
                        }
                        ShareLink(item: card.link.absoluteString) { Label("Share Card Link", systemImage: "square.and.arrow.up") }
                        Button { shortcutHelp = true } label: {
                            Label("Add to Home Screen…", systemImage: "plus.app")
                        }
                    } label: { Label("Share Card", systemImage: "square.and.arrow.up") }
                    .alert("Add to Home Screen", isPresented: $shortcutHelp) {
                        Button("Copy Link") { UIPasteboard.general.string = card.link.absoluteString }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Copy this link. In Shortcuts, create a shortcut with the Open URLs action and paste the link. Tap the shortcut name, then Add to Home Screen. The link works only on this device while the card is saved.")
                    }
                    Button(role: .destructive) { deleting = true } label: { Label("Delete Card", systemImage: "trash") }
                        .disabled(busy)
                        .confirmationDialog("Delete this card?", isPresented: $deleting, titleVisibility: .visible) {
                            Button("Delete Card", role: .destructive) {
                                stop {
                                    if requests.pending == card.id { requests.pending = nil }
                                    withAnimation(motion) { selected = nil; remove(card.id) }
                                }
                            }
                        }
                }
            } else {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button { debugging = true } label: { Label("Debug", systemImage: "wrench.and.screwdriver") }.disabled(busy)
                    Button { adding = true } label: { Label("Add Card", systemImage: "plus.circle.fill") }
                }
            }
        }
        .onAppear { handleRequest() }
        .onChange(of: requests.pending) { _ in handleRequest() }
        .alert("Couldn’t stop emulation", isPresented: Binding(
            get: { selected == nil && active && error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("Retry") { stop {} }
            Button("Cancel", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    @ViewBuilder private func status(_ card: Card) -> some View {
        VStack(spacing: 14) {
            if busy {
                ProgressView(active ? "Stopping…" : "Starting…")
            } else {
                if let error {
                    Label(active ? "Couldn’t stop emulation" : "Couldn’t start emulation", systemImage: "exclamationmark.triangle.fill").foregroundColor(.orange)
                    Text(error).font(.footnote).textSelection(.enabled).foregroundStyle(.secondary)
                } else if active {
                    Image(systemName: "wave.3.right.circle.fill").font(.system(size: 48)).foregroundColor(.green)
                    Text("Emulating").font(.title2.bold())
                    Text("Hold the top of your iPhone near the reader.").foregroundStyle(.secondary)
                } else { Text("Emulation stopped").foregroundStyle(.secondary) }
                Button(active ? "Stop Emulation" : "Start Emulation") {
                    if active { stop {} } else { start(card) }
                }.buttonStyle(.borderedProminent).tint(active ? .red : .blue).buttonBorderShape(.capsule)
            }
        }.multilineTextAlignment(.center)
    }
}
