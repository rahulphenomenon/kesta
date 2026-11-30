import SwiftUI

/// The privacy policy, in the app: `docs/PRIVACY.md`, set in Kesta's type. Keep the text below in
/// step with that file.
struct PrivacyPolicyView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.large) {
                    ForEach(Array(PrivacyPolicy.blocks.enumerated()), id: \.offset) { _, block in
                        BlockView(block: block)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Spacing.page)
                .padding(.top, Spacing.small)
                .padding(.bottom, Spacing.huge)
            }
            .background(KestaColor.ground)
            .navigationTitle("Privacy policy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
            .tint(KestaColor.ink)
        }
        .presentationBackground(KestaColor.ground)
        .presentationDragIndicator(.visible)
    }
}

private struct BlockView: View {
    let block: PrivacyPolicy.Block

    var body: some View {
        switch block {
        case .heading(let text):
            Text(text.lowercased())
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Spacing.large)
                .accessibilityAddTraits(.isHeader)
        case .meta(let text):
            Text(text.lowercased())
                .font(.unit)
                .foregroundStyle(KestaColor.inkFaint)
                .fixedSize(horizontal: false, vertical: true)
        case .paragraph(let text):
            Text(PrivacyPolicy.inline(text))
                .font(.body)
                .foregroundStyle(KestaColor.ink.opacity(0.88))
                .fixedSize(horizontal: false, vertical: true)
        case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                Circle()
                    .fill(KestaColor.inkMuted)
                    .frame(width: 5, height: 5)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 4 }
                Text(PrivacyPolicy.inline(text))
                    .font(.body)
                    .foregroundStyle(KestaColor.ink.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

enum PrivacyPolicy {
    enum Block {
        case heading(String)
        case meta(String)
        case paragraph(String)
        case bullet(String)
    }

    /// Inline Markdown (bold) as styled text; bold runs in full ink.
    static func inline(_ text: String) -> AttributedString {
        var string = (try? AttributedString(markdown: text)) ?? AttributedString(text)
        for run in string.runs where run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
            string[run.range].foregroundColor = KestaColor.ink
            string[run.range].font = .body.weight(.semibold)
        }
        return string
    }

    static let blocks: [Block] = text
        .components(separatedBy: "\n\n")
        .flatMap { chunk -> [Block] in
            let trimmed = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("## ") { return [.heading(String(trimmed.dropFirst(3)))] }
            if trimmed.hasPrefix("Last updated") { return [.meta(trimmed)] }
            if trimmed.hasPrefix("- ") {
                return trimmed.components(separatedBy: "\n").map { .bullet(String($0.dropFirst(2))) }
            }
            return [.paragraph(trimmed)]
        }

    private static let text = #"""
Last updated: 27 November 2026

Kesta is an interval-training coach for iPhone and SPECS glasses. This policy explains what Kesta keeps, where it goes and how to delete it. In short: Kesta keeps only what it needs to plan and coach your training. It never sells your data, never uses it for ads and never tracks you across apps.

## What Kesta keeps

**Your answers.** Onboarding asks for your goal, the machines you train on, your schedule, your current training, your age, sex, height and weight, your fitness and a short safety check (for example, a heart condition or a current injury). Kesta uses these to build your plan and to keep it safe.

**Your training.** Kesta keeps your plan, the sessions you finish (times, steps, the effort you rated, heart rate, notes), fitness test results, VO2 max estimates and the workouts you build.

**Apple Health.** If you allow it, Kesta reads heart rate during sessions, and VO2 max, resting heart rate, age, sex, height and weight to fit your plan. It saves each session to Apple Health as a workout, with its route when you train outdoors. Kesta never writes simulated (demo) heart rate to Apple Health. You choose what Kesta can read or write in the Health app.

**Location.** For outdoor sessions only, and only while a session runs, Kesta uses your location to measure distance and pace and draw your route. Routes stay on your iPhone and in Apple Health. They are not sent to Kesta's servers.

**Glasses.** If you link SPECS glasses, Kesta sends each machine's next workout to the glasses and brings finished glasses workouts back into your history.

## Where it's stored

Your training data is stored on your iPhone and in Google Firebase (Cloud Firestore), under an anonymous account Kesta creates for you. There's no name, email or password. The account keeps your training safe if you reinstall Kesta and lets the glasses reach your workouts. Firebase App Check protects the servers from use by anything other than Kesta. Data is encrypted in transit and at rest.

## Coaching from the cloud

Kesta asks before anything goes to a cloud AI model, and you can change your answer any time in Settings → Coaching.

- **If you allow cloud coaching:** Kesta sends your answers, your plan, summaries of finished sessions and the lines it speaks during sessions to Google's Gemini models, through Firebase AI Logic. Gemini uses them to shape your plan, write coaching notes and make the coaching voice. Google processes this data on Kesta's behalf under the Gemini API terms for paid services, which don't let Google use it to improve its products.
- **If you don't:** everything runs on your iPhone. Apple's on-device model writes the coaching, or Kesta's own built-in words do on an iPhone without Apple Intelligence. The iPhone's voice speaks.

Either way, an AI model only proposes. Kesta's training rules check every plan and change before you see it, and they set every heart-rate zone, VO2 max value and safety limit. Those come from code and published formulas, never from a model.

## Who else sees it

Only the service providers that run Kesta: Google (Firebase and, if you allow it, Gemini) and Apple (Apple Health and on-device models). They process data on Kesta's behalf and protect it as this policy does. Kesta doesn't sell, rent or share your data with anyone else, and doesn't use it for advertising or marketing.

## Deleting your data

Settings → Delete all data removes your plan, sessions, fitness results, records, built workouts and linked glasses from your iPhone and from Kesta's servers, and deletes your account. It takes effect at once and can't be undone. Workouts Kesta saved to Apple Health stay there; you can delete them in the Health app. Deleting Kesta from your iPhone without this leaves your account's data on the servers.

## Children

Kesta is for adults. It isn't meant for anyone under 18, and onboarding doesn't build a plan for them.

## Medical note

Kesta isn't a medical device and doesn't give medical advice. Stop exercising and get help if you have chest pain, unusual breathlessness, dizziness or palpitations.

## Changes and contact

When this policy changes, the date above changes with it. For questions or requests about your data, open an issue at https://github.com/rahulphenomenon/kesta/issues.
"""#
}
