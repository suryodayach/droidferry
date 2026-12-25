import AppKit
import FerryCore
import SwiftUI

struct Sidebar: View {
    let model: AppModel

    var body: some View {
        List(selection: Binding(get: { model.browser.path }, set: { if let p = $0 { model.browser.go(p) } })) {
            if model.devices.all.count > 1 {
                Picker("Phone", selection: Binding(get: { model.devices.selected ?? "" }, set: { model.devices.select($0) })) {
                    ForEach(model.devices.all) { Text("\($0.name) (\($0.serial.suffix(4)))").tag($0.serial) }
                }.labelsHidden()
            }
            if model.devices.connection != nil {
                Section("Phone") {
                    row("Internal Storage", "internaldrive", "/sdcard")
                    ForEach(model.shortcuts, id: \.self) { p in row((p as NSString).lastPathComponent, icon(p), p) }
                    ForEach(model.volumes, id: \.self) { row("SD Card", "sdcard", $0) }
                }
            }
        }
    }

    private func row(_ title: String, _ icon: String, _ path: String) -> some View {
        Label(title, systemImage: icon).tag(path)
    }

    private func icon(_ p: String) -> String {
        switch (p as NSString).lastPathComponent {
        case "Download": "arrow.down.circle"
        case "Camera": "camera"
        case "Screenshots": "camera.viewfinder"
        case "Pictures": "photo"
        case "Movies": "film"
        case "Music": "music.note"
        default: "doc"
        }
    }
}
