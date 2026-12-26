import Foundation

/// The file on disk.
enum SharedItemFile {
    /// The file's bytes. Reads no more than one byte over the limit, which
    /// `SharedItem(data:)` then refuses.
    static func read(_ url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: SharedItem.maxBytes + 1) ?? Data()
    }

    /// Reads a file that iOS opened Trim with. It is either the person's own
    /// file, which is only read, or a copy that iOS made for Trim, which is
    /// then deleted, whether or not it could be read.
    static func open(_ url: URL, home: URL = .homeDirectory) throws -> SharedItem {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer {
            if isScoped { url.stopAccessingSecurityScopedResource() }
            if isCopy(url, home: home) { try? FileManager.default.removeItem(at: url) }
        }
        var result: Result<Data, any Error> = .failure(SharedItemError.damaged)
        var coordinationError: NSError?
        // The file can be in iCloud Drive or another app's folder.
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { url in
            result = Result { try read(url) }
        }
        if let coordinationError { throw coordinationError }
        return try SharedItem(data: result.get())
    }

    /// iOS puts its copies in `tmp/<bundle ID>-Inbox` (iOS 27) or
    /// `Documents/Inbox`, inside Trim's own folder.
    private static func isCopy(_ url: URL, home: URL) -> Bool {
        let folder = url.resolvingSymlinksInPath().deletingLastPathComponent()
        return folder.path.hasPrefix(home.resolvingSymlinksInPath().path + "/")
            && folder.lastPathComponent.hasSuffix("Inbox")
    }

    /// Writes the item to a file named after it, in a folder of its own. The
    /// folder replaces the one from the last share, in case that one wasn't
    /// deleted.
    static func write(_ item: SharedItem, in temporary: URL = .temporaryDirectory) throws -> URL {
        let data = try item.data()
        let folder = temporary.appending(path: "Shared item", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "\(fileName(item.name)).\(SharedItem.fileExtension)", directoryHint: .notDirectory)
        try data.write(to: url)
        return url
    }

    /// The name without the characters that a file name can't have, or that
    /// would hide the file. At most 60 characters, because the limit is in
    /// bytes and one character can take several.
    static func fileName(_ name: String) -> String {
        let unsafe = CharacterSet(charactersIn: "/\\:").union(.controlCharacters).union(.newlines)
        var result = name.components(separatedBy: unsafe).joined(separator: "-").trimmed
        result = String(result.drop { $0 == "." }.prefix(60))
        while result.utf8.count > 200 { result.removeLast() }
        return result.trimmed.nonEmpty ?? "Trim item"
    }
}
