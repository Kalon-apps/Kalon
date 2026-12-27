import SwiftUI

struct WifiPage: View {
    @ObservedObject var source: WifiSource
    /// The network whose password is asked, and which row it is.
    @State private var asking: (network: WifiNetwork, row: Int)?
    @State private var password = ""
    @FocusState private var typing: Bool
    init(_ source: WifiSource = .shared) { self.source = source }
    /// While a password is typed its network stays where it is, also when it is no longer heard.
    private var rows: [WifiNetwork] {
        guard let asking else { return source.around }
        var rows = source.around.filter { $0.id != asking.network.id }
        rows.insert(asking.network, at: min(asking.row, rows.count))
        return Array(rows.prefix(8))
    }
    var body: some View {
        PanelCard { WifiPanel.Details(link: false, source: source) }
        if source.wifi.on {
            HStack {
                Caption("Networks")
                Spacer()
                if source.looking { ProgressView().controlSize(.small) } else { IconButton("arrow.clockwise", "Look again", size: 11) { source.look() } }
            }.frame(height: 32).onAppear { source.look() }
            PanelCard {
                VStack(alignment: .leading, spacing: 2) {
                    if let trouble = source.trouble { Text(trouble).foregroundStyle(ink("error")).padding(.bottom, 4) }
                    ForEach(rows) { network in
                        row(network)
                        if asking?.network.id == network.id { field(network) }
                    }
                    if rows.isEmpty { nothing }
                }
            }
        }
    }
    @ViewBuilder private var nothing: some View {
        if source.looking {
            Text("Looking for networks…").foregroundStyle(ink("on_surface_variant"))
        } else if source.mayKnowNames {
            Text("No network within reach").foregroundStyle(ink("on_surface_variant"))
        } else {
            Text("macOS shows the names of networks only to apps that may know where you are.").font(face(11)).foregroundStyle(ink("on_surface_variant"))
                .fixedSize(horizontal: false, vertical: true)
            LinkRow("Allow…", icon: "location.fill") { source.askForName() }
        }
    }
    private func row(_ network: WifiNetwork) -> some View {
        let used = network.name == source.wifi.name
        return Row {
            if used { return }
            if network.locked, !network.known {
                asking = asking?.network.id == network.id ? nil : rows.firstIndex { $0.id == network.id }.map { (network, $0) }
                password = ""
                typing = true
            } else {
                source.join(network.name, password: network.known ? nil : "")
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "wifi", variableValue: min(1, max(0, Double(network.signal + 90) / 45))).frame(width: 20)
                Text(network.name).lineLimit(1)
                Spacer()
                if used {
                    Symbol(name: "checkmark", size: 11)
                } else if network.known {
                    Text("Known").font(face(11)).foregroundStyle(ink("on_surface_variant"))
                } else if network.locked {
                    Symbol(name: "lock.fill", size: 10).foregroundStyle(ink("on_surface_variant"))
                }
            }
        }
    }
    private func field(_ network: WifiNetwork) -> some View {
        HStack(spacing: 8) {
            SecureField("Password", text: $password).textFieldStyle(.plain).focused($typing).padding(.horizontal, 10).frame(height: 30).background(
                ink("on_surface/0.08"), in: RoundedRectangle(cornerRadius: 8)
            ).onSubmit { join(network) }
            IconButton("arrow.right", "Join", size: 12, on: true) { join(network) }
        }.padding(.vertical, 4)
    }
    private func join(_ network: WifiNetwork) {
        source.join(network.name, password: password)
        asking = nil
        password = ""
    }
}
