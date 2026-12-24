import Foundation
import Testing

@testable import Kalon

extension UsingTheHomeFolder {
    @MainActor @Suite(.serialized) struct FormatsForMoreApps {
        private let home = Home("")
        private let template = Template(
            dark: ["primary": "#ff8000", "terminal_normal_red": "#cc0000"], light: ["primary": "#0000ff", "terminal_normal_red": "#aa0000"], isDark: true)
        init() { HomeFolder.path = home.folder.path }
        private func finish() { HomeFolder.path = UsingTheHomeFolder.nowhere }
        private func read(_ text: String, _ name: String = "app.toml", template: String = "c={{colors.primary.default.hex}}") throws -> [AppFormat] {
            home.write(text, to: "got/\(name)")
            home.write(template, to: "got/t.conf")
            return try AppFormat.read(home.folder.appendingPathComponent("got"))
        }
        private func own() -> [AppTheme] { AppTheme.all(home.folder).filter { $0.added != nil } }

        @Test func kalonsOwnForm() throws {
            defer { finish() }
            home.write("x = 1\n", to: "foo/config")
            let one = try #require(
                try read(
                    "[foo]\nname = \"Foo\"\nneeds = \"~/foo\"\nfiles = [{ from = \"t.conf\", to = \"~/foo/kalon.conf\" }]\nline = { file = \"~/foo/config\", text = \"include kalon.conf\" }\nrun = \"touch ~/x\"\n"
                ).first)
            #expect(one.deeds == ["Writes ~/foo/kalon.conf", "Changes a line in ~/foo/config", "Then runs: touch ~/x"])
            #expect(own().isEmpty && home.text("foo/kalon.conf") == nil, "nothing happens before the person says yes")
            try one.add(to: home.folder, template)
            try FileManager.default.removeItem(at: home.folder.appendingPathComponent("got"))  // it does not need the original any more
            let app = try #require(own().first)
            #expect(app.id == "foo" && app.name == "Foo" && app.present && app.run == "touch ~/x")
            #expect(AppThemes(all: [app], template: template).apply(["foo"]) == [])
            #expect(home.text("foo/kalon.conf") == "c=#ff8000" && home.text("foo/config") == "x = 1\ninclude kalon.conf\n")
        }
        /// A file that always shows one side keeps saying so after it was added.
        @Test func aSideStaysASide() throws {
            defer { finish() }
            let one = try #require(
                try read(
                    "[foo]\nneeds = \"~/foo\"\nfiles = [{ from = \"t.conf\", to = \"~/foo/light\", side = \"light\" }]\n",
                    template: "{{mode}}"
                ).first)
            try one.add(to: home.folder, template)
            let kept = try #require(own().first)
            #expect(try kept.filled(kept.files[0], template) == "light")
        }
        @Test func theFormOfNoctaliaAndMatugen() throws {
            defer { finish() }
            let shared =
                "[catalog.foo]\nname = \"Foo\"\n[templates.foo-a]\ninput_path = \"t.conf\"\noutput_path = \"$XDG_CONFIG_HOME/foo/themes/n.conf\"\npost_hook = \"bash apply.sh\"\n[templates.foo-b]\ninput_path = \"./t.conf\"\noutput_path = \"~/.config/foo/b\"\n"
            let foo = try #require(try read(shared, "template.toml").first)
            #expect(foo.id == "foo" && foo.theme.needs == "~/.config/foo" && foo.theme.files.map(\.to) == ["~/.config/foo/themes/n.conf", "~/.config/foo/b"])
            #expect(foo.theme.run == nil && foo.theme.tip?.contains("does not run") == true && !foo.deeds.contains { $0.contains("bash") })
            try foo.add(to: home.folder, template)
            let kept = try #require(own().first)
            #expect(kept.files.count == 2)
            for file in kept.files { #expect(try kept.text(file).hasPrefix("c=")) }
            try FileManager.default.removeItem(at: home.folder.appendingPathComponent("got"))
            let mine = try read(
                "[config]\n[templates.kitty-light]\ninput_path = \"t.conf\"\noutput_path = \"~/k/l\"\n[templates.kitty-dark]\ninput_path = \"t.conf\"\noutput_path = \"~/k/d\"\n[templates.zed]\ninput_path = \"t.conf\"\noutput_path = \"~/z\"\n",
                "config.toml")
            #expect(mine.map(\.theme.name) == ["Kitty", "Zed"] && mine.first?.theme.files.count == 2)
            // The words matugen uses for its own colours.
            #expect(try template.fill("{{colors.red.light.hex | saturate: 0.0, \"hsl\"}}") == "#aa0000")
        }
        @Test func whatIsWrongIsRefusedWithAReason() throws {
            defer { finish() }
            func app(_ from: String, _ to: String, _ more: String = "") -> String {
                "[foo]\nneeds = \"~/foo\"\nfiles = [{ from = \"\(from)\", to = \"\(to)\" }]\n\(more)\n"
            }
            home.write("secret", to: "outside")
            for bad in [
                app("../outside", "~/foo/x"), app("gone", "~/foo/x"), app("t.conf", "/etc/x"), app("t.conf", "~/../x"),
                app("t.conf", "~/x", "line = { file = \"/etc/hosts\", text = \"x\" }"), "[foo]\nneeds = \"~/foo\"\n", "hello", "x = 1\n",
            ] {
                #expect(throws: (any Error).self, "\(bad)") { try read(bad) }
            }
            #expect(throws: (any Error).self) { try AppFormat.read(home.folder.appendingPathComponent("empty")) }
            let odd = try #require(try read(app("t.conf", "~/foo/x"), template: "{{colors.nothing.default.hex}}").first)
            #expect(throws: Template.Problem.self) { try odd.add(to: home.folder, template) }
            #expect(own().isEmpty)
        }
        @Test func oneToStartFromWorks() throws {
            defer { finish() }
            try FileManager.default.createDirectory(at: home.folder.appendingPathComponent(".config"), withIntermediateDirectories: true)
            let folder = try AppFormat.start(in: home.folder)
            let second = try AppFormat.start(in: home.folder)
            #expect(second != folder && own().count == 2 && own().allSatisfy(\.present))
            let palette = try #require(try? Data(contentsOf: Project.store.appendingPathComponent("palettes/nord.json")))
            let nord = try #require(Template(palette, isDark: true))
            for one in own() { #expect(try nord.fill(one.text(one.files[0])).contains("background = #")) }
            #expect(try AppFormat.read(folder).count == 1)  // and somebody else can add it
        }
    }
}
