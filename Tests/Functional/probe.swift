// Prints the built-in backlight level and idle seconds, for functional tests.
// Usage: probe [brightness|idle|set <value>|move]
import CoreGraphics
import Foundation

typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)!
let get = unsafeBitCast(dlsym(h, "DisplayServicesGetBrightness")!, to: Get.self)
let set = unsafeBitCast(dlsym(h, "DisplayServicesSetBrightness")!, to: Set.self)
let display = CGMainDisplayID()
let args = CommandLine.arguments.dropFirst()
switch args.first ?? "brightness" {
case "brightness":
    var b: Float = -1
    _ = get(display, &b)
    print(String(format: "%.4f", b))
case "set":
    _ = set(display, Float(args.dropFirst().first ?? "0.5") ?? 0.5)
case "idle":
    let any = CGEventType(rawValue: ~0)!
    print(String(format: "%.1f", CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)))
case "move":
    // A synthetic mouse nudge, like an agent would post.
    let p = CGEvent(source: nil)!.location
    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: p.x + 1, y: p.y), mouseButton: .left)!.post(tap: .cghidEventTap)
    usleep(50_000)
    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)!.post(tap: .cghidEventTap)
default:
    print("usage: probe [brightness|idle|set <v>|move]")
}
