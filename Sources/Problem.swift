import Foundation

enum Problem: Equatable {
    case unreadable, unwritable, full, missing, other(String)

    init(_ error: Error) {
        var current: NSError? = error as NSError
        while let e = current {
            if e.domain == NSCocoaErrorDomain {
                switch e.code {
                case NSFileWriteOutOfSpaceError: self = .full; return
                case NSFileWriteNoPermissionError, NSFileWriteVolumeReadOnlyError: self = .unwritable; return
                default: break
                }
            }
            if e.domain == NSPOSIXErrorDomain {
                switch Int32(e.code) {
                case ENOSPC: self = .full; return
                case EACCES, EPERM, EROFS: self = .unwritable; return
                default: break
                }
            }
            current = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        self = .other(error.localizedDescription)
    }

    func text(destination: URL, count: Int) -> String {
        let name = destination.lastPathComponent
        switch self {
        case .unreadable: return "\(Brand.name) isn't allowed to read this folder."
        case .unwritable: return "\(Brand.name) can't write to \(name). Choose another folder."
        case .full:
            var ancestor = destination
            while ancestor.path != "/", !FileManager.default.fileExists(atPath: ancestor.path) {
                ancestor.deleteLastPathComponent()
            }
            let volume = (try? ancestor.resolvingSymlinksInPath().resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? name
            return "Not enough space on \(volume). \(Fmt.plural(count, "pick is", "picks are")) waiting."
        case .missing: return "\(Fmt.plural(count, "pick is", "picks are")) no longer in the picks folder."
        case .other(let text): return text
        }
    }

    var action: String {
        switch self {
        case .unreadable: return "Open Privacy Settings"
        case .unwritable: return "Choose folder…"
        case .missing: return "Send again"
        case .full, .other: return "Try again"
        }
    }
}
