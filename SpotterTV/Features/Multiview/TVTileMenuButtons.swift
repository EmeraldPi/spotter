import SwiftUI

/// One set of buttons for both a tile's context menu and its accessibility actions, so they cannot drift apart.
struct TVTileMenuButtons: View {
    let items: [TVTileMenuItem]
    let perform: (TVTileMenuItem) -> Void

    var body: some View {
        ForEach(items, id: \.self) { item in
            Button(item.title, systemImage: item.systemImage, role: item.isDestructive ? .destructive : nil) {
                perform(item)
            }
        }
    }
}
