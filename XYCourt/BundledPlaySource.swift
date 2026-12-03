import Foundation

enum BundledPlaySource {
    static func load(in bundle: Bundle = .main) throws -> Play {
        guard let url = bundle.url(forResource: "PressBreak", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try PlayJSON.decode(Data(contentsOf: url))
    }
}
