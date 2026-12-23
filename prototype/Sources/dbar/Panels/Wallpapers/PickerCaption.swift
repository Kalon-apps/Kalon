import SwiftUI

/// The words below the strip: which picture it is, its colours, and what can be done.
struct PickerCaption: View {
    @ObservedObject var model: PickerModel
    /// Whether the colours come from the picture, and not from a palette that stays the same.
    let ownColours: Bool

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                name.frame(maxWidth: .infinity, alignment: .leading)
                if ownColours { dots }
                HStack(spacing: 8) {
                    star
                    use
                }.frame(maxWidth: .infinity, alignment: .trailing)
            }
            hints
        }.animation(Animation(.fade), value: Skin.version)
    }

    private var name: some View {
        let choice = model.choice
        let place = "\(choice.index + 1) of \(choice.pictures.count)"
        return VStack(alignment: .leading, spacing: 2) {
            Text(choice.chosen.map(Self.title) ?? "").font(face(15, .semibold)).lineLimit(1).truncationMode(.middle)
            Text(model.problem ?? (choice.isNow ? place + ", on your desktop now" : place)).font(face(12)).lineLimit(1)
                .foregroundStyle(ink(model.problem == nil ? "on_surface_variant" : "error"))
        }
    }
    /// "a_close_up_of_leaves.jpg" is "a close up of leaves".
    static func title(_ picture: URL) -> String { picture.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " ") }

    private var dots: some View {
        // The colours themselves are what the list is made of. With their names SwiftUI would see no change and keep the old ones.
        let colours = ["primary", "secondary", "tertiary", "primary_container", "surface_container_highest"].map(ink)
        return HStack(spacing: 6) {
            ForEach(Array(colours.enumerated()), id: \.offset) { Circle().fill($0.element).frame(width: 18, height: 18) }
        }.padding(.horizontal, 10).frame(height: 32).background(ink("on_surface/0.08"), in: Capsule()).help("The colours your bar and apps get")
            .accessibilityElement().accessibilityLabel("The colours your bar and apps get")
    }
    private var star: some View {
        let on = model.choice.isStarred
        let words = on ? "Remove from the favourites" : "Add to the favourites"
        return Button {
            model.obey(.star)
        } label: {
            Symbol(name: on ? "star.fill" : "star", size: 13).foregroundStyle(ink(on ? "primary" : "on_surface")).frame(width: 32, height: 32)
                .background(ink("on_surface/0.08"), in: Circle()).contentShape(Circle())
        }.buttonStyle(Pressed()).help(words).accessibilityLabel(words)
    }
    private var use: some View {
        Button {
            model.obey(.use)
        } label: {
            Text(model.choice.isNow ? "Keep this one" : "Use this wallpaper").font(face(13, .semibold)).lineLimit(1).fixedSize()
                .foregroundStyle(ink("on_primary")).padding(.horizontal, 16).frame(height: 32).background(ink("primary"), in: Capsule())
                .contentShape(Capsule())
        }.buttonStyle(Pressed())
    }
    private var hints: some View {
        HStack(spacing: 18) {
            hint("← →", "look around")
            hint("return", "use it")
            hint("S", "favourite")
            hint("esc", "close, nothing changes")
        }.font(face(11)).foregroundStyle(ink("on_surface_variant")).lineLimit(1).fixedSize().accessibilityHidden(true)
    }
    private func hint(_ key: String, _ words: String) -> some View {
        HStack(spacing: 6) {
            Text(key).font(face(11, .medium)).foregroundStyle(ink("on_surface")).padding(.horizontal, 6).frame(height: 18)
                .background(ink("on_surface/0.1"), in: RoundedRectangle(cornerRadius: 5))
            Text(words)
        }
    }
}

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
