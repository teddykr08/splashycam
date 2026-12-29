import SwiftUI

// Raw values are stable bit positions, not the order of the controls.
enum ClipRule: Int, CaseIterable {
    case date = 0, target = 1, ending = 2, clean = 3, crosshair = 4, both = 5
    var bit: Int { 1 << rawValue }
    var title: String {
        switch self {
        case .date: "Date and time"
        case .target: "Target name"
        case .ending: "End on me"
        case .clean: "Also save a clean copy"
        case .crosshair: "Crosshair on the clip"
        case .both: "Both cameras (film me too)"
        }
    }
    var request: String {
        switch self {
        case .date: "Show the recording date and time."
        case .target: "Add a target name when saving."
        case .ending: "End on me · Record 3 seconds with the front camera and mic after you tap stop."
        case .clean: "Save a second, clean rear-camera copy."
        case .crosshair: "Show the crosshair in the saved clip."
        case .both: "Record the front and rear cameras with mic audio in both Scope and Handheld on supported phones."
        }
    }
}

struct HostRules: Codable, Equatable {
    private static let alphabet = Array("23456789ABCDEFGHJKMNPQRSTUVWXYZ")
    private static let validBits = 0x3f
    private(set) var bits = 0
    private var legacyOff = 0

    init() {}
    subscript(_ rule: ClipRule) -> Bool {
        get { bits & rule.bit != 0 }
        set { bits = newValue ? bits | rule.bit : bits & ~rule.bit }
    }
    func sets(_ rule: ClipRule) -> Bool { (bits | legacyOff) & rule.bit != 0 }
    var requested: [ClipRule] { ClipRule.allCases.filter(sets) }

    // Version 2, two base-31 digits and a weighted check digit. Distinct
    // nonzero weights catch any one substitution and adjacent transposition.
    private static func check(_ high: Int, _ low: Int) -> Int {
        (2 + 3 * high + 7 * low) % alphabet.count
    }
    var code: String {
        let (high, low) = bits.quotientAndRemainder(dividingBy: Self.alphabet.count)
        let digits = Self.alphabet
        return "2" + String([digits[high], digits[low], digits[Self.check(high, low)]])
    }

    init?(_ input: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= 48 else { return nil }
        if text.uppercased().hasPrefix("SC1-") {
            let fields = text.dropFirst(4).split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard let flags = fields.first, flags.count == 3,
                  flags.allSatisfy({ $0 == "1" || $0 == "0" }) else { return nil }
            for (rule, flag) in zip([ClipRule.date, .ending, .clean], flags) {
                if flag == "1" { self[rule] = true } else { legacyOff |= rule.bit }
            }
            // Older codes could contain a literal name. Never store it in
            // the host record or replace the player's name on reset.
            if fields.count == 2 {
                let name = fields[1].trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, name.count <= 40, name.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
                self[.target] = true
            }
            return
        }
        guard text.utf8.count == 4, text.allSatisfy(\.isASCII), text.first == "2" else { return nil }
        let digits = text.uppercased().dropFirst().compactMap { Self.alphabet.firstIndex(of: $0) }
        guard digits.count == 3, Self.check(digits[0], digits[1]) == digits[2] else { return nil }
        bits = digits[0] * Self.alphabet.count + digits[1]
        guard (1...Self.validBits).contains(bits) else { return nil }
    }

    func changed(_ rule: ClipRule, in options: Options) -> Bool {
        guard sets(rule) else { return false }
        return options.ruleEnabled(rule) != self[rule]
    }
    func differs(from options: Options) -> Bool {
        requested.contains { changed($0, in: options) }
    }

    func apply(to options: inout Options) {
        for rule in requested { options.setRule(rule, self[rule]) }
    }
}

extension Options {
    func ruleEnabled(_ rule: ClipRule) -> Bool {
        switch rule {
        case .date: showTimestamp
        case .target: askForTarget == true
        case .ending: endOnMe
        case .clean: saveCleanCopy
        case .crosshair: decoration
        case .both: scope ? filmMeToo == true : face != .off
        }
    }

    mutating func setRule(_ rule: ClipRule, _ enabled: Bool) {
        switch rule {
        case .date: showTimestamp = enabled
        case .target: askForTarget = enabled
        case .ending: endOnMe = enabled
        case .clean: saveCleanCopy = enabled
        case .crosshair: decoration = enabled
        case .both:
            filmMeToo = enabled
            if enabled && face == .off { face = .bubble }
            if !enabled { face = .off }
        }
    }
}

// This record is separate from the player's mutable Options. Save only
// rule states, never a snapshot of aim, appearance or the player's name.
struct HostAgreement: Codable {
    let original: HostRules
    private let previous: HostRules
    private let previousFace: Face
    private static let key = "SplashyCam.hostAgreement"

    init(_ rules: HostRules, before options: Options) {
        original = rules
        var before = HostRules()
        for rule in rules.requested { before[rule] = options.ruleEnabled(rule) }
        before[.both] = options.filmMeToo == true
        previous = before
        previousFace = options.face
    }

    func remove(from options: inout Options) {
        // Either mode may have been switched off independently since acceptance.
        if original[.both] {
            if options.filmMeToo == true { options.filmMeToo = previous[.both] }
            // Changing Bubble to Split changes framing, not consent.
            if previousFace == .off { options.face = .off }
        }
        for rule in original.requested where rule != .both && original[rule] && options.ruleEnabled(rule) {
            options.setRule(rule, previous[rule])
        }
        // Legacy codes can force options off. Restore non-capture choices
        // only while they still match that request. Never restart a selfie.
        for rule in [ClipRule.date, .clean] where original.sets(rule) && !original[rule] {
            if !options.ruleEnabled(rule) { options.setRule(rule, previous[rule]) }
        }
        options.askForTarget = nil
    }

    static func load() -> Self? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
    static func store(_ value: Self?) {
        if let value, let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

extension CameraModel {
    var host: HostRules? { agreement?.original }

    func frontRuleUnavailable(_ options: Options) -> Bool {
        guard host?[.both] == true, options.ruleEnabled(.both) else { return false }
        if options.scope && !Capture.supportsScopePair { return true }
        if !options.scope && !Capture.supportsHandheldPair { return true }
        return frontPaused && camera?.scope == options.scope
    }

    func accept(_ rules: HostRules, options: inout Options) {
        agreement?.remove(from: &options)
        agreement = HostAgreement(rules, before: options)
        rules.apply(to: &options)
        options.persist()
    }

    func removeHost(options: inout Options) {
        agreement?.remove(from: &options)
        agreement = nil
        options.persist()
    }
}

struct HostNote: View {
    var body: some View {
        Text("your host asked for this.")
            .font(.brandDetail).foregroundStyle(Color.warning)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct HostRulesScreen: View {
    @Binding var options: Options
    @ObservedObject var model: CameraModel
    var firstLaunch = false
    let finish: () -> Void
    @State private var making = false
    @State private var input = ""
    @FocusState private var typing: Bool

    private var proposal: HostRules? { HostRules(input) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if firstLaunch {
                    CameraMark(side: 68)
                    BrandTitle(text: "got a host code?", size: 31)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    entry
                } else {
                    HStack {
                        BrandTitle(text: "host rules")
                        Spacer()
                        Button("done", action: finish).buttonStyle(SplashButton())
                    }.dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    if let rules = model.host {
                        current(rules)
                    }
                    Text(model.host == nil ? "got a host code?" : "use a different code")
                        .font(.headlineBrand(21))
                    entry
                    Button { typing = false; making = true } label: {
                        Text("make a code for my game").frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center).padding(.vertical, 8)
                    }.buttonStyle(SplashButton(fill: .sky))
                }
            }.padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if firstLaunch {
                Button("skip, i don't have one", action: finish)
                    .buttonStyle(SplashButton(fill: .white))
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(Color.cream)
                    .overlay(alignment: .top) { Divider() }
            }
        }
        .foregroundStyle(Color.navy).font(.brandLabel).background(SplashBackdrop())
        .sheet(isPresented: $making) { MakeHostCode() }
    }

    @ViewBuilder private var entry: some View {
        TextField("Host code", text: $input)
            .focused($typing).textInputAutocapitalization(.characters)
            .keyboardType(.asciiCapable).autocorrectionDisabled()
            .submitLabel(.done).onSubmit { typing = false }
            .font(.headlineBrand(24)).padding(14).cardSurface().accessibilityLabel("Host code")
        if let rules = proposal {
            VStack(alignment: .leading, spacing: 12) {
                Text("your host asks you to").font(.headlineBrand(19))
                ForEach(rules.requested, id: \.self) { rule in
                    Label(rules[rule] ? rule.request : "Turn off " + rule.title + ".", systemImage: "checkmark")
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle((rule == .ending || rule == .both) && rules[rule] ? Color.warning : Color.navy)
                }
                Text("These choices stay on this phone until you change or remove them.")
                    .font(.brandDetail)
            }.padding(14).cardSurface()
            Button {
                model.accept(rules, options: &options)
                finish()
            } label: {
                Text("use these rules").frame(maxWidth: .infinity)
            }.buttonStyle(SplashButton())
        } else if !input.isEmpty && (!typing || input.count >= 4) {
            Text("that code doesn't look right. check it with your host.")
                .foregroundStyle(Color.warning).accessibilityIdentifier("invalidCode")
        }
    }

    private func current(_ rules: HostRules) -> some View {
        let changed = rules.differs(from: options)
        let unavailable = model.frontRuleUnavailable(options)
        return VStack(alignment: .leading, spacing: 12) {
            Text("your host’s rules").font(.headlineBrand(21))
            ForEach(rules.requested, id: \.self) { rule in
                VStack(alignment: .leading, spacing: 3) {
                    Toggle(rule.title, isOn: Binding(
                        get: { options.ruleEnabled(rule) },
                        set: { options.setRule(rule, $0) }
                    )).tint(.sky)
                    if rules.changed(rule, in: options) { HostNote() }
                    if rule == .both {
                        Text("Applies to Scope and Handheld. Turn off End on me separately to skip selfies.")
                            .font(.brandDetail)
                    }
                    if rule == .ending {
                        Text("Record 3 seconds with the front camera and mic after you tap stop.")
                            .font(.brandDetail)
                    }
                }
            }
            Text("You can change any rule. Your host decides what counts.").font(.brandDetail)
            if unavailable {
                Text("Both cameras requested. This mode is using the rear camera only.")
                    .foregroundStyle(Color.warning).font(.brandDetail)
            }
            Button {
                rules.apply(to: &options)
                options.persist()
            } label: {
                Text(changed ? "reset to host settings" : unavailable ? "rear camera only" : "matches your host")
                    .multilineTextAlignment(.center).padding(.vertical, 8).frame(maxWidth: .infinity)
            }.buttonStyle(SplashButton(fill: changed ? .tangerine : Color.gray.opacity(0.3)))
                .disabled(!changed)
            Button("remove host rules") { model.removeHost(options: &options) }
                .foregroundStyle(Color.warning).frame(maxWidth: .infinity, minHeight: 44)
        }.padding(14).cardSurface()
    }
}

private struct MakeHostCode: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft = HostRules()
    @State private var copied: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    BrandTitle(text: "my game")
                    Spacer()
                    Button("done") { dismiss() }.buttonStyle(SplashButton())
                }.dynamicTypeSize(...DynamicTypeSize.xxLarge)
                Text("Choose what you want in each clip.")
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(ClipRule.allCases, id: \.self) { rule in
                        Toggle(rule.title, isOn: Binding(get: { draft[rule] }, set: { draft[rule] = $0 }))
                            .accessibilityIdentifier("makeRule.\(rule.rawValue)")
                            .frame(minHeight: 44).tint(.sky)
                        if rule == .ending {
                            Text("3 seconds of front camera and mic after stop.").font(.brandDetail)
                        }
                        if rule != .both { Divider() }
                    }
                }.padding(.horizontal, 14).padding(.vertical, 6).cardSurface()
                if draft.bits == 0 {
                    Text("Choose a rule to make your code.").font(.brandDetail)
                } else {
                    let code = draft.code
                    Text(code).font(.headlineBrand(34)).tracking(5).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity).padding(.vertical, 6).cardSurface(.sky)
                        .accessibilityLabel(code.map(String.init).joined(separator: " "))
                        .accessibilityIdentifier("gameCode")
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { actions(code) }.fixedSize()
                        VStack(spacing: 12) { actions(code) }
                    }.frame(maxWidth: .infinity)
                }
            }.padding(.horizontal, 20).padding(.vertical, 12)
        }.foregroundStyle(Color.navy).font(.brandLabel).background(SplashBackdrop())
    }

    @ViewBuilder private func actions(_ code: String) -> some View {
        Button {
            UIPasteboard.general.string = code
            copied = code
        } label: {
            Label(copied == code ? "copied" : "copy", systemImage: "doc.on.doc")
        }.buttonStyle(SplashButton(fill: .white))
        ShareLink(item: code) { Label("share", systemImage: "square.and.arrow.up") }
            .buttonStyle(SplashButton())
    }
}
