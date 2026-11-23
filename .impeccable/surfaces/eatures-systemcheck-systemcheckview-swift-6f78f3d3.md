---
version: 1
slug: "eatures-systemcheck-systemcheckview-swift-6f78f3d3"
primary_target: "ios/Kesta/Kesta/Features/SystemCheck/SystemCheckView.swift"
related_targets: []
---

# System check (iOS)

Scope: the app's first screen until onboarding lands, then Settings → Developer → System check. Mode: Operate. Platform: iOS 27, SwiftUI, native controls only.

Audience and job: a developer or demo presenter confirms every dependency (account, Firestore, App Check, Remote Config, on-device model, network) and proves the hybrid coach answers, with which model and how fast. Used before a demo or after setup, a few seconds at a time.

Constraints: native List, segmented control, toolbar, large title; Liquid Glass only on chrome (nav bar, bottom toolbar button). Dynamic Type to AX5, VoiceOver, dark mode. No cloud call unless the route says so.

## Direction contract

THESIS: Kesta writes training the way a good coach writes it on the track-side whiteboard: compact interval notation in a few marker colours, every number exact. The app is that board, kept tidy. It refuses the category default of a near-black dashboard with neon rings and glowing gradients.

OWN-WORLD: Cool enamel-white board ground with white writing panels (slate board and graphite panels in dark mode). Marker-black ink for everything the athlete owns, coach blue (deep ultramarine) for everything the coach says and for every interactive control. Flat marker colours for effort, never gradients: Recovery faded grey, Easy green, Steady ochre, Hard orange, Very hard red. SF Pro throughout; numerals in the condensed width, bold, tabular, with real primes and ×. No glows, no shadows on content.

STORY: The visitor sees at a glance whether everything is ready, runs one coach check, and reads the coach's line in coach blue with exactly one note of where it came from and how long it took. If a route was skipped or failed, the trace says which and why.

FIRST VIEWPORT: Large title "System check" with a subtitle counting checks that pass. First section is the coach panel: the coach's line at title size in coach blue, or a quiet idle prompt; under it one provenance line (source badge plus duration in condensed numerals). Route segmented control below with a one-sentence footer. Firebase and This iPhone sections follow as native inset rows: label left, value and status glyph right. The primary action "Run coach check" sits in the bottom toolbar as the one glass-prominent button, tinted coach blue.

FORM: Coach's track-side whiteboard / training log, list position 6 of 7, seed: seed:74b055ac9fa9f525. Signature move: interval notation, numbers in condensed bold with real primes, the key word carrying a flat marker underline in its effort or coach colour. Raises: from Labanotation, block length is exact duration and effort is also encoded by height, never colour alone; from the cassette J-card, every duration is right-aligned tabular and totals sum exactly; from the split-flap board, columns never move and changed values update in place without layout shift; from the Saville sleeve, nothing is labelled twice.

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
