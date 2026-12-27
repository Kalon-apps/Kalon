import SwiftUI

/// Whole desktops kept under a name: a click switches to one.
struct DesktopsPage: View {
    @ObservedObject var m: SettingsModel
    @State private var naming: String?
    @StateObject private var thumbs = Thumbs()
    var body: some View {
        let desktops = m.desktops
        let names = desktops.names
        let current = desktops.current
        if let start = m.savingDesktop {
            SaveDesktopCard(m: m, start: start, chosen: start.isEmpty ? desktops.offered : desktops.parts(of: start), offered: desktops.offered).id(start)
        } else {
            HStack(spacing: 10) {
                Button("Save Desktop…") { m.savingDesktop = "" }.buttonStyle(.borderedProminent).controlSize(.large)
                if desktops.canGoBack { Button("Undo the last switch") { m.desktops { try $0.goBack() } }.controlSize(.large) }
            }
        }
        if !names.isEmpty {
            Card(title: "Saved desktops") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: 3), spacing: 16) {
                    ForEach(names, id: \.self) { name in tile(name, desktops, on: name == current) }
                }.padding(14)
            }
        }
        Text("Shortcuts, commands and folders are never part of a desktop, so switching does not change them.").font(.system(size: 11)).foregroundStyle(
            ink("on_surface_variant")
        ).padding(.leading, 4)
    }

    private func tile(_ name: String, _ desktops: SavedDesktops, on: Bool) -> some View {
        let parts = desktops.parts(of: name)
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                m.desktops { try $0.use(name) }
            } label: {
                DesktopPicture(picture: desktops.picture(of: name), bar: desktops.bar(of: name), dir: m.dir, thumbs: thumbs).overlay(
                    RoundedRectangle(cornerRadius: 9).strokeBorder(ink(on ? "primary" : "outline_variant"), lineWidth: on ? 2 : 1)
                ).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Switch to “\(name)”").accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
            HStack(spacing: 6) {
                if naming == name {
                    NameField(start: name) { new in
                        naming = nil
                        if let new, new != name { m.desktops(switching: false) { try $0.rename(name, new) } }
                    }
                } else {
                    Text(name).font(.system(size: 13, weight: on ? .semibold : .medium)).lineLimit(1)
                    Spacer(minLength: 0)
                    Menu {
                        choices(name)
                    } label: {
                        Symbol(name: "ellipsis", size: 12)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Rename, update or delete")
                }
            }.frame(height: 22)
            HStack(spacing: 7) {
                ForEach(DesktopPart.allCases.filter(parts.contains), id: \.self) { part in Symbol(name: part.icon, size: 11).help(part.title) }
            }.foregroundStyle(ink("on_surface_variant")).accessibilityElement(children: .ignore).accessibilityLabel(
                DesktopPart.allCases.filter(parts.contains).map(\.title).joined(separator: ", "))
        }.contextMenu {
            Button("Switch to this desktop") { m.desktops { try $0.use(name) } }
            choices(name)
        }
    }
    @ViewBuilder private func choices(_ name: String) -> some View {
        Button("Update with the current desktop…") { m.savingDesktop = name }
        Button("Rename…") { naming = name }
        Divider()
        Button("Move to the Trash") { m.desktops(switching: false) { try $0.remove(name) } }
    }
}

extension DesktopPart {
    var title: String {
        switch self {
        case .wallpaper: "Wallpaper"
        case .colors: "Colours"
        case .bar: "Bar"
        case .launcher: "Launcher"
        case .files: "File manager"
        }
    }
    var icon: String {
        switch self {
        case .wallpaper: "photo"
        case .colors: "paintpalette"
        case .bar: "menubar.rectangle"
        case .launcher: "magnifyingglass"
        case .files: "folder"
        }
    }
    var about: String {
        switch self {
        case .wallpaper: "The picture on your desktop"
        case .colors: "Palette, light or dark"
        case .bar: "Its place, look and widgets"
        case .launcher: "How \(LauncherApp.name) looks"
        case .files: "How \(FilesApp.name) looks"
        }
    }
}

/// A name, and a checkbox for each thing that can be saved.
private struct SaveDesktopCard: View {
    @ObservedObject var m: SettingsModel
    /// The desktop being updated, or "" for a new one.
    let start: String
    @State var chosen: Set<DesktopPart>
    let offered: Set<DesktopPart>
    @State private var name = ""
    @FocusState private var naming: Bool
    var body: some View {
        Card(title: start.isEmpty ? "Save Desktop" : "Update “\(start)”") {
            VStack(alignment: .leading, spacing: 14) {
                if start.isEmpty {
                    TextField("Name", text: $name).textFieldStyle(.plain).focused($naming).font(.system(size: 14)).padding(.horizontal, 10).frame(height: 32)
                        .background(ink("on_surface/0.08"), in: RoundedRectangle(cornerRadius: 8)).frame(maxWidth: 340).onSubmit(save)
                        .onExitCommand { m.savingDesktop = nil }.onAppear { naming = true }
                }
                Text("What to save").font(.system(size: 12, weight: .semibold)).foregroundStyle(ink("on_surface_variant"))
                ForEach(DesktopPart.allCases.filter(offered.contains), id: \.self) { part in
                    Toggle(isOn: Binding(get: { chosen.contains(part) }, set: { if $0 { chosen.insert(part) } else { chosen.remove(part) } })) {
                        HStack(spacing: 9) {
                            Symbol(name: part.icon, size: 13).frame(width: 20)
                            Text(part.title).fontWeight(.medium)
                            Text(part.about).foregroundStyle(ink("on_surface_variant"))
                        }.padding(.leading, 4)
                    }.toggleStyle(.checkbox)
                }
                Text("What is not ticked stays as it is when you switch to this desktop.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant"))
                HStack(spacing: 10) {
                    Button(start.isEmpty ? "Save" : "Update", action: save).buttonStyle(.borderedProminent).disabled(wanted.isEmpty || chosen.isEmpty)
                    Button("Cancel") { m.savingDesktop = nil }
                    if isTaken { Text("This replaces the saved “\(wanted)”.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")) }
                }
            }.padding(16)
        }
    }
    private var wanted: String { start.isEmpty ? name.trimmingCharacters(in: .whitespaces) : start }
    private var isTaken: Bool { start.isEmpty && m.desktops.names.contains { $0.lowercased() == wanted.lowercased() } }
    private func save() {
        guard !wanted.isEmpty, !chosen.isEmpty else { return }
        if m.desktops(switching: false, { try $0.save(wanted, chosen) }) { m.savingDesktop = nil }
    }
}

/// The wallpaper with the bar on it, as far as the desktop holds them.
private struct DesktopPicture: View {
    let picture: URL?, bar: String?, dir: URL, thumbs: Thumbs
    @State private var image: CGImage?
    var body: some View {
        ZStack {
            if let image {
                Color.clear.overlay { Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fill) }
            } else {
                LinearGradient(colors: [ink("primary/0.35"), ink("tertiary/0.22")], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            if let config = bar.flatMap({ try? Toml($0) }).map({ Config(user: $0, dir: dir) }) { BarStrips(config: config) }
        }.frame(height: 116).clipShape(RoundedRectangle(cornerRadius: 9)).onAppear { if let picture { thumbs.want(picture) { image = $0 } } }
    }
}

extension SettingsModel {
    var desktops: SavedDesktops { SavedDesktops(file) }
    /// Whether it worked. A switch is one step for Undo, and the steps before it are about files that are different now.
    @discardableResult
    func desktops(switching: Bool = true, _ change: (SavedDesktops) throws -> Void) -> Bool {
        do {
            try change(desktops)
            if switching { rememberSwitch() } else { LauncherCommands.offer(desktops.names, for: "desktop.use") }
        } catch {
            if case SavedDesktops.Problem.picture = error { rememberSwitch() }
            complain(error)
            read()
            return false
        }
        read()
        return true
    }
}
