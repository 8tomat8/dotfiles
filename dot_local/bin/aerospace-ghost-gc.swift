// Closes AeroSpace windows that leave empty tiles behind. Two kinds:
// - gone from WindowServer: AeroSpace missed the destroyed event (upstream #1257, #1615, #570);
// - hidden on close, not destroyed (Wispr Flow, OrbStack): AeroSpace keeps the tile for as long
//   as the window's AX element resolves. Reopening the window makes AeroSpace detect it anew.
//
// Run from on-focus-changed in ~/.aerospace.toml. Closing an app's last window changes no focus,
// so the first run also stays resident (one instance, by lock file) and collects whenever a window
// leaves the screen, until AeroSpace exits. `--dry-run` prints once and never stays.
//
// Build: swiftc -O ~/.local/bin/aerospace-ghost-gc.swift -o ~/.local/bin/aerospace-ghost-gc
// then `pkill -f aerospace-ghost-gc`; the next focus change starts the new build.
import AppKit

@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ id: inout CGWindowID) -> AXError
@_silgen_name("CGSMainConnectionID")
func CGSMainConnectionID() -> Int32
@_silgen_name("CGSCopySpacesForWindows")
func CGSCopySpacesForWindows(_ connection: Int32, _ mask: Int32, _ ids: CFArray) -> Unmanaged<CFArray>?

func aerospace(_ args: String...) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/aerospace")
    p.arguments = args
    let out = Pipe()
    p.standardOutput = out
    try? p.run()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

func windowList(_ option: CGWindowListOption) -> [[String: Any]] {
    CGWindowListCopyWindowInfo(option, kCGNullWindowID) as? [[String: Any]] ?? []
}

/// nil = WindowServer did not answer.
func spaces(_ id: Int) -> Set<Int>? {
    (CGSCopySpacesForWindows(CGSMainConnectionID(), 7, [id] as CFArray)?.takeRetainedValue() as? [Int]).map(Set.init)
}

/// Windows the app itself lists on the current Space, minimized ones included.
/// nil = the app is hidden (Cmd-H) or did not answer.
func axWindowIds(_ pid: pid_t) -> Set<Int>? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 1)
    var hidden: CFTypeRef?, value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXHiddenAttribute as CFString, &hidden) == .success,
          hidden as? Bool == false,
          AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
          let windows = value as? [AXUIElement] else { return nil }
    var ids = Set<Int>()
    for window in windows {
        var id = CGWindowID(0)
        guard _AXUIElementGetWindow(window, &id) == .success else { return nil }
        ids.insert(Int(id))
    }
    return ids
}

func ghosts() -> Set<Int> {
    // AeroSpace list first, WindowServer second: a window opened in between is absent from
    // the first snapshot, so it can never be mistaken for a ghost.
    let tracked = aerospace("list-windows", "--all", "--format", "%{window-id} %{window-layout}")
        .split(separator: "\n").compactMap { line -> (id: Int, isTile: Bool)? in
            let fields = line.split(separator: " ")
            guard fields.count == 2, let id = Int(fields[0]) else { return nil }
            // Not proof of a normal window: minimized and native-fullscreen ones report h_tiles too.
            return (id, fields[1].hasSuffix("_tiles") || fields[1].hasSuffix("_accordion"))
        }
    var live: [Int: (pid: pid_t, onscreen: Bool)] = [:]
    for w in windowList(.optionAll) {
        guard let id = w[kCGWindowNumber as String] as? Int,
              let pid = w[kCGWindowOwnerPID as String] as? pid_t else { continue }
        live[id] = (pid, w[kCGWindowIsOnscreen as String] as? Bool ?? false)
    }
    guard !live.isEmpty else { return [] }

    // AeroSpace parks inactive workspaces in a screen corner, so their windows stay onscreen.
    let visibleSpaces = tracked.filter { live[$0.id]?.onscreen == true }
        .reduce(into: Set<Int>()) { $0.formUnion(spaces($1.id) ?? []) }
    let isLocked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false

    return Set(tracked.filter { id, isTile in
        guard let window = live[id] else { return true }
        // `close` presses the real close button, so any doubt means "not a ghost": a window on
        // another Space, of a hidden app, or of an app that does not answer is left alone.
        guard isTile, !window.onscreen, !isLocked, !visibleSpaces.isEmpty,
              let own = spaces(id), own.isSubset(of: visibleSpaces),
              let listed = axWindowIds(window.pid) else { return false }
        return !listed.contains(id)
    }.map(\.id))
}

func collect(dryRun: Bool = false) {
    let suspects = ghosts()
    if suspects.isEmpty { return }
    // Minimize, fullscreen and Space animations pass through half-updated states; a ghost stays one.
    usleep(300_000)
    for id in suspects.intersection(ghosts()) {
        if !dryRun { _ = aerospace("close", "--window-id", String(id)) }
        print("\(dryRun ? "would close" : "closed") ghost \(id)")
    }
}

func onscreenWindows() -> Set<Int> {
    Set(windowList(.optionOnScreenOnly).compactMap {
        $0[kCGWindowLayer as String] as? Int == 0 ? $0[kCGWindowNumber as String] as? Int : nil
    })
}

if CommandLine.arguments.contains("--dry-run") {
    collect(dryRun: true)
    exit(0)
}
collect()

let lock = open(NSTemporaryDirectory() + "aerospace-ghost-gc.lock", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
guard lock >= 0, flock(lock, LOCK_EX | LOCK_NB) == 0,
      let server = NSRunningApplication.runningApplications(withBundleIdentifier: "bobko.aerospace").first?.processIdentifier
else { exit(0) }

// ponytail: polls twice a second, AeroSpace 0.20 has no window-closed callback.
var before = onscreenWindows()
while kill(server, 0) == 0 {
    usleep(500_000)
    autoreleasepool {
        let now = onscreenWindows()
        if !before.isSubset(of: now) { collect() }
        before = now
    }
}
