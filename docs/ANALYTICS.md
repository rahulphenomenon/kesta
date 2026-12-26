# Analytics

What Kesta measures, and what to look at. The events are a closed list in [`AnalyticsEvent`](../ios/KestaKit/Sources/ProductKit/AnalyticsEvent.swift); PostHog receives them.

## Rules

- No event carries a health value, a fitness result, why a session changed, a place, a name, or anything the athlete wrote or said.
- Sharing follows Settings → Improving Kesta. Off sends nothing.
- When what's collected changes, change [`PRIVACY.md`](PRIVACY.md), `PrivacyPolicyView.swift` and `PrivacyInfo.xcprivacy` with it.

## On every event

| Property | Values |
|---|---|
| `access` | `unknown`, `free`, `trial`, `pro` |
| `is_update` | `true` when the app was updated from an earlier version, `false` for a new install |
| `region` | the country in the iPhone's settings |
| `cloud_coaching` | `not_asked`, `allowed`, `declined` |
| `reminders_on` | `true`, `false` |

PostHog adds the app version, iPhone model, iOS version, `$is_testflight` and `$is_sideloaded`. Its own `Application Installed`, `Application Updated` and `Application Opened` events are on.

## Set up PostHog

1. Settings → Project → turn on **Discard client IP data**.
2. Settings → filter out internal and test users: `$is_testflight` is `true`, `$is_sideloaded` is `true`, `$is_emulator` is `true`. Then tick the filter on every insight.
3. In RevenueCat, turn on the PostHog integration with production purchases only. Revenue comes from there, never from the app's own purchase events, which don't see renewals or refunds. People who don't share usage are counted together as `not-sharing`: leave that ID out of insights about people, and keep it in revenue.

## The dashboard

**Do people get started?** Funnel, within one day: `onboarding_started` → `onboarding_step_reached` with `step` = `age`, `goal`, `equipment`, `schedule`, `safety`, `cloud_coaching`, `plan` → `onboarding_completed` → `session_started`. The steps `health_access`, `fitness`, `body` and `heart_rates` depend on earlier answers, so leave them out of the funnel and count them on their own.

**Do they train?** Funnel, within seven days: `onboarding_completed` → `session_finished` where `number` = 1 → `number` = 2 → `number` = 3. The first is activation.

**Do they stay?** Weekly retention, from `session_finished` to `session_finished`. Training is weekly, so daily retention says little.

**Do they pay?** Funnel: `paywall_shown` → `purchase_started` → `purchase_finished`, split by `trigger`. Beside it, `paywall_unavailable` and `purchase_failed` by `reason`: either one rising means money is being lost to a fault.

**Did the update go well?** Every funnel above, split by `is_update`. For the first weeks, also the share of `is_update` people whose `access` is `trial` or `pro`, against the number of subscribers before.

**Is Kai any good?** `coach_replied` and `session_coached` by `source`, with the median and 95th percentile of `milliseconds`; the share of `coach_replied` that's `unanswered`; `plan_change_undone` against `plan_changed` where `by` = `coach`.

**Do reminders help?** `reminder_opened`, then `session_started` within a day.

**Is anything broken?** `problem_hit` by `problem`. The error codes are in Crashlytics, under non-fatals.

## Alerts

- `problem_hit` with `sync`: any sudden rise. The likely cause is security rules that weren't deployed.
- `problem_hit` with `purchase_not_moved`: any at all in release week. Check RevenueCat's restore behavior.
- `paywall_unavailable`: more than 2% of `paywall_shown`.
- Crash-free users in Crashlytics: under 99.5%.
