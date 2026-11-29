import AppKit

/// Puts windows on the lock screen.
///
/// macOS hides every app window while the session is locked. The window server's
/// private SkyLight API can make a space with an *absolute level*; spaces stack by that
/// level, and the lock screen itself lives at level 300 (setup assistant 100, security
/// agent 200, screen lock 300, notifications over the lock screen 400). A space at 400
/// therefore shows above the lock screen, the way notifications do, and windows moved
/// into it stay visible and clickable while locked.
///
/// A fresh space is made for each lock and destroyed on unlock, so nothing lingers above
/// the desktop. Everything is looked up at runtime: if Apple changes the API, the
/// feature turns itself off instead of crashing.
@MainActor
final class LockScreenSpace {
    static let shared = LockScreenSpace()

    /// Notification Center's level on the lock screen: just above the lock screen (300).
    static let defaultLevel: Int32 = 400

    private typealias MainConnectionID = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, UnsafeRawPointer?) -> UInt64
    private typealias SpaceDestroy = @convention(c) (Int32, UInt64) -> Int32
    private typealias SpaceSetAbsoluteLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias SpacesChange = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindowsAndRemoveFromSpaces = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32

    let isAvailable: Bool
    private let connection: Int32
    private let createSpace: SpaceCreate?
    private let destroySpace: SpaceDestroy?
    private let setLevel: SpaceSetAbsoluteLevel?
    private let showSpaces: SpacesChange?
    private let hideSpaces: SpacesChange?
    private let addWindows: AddWindowsAndRemoveFromSpaces?
    private var space: UInt64 = 0

    private init() {
        let path = "/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight"
        let handle = dlopen(path, RTLD_LAZY)
        let mainConnection = handle.flatMap { Self.symbol($0, "SLSMainConnectionID", as: MainConnectionID.self) }
        createSpace = handle.flatMap { Self.symbol($0, "SLSSpaceCreate", as: SpaceCreate.self) }
        destroySpace = handle.flatMap { Self.symbol($0, "SLSSpaceDestroy", as: SpaceDestroy.self) }
        setLevel = handle.flatMap { Self.symbol($0, "SLSSpaceSetAbsoluteLevel", as: SpaceSetAbsoluteLevel.self) }
        showSpaces = handle.flatMap { Self.symbol($0, "SLSShowSpaces", as: SpacesChange.self) }
        hideSpaces = handle.flatMap { Self.symbol($0, "SLSHideSpaces", as: SpacesChange.self) }
        addWindows = handle.flatMap { Self.symbol($0, "SLSSpaceAddWindowsAndRemoveFromSpaces", as: AddWindowsAndRemoveFromSpaces.self) }
        connection = mainConnection?() ?? 0
        isAvailable = connection != 0 && createSpace != nil && setLevel != nil && showSpaces != nil && addWindows != nil
        if !isAvailable {
            Log.lock.error("SkyLight lock-screen API unavailable; lock screen widgets are off")
        }
        LockLog.write("SkyLight available \(isAvailable), connection \(connection)")
    }

    /// The level used, overridable for testing with
    /// `defaults write dev.brim.Brim lockSpaceLevel -int 400`.
    private var level: Int32 {
        let stored = Prefs.value("lockSpaceLevel", 0)
        return stored > 0 ? Int32(stored) : Self.defaultLevel
    }

    /// Makes and shows a fresh space above the lock screen.
    func begin() {
        guard isAvailable, let createSpace, let setLevel, let showSpaces else { return }
        end()
        space = createSpace(connection, 1, nil)
        let levelResult = setLevel(connection, space, level)
        let showResult = showSpaces(connection, [NSNumber(value: space)] as CFArray)
        LockLog.write("space \(space) at level \(level) → setLevel \(levelResult), show \(showResult)")
    }

    /// Moves a window into the space. Call after the window is ordered in.
    func attach(_ window: NSWindow) {
        guard isAvailable, space != 0, let addWindows else { return }
        let result = addWindows(connection, space, [NSNumber(value: window.windowNumber)] as CFArray, 7)
        LockLog.write("attached #\(window.windowNumber) → \(result)")
    }

    /// Hides and destroys the space. Order the windows out first.
    func end() {
        guard space != 0 else { return }
        _ = hideSpaces?(connection, [NSNumber(value: space)] as CFArray)
        _ = destroySpace?(connection, space)
        LockLog.write("space \(space) destroyed")
        space = 0
    }

    private static func symbol<T>(_ handle: UnsafeMutableRawPointer, _ name: String, as type: T.Type) -> T? {
        guard let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: type)
    }
}

/// A small log of what happens around locking, in Application Support/Brim/lock.log, so
/// lock-screen problems can be diagnosed after the fact.
enum LockLog {
    private static let url = AppInfo.supportDirectory.appendingPathComponent("lock.log")

    static func write(_ message: String) {
        Log.lock.info("\(message, privacy: .public)")
        let line = "\(Date().formatted(.iso8601)) \(message)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            if let size = try? handle.seekToEnd(), size > 200_000 {
                try? handle.truncate(atOffset: 0)
            }
            try? handle.write(contentsOf: Data(line.utf8))
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }
}
