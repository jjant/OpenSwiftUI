# SwiftUI in a web page

A module called `SwiftUI`, so an app's sources build for WebAssembly with their `import SwiftUI` as it
is. It's OpenSwiftUI with what that lacks off Apple's platforms:

- **Not there yet:** `TabView`, `ScrollView`, `LazyVGrid`, `NavigationStack`, `Form`, `TextEditor`, `ShareLink`,
  sheets with detents and confirmation dialogs.
- **There, but made with CoreText, CoreGraphics or UIKit:** `Text`, `Image`, `AsyncImage`, `Label`, `TextField`, `Picker` and the
  system's button styles. These hide the engine's of the same name.

`Observation` does the same for models: it's OpenObservation, which the engine's views watch.

`SwiftUIWebApp` runs an app in a page: `WebApp.run { ContentView() }`, and in the page `run` of
`Page/swiftui-web.js`, which shows the frames and gives the app its files, fingers and keys. Under it is
`SwiftUIWebHost`, whose `WebView` takes touches and gives each frame as SVG. A view can
leave a hole (`PayloadShape(.hole("name"))`) for the page to show an element of its own through.

They draw iOS's look by eye, and only as much of each API as was needed: an initializer or a style may be
missing. Text needs font files (`FontBook`). About 160 symbols have drawings, and an app can add more
(`Symbols.drawings`). `PictureLoader` is how the page says whether a picture came.

Keep the packages that OpenSwiftUI depends on beside this repository, with
`OPENSWIFTUI_USE_LOCAL_DEPS=1` and `OPENSWIFTUI_OPENATTRIBUTESHIMS_COMPUTE=1`, as `Renderer/Web` does. A release build needs
`-Xswiftc -enable-testing`.
