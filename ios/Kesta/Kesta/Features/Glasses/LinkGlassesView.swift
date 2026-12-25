import ProductKit
import SwiftUI
import TrainingKit

/// Typing the code the glasses show, and linking them.
@MainActor
@Observable
final class LinkGlassesModel {
    enum State: Equatable {
        case entering
        case linking
        case failed(LensSync.LinkError)
        case linked
    }

    private(set) var state: State = .entering
    /// The code as typed, kept to the code alphabet and six characters.
    var code = "" {
        didSet {
            let cleaned = String(code.uppercased().filter(LensSync.codeAlphabet.contains).prefix(LensSync.codeLength))
            // Look-alikes the alphabet leaves out get a hint; other characters just disappear.
            if code.uppercased().contains(where: { "IO01".contains($0) }) { typedLookAlike = true }
            if cleaned != code { code = cleaned }
            if case .failed = state { state = .entering }
        }
    }
    private(set) var typedLookAlike = false
    private let lens: LensSync

    init(lens: LensSync) {
        self.lens = lens
    }

    var canLink: Bool { LensSync.isLinkCode(code) && state != .linking && state != .linked }

    func link() async {
        guard canLink else { return }
        state = .linking
        do {
            try await lens.link(code: code)
            state = .linked
        } catch {
            state = .failed(error)
        }
    }
}

extension LensSync.LinkError {
    var message: LocalizedStringResource {
        switch self {
        case .invalidCode: "Enter all six characters."
        case .expired: "That code has expired or doesn't exist. Codes last 10 minutes, so check the glasses for a new one."
        case .alreadyLinked: "Those glasses are linked to another Kesta account. Unlink them on the glasses, then try their new code."
        case .offline: "You're offline. Connect to the internet, then try again."
        case .notSignedIn: "Kesta is still signing in. Try again in a moment."
        case .unexpected: "Kesta couldn't link the glasses. Try again in a moment."
        }
    }
}

struct LinkGlassesView: View {
    @State private var model: LinkGlassesModel
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppEnvironment.self) private var environment: AppEnvironment?

    init(lens: LensSync) {
        _model = State(initialValue: LinkGlassesModel(lens: lens))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xLarge) {
                if model.state == .linked {
                    linked
                } else {
                    entry
                }
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.small)
            .padding(.bottom, Spacing.huge)
            .animation(reduceMotion ? nil : .kesta, value: model.state)
        }
        .onChange(of: model.state) { _, state in
            if state == .linked { environment?.analytics.track(.glassesLinked) }
        }
        .scrollDismissesKeyboard(.never)
        .background(KestaColor.ground)
        .navigationTitle("Link glasses")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaBar(edge: .bottom) {
            Group {
                if model.state == .linked {
                    Button("Done") { dismiss() }
                        .buttonStyle(.primary)
                } else {
                    Button {
                        Task { await model.link() }
                    } label: {
                        if model.state == .linking {
                            HStack(spacing: Spacing.small) {
                                ProgressView().tint(KestaColor.ground)
                                Text("Linking")
                            }
                        } else {
                            Text("Link")
                        }
                    }
                    .buttonStyle(.primary)
                    .disabled(!model.canLink)
                }
            }
            .padding(.horizontal, Spacing.page)
            .padding(.bottom, Spacing.small)
        }
        .sensoryFeedback(.success, trigger: model.state == .linked)
        .tint(KestaColor.ink)
        .onAppear { focused = true }
    }

    @ViewBuilder private var entry: some View {
        Text("Open Kesta on your SPECS. It shows a six-character code. Enter it here.")
            .font(.body)
            .foregroundStyle(KestaColor.inkMuted)
            .fixedSize(horizontal: false, vertical: true)

        VStack(alignment: .leading, spacing: Spacing.small) {
            TextField(text: $model.code) {
                Text(verbatim: "······")
            }
            .font(.display(size: 44))
            .kerning(8)
            .multilineTextAlignment(.center)
            .foregroundStyle(KestaColor.ink)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .keyboardType(.asciiCapable)
            .submitLabel(.go)
            .tint(KestaColor.ink)
            .focused($focused)
            .onSubmit { Task { await model.link() } }
            .disabled(model.state == .linking)
            .padding(.vertical, Spacing.large)
            .frame(maxWidth: .infinity, minHeight: 96)
            .background(KestaColor.surface, in: .rect(cornerRadius: Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card)
                    .strokeBorder(isFailed ? KestaColor.ink : KestaColor.hairline, lineWidth: isFailed ? 1.5 : 1)
            }
            .accessibilityLabel(Text("Link code"))
            .accessibilityHint(Text("Six letters and digits"))

            if case .failed(let error) = model.state {
                Label {
                    Text(error.message)
                } icon: {
                    Image(systemName: "exclamationmark.circle")
                        .foregroundStyle(KestaColor.ink)
                }
                .font(.subheadline)
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .transition(.opacity)
            } else if model.typedLookAlike {
                Text("Codes never use I, O, 0 or 1.")
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
            }
        }

        Text("Your next bike, elliptical and treadmill sessions go to the glasses. Workouts you finish there come back to Kesta.")
            .font(.footnote)
            .foregroundStyle(KestaColor.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var linked: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text("Glasses linked")
                .font(.largeTitle.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Your next bike, elliptical and treadmill sessions are on the glasses now. Workouts you finish there come back to Kesta.")
                .font(.body)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .transition(.opacity)
    }

    private var isFailed: Bool {
        if case .failed = model.state { true } else { false }
    }
}
