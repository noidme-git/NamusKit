/// Where the app accepts links from: its own URL schemes, and the web hosts of its universal links.
///
/// A link with a custom scheme reads its host as the first segment of its path, so `shop://orders/42` and
/// `https://shop.example/orders/42` both lead to the path `orders/42`. Web links are accepted only over `https`, and
/// only from the hosts listed here, exactly: a subdomain is a host of its own.
public struct LinkOrigins: Sendable, Equatable {
    /// The app's own URL schemes, in lower case, such as `"shop"`.
    public let schemes: Set<String>
    /// The hosts of the app's universal links, in lower case, such as `"shop.example"`.
    public let hosts: Set<String>

    /// Creates origins. Schemes and hosts match whatever their case.
    ///
    /// - Parameters:
    ///   - schemes: The app's own URL schemes. Leave out `http` and `https`: web links come only from `hosts`.
    ///   - hosts: The hosts of the app's universal links.
    public init(schemes: Set<String> = [], hosts: Set<String> = []) {
        self.schemes = Set(schemes.map { $0.lowercased() }).subtracting(["http", "https"])
        self.hosts = Set(hosts.map { $0.lowercased() })
    }
}
