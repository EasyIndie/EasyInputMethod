import Foundation

struct Example: Decodable {
    let prefix: String
    let sentence: String

    static func read() throws -> Example {
        let url = URL(fileURLWithPath: "video/src/example.json")
        return try JSONDecoder().decode(Example.self, from: Data(contentsOf: url))
    }
}
