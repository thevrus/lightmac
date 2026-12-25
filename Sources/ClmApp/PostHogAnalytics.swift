#if canImport(PostHog)
    import Foundation
    import PostHog

    /// PostHog behind `AnalyticsProvider` (posthog-ios 4.5.12, MIT). Anonymous only: no person profiles, no
    /// automatic screen or lifecycle events, no feature flags, no GeoIP. The app sends only `AnalyticsEvent`s.
    struct PostHogAnalytics: AnalyticsProvider {
        /// PostHog's own properties that may leave: which macOS and LightMac version, and which SDK sent it. Everything
        /// else it adds (Mac model, screen size, locale, time zone, session) is dropped before sending.
        static let kept: Set<String> = [
            "$os_name", "$os_version", "$app_version", "$lib", "$lib_version", "$process_person_profile", "$geoip_disable",
        ]

        private let token: String
        private let host: String?

        init(token: String, host: String?, enabled: Bool) {
            self.token = token
            self.host = host
            // Setup alone loads PostHog's remote config and writes an id, opted out or not: never before a yes.
            if enabled { start() }
        }

        /// A second setup is a no-op in the SDK, so turning the switch on again is safe.
        private func start() {
            let config = PostHogConfig(projectToken: token, host: host ?? PostHogConfig.defaultHost)
            config.personProfiles = .never
            config.captureApplicationLifecycleEvents = false
            config.captureScreenViews = false
            config.preloadFeatureFlags = false
            config.sendFeatureFlagEvent = false
            config.disableGeoIp = true
            // Each event goes at once: opting out does not empty the SDK's queue, so nothing waits in it.
            config.flushAt = 1
            // Our own keys never start with "$"; of PostHog's, only `kept` goes.
            let strip: BeforeSendBlock = { event in
                event.properties = event.properties.filter { !$0.key.hasPrefix("$") || Self.kept.contains($0.key) }
                return event
            }
            config.setBeforeSend(strip)
            PostHogSDK.shared.setup(config)
            // The SDK keeps its own copy of opt-out and lets it win at setup; ours is the truth.
            PostHogSDK.shared.optIn()
        }

        func send(_ event: String, _ properties: [String: AnalyticsValue]) {
            PostHogSDK.shared.capture(event, properties: properties.mapValues(\.plain))
        }

        func setEnabled(_ on: Bool) {
            if on {
                start()
            } else {
                PostHogSDK.shared.optOut()
            }
        }
    }
#endif
