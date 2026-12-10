import UIKit

/// Fetches Are.na renditions, decodes them off the main thread and keeps a
/// memory-bounded cache. Concurrent requests for one URL share a download.
@MainActor
final class ImageLoader {
    static let shared = ImageLoader()

    private let cache: NSCache<NSURL, UIImage> = {
        let c = NSCache<NSURL, UIImage>()
        c.totalCostLimit = 200 * 1024 * 1024
        return c
    }()
    private var inflight: [URL: Task<UIImage?, Never>] = [:]

    func cached(_ url: URL) -> UIImage? { cache.object(forKey: url as NSURL) }

    func image(for url: URL) async -> UIImage? {
        if let hit = cached(url) { return hit }
        if let running = inflight[url] { return await running.value }
        let task = Task<UIImage?, Never> {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else { return nil }
            return await image.byPreparingForDisplay() ?? image
        }
        inflight[url] = task
        let image = await task.value
        inflight[url] = nil
        if let image {
            let px = image.size.width * image.scale * image.size.height * image.scale
            cache.setObject(image, forKey: url as NSURL, cost: Int(px * 4))
        }
        return image
    }
}
