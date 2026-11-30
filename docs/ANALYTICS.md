# Native app analytics — 2026-11-30

The public home/dining build now has optional first-party analytics. Home's brand
and dining's settings button open the persistent consent control. No collection
or visitor ID before consent; withdrawal of consent clears the encrypted Keychain
outbox and visitor ID. Identity changes discard old queues and rotate IDs.

Foreground duration uses systemUptime, a 30-second heartbeat, 60-second maximum
increment, and 30-minute session gap. Fixed screen codes cover home, dining/detail,
search, buildings/facilities, cafes/details, directions, treasure and settings.
No location, query, content, email, password, fingerprint or admin key is sent.
Keychain holds at most 200 pending events; requests contain at most 50, retry IDs
are stable, and events expire after 24 hours. Server records auth.uid(), not client
identity. One shared CommunityAPI coordinates session refreshes across features.

Debug is environment=qa; release is production. Operations defaults to production
and provides a separate 연결 테스트 selector. Use https://chargajoe-operations.vercel.app/
with the team's administrator login; browser/client bundles contain no read key.

Account deletion submits optional reason and confirmation to analytics_account_delete
atomically with the existing deletion. A failed deletion creates no withdrawal count.
Detailed user events are removed by the auth delete trigger; reason totals are anonymous.
The privacy manifest declares linked ProductInteraction, DeviceID and UserID for
analytics without tracking. The in-app link describes scope and 90-day retention.

AnalyticsStateTests cover opt-in/purge, foreground attribution, session gap,
account switch/late ACK, stable retry persistence and expiry, and timer clamping.
AnalyticsUITests exercises real optional consent, native settings/home/dining,
background transition, Supabase QA delivery and opt-out. Existing preview launches
skip analytics and do not create sample production events.

An App Store update is required for previously installed versions. Simulator
artifacts and passing CI do not constitute a signed App Store release. Before store
submission, align App Privacy declarations with the included manifest and consent
flow. Do not store signing credentials, admin passwords or server read keys in Git.

The baseline AR coordinator had an ambiguous AnchorEntity initializer under the
x86_64 simulator compiler. The explicit identifier target preserves attachment to
the same detected AR anchor; no world-fixed fallback or camera behavior was added.
