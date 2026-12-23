import SwiftUI

/// What is said when there is nothing to choose from.
struct NoWallpapers: View {
    let folder: URL, close: () -> Void
    var body: some View {
        let exists = FileManager.default.fileExists(atPath: folder.path)
        let place = (folder.path as NSString).abbreviatingWithTildeInPath
        VStack(spacing: 14) {
            Symbol(name: "photo.on.rectangle.angled", size: 34).foregroundStyle(ink("primary"))
            Text(exists ? "There are no pictures in \(place)" : "The folder \(place) does not exist").font(face(16, .semibold))
            Text(exists ? "Put some pictures in it, or choose another folder." : "Choose the folder that has your pictures.").foregroundStyle(
                ink("on_surface_variant"))
            HStack(spacing: 8) {
                if exists {
                    button("Open the folder", "on_surface/0.1", "on_surface") {
                        close()
                        if !Rehearsal.quiet { NSWorkspace.shared.open(folder) }
                    }
                }
                button(exists ? "Choose another folder" : "Choose a folder", "primary", "on_primary") { Bridges.current.openSettings("colors.wallpaper") }
            }.padding(.top, 4)
        }.multilineTextAlignment(.center)
    }
    private func button(_ words: String, _ back: String, _ front: String, _ press: @escaping () -> Void) -> some View {
        Button(action: press) {
            Text(words).font(face(13, .semibold)).foregroundStyle(ink(front)).padding(.horizontal, 16).frame(height: 32).background(ink(back), in: Capsule())
                .contentShape(Capsule())
        }.buttonStyle(Pressed())
    }
}
