import SwiftUI

@MainActor @objc(WalletRoot) final class WalletRoot: NSObject {
    @objc static func makeController() -> UIViewController {
        UIHostingController(rootView: Wallet())
    }
}

private struct Card: Identifiable, Codable {
    let id: UUID
    let name: String
    let uid: Data
    let ink: Ink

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
    @AppStorage("wallet.cards") private var saved = Data()
    @State private var adding = false
    @State private var debugging = false
    @State private var selected: Card?

    private var cards: [Card] { (try? JSONDecoder().decode([Card].self, from: saved)) ?? [] }

    private func save(_ cards: [Card]) {
        if let data = try? JSONEncoder().encode(cards) { saved = data }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if cards.isEmpty {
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
                } else {
                    VStack(spacing: 0) {
                        ForEach(cards) { card in
                            Button { selected = card } label: { CardFace(card) }
                                .buttonStyle(.plain)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityHint("Opens the card and starts emulation")
                                .frame(height: card.id == cards.last?.id ? nil : 78, alignment: .top)
                                .contentShape(Rectangle())
                        }
                    }.frame(maxWidth: 480).padding(20)
                    Text("Tap a card to start emulation").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Wallet")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button { debugging = true } label: { Label("Debug", systemImage: "wrench.and.screwdriver") }
                    Button { adding = true } label: { Label("Add Card", systemImage: "plus.circle.fill") }
                }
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
            .fullScreenCover(item: $selected) { card in
                CardSession(card: card) { save(cards.filter { $0.id != card.id }) }
            }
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

private struct CardSession: View {
    let card: Card
    let remove: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var active = false
    @State private var error: String?
    @State private var deleting = false

    private func start() {
        busy = true
        error = nil
        UIDNFCDClient.shared().start(uid: card.uid) { success, message in
            busy = false
            active = success
            if !success { error = message }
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
            } else { error = message }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    CardFace(card).padding(.bottom, 20)
                    if busy {
                        ProgressView(active ? "Stopping…" : "Starting…")
                    } else {
                        if let error {
                            Label(active ? "Couldn’t stop emulation" : "Couldn’t start emulation", systemImage: "exclamationmark.triangle.fill").foregroundColor(.orange)
                            Text(error).font(.footnote).textSelection(.enabled).foregroundStyle(.secondary)
                            if active {
                                Button("Close Anyway — Emulation May Still Be Active") { dismiss() }
                                    .font(.footnote)
                            }
                        } else if active {
                            Image(systemName: "wave.3.right.circle.fill").font(.system(size: 58)).foregroundColor(.green)
                            Text("Emulating").font(.title2.bold())
                            Text("Hold the top of your iPhone near the reader.").foregroundStyle(.secondary)
                        } else { Text("Emulation stopped").foregroundStyle(.secondary) }
                        Button(active ? "Stop Emulation" : "Start Emulation") {
                            if active { stop {} } else { start() }
                        }.buttonStyle(.borderedProminent).tint(active ? .red : .blue).controlSize(.large).buttonBorderShape(.capsule)
                    }
                }.frame(maxWidth: 480).padding(20)
            }
            .navigationTitle("Card Details").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") { stop { dismiss() } }.disabled(busy)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(role: .destructive) { deleting = true } label: { Label("Delete Card", systemImage: "trash") }
                        .disabled(busy)
                        .confirmationDialog("Delete this card?", isPresented: $deleting, titleVisibility: .visible) {
                            Button("Delete Card", role: .destructive) { stop { remove(); dismiss() } }
                            Button("Cancel", role: .cancel) {}
                        }
                }
            }
        }.onAppear(perform: start)
    }
}
