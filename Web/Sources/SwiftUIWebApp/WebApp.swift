// An app in a page: a phone's screen, driven by Page/swiftui-web.js.
import Foundation
import JavaScriptEventLoop
import JavaScriptKit
import SwiftUI
import SwiftUIWebHost

@MainActor
public enum WebApp {
    /// What the page calls, kept as long as it is.
    private static var kept: [JSClosure] = []

    /// Shows `content` in the page that loaded this program. Once per page.
    public static func run<Content: View>(@ViewBuilder content: () -> Content) {
        JavaScriptEventLoop.installGlobalExecutor()
        let view = WebView(
            Device(content: content), width: Phone.width, height: Phone.height, safeArea: Phone.safeArea)
        Outside.shared.opener = { url in
            _ = JSObject.global.open.function!(url.absoluteString, "_blank", "noopener")
        }
        PictureLoader.load = { url in
            // It fails for a picture that didn't come, too.
            let picture = JSObject.global.Image.function!.new()
            picture.src = .string(url.absoluteString)
            guard let decoded = picture.decode!().object.flatMap({ JSPromise($0) }) else { return false }
            return (try? await decoded.value) != nil
        }

        let screen = JSObject.global.Object.function!.new()
        screen.width = .number(Double(Phone.width))
        screen.height = .number(Double(Phone.height))
        func method(_ name: String, _ body: @escaping ([JSValue]) -> JSValue) {
            let closure = JSClosure { arguments in body(arguments) }
            kept.append(closure)
            screen[name] = .object(closure)
        }
        func point(_ x: JSValue, _ y: JSValue) -> CGPoint { CGPoint(x: x.number!, y: y.number!) }
        // The frame as SVG, if it's another than the last.
        method("refresh") { passed in
            view.refreshed(passed: passed[0].number!).map { .string($0.svg) } ?? .null
        }
        // A finger's number, if something took it.
        method("down") { at in view.down(at: point(at[0], at[1])).map { .number(Double($0)) } ?? .null }
        method("move") { at in
            view.move(Int(at[0].number!), to: point(at[1], at[2]))
            return .undefined
        }
        method("up") { at in
            view.up(Int(at[0].number!), at: point(at[1], at[2]))
            return .undefined
        }
        method("key") { key in
            Keyboard.shared.key(key[0].string!)
            return .undefined
        }
        // Whether a field is being written in.
        method("writing") { _ in .boolean(Keyboard.shared.focused != nil) }
        // What shows and where, a line each, for a test to tap.
        method("marks") { _ in
            .string(
                view.marks().filter { !$0.shown.isEmpty }
                    .map { "\(Int($0.center.x)),\(Int($0.center.y)) \($0.label)" }.joined(separator: "\n"))
        }
        _ = JSObject.global.swiftUIWebReady.function!(screen)
    }
}
