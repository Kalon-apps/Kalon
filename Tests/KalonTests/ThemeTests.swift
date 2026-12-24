import AppKit
import Testing

@testable import Kalon

@MainActor @Suite struct ColorsFromAPicture {
    private func check(_ side: [String: String], _ what: String) {
        for (text, behind, least) in [
            ("on_surface", "surface", 7.0), ("on_surface", "surface_container_highest", 7), ("on_surface_variant", "surface", 4.5),
            ("on_surface_variant", "surface_container_highest", 4.5), ("primary", "surface_container_high", 4.5),
            ("on_primary", "primary", 4.5), ("on_primary_container", "primary_container", 4.5), ("primary", "surface", 4.5), ("error", "surface", 4.5),
            ("terminal_normal_blue", "surface", 4.5), ("terminal_normal_yellow", "surface", 4.5),
        ] {
            #expect(Palette.contrast(side[text]!, side[behind]!) >= least, "\(text) on \(behind), \(what)")
        }
    }
    @Test(arguments: [
        ("surface", 1.0, false, true), ("surface", 0.3, false, false), ("surface/0.3", 1, false, false), ("surface", 0.3, true, true), ("none", 1, false, true),
    ])
    func aShadowNeedsSomethingThatCastsIt(background: String, opacity: Double, blur: Bool, wanted: Bool) throws {
        let config = try Home().config("[bar]\nshadow = true\nbackground = \"\(background)\"\nbackground_opacity = \(opacity)\nblur = \(blur)\n")
        #expect(Theme(config: config).shadow("bar", config) == wanted)
    }
    @Test func textCanBeReadWhateverThePicture() {
        for hue in stride(from: 0.0, to: 360, by: 20) {
            for style in WallpaperColors.Style.allCases {
                for dark in [true, false] {
                    check(WallpaperColors.side(.init(hue: hue, chroma: 0.12, second: hue + 100), style, dark: dark), "\(hue) \(style) \(dark)")
                }
            }
        }
    }
    @Test func thePictureDecides() {
        let red = Lab(red: 0.8, green: 0.15, blue: 0.1)
        let gray = Lab(red: 0.5, green: 0.5, blue: 0.5)
        let found = PictureColors([Lab](repeating: gray, count: 800) + [Lab](repeating: red, count: 200))
        #expect(abs(found.hue - red.hue) < 4 && found.chroma > 0.1)
        let plain = WallpaperColors.side(PictureColors([Lab](repeating: gray, count: 100)), .vivid, dark: true)["primary"]!
        let c = Theme.hex(plain)!
        #expect(
            max(c.redComponent, c.greenComponent, c.blueComponent) - min(c.redComponent, c.greenComponent, c.blueComponent) < 0.06,
            "a gray picture gave \(plain)")
    }
    @Test func theSecondColourIsClearlyDifferent() throws {
        let (red, blue, orange) = (Lab(red: 0.8, green: 0.15, blue: 0.1), Lab(red: 0.1, green: 0.3, blue: 0.8), Lab(red: 0.85, green: 0.3, blue: 0.1))
        let found = PictureColors([Lab](repeating: red, count: 500) + [Lab](repeating: orange, count: 300) + [Lab](repeating: blue, count: 100))
        #expect(abs(try #require(found.second) - blue.hue) < 8)
        #expect(PictureColors([Lab](repeating: red, count: 500)).second == nil)
    }
    @Test func noTwoWaysLookTheSame() {
        for dark in [true, false] {
            let looks = WallpaperColors.Style.allCases.map { style in
                let side = WallpaperColors.side(.init(hue: 40, chroma: 0.12, second: 200), style, dark: dark)
                return ["primary", "tertiary", "surface"].map { side[$0]! }
            }
            #expect(Set(looks).count == looks.count)
        }
    }
    /// A green picture gives a green bar, and not a white or black one with a breath of green.
    @Test func theBackgroundWearsTheColour() throws {
        func colour(_ style: WallpaperColors.Style, own: Double = 0.12, hue: Double, dark: Bool) throws -> Double {
            let c = try #require(Theme.hex(WallpaperColors.side(.init(hue: hue, chroma: own, second: nil), style, dark: dark)["surface"]!))
            return Lab(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent).chroma
        }
        for hue in stride(from: 0.0, to: 360, by: 30) {
            for dark in [true, false] {
                let (muted, soft, vivid) = (
                    try colour(.muted, hue: hue, dark: dark), try colour(.soft, hue: hue, dark: dark), try colour(.vivid, hue: hue, dark: dark)
                )
                #expect(muted > 0.01 && soft > muted * 1.3 && vivid > soft * 1.1 && vivid > muted * 2 && vivid > 0.04, "\(hue) \(dark): \(muted) \(soft) \(vivid)")
                #expect(try colour(.vivid, own: 0.03, hue: hue, dark: dark) < 0.025, "a pale picture stays pale")
            }
        }
    }
    /// A wood under a pale sky is green, although the sky is larger.
    @Test func strengthCountsMoreThanSize() throws {
        let (sky, leaf, trunk) = (Lab(red: 0.93, green: 0.98, blue: 0.91), Lab(red: 0.5, green: 0.72, blue: 0.25), Lab(red: 0.22, green: 0.18, blue: 0.12))
        let found = PictureColors([Lab](repeating: sky, count: 600) + [Lab](repeating: leaf, count: 250) + [Lab](repeating: trunk, count: 150))
        #expect(abs(found.hue - leaf.hue) < 3 && abs(found.chroma - leaf.chroma) < 0.01)
        #expect(try #require(found.common).chroma < leaf.chroma)  // the faithful way shows what covers the most
    }
    @Test func everyWayCanBeChosen() throws {
        for style in WallpaperColors.Style.allCases {
            #expect(try Home("").config("[theme]\nstyle = \"\(style.rawValue)\"\n").problems == [], "\(style)")
        }
    }
    @Test func aWallpaperCanHaveItsOwnWay() throws {
        let home = Home("")
        let own = ColorMix(config: try home.config("[theme]\nstyle = \"muted\"\n[wallpaper.own_styles]\n\"a b.jpg\" = \"vivid\"\n\"c.jpg\" = \"nonsense\"\n"))
        #expect(own.config.problems == [] && own.names.count == WallpaperColors.Style.allCases.count && own.general == "muted")
        #expect(own.style(URL(fileURLWithPath: "/x/a b.jpg")) == "vivid" && own.style(URL(fileURLWithPath: "/x/c.jpg")) == "muted" && own.style(nil) == "muted")
        #expect(ColorMix(config: try home.config("[theme]\ncolors = \"/x\"\n")).names.isEmpty)  // the colours come from somewhere else
    }
    /// Code in an editor and lines added or removed in a terminal need colours that stay apart, whatever the wallpaper.
    @Test func theNamedColoursStayApart() {
        for dark in [true, false] {
            for hue in [20.0, 140, 260] {
                let side = WallpaperColors.side(.init(hue: hue, chroma: 0.12, second: nil), .soft, dark: dark)
                let named = Palette.named.map { side[$0]! }
                #expect(Set(named).count == Palette.named.count)
                for name in Palette.named {
                    #expect(Palette.contrast(side[name]!, side["surface"]!) >= 4.5, "\(name) \(hue) \(dark)")
                    #expect(Palette.contrast(side["on_" + name]!, side[name]!) >= 4, "on_\(name) \(hue) \(dark)")
                    #expect(Palette.contrast(side["on_\(name)_container"]!, side[name + "_container"]!) >= 4.5, "on_\(name)_container \(hue) \(dark)")
                }
            }
        }
    }
    @Test func inkOnPaper() throws {
        let side = WallpaperColors.side(.init(hue: 40, chroma: 0.12, second: nil), .vivid, dark: false)
        let page = EInk.side(side, dark: false)
        #expect(page.keys.sorted() == side.keys.sorted())
        #expect(EInk.ink("#000000") == "#1a1a1f" && EInk.ink("#ffffff") == "#f0ebdb")
        let coloured = Set(Palette.inks + Palette.named)
        for (role, hex) in page where coloured.allSatisfy({ !role.contains($0) }) && !role.contains("error") {
            let c = try #require(Theme.hex(hex))
            #expect(c.redComponent - c.blueComponent < 0.09 && c.redComponent - c.blueComponent > -0.03, "\(role) is \(hex)")
        }
        #expect(page["red"] == "#8c2f28" && page["terminal_normal_green"] == "#3b5e25" && EInk.side(side, dark: true)["red"] == "#e09a8c")
        for name in Palette.named { #expect(Palette.contrast(page[name]!, page["surface"]!) >= 4.5, "\(name)") }
        #expect(Palette.contrast(page["on_surface"]!, page["surface"]!) >= 7)
    }
    /// The bar, its panels and the apps all wear it, and a palette that is only looked at does not.
    @Test func inkOnPaperIsOneSetting() throws {
        let home = Home("")
        home.write(##"{"dark":{"primary":"#ff8000","surface":"#101010","on_surface":"#eeeeee"}}"##, to: "palettes/p.json")
        let text = "[theme]\nsource = \"p\"\nmode = \"dark\"\n"
        let plain = try home.config(text)
        let paper = try home.config(text + "eink = true\n")
        #expect(paper.problems == [])
        let file = Theme.file(paper)
        #expect(Theme(config: paper).roles["primary"] != Theme(config: plain).roles["primary"])
        #expect(Theme(config: paper, file: file).roles["primary"] == Theme(config: plain).roles["primary"])
        let worn = try #require(Template(paper)).fill("{{colors.primary.default.hex}}")
        let bare = try #require(Template(plain)).fill("{{colors.primary.default.hex}}")
        #expect(worn == EInk.ink("#ff8000") && bare == "#ff8000")
    }
    @Test func aFileThatIsNoPictureGivesNothing() {
        let home = Home("hello")
        #expect(WallpaperColors.palette(of: home.file, .soft) == nil)
    }
}

extension UsingTheHomeFolder {
    @MainActor @Suite(.serialized) struct AppsInKalonsColors {
        private let home = Home("")
        private let template = Template(dark: ["primary": "#ff8000", "surface": "#101010"], light: ["primary": "#0000ff", "surface": "#ffffff"], isDark: true)
        init() { HomeFolder.path = home.folder.path }
        private func finish() { HomeFolder.path = UsingTheHomeFolder.nowhere }

        @Test func templates() throws {
            defer { finish() }
            #expect(try template.fill("a={{colors.primary.default.hex}} b={{ colors.primary.light.hex_stripped }} {{mode}}") == "a=#ff8000 b=0000ff dark")
            #expect(
                try template.fill("{{ colors.primary.dark.rgba | set_alpha: 0.5 }} {{colors.primary.default.rgb_csv}} {{colors.primary.default.hue}}")
                    == "rgba(255, 128, 0, 0.5) 255,128,0 30")
            #expect(try template.fill("{{ colors.primary.dark.hex | darken 10 }}{{ colors.surface.light.hex | lighten 10 }}") == "#cc6600#ffffff")
            #expect(try template.fill("{{colors.primary.dark.floats}}") == "1.000 0.502 0.000")
            #expect(try template.fill("{{{ not one }\n{{\n") == "{{{ not one }\n{{\n")
            for wrong in [
                "{{ colors.nothing.default.hex }}", "{{ colors.primary.default.cmyk }}", "{{ colors.primary.default.hex | explode 3 }}", "<* if x *>",
                "{{ image }}",
            ] { #expect(throws: Template.Problem.self) { try template.fill(wrong) } }
        }
        @Test func everyTemplateFitsEveryPalette() throws {
            defer { finish() }
            let store = Project.folder.appendingPathComponent("store")
            let text = try String(contentsOf: store.appendingPathComponent("themes/apps.toml"), encoding: .utf8)
            let table = try Toml.parse(text)
            let palettes = try FileManager.default.contentsOfDirectory(at: store.appendingPathComponent("palettes"), includingPropertiesForKeys: nil).filter {
                $0.pathExtension == "json"
            }
            #expect(palettes.count == 10)
            var filled = 0
            for (id, value) in table where (value as! Table)["files"] != nil {
                let theme = try #require(AppTheme(id, value as! Table, folder: store.appendingPathComponent("themes")))
                // Cmdr, Theke and eza read one fixed file name.
                let fixed = ["eza", "cmdr", "theke"].contains(theme.id)
                #expect(theme.files.allSatisfy { $0.to.hasPrefix("~/") && ($0.to.lowercased().contains("kalon") || fixed) }, "\(id)")
                for palette in palettes {
                    let sides = try #require(Palette.read(Data(contentsOf: palette)), "\(palette.lastPathComponent)")
                    for file in theme.files where file.md5 == nil {
                        filled += 1
                        #expect(
                            try !Template(dark: sides["dark"] as! [String: String], light: sides["light"] as! [String: String], isDark: false).fill(
                                theme.text(file)
                            ).contains("{{"))
                    }
                }
            }
            #expect(filled > 200)
        }
        private func theme() throws -> AppTheme {
            home.write("bg={{colors.surface.default.hex}}", to: "themes/t")
            home.write("theme = old\nsize = 1\n", to: "app/config")
            home.write("[ui]\ntheme = \"mine\" # note\n", to: "app/more.toml")
            return try #require(
                AppTheme(
                    "x",
                    Toml.parse(
                        "needs = \"~/app\"\nfiles = [{ from = \"t\", to = \"~/app/themes/kalon\" }]\nline = { file = \"~/app/config\", text = \"theme = kalon\", instead = \"theme\" }\nvalues = [{ file = \"~/app/more.toml\", table = \"ui\", key = \"theme\", value = \"kalon\" }]"
                    ), folder: home.folder.appendingPathComponent("themes")))
        }
        @Test func onAndOffGivesBackWhatWasThere() throws {
            defer { finish() }
            let app = try theme()
            let themes = AppThemes(all: [app], template: template)
            #expect(
                themes.apply(["x"]) == [] && home.text("app/themes/kalon") == "bg=#101010" && home.text("app/config") == "theme = kalon\nsize = 1\n"
                    && home.text("app/more.toml")!.contains("theme = \"kalon\""))
            #expect(themes.apply(["x"]) == [] && AppThemes.active == ["x"])  // again changes nothing
            #expect(
                themes.apply([]) == [] && home.text("app/themes/kalon") == nil && home.text("app/config") == "theme = old\nsize = 1\n"
                    && home.text("app/more.toml") == "[ui]\ntheme = \"mine\" # note\n" && AppThemes.active == [])
        }
        @Test func whetherAnAppIsInStep() throws {
            defer { finish() }
            let app = try theme()
            let themes = AppThemes(all: [app], template: template)
            #expect(themes.fit(app) == .older)
            _ = themes.apply(["x"])
            #expect(themes.fit(app) == .good)
            let next = AppThemes(all: [app], template: Template(dark: ["primary": "#ff8000", "surface": "#222222"], light: template.light, isDark: true))
            #expect(next.fit(app) == .older)
            home.write("theme = newer\n", to: "app/config")
            #expect(themes.fit(app) == .elsewhere)
            home.write("theme = kalon\n", to: "app/config")
            home.write("[ui]\ntheme = \"newer\"\n", to: "app/more.toml")
            #expect(themes.fit(app) == .elsewhere)
        }
        @Test func aChoiceMadeSinceThenStays() throws {
            defer { finish() }
            let app = try theme()
            let themes = AppThemes(all: [app], template: template)
            _ = themes.apply(["x"])
            home.write("theme = newer\n", to: "app/config")
            home.write("[ui]\ntheme = \"newer\"\n", to: "app/more.toml")
            #expect(themes.apply([]) == [] && home.text("app/config") == "theme = newer\n" && home.text("app/more.toml") == "[ui]\ntheme = \"newer\"\n")
        }
        @Test func aThemeOfTheSameNameComesBack() throws {
            defer { finish() }
            let app = try theme()
            let themes = AppThemes(all: [app], template: template)
            home.write("my own", to: "app/themes/kalon")
            #expect(
                themes.apply(["x"]) == [] && home.text("app/themes/kalon") == "bg=#101010" && themes.apply([]) == [] && home.text("app/themes/kalon") == "my own")
        }
        /// Many keep such files in a dotfiles folder, with a link to them.
        @Test func aThemeThatIsALinkIsNotWrittenThrough() throws {
            defer { finish() }
            let app = try theme()
            home.write("my own", to: "dotfiles/theme")
            home.write("", to: "app/themes/other")
            let place = home.folder.appendingPathComponent("app/themes/kalon").path
            try FileManager.default.createSymbolicLink(atPath: place, withDestinationPath: "../../dotfiles/theme")
            let themes = AppThemes(all: [app], template: template)
            #expect(themes.apply(["x"]) == [] && home.text("app/themes/kalon") == "bg=#101010" && home.text("dotfiles/theme") == "my own")
            #expect(themes.apply([]) == [] && home.text("app/themes/kalon") == "my own")
            #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: place)) == "../../dotfiles/theme")
        }
        @Test(arguments: ["[ui]\ntheme = { light = \"a\", dark = \"b\" }\n", "[ui.theme]\nlight = \"a\"\n"])
        func aSettingThatIsMoreThanANameIsLeftAlone(_ text: String) throws {
            defer { finish() }
            let app = try theme()
            home.write(text, to: "app/more.toml")
            let themes = AppThemes(all: [app], template: template)
            #expect(themes.apply(["x"]).count == 1 && home.text("app/more.toml") == text && home.text("app/config") == "theme = old\nsize = 1\n")
            #expect(home.text("app/themes/kalon") == nil && AppThemes.active == [])
        }
        @Test func whatFailedOnceIsTriedAgain() throws {
            defer { finish() }
            let app = try theme()
            home.write("my own", to: "app/themes/kalon")
            let themes = AppThemes(all: [app], template: template)
            func lock(_ mode: Int) throws {
                try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: home.folder.appendingPathComponent("app").path)
            }
            try lock(0o500)  // its settings can be read but not changed
            #expect(themes.apply(["x"]).count == 1)
            try lock(0o700)
            #expect(AppThemes.active == [] && home.text("app/themes/kalon") == "my own" && home.text("app/config") == "theme = old\nsize = 1\n")
            #expect(themes.apply(["x"]) == [] && home.text("app/config") == "theme = kalon\nsize = 1\n")
            #expect(themes.apply([]) == [] && home.text("app/themes/kalon") == "my own")
        }
        /// A program beside the format does what a signal cannot. It is told which side is in use.
        @Test func aProgramBesideTheFormat() throws {
            defer { finish() }
            home.write("echo $KALON_MODE $(basename \"$PWD\") > said\n", to: "themes/x/apply.sh")
            AppThemes.start("/bin/sh", ["-c", "sh apply.sh"], in: home.folder.appendingPathComponent("themes/x"), isDark: false)
            #expect(home.text("themes/x/said") == "light x\n")
        }
        @Test func aBrokenTemplateLeavesTheAppAlone() throws {
            defer { finish() }
            let app = try theme()
            home.write("{{ oh no }}", to: "themes/t")
            #expect(
                AppThemes(all: [app], template: template).apply(["x"]).count == 1 && home.text("app/config") == "theme = old\nsize = 1\n"
                    && home.text("app/themes/kalon") == nil)
        }
        @Test func aWordThatOnlyBeginsTheSameIsNotReplaced() {
            defer { finish() }
            let line = AppTheme.Line(file: "", text: "theme = kalon", instead: "theme")
            #expect(
                AppThemes.add(line, to: "themes-dir = x") == "themes-dir = x\ntheme = kalon\n"
                    && AppThemes.remove(line, from: "a\ntheme = kalon\n", before: nil) == "a\n")
        }
        /// matugen's own list, and the one that leaves the text colour out.
        @Test func otherWaysToWriteAPalette() {
            defer { finish() }
            let data = Data(
                ##"{"colors":{"surface":{"dark":{"color":"#101010"},"light":{"color":"#ffffff"}},"on_surface":{"dark":"#eeeeee","light":"#111111"},"primary":{"dark":"#aa0000","light":"#bb0000"}}}"##
                    .utf8)
            #expect((Palette.read(data)?["light"] as? [String: String])?["primary"] == "#bb0000")
        }
    }
}
