#if os(iOS)
enum GoogleConfig {
    // Supply the app owner's TVs and Limited Input devices OAuth credentials before distribution.
    static let clientID = ""
    static let clientSecret = ""
    static var isConfigured: Bool { !clientID.isEmpty && !clientSecret.isEmpty }
}
#endif
