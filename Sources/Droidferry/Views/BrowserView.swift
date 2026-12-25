import FerryCore
import SwiftUI

struct BrowserView: View {
    @Bindable var model: AppModel

    var body: some View {
        @Bindable var browser = model.browser
        NavigationSplitView {
            Sidebar(model: model).navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            VStack(spacing: 0) {
                if model.devices.connection == nil {
                    SetupGuide(model: model)
                } else {
                    if let notice = model.devices.notice, notice != model.devices.hiddenNotice { banner(notice) }
                    PathBar(browser: browser)
                    Divider()
                    ZStack { files; overlay.allowsHitTesting(false) }
                    Divider()
                    StatusBar(browser: browser)
                }
                if !model.transfers.all.isEmpty {
                    Divider()
                    TransferList(model: model).frame(maxHeight: 170)
                }
            }
        }
        .navigationTitle(model.devices.current?.name ?? "Droidferry")
        .toolbar { toolbar(browser) }
        .searchable(text: $browser.filter, prompt: "Filter this folder")
        .sheet(isPresented: $model.showGuide) {
            VStack(spacing: 0) {
                FinishGuide()
                Button("Done") { model.showGuide = false }.keyboardShortcut(.defaultAction).padding()
            }.frame(width: 440)
        }
        .sheet(isPresented: Binding(get: { model.devices.isSettingUp }, set: { model.devices.isSettingUp = $0 })) {
            VStack(spacing: 0) {
                SetupGuide(model: model)
                Button("Close") { model.devices.isSettingUp = false }.keyboardShortcut(.cancelAction).padding()
            }.frame(width: 640, height: 600)
        }
        .alert("Something went wrong", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        } message: { Text(model.message ?? "") }
        .frame(minWidth: 820, minHeight: 480)
    }

    private func banner(_ notice: String) -> some View {
        HStack {
            Label(notice, systemImage: "cable.connector").font(.callout.weight(.medium))
            Spacer()
            Button("Set Up Phone…") { model.devices.isSettingUp = true }
            Button { model.devices.hiddenNotice = notice } label: { Image(systemName: "xmark") }
                .buttonStyle(.plain).accessibilityLabel("Hide this message")
        }
        .padding(.horizontal, 14).padding(.vertical, 8).background(.orange.opacity(0.18))
    }

    @ViewBuilder var files: some View {
        let b = model.browser
        switch b.viewMode {
        case .list: FileListView(model: model, sections: b.sections, selection: b.selection, arrangement: b.arrangement)
        case .grid: FileGridView(model: model, sections: b.sections, selection: b.selection, iconSize: b.iconSize, refreshCount: b.refreshCount)
        }
    }

    @ToolbarContentBuilder private func toolbar(_ b: BrowserModel) -> some ToolbarContent {
        @Bindable var b = b
        ToolbarItemGroup(placement: .navigation) {
            Button("Back", systemImage: "chevron.left") { b.back() }.disabled(b.history.isEmpty)
            Button("Enclosing Folder", systemImage: "chevron.up") { b.up() }.disabled(b.parent == nil)
        }
        ToolbarItemGroup {
            Picker("View", selection: $b.viewMode) {
                Label("List", systemImage: "list.bullet").tag(BrowserModel.ViewMode.list)
                Label("Grid", systemImage: "square.grid.2x2").tag(BrowserModel.ViewMode.grid)
            }.pickerStyle(.segmented)
            Menu("Sort and Group", systemImage: "arrow.up.arrow.down") {
                Picker("Sort By", selection: $b.arrangement.sort) { ForEach(Arrangement.Sort.allCases, id: \.self) { Text($0.title) } }.pickerStyle(.inline)
                Picker("Order", selection: $b.arrangement.ascending) { Text("Ascending").tag(true); Text("Descending").tag(false) }.pickerStyle(.inline)
                Picker("Group By", selection: $b.arrangement.group) { ForEach(Arrangement.Group.allCases, id: \.self) { Text($0.title) } }.pickerStyle(.inline)
            }
            Button("Send Files to Phone", systemImage: "square.and.arrow.up") { model.pickAndUpload() }.disabled(model.devices.connection == nil)
            Button("Save to Mac", systemImage: "square.and.arrow.down") { model.chooseAndSave(b.selected) }.disabled(b.selection.isEmpty)
            Button("New Folder", systemImage: "folder.badge.plus") { model.newFolder() }.disabled(model.devices.connection == nil)
        }
    }

    @ViewBuilder private var overlay: some View {
        let b = model.browser
        if let e = b.loadError {
            ContentUnavailableView("Can’t open this folder", systemImage: "lock", description: Text(e))
        } else if b.isLoading && b.sections.isEmpty {
            ProgressView()
        } else if b.sections.isEmpty {
            if !b.filter.isEmpty { ContentUnavailableView.search(text: b.filter) }
            else { ContentUnavailableView("This folder is empty", systemImage: "folder", description: Text("Drop files here to send them to the phone.")) }
        }
    }
}
