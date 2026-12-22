// Pictures: from pixels, and from an address. OpenSwiftUI draws and loads them with CoreGraphics
// and ImageIO; here the page does, given an address.
import Foundation
import OpenCoreGraphicsShims
import OpenSwiftUI
import SwiftUIWebHost

extension Image {
    public enum Interpolation: Sendable { case none, low, medium, high }

    /// A picture nobody needs to be told of.
    public init(decorative image: CGImage, scale: CGFloat) {
        self.init(picture: image.address)
    }

    /// It takes the size it's given. One that isn't asked to does too, here.
    public func resizable() -> Image { self }
    public func interpolation(_ interpolation: Interpolation) -> Image { self }
    /// More particular than the engine's, which goes by the size of what it scales: the page knows
    /// a picture's, and cuts it to its place.
    public func scaledToFill() -> Image { self }
}

// MARK: From an address

/// What fetches a picture, for the page to set: whether it came. The page keeps it, so it's there
/// when it's drawn.
@MainActor
public enum PictureLoader {
    public static var load: (URL) async -> Bool = { _ in true }
}

public enum AsyncImagePhase {
    case empty
    case success(Image)
    case failure(any Error)
}

public struct AsyncImage<Content: View>: View {
    private let url: URL?
    private let content: (AsyncImagePhase) -> Content
    @State private var phase = AsyncImagePhase.empty

    public init(
        url: URL?, scale: CGFloat = 1, transaction: Transaction = Transaction(),
        @ViewBuilder content: @escaping (AsyncImagePhase) -> Content
    ) {
        self.url = url
        self.content = content
    }

    public var body: some View {
        content(phase)
            .task(id: url) {
                phase = .empty
                guard let url else { return }
                let came = await PictureLoader.load(url)
                guard !Task.isCancelled else { return }
                phase = came ? .success(Image(picture: url.absoluteString)) : .failure(URLError(.cannotDecodeContentData))
            }
    }
}

// MARK: From pixels

// As much of CoreGraphics as makes a picture of pixels in memory: 8 bits a channel, red, green, blue
// and alpha in that order.

public typealias CFData = Data

public final class CGDataProvider {
    let data: Data
    public init?(data: CFData) { self.data = data }
}

public enum CGImageAlphaInfo: UInt32, Sendable {
    case none, premultipliedLast, premultipliedFirst, last, first, noneSkipLast, noneSkipFirst, alphaOnly
}

public struct CGBitmapInfo: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
}

public enum CGColorRenderingIntent: Sendable { case defaultIntent }

public struct DeviceRGB: Sendable {}
public func CGColorSpaceCreateDeviceRGB() -> DeviceRGB { DeviceRGB() }

public final class CGImage {
    /// The picture in an address of its own.
    let address: String

    public init?(
        width: Int, height: Int, bitsPerComponent: Int, bitsPerPixel: Int, bytesPerRow: Int, space: DeviceRGB,
        bitmapInfo: CGBitmapInfo, provider: CGDataProvider, decode: UnsafePointer<CGFloat>?, shouldInterpolate: Bool,
        intent: CGColorRenderingIntent
    ) {
        guard bitsPerComponent == 8, bitsPerPixel == 32, bytesPerRow == width * 4,
            bitmapInfo.rawValue == CGImageAlphaInfo.last.rawValue,
            let png = PNG.file(rgba: provider.data, width: width, height: height)
        else { return nil }
        address = "data:image/png;base64," + png.base64EncodedString()
    }
}
