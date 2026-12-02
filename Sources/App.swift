import SwiftUI

final class Delegate: NSObject, NSApplicationDelegate {
    static let session = Session()
    func application(_ application:NSApplication,open urls:[URL]) { if let url = urls.first { Self.session.load(url) } }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) {
        if let p = Self.session.proc, p.isRunning { p.terminate() }
    }
}

@main struct TraceApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @ObservedObject var s = Delegate.session
    @AppStorage("appearanceMode") var appearance = "原版深色"
    private func applyAppearance() {
        switch appearance {
        case "原版深色": NSApp.appearance = NSAppearance(named:.darkAqua)
        case "浅色": NSApp.appearance = NSAppearance(named:.aqua)
        default: NSApp.appearance = nil
        }
    }
    var body: some Scene {
        Window("本机请求台",id:"trace") { TraceWindow(s:s).onAppear { applyAppearance() }.onChange(of:appearance) { applyAppearance() } }
            .defaultSize(width:1059,height:826)
            .commands {
                CommandGroup(replacing:.newItem) {
                    Button("打开 HAR…") { s.openPanel() }.keyboardShortcut("o")
                    Button("保存本地会话…") { s.save(share:false) }.keyboardShortcut("s").disabled(s.flows.isEmpty)
                    Button("导出脱敏 HAR…") { s.save(share:true) }.keyboardShortcut("e",modifiers:[.command,.shift]).disabled(s.flows.isEmpty)
                }
                CommandGroup(after:.toolbar) {
                    Picker("外观",selection:$appearance) {
                        ForEach(["原版深色","跟随系统","浅色"], id:\.self) { Text($0) }
                    }
                }
                CommandGroup(after:.textEditing) {
                    Button("筛选请求") { NotificationCenter.default.post(name:.init("trace.find"),object:nil) }.keyboardShortcut("f")
                }
            }
    }
}
