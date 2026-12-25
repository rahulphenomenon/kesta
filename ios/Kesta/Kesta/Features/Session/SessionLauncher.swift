import Observation
import ProductKit
import SwiftUI
import TrainingKit

/// The session running full screen, if any, and the one way to start one. `MainView` presents
/// whatever this holds, so a session stays up while the screens behind it change.
@MainActor
@Observable
final class SessionLauncher {
    var running: SessionLaunch?
    /// A session waiting for Kesta Pro, or Kesta Pro asked for on its own.
    var paywall: PaywallRequest?
    /// A session waiting on an earlier one that was never saved.
    var blocked: PlannedSession?

    /// Whether `ProFeature.session` is open right now, and whether an unsaved session is waiting.
    @ObservationIgnored var allowsSession: () -> Bool = { true }
    @ObservationIgnored var hasUnsavedSession: () -> Bool = { false }

    /// Starts a session, unless an earlier one still needs saving or the free sessions are used.
    func start(_ session: PlannedSession) {
        guard running == nil else { return }
        if hasUnsavedSession() {
            blocked = session
        } else if !allowsSession() {
            paywall = PaywallRequest(trigger: .session, session: session)
        } else {
            running = SessionLaunch(session: session)
        }
    }

    /// Carries on a stopped session where it stopped. It was already started, so it's never
    /// held back.
    func resume(_ journal: SessionJournal) {
        running = SessionLaunch(session: journal.session, journal: journal, resume: true)
    }

    /// Ends a stopped session where it stopped, for the debrief.
    func save(_ journal: SessionJournal) {
        running = SessionLaunch(session: journal.session, journal: journal, resume: false)
    }
}

/// A session to run: a fresh start, or one picked up from its journal.
struct SessionLaunch: Identifiable {
    let id = UUID()
    let session: PlannedSession
    var journal: SessionJournal?
    /// With a journal: carry on where it stopped, or end it there for the debrief.
    var resume = false
}

/// Why Kesta Pro is being shown, and what to start once it's bought.
struct PaywallRequest: Identifiable {
    let id = UUID()
    let trigger: AnalyticsEvent.PaywallTrigger
    var session: PlannedSession?
}

/// Starts a session full screen.
struct StartSessionButton: View {
    let session: PlannedSession
    let store: TrainingStore
    var title: LocalizedStringResource = "Start"
    @Environment(SessionLauncher.self) private var launcher

    var body: some View {
        Button {
            launcher.start(session)
        } label: {
            Text(title)
        }
        .buttonStyle(.primary)
        .accessibilityHint(Text("\(Text(SessionCopy.name(for: session))), \(session.displayMinutes) minutes"))
    }
}
