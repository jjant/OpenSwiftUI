// A screen's own focus (`@FocusState`, `isWriting = true`): the engine has no focus
// system to take it to, so what was asked stays put aside in the state's store. It's read from
// there, after each update, by whoever stands in for the field.
import Foundation
@testable import OpenSwiftUI

/// What a screen last asked of its focus state, once: nil if it asked nothing since.
@MainActor
public func takeFocusAsked(_ binding: FocusState<Bool>.Binding) -> Bool? {
    let location = binding.location
    guard let (value, _) = location.deferredUpdate else { return nil }
    location.deferredUpdate = nil
    return value
}

/// What's looked at after each update of the views, by name: told how many seconds the update
/// stood for, as a screen's refresh would.
@MainActor
public enum AfterUpdate {
    private static var looks: [String: (Double) -> Void] = [:]

    public static func look(_ name: String, _ look: @escaping (Double) -> Void) {
        looks[name] = look
    }

    public static func stop(_ name: String) {
        looks[name] = nil
    }

    static func run(passed: Double) {
        for look in looks.values { look(passed) }
    }
}
