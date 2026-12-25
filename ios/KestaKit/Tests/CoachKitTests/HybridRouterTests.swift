import Testing
@testable import CoachKit

@Suite("Hybrid router fallback order")
struct HybridRouterTests {
    let router = HybridRouter()
    let cloud = ModelRoute.cloud(model: "gemini-test")

    func conditions(
        onDevice: RoutingConditions.OnDeviceStatus = .available,
        tokens: Int? = 500,
        foreground: Bool = true,
        online: Bool = true
    ) -> RoutingConditions {
        RoutingConditions(onDevice: onDevice, onDeviceTokenEstimate: tokens, onDeviceContextSize: 4096, isForeground: foreground, isOnline: online)
    }

    @Test("Prefer on-device tries on-device, then cloud")
    func preferOnDevice() {
        let plan = router.plan(mode: .preferOnDevice, cloudModel: "gemini-test", conditions: conditions())
        #expect(plan == [.attempt(.onDevice), .attempt(cloud)])
    }

    @Test("Prefer cloud tries cloud, then on-device")
    func preferCloud() {
        let plan = router.plan(mode: .preferCloud, cloudModel: "gemini-test", conditions: conditions())
        #expect(plan == [.attempt(cloud), .attempt(.onDevice)])
    }

    @Test("On-device only never plans a cloud call, even when on-device is blocked")
    func onDeviceOnly() {
        let plan = router.plan(mode: .onDeviceOnly, cloudModel: "gemini-test", conditions: conditions(onDevice: .unavailable(.modelNotReady)))
        #expect(plan == [.skip(.onDevice, .onDeviceUnavailable(.modelNotReady))])
    }

    @Test("Cloud only never plans an on-device call")
    func cloudOnly() {
        let plan = router.plan(mode: .cloudOnly, cloudModel: "gemini-test", conditions: conditions())
        #expect(plan == [.attempt(cloud)])
    }

    @Test("A prompt too large for the on-device context goes straight to the cloud")
    func tooLarge() {
        let plan = router.plan(mode: .preferOnDevice, cloudModel: "gemini-test", conditions: conditions(tokens: 5000))
        #expect(plan == [.skip(.onDevice, .promptTooLargeForOnDevice(tokens: 5000, limit: 4096)), .attempt(cloud)])
    }

    @Test("A prompt that exactly fills the context still runs on-device")
    func exactFit() {
        let plan = router.plan(mode: .preferOnDevice, cloudModel: "gemini-test", conditions: conditions(tokens: 4096))
        #expect(plan.first == .attempt(.onDevice))
    }

    @Test("An unreported context size never blocks on-device")
    func unknownContextSize() {
        let unknown = RoutingConditions(onDevice: .available, onDeviceTokenEstimate: 265, onDeviceContextSize: 0, isForeground: true, isOnline: true)
        let plan = router.plan(mode: .onDeviceOnly, cloudModel: "gemini-test", conditions: unknown)
        #expect(plan == [.attempt(.onDevice)])
    }

    @Test("In the background, on-device is skipped")
    func background() {
        let plan = router.plan(mode: .preferOnDevice, cloudModel: "gemini-test", conditions: conditions(foreground: false))
        #expect(plan == [.skip(.onDevice, .appInBackground), .attempt(cloud)])
    }

    @Test("Offline, cloud is skipped and on-device still runs")
    func offline() {
        let plan = router.plan(mode: .preferCloud, cloudModel: "gemini-test", conditions: conditions(online: false))
        #expect(plan == [.skip(cloud, .offline), .attempt(.onDevice)])
    }

    @Test("Offline with no on-device model, nothing is attempted, so rules answer")
    func nothingAvailable() {
        let plan = router.plan(mode: .preferOnDevice, cloudModel: "gemini-test", conditions: conditions(onDevice: .unavailable(.deviceNotEligible), tokens: nil, online: false))
        #expect(!plan.contains { if case .attempt = $0 { true } else { false } })
    }
}

@Suite("Routing configuration")
struct CoachConfigurationTests {
    let base = CoachConfiguration(cloudModel: "big", fastCloudModel: "fast")

    @Test("Developer overrides replace the task's mode")
    func overrides() {
        var configuration = base
        configuration.routingOverride = .forceCloud
        #expect(configuration.mode(for: .adaptInSession) == .cloudOnly)
        configuration.routingOverride = .forceOnDevice
        #expect(configuration.mode(for: .outlineBlock) == .onDeviceOnly)
    }

    @Test("Remote routing applies per task and ignores unknown names")
    func remoteRouting() {
        let routing = CoachConfiguration.parseRouting(json: #"{"debrief":"preferCloud","nope":"cloudOnly","detailWeek":"sometimes"}"#)
        #expect(routing == [.debrief: .preferCloud])
        var configuration = base
        configuration.routing = routing
        #expect(configuration.mode(for: .debrief) == .preferCloud)
        #expect(configuration.mode(for: .detailWeek) == CoachTask.detailWeek.defaultMode)
    }

    @Test("Malformed remote routing falls back to defaults")
    func malformedRouting() {
        #expect(CoachConfiguration.parseRouting(json: "not json").isEmpty)
    }

    @Test("Every task uses the main cloud model, cloud first")
    func modelChoice() {
        for task in CoachTask.allCases {
            #expect(base.cloudModel(for: task) == "big")
            // The mid-rep line can't wait on a network; everything else tries Gemini first.
            #expect(task.defaultMode == (task == .adaptInSession ? .onDeviceOnly : .preferCloud))
        }
    }
}

@Suite("Copy rules")
struct CopyRulesTests {
    @Test("Clean lines pass, trimmed of whitespace and quotes")
    func passes() {
        #expect(CopyRules.validatedLine("  \"Good to see you.\" ", maxWords: 12, allowsDigits: false) == "Good to see you.")
    }

    @Test("Lines that break the rules are rejected", arguments: [
        "Let's go!",
        "",
        "Two lines\nof copy",
        "You did 5 reps.",
        "one two three four five six seven eight nine ten eleven twelve thirteen",
    ])
    func rejects(_ line: String) {
        #expect(CopyRules.validatedLine(line, maxWords: 12, allowsDigits: false) == nil)
    }
}
