import Foundation

enum SupportLinks {
    static let contact = destination()
    static let feedback = destination(subject: "Outloud feedback")
    static let help = destination(subject: "Outloud help")

    private static func destination(subject: String? = nil) -> URL {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = "wirebuilds@icloud.com"
        if let subject { components.queryItems = [URLQueryItem(name: "subject", value: subject)] }
        return components.url!
    }
}
