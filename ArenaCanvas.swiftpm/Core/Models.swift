import Foundation

// Foundation-only: no UIKit here, so this file stays portable and testable.

struct ArenaImage: Codable, Hashable {
    var small: URL?     // ~400px
    var small2x: URL?   // ~800px
    var medium: URL?    // ~1200px
    var large: URL?     // ~1800px
    var original: URL?
    var width: Double
    var height: Double
    var alt: String?

    /// Best rendition for a card that covers `pixels` device pixels on screen.
    func url(forPixels pixels: Double) -> URL? {
        let tiers: [(Double, URL?)] = [(400, small), (800, small2x), (1200, medium), (.infinity, large)]
        for (limit, url) in tiers where pixels <= limit {
            if let url { return url }
        }
        return large ?? medium ?? original ?? small
    }
}

enum BlockType: String, Codable {
    case image = "Image", text = "Text", link = "Link", embed = "Embed"
    case attachment = "Attachment", channel = "Channel", unknown = "Unknown"
}

struct Block: Codable, Identifiable, Hashable {
    var id: Int
    var type: BlockType
    var title: String?
    var description: String?
    var text: String?            // Text blocks
    var image: ArenaImage?
    var sourceURL: URL?
    var sourceProvider: String?
    var attachmentURL: URL?
    var attachmentFilename: String?
    var attachmentExtension: String?
    var channelSlug: String?
    var channelCount: Int?
    var channelVisibility: String?
    var user: String?

    var arenaURL: URL {
        if type == .channel, let slug = channelSlug {
            return URL(string: "https://www.are.na/channel/\(slug)")!
        }
        return URL(string: "https://www.are.na/block/\(id)")!
    }

    var displayTitle: String {
        title ?? attachmentFilename ?? text.map { String($0.prefix(60)) } ?? type.rawValue
    }
}

struct ChannelInfo: Codable, Hashable {
    var id: Int
    var slug: String
    var title: String
    var description: String?
    var owner: String?
    var count: Int
    var visibility: String?
}

enum NoteColor: String, Codable, CaseIterable {
    case yellow, pink, blue, green, purple, white, plain
}

/// Anything placed on the board. Coordinates are canvas points at zoom 1.
struct BoardItem: Codable, Identifiable, Hashable {
    var id: String
    var blockId: Int?          // nil → sticky note / text
    var text: String = ""
    var color: NoteColor = .yellow
    var x: Double
    var y: Double
    var w: Double
    var h: Double
    var rotation: Double = 0   // degrees

    var isNote: Bool { blockId == nil }

    static func blockItemID(_ blockId: Int) -> String { "b\(blockId)" }
}

struct Camera: Codable, Hashable {
    var offsetX: Double
    var offsetY: Double
    var zoom: Double
}

/// Persisted per channel. Ink is stored next to it as PencilKit data.
struct BoardDoc: Codable {
    var version: Int = 1
    var slug: String
    var items: [String: BoardItem]
    var order: [String]          // z-order, last = top
    /// Every block id ever seen in this channel, so a refresh can tell
    /// "new on Are.na" (place it) from "removed by you" (keep it in the tray).
    var known: [Int]
    var camera: Camera?
    var updatedAt: Date
}

struct RecentBoard: Codable, Hashable, Identifiable {
    var slug: String
    var title: String
    var count: Int
    var owner: String?
    var openedAt: Date
    var id: String { slug }
}
