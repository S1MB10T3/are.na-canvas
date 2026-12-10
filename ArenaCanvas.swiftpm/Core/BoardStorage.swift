import Foundation

/// Boards live as files in Application Support/Boards:
///   <slug>.json     layout (BoardDoc)
///   <slug>.drawing  PencilKit ink (PKDrawing.dataRepresentation())
enum BoardStorage {
    static var directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("Boards", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static func safe(_ slug: String) -> String {
        slug.replacingOccurrences(of: "/", with: "_")
    }
    static func docURL(_ slug: String) -> URL { directory.appendingPathComponent("\(safe(slug)).json") }
    static func drawingURL(_ slug: String) -> URL { directory.appendingPathComponent("\(safe(slug)).drawing") }
    static var recentsURL: URL { directory.appendingPathComponent("recents.json") }

    static func loadDoc(_ slug: String) -> BoardDoc? {
        guard let data = try? Data(contentsOf: docURL(slug)) else { return nil }
        return try? JSONDecoder().decode(BoardDoc.self, from: data)
    }

    static func save(_ doc: BoardDoc) {
        guard let data = try? JSONEncoder().encode(doc) else { return }
        try? data.write(to: docURL(doc.slug), options: .atomic)
    }

    static func loadDrawing(_ slug: String) -> Data? { try? Data(contentsOf: drawingURL(slug)) }
    static func saveDrawing(_ data: Data, slug: String) { try? data.write(to: drawingURL(slug), options: .atomic) }

    static func delete(_ slug: String) {
        try? FileManager.default.removeItem(at: docURL(slug))
        try? FileManager.default.removeItem(at: drawingURL(slug))
        saveRecents(recents().filter { $0.slug != slug })
    }

    static func recents() -> [RecentBoard] {
        guard let data = try? Data(contentsOf: recentsURL) else { return [] }
        return (try? JSONDecoder().decode([RecentBoard].self, from: data)) ?? []
    }

    static func saveRecents(_ r: [RecentBoard]) {
        guard let data = try? JSONEncoder().encode(Array(r.prefix(30))) else { return }
        try? data.write(to: recentsURL, options: .atomic)
    }

    static func touchRecent(_ info: ChannelInfo) {
        let entry = RecentBoard(slug: info.slug, title: info.title, count: info.count, owner: info.owner, openedAt: Date())
        saveRecents([entry] + recents().filter { $0.slug != info.slug })
    }
}
