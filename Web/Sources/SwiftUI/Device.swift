// The phone around the app: what a view needs around it to be drawn as on an iPhone.
// The system's own button style, the sheets and dialogs it presents, and the status bar and home
// indicator over it all.
import Foundation
import OpenCoreGraphicsShims
import OpenSwiftUI

/// The size and safe area of the phone the screens are drawn for: an iPhone 15's, in points.
public enum Phone {
    /// Which phone is stood in for (`PHONE` in the environment): an iPhone 15 if it isn't said, `se` (the
    /// smallest that runs iOS 17, with a home button) or `max` (a 16 Pro Max).
    private static let kind = ProcessInfo.processInfo.environment["PHONE"] ?? "15"
    public static let width: CGFloat = kind == "se" ? 375 : kind == "max" ? 440 : 393
    public static let height: CGFloat = kind == "se" ? 667 : kind == "max" ? 956 : 852
    public static let safeArea =
        kind == "se"
        ? EdgeInsets(top: 20, leading: 0, bottom: 0, trailing: 0)
        : EdgeInsets(top: kind == "max" ? 62 : 59, leading: 0, bottom: 34, trailing: 0)
    /// Whether it has an island at the top and a bar at the bottom, not a home button.
    static let isAllScreen = kind != "se"
}

public struct Device<Content: View>: View {
    let content: Content
    let showsBars: Bool

    /// `showsBars`: whether the status bar and the home indicator are drawn.
    public init(showsBars: Bool = true, @ViewBuilder content: () -> Content) {
        self.content = content()
        self.showsBars = showsBars
    }

    public var body: some View {
        // What's written in brings the keyboard up: the screen keeps clear of it, as of a bar.
        let typing = Keyboard.shared.focused != nil
        return PresentationHost {
            content
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if typing {
                KeyboardPicture()
            }
        }
        .buttonStyle(SystemButtonStyle())
        .background {
            Chrome.background.ignoresSafeArea()
        }
        .overlay {
            if showsBars, Phone.isAllScreen {
                PhoneBars().ignoresSafeArea().allowsHitTesting(false)
            }
        }
    }
}

/// The time, the island, the battery, and the bar at the bottom: drawn, not working.
private struct PhoneBars: View {
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Capsule().fill(Color.black).frame(width: 126, height: 37)
                HStack {
                    Text("9:41").font(.system(size: 17, weight: .semibold))
                    Spacer()
                    HStack(spacing: 6) {
                        HStack(alignment: .bottom, spacing: 2) {
                            ForEach(0..<4, id: \.self) { bar in
                                RoundedRectangle(cornerRadius: 1).frame(width: 3, height: 4 + 2.5 * CGFloat(bar))
                            }
                        }
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.4), lineWidth: 1)
                            .frame(width: 26, height: 13)
                            .overlay(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous).frame(width: 21, height: 9).padding(.leading, 2)
                            }
                    }
                }
                .padding(.horizontal, 44)
            }
            .foregroundStyle(Color.black)
            .frame(height: 37)
            .padding(.top, 11)
            Spacer()
            Capsule().fill(Color.black).frame(width: 139, height: 5).padding(.bottom, 8)
        }
    }
}

/// iOS's keyboard, drawn: it takes its room and covers what's under it, and no key of it works
/// (what's typed goes to `Keyboard.shared.key`).
private struct KeyboardPicture: View {
    private static let board = Color(red: 209 / 255, green: 212 / 255, blue: 219 / 255)
    private static let grey = Color(red: 171 / 255, green: 177 / 255, blue: 186 / 255)
    private static let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]

    var body: some View {
        VStack(spacing: 11) {
            ForEach(Self.rows, id: \.self) { row in
                HStack(spacing: 6) {
                    if row == Self.rows[2] {
                        special("shift").frame(width: 42)
                        Spacer(minLength: 0)
                    }
                    ForEach(Array(row), id: \.self) { letter in
                        key(String(letter))
                    }
                    if row == Self.rows[2] {
                        Spacer(minLength: 0)
                        special("delete.left").frame(width: 42)
                    }
                }
                .padding(.horizontal, row == Self.rows[1] ? 19 : 0)
            }
            HStack(spacing: 6) {
                word("123").frame(width: 88)
                word("space", fill: Color.white)
                word("return").frame(width: 88)
            }
        }
        .padding(.horizontal, 3)
        .padding(.top, 9)
        .frame(maxWidth: .infinity, alignment: .top)
        .frame(height: Keyboard.height - Phone.safeArea.bottom, alignment: .top)
        .background {
            Self.board.ignoresSafeArea(edges: .bottom)
        }
        .foregroundStyle(Color.black)
        .accessibilityHidden(true)
    }

    private func cap<Label: View>(_ fill: Color, @ViewBuilder label: () -> Label) -> some View {
        label()
            .frame(maxWidth: .infinity)
            .frame(height: 43)
            .background(fill, in: RoundedRectangle(cornerRadius: 5))
            .shadow(color: .black.opacity(0.3), radius: 0, y: 1)
    }

    private func key(_ letter: String) -> some View {
        cap(Color.white) { Text(letter).font(.system(size: 23, weight: .light)) }
    }

    private func special(_ symbol: String) -> some View {
        cap(Self.grey) { Image(systemName: symbol).font(.system(size: 18)) }
    }

    private func word(_ word: String, fill: Color = KeyboardPicture.grey) -> some View {
        cap(fill) { Text(word).font(.system(size: 16)) }
    }
}
