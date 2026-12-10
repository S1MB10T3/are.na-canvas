import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum ArenaError: LocalizedError {
    case notFound, forbidden, rateLimited(retryAfter: String?), http(Int), badChannelInput

    var errorDescription: String? {
        switch self {
        case .notFound: return "Channel not found. If it's private, add an access token."
        case .forbidden: return "You don't have access to this channel. Check your access token."
        case .rateLimited(let wait):
            return "Are.na is rate-limiting requests" + (wait.map { ". Try again in \($0)s." } ?? ".") + " An access token raises the limit."
        case .http(let code): return "Are.na returned an error (\(code))."
        case .badChannelInput: return "Paste an Are.na channel link or slug."
        }
    }
}

/// Client for the public Are.na v3 API (https://www.are.na/developers/explore).
struct ArenaAPI {
    var token: String?
    var session: URLSession = .shared

    /// Accepts a slug, `are.na/user/slug`, or a full URL and returns the channel slug.
    static func parseChannelInput(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.lowercased().hasPrefix("are.na/") || s.lowercased().hasPrefix("www.are.na/") {
            s = "https://" + s
        }
        if s.lowercased().hasPrefix("http"), let url = URL(string: s) {
            let parts = url.path.split(separator: "/").map(String.init)
            if parts.first == "channel" || parts.first == "channels" { return parts.count > 1 ? parts[1] : nil }
            return parts.last
        }
        let parts = s.split(separator: "/").map(String.init)
        guard let last = parts.last, !last.isEmpty, !last.contains(" ") else { return nil }
        return last
    }

    func fetchChannel(
        slug: String,
        progress: @escaping (Int, Int) -> Void = { _, _ in }
    ) async throws -> (ChannelInfo, [Block]) {
        let escaped = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        let c: ChannelDTO = try await get("channels/\(escaped)")
        let info = ChannelInfo(
            id: c.id, slug: c.slug ?? slug, title: c.title ?? slug,
            description: c.description?.plain, owner: c.owner?.name,
            count: c.counts?.contents ?? 0, visibility: c.visibility
        )
        var blocks: [Block] = []
        var page = 1
        while page <= 100 { // safety cap: 10k blocks
            let res: PageDTO = try await get("channels/\(escaped)/contents?per=100&page=\(page)")
            blocks.append(contentsOf: res.data.compactMap { $0.value?.normalized })
            progress(blocks.count, res.meta?.totalCount ?? info.count)
            guard res.meta?.hasMorePages == true, let next = res.meta?.nextPage else { break }
            page = next
        }
        return (info, blocks)
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        guard let url = URL(string: "https://api.are.na/v3/" + path) else {
            throw ArenaError.badChannelInput
        }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token, !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await session.data(for: req)
        let http = response as? HTTPURLResponse
        switch http?.statusCode ?? 200 {
        case 200..<300: break
        case 404: throw ArenaError.notFound
        case 401, 403: throw ArenaError.forbidden
        case 429: throw ArenaError.rateLimited(retryAfter: http?.value(forHTTPHeaderField: "Retry-After"))
        case let code: throw ArenaError.http(code)
        }
        return try Self.decoder.decode(T.self, from: data)
    }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()
}

// MARK: - Wire format (v3). Everything optional so one odd block can't break a page.

/// Decodes `T` if it can, `nil` otherwise.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

/// Are.na rich text: `{ markdown, html, plain }`, or occasionally a bare string.
struct RichTextDTO: Decodable {
    let plain: String?
    private enum K: String, CodingKey { case plain, markdown }
    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let s = try? single.decode(String.self) {
            plain = s
            return
        }
        let k = try decoder.container(keyedBy: K.self)
        plain = try (k.decodeIfPresent(String.self, forKey: .plain)) ?? (k.decodeIfPresent(String.self, forKey: .markdown))
    }
}

struct NamedDTO: Decodable { let name: String? }
struct CountsDTO: Decodable { let contents: Int? }

struct ChannelDTO: Decodable {
    let id: Int
    let slug: String?
    let title: String?
    let description: RichTextDTO?
    let owner: NamedDTO?
    let counts: CountsDTO?
    let visibility: String?
}

struct ImageVersionDTO: Decodable {
    let src: String?
    let src2x: String?
}

struct ImageDTO: Decodable {
    let src: String?
    let width: Double?
    let height: Double?
    let altText: String?
    let small: ImageVersionDTO?
    let medium: ImageVersionDTO?
    let large: ImageVersionDTO?
}

struct SourceDTO: Decodable {
    let url: String?
    let provider: NamedDTO?
}

struct AttachmentDTO: Decodable {
    let url: String?
    let filename: String?
    let fileExtension: String?
}

struct BlockDTO: Decodable {
    let id: Int
    let type: String
    let title: String?
    let slug: String?
    let description: RichTextDTO?
    let content: RichTextDTO?
    let image: ImageDTO?
    let source: SourceDTO?
    let attachment: AttachmentDTO?
    let user: NamedDTO?
    let owner: NamedDTO?
    let counts: CountsDTO?
    let visibility: String?

    var normalized: Block {
        let kind = BlockType(rawValue: type) ?? .unknown
        let u: (String?) -> URL? = { $0.flatMap(URL.init(string:)) }
        var img: ArenaImage?
        if let i = image, let src = i.src {
            img = ArenaImage(
                small: u(i.small?.src) ?? u(src),
                small2x: u(i.small?.src2x) ?? u(i.medium?.src) ?? u(src),
                medium: u(i.medium?.src) ?? u(src),
                large: u(i.large?.src) ?? u(i.medium?.src) ?? u(src),
                original: u(src),
                width: (i.width ?? 0) > 0 ? i.width! : 400,
                height: (i.height ?? 0) > 0 ? i.height! : 300,
                alt: i.altText
            )
        }
        return Block(
            id: id,
            type: kind,
            title: (title?.isEmpty == false) ? title : (kind == .channel ? slug : nil),
            description: description?.plain,
            text: kind == .text ? content?.plain : nil,
            image: kind == .channel ? nil : img,
            sourceURL: u(source?.url),
            sourceProvider: source?.provider?.name,
            attachmentURL: u(attachment?.url),
            attachmentFilename: attachment?.filename,
            attachmentExtension: attachment?.fileExtension,
            channelSlug: kind == .channel ? slug : nil,
            channelCount: kind == .channel ? counts?.contents : nil,
            channelVisibility: kind == .channel ? visibility : nil,
            user: (owner ?? user)?.name
        )
    }
}

struct PageMetaDTO: Decodable {
    let totalCount: Int?
    let hasMorePages: Bool?
    let nextPage: Int?
}

struct PageDTO: Decodable {
    let meta: PageMetaDTO?
    let data: [Lossy<BlockDTO>]
}
