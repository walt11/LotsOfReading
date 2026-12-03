#if DEBUG
import UIKit

// Original sample stories and illustrations for repeatable App Store captures.
// Only used by an explicit launch argument in debug builds; never loads an account.
extension NewsStore {
    func startStoreScreenshots() {
        startDemo()
        accounts = []; account = nil
        let defaults = UserDefaults.standard
        defaults.set("classic", forKey: "appTheme")
        defaults.set(AppAccent.defaultHex, forKey: "accentColorHex")
        defaults.set("detailedThumbnail", forKey: "articleLayout")
        defaults.set(false, forKey: "markReadOnOpen")
        defaults.set(false, forKey: "refreshOnOpening")
        defaults.set(false, forKey: "refreshOnReturn")
        let stories: [(String, String, Int)] = [
            ("A trail worth taking your time on", "Some of the best discoveries happen when you slow down. A morning walk offers a fresh view of familiar places.", 1),
            ("Small spaces, thoughtful design", "A little natural light and a few useful objects can change the feeling of an entire room.", 2),
            ("Looking up at a quieter sky", "Step outside after sunset and rediscover the simple pleasure of watching the stars.", 3),
            ("The city from a different angle", "Public gardens, quiet corners, and small streets reveal another side of a busy neighborhood.", 4),
            ("Make room for a good book", "A reading habit starts with a little space in your day and a story you want to return to.", 5),
            ("What the ocean can teach us", "Along the shoreline, every tide leaves something new to notice.", 1),
            ("Technology that fits your day", "Simple tools can help us spend less time organizing and more time doing what matters.", 2),
            ("A closer look at the natural world", "From a leaf to a distant mountain, familiar landscapes reward a second look.", 3),
            ("A weekend closer to home", "Find something unexpected in the places you pass every day.", 4),
            ("The art of keeping a notebook", "A place for ideas, observations, and the things you would like to remember.", 5),
            ("Finding a little more green", "Pocket parks and balcony gardens bring nature into everyday life.", 1),
            ("Good ideas, shared simply", "The best tools leave room for your own way of working.", 2)
        ]
        let body = """
        <p>Some of the best discoveries happen when you slow down. A morning walk offers a fresh view of familiar places: the shape of a hillside, the sound of water, or sunlight moving through the trees.</p>
        <h2>The value of a slower morning</h2>
        <p>You do not need a distant destination to find a little breathing room. Choose a familiar path, leave a little earlier, and give yourself permission to stop along the way.</p>
        <p>Notice the small things. A new leaf on an old tree. A bird you have heard but never seen. A view that looks different with the changing season.</p>
        <blockquote>Sometimes the most memorable part of a walk is the moment you decide to pause.</blockquote>
        <h2>Bring curiosity along</h2>
        <p>A notebook can be a good companion. Write down a question, sketch a shape, or save an idea for later. The point is to pay attention, without turning the walk into another task to finish.</p>
        <p>When it is time to head home, take the long way if you can. There is always something else to notice.</p>
        """
        snapshot = Snapshot(
            feeds: [Feed(id: 1, title: "Field Notes", folderId: 1), Feed(id: 2, title: "Design Journal", folderId: 2), Feed(id: 3, title: "Science Notebook", folderId: 1), Feed(id: 4, title: "City Observer", folderId: 3), Feed(id: 5, title: "The Reading Room", folderId: 3)],
            folders: [Folder(id: 1, name: "Nature & science"), Folder(id: 2, name: "Design & technology"), Folder(id: 3, name: "Culture & everyday life")],
            articles: stories.enumerated().map { index, story in
                let url = URL(string: "https://samples.lotsofreading.invalid/image-\(index).png")!
                let target = OfflineCache.assetFile(url, account: "demo")
                try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? Self.sampleIllustration(index).pngData()?.write(to: target)
                return Article(id: index + 1, feedId: story.2, title: story.0,
                    body: index == 0 ? body : "<p>\(story.1)</p><p>There is always something new to discover when we take a closer look.</p>",
                    author: "Editorial desk", pubDate: Date().addingTimeInterval(-Double((index + 1) * 3600)).timeIntervalSince1970,
                    mediaThumbnail: url.absoluteString, unread: true, starred: [0, 4, 8].contains(index))
            })
    }

    private static func sampleIllustration(_ index: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 480, height: 360), format: format).image { context in
            let palettes: [(UInt32, UInt32, UInt32)] = [(0xCEE6DC, 0x42786E, 0x183F44), (0xEBD7BF, 0xC68059, 0x675A4A), (0x283951, 0x697D9C, 0xEFD49E), (0xC9DFEA, 0x7396A1, 0x385563), (0xE8D0C6, 0xB07870, 0x654A57)]
            let palette = palettes[index % palettes.count]
            func color(_ value: UInt32) -> UIColor { UIColor(red: CGFloat((value >> 16) & 255) / 255, green: CGFloat((value >> 8) & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1) }
            color(palette.0).setFill(); context.fill(CGRect(x: 0, y: 0, width: 480, height: 360))
            color(palette.2).setFill()
            if index % 5 == 2 {
                UIBezierPath(ovalIn: CGRect(x: 285, y: 50, width: 105, height: 105)).fill()
                for point in [CGPoint(x: 80, y: 60), CGPoint(x: 190, y: 115), CGPoint(x: 420, y: 175), CGPoint(x: 125, y: 200)] { UIBezierPath(ovalIn: CGRect(x: point.x, y: point.y, width: 5, height: 5)).fill() }
            } else {
                UIColor.white.withAlphaComponent(0.8).setFill(); UIBezierPath(ovalIn: CGRect(x: 335, y: 38, width: 72, height: 72)).fill()
            }
            color(palette.1).setFill()
            let back = UIBezierPath(); back.move(to: CGPoint(x: 0, y: 255)); back.addLine(to: CGPoint(x: 145, y: 105)); back.addLine(to: CGPoint(x: 305, y: 285)); back.addLine(to: CGPoint(x: 410, y: 175)); back.addLine(to: CGPoint(x: 480, y: 235)); back.addLine(to: CGPoint(x: 480, y: 360)); back.addLine(to: CGPoint(x: 0, y: 360)); back.close(); back.fill()
            color(palette.2).setFill()
            let front = UIBezierPath(); front.move(to: CGPoint(x: 0, y: 320)); front.addCurve(to: CGPoint(x: 480, y: 250), controlPoint1: CGPoint(x: 190, y: 170), controlPoint2: CGPoint(x: 320, y: 365)); front.addLine(to: CGPoint(x: 480, y: 360)); front.addLine(to: CGPoint(x: 0, y: 360)); front.close(); front.fill()
        }
    }
}
#endif
