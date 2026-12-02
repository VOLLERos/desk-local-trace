import SwiftUI

struct SettingsPanel: View {
    @ObservedObject var s: Session
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("接入自己的测试服务").font(.title3.bold())
            Text("服务地址限于 localhost、127.0.0.1 和 ::1。填写服务本身使用的端口，然后开始记录。").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            TextField("服务端口",text:$s.targets).disabled(s.running)
            Toggle("允许本轮 HTTPS 测试",isOn:$s.tls).disabled(s.running)
            if s.tls {
                HStack {
                    Button("选择服务端测试 CA…") {
                        let p = NSOpenPanel()
                        if p.runModal() == .OK { s.upstreamCA = p.url }
                    }.disabled(s.running)
                    Text(s.upstreamCA?.lastPathComponent ?? "使用标准根证书").font(.caption)
                    if s.upstreamCA != nil { Button("重置") { s.upstreamCA = nil }.disabled(s.running) }
                }
            }
            if !s.endpoint.isEmpty {
                Divider()
                Text("只在被测客户端的终端设置环境变量").font(.headline)
                Text("export http_proxy=http://\(s.endpoint)\nexport https_proxy=$http_proxy\nexport HTTP_PROXY=$http_proxy HTTPS_PROXY=$https_proxy\nexport no_proxy='' NO_PROXY=''").font(.system(size:11,design:.monospaced)).textSelection(.enabled)
                if !s.caPath.isEmpty {
                    Text("仅此客户端使用的临时公开 CA").font(.caption)
                    Text(s.caPath).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
            HStack {
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
                if !s.running { Button("开始记录") { dismiss(); s.toggle() }.keyboardShortcut(.defaultAction) }
            }
        }.padding(22).frame(width:460)
    }
}

struct TraceWindow: View {
    @ObservedObject var s: Session
    @AppStorage("tableRatio") private var tableRatio = 0.31
    @State private var startRatio: Double?
    @State private var config = false
    @State private var compare = false
    @State private var noteID: UUID?
    @State private var noteText = ""
    @State private var expandApps = true
    @State private var expandDomains = true
    @FocusState private var findFocus: Bool
    private func sideButton(_ label:String, _ icon:String, _ selected:Bool, action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Label(label,systemImage:icon).lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,8).frame(height:27)
                .background(selected ? Color.accentColor.opacity(0.16) : .clear,in:RoundedRectangle(cornerRadius:6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    var sidebar: some View {
        VStack(alignment:.leading,spacing:8) {
            ScrollView {
                VStack(alignment:.leading,spacing:3) {
                    Text("捕获").font(.caption.bold()).foregroundStyle(.secondary)
                    sideButton("全部请求","chart.bar.xaxis",!s.viewingFile && s.group == "全部") { s.changeScope(file:false) }
                    if let file = s.fileName {
                        sideButton(file,"doc.text",s.viewingFile && s.group == "全部") { s.changeScope(file:true) }
                    }
                    sideButton("已标注","bookmark",s.group == "已标注") { s.group = "已标注" }
                    Text("所有").font(.caption.bold()).foregroundStyle(.secondary).padding(.top,15)
                    DisclosureGroup(isExpanded:$expandApps) {
                        ForEach(Set(s.flows.map(\.app)).sorted(),id:\.self) { a in
                            sideButton(a,"app",s.group == "app/"+a) { s.group = "app/"+a }
                        }
                    } label:{ Label("应用程序",systemImage:"macwindow") }
                    DisclosureGroup(isExpanded:$expandDomains) {
                        ForEach(Set(s.flows.map(\.host)).sorted(),id:\.self) { h in
                            sideButton(h,"globe",s.group == "domain/"+h) { s.group = "domain/"+h }
                        }
                    } label:{ Label("域名",systemImage:"network") }
                }.padding(12)
            }
            Divider()
            HStack(spacing:5) { Image(systemName:"magnifyingglass"); TextField("筛选请求  ⌘F",text:$s.search).textFieldStyle(.plain).focused($findFocus) }
                .padding(8).background(.quaternary,in:RoundedRectangle(cornerRadius:8)).padding([.horizontal,.bottom],8)
        }.frame(minWidth:155,idealWidth:215,maxWidth:225).background(.bar)
    }
    var filterBar: some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:3) {
                ForEach(["全部","HTTP","HTTPS","WebSocket","JSON","表单","媒体","失败","慢请求"],id:\.self) { name in
                    Button(name) { s.filter = name }.buttonStyle(.plain).font(.system(size:12,weight:s.filter == name ? .semibold : .regular))
                        .padding(.vertical,4).padding(.horizontal,7)
                        .background(s.filter == name ? Color.secondary.opacity(0.19) : .clear,in:RoundedRectangle(cornerRadius:5))
                }
            }.padding(.horizontal,8)
        }.frame(height:36)
    }
    var requests: some View {
        Table(s.shown,selection:$s.selection) {
            TableColumn("网址") { (f:Flow) in
                HStack(spacing:6) {
                    Circle().fill(f.failed ? Color.red : .green).frame(width:7,height:7)
                    if !f.note.isEmpty { Image(systemName:"bookmark.fill").foregroundStyle(.orange) }
                    Text(f.url).lineLimit(1).truncationMode(.middle)
                }.help(f.url)
            }.width(min:120,ideal:320)
            TableColumn("客户端") { Text($0.app).lineLimit(1) }.width(min:45,ideal:90,max:135)
            TableColumn("方法") { Text($0.method) }.width(min:45,ideal:54,max:70)
            TableColumn("状态") { StatusTag(flow:$0) }.width(min:50,ideal:62,max:82)
            TableColumn("耗时") { Text(String(format:"%.1f ms",$0.duration)) }.width(min:64,ideal:78,max:95)
            TableColumn("大小") { Text(Flow.byteString($0.size)) }.width(min:45,ideal:60,max:85)
        }.tableStyle(.bordered).font(.system(size:11,design:.monospaced)).alternatingRowBackgrounds(.enabled)
    }
    var detail: some View {
        VStack(spacing:0) {
            if let f = s.selected.first {
                HStack(spacing:8) {
                    Text(f.method).font(.caption.monospaced().bold())
                    StatusTag(flow:f)
                    Text(f.url).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    Spacer()
                    if f.entry["_truncated"] as? Bool == true { Text("预览已截断").font(.caption).foregroundStyle(.orange) }
                    Button { noteText = f.note; noteID = f.id } label:{ Image(systemName:f.note.isEmpty ? "bookmark" : "bookmark.fill") }.buttonStyle(.plain).help("标注请求")
                }.padding(.horizontal,10).frame(height:34)
                if let detail = f.res["_error"] as? String {
                    Text((f.entry["_failureStage"] as? String ?? "连接错误") + " · " + detail)
                        .font(.caption).foregroundStyle(.red).textSelection(.enabled)
                        .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,10).padding(.bottom,5)
                }
                if !f.note.isEmpty { Text(f.note).font(.caption).frame(maxWidth:.infinity,alignment:.leading).padding(6).background(.yellow.opacity(0.15)) }
                Divider()
                HSplitView { DetailsPane(flow:f,request:true); DetailsPane(flow:f,request:false) }
            } else {
                Spacer()
                Image(systemName:"text.magnifyingglass").font(.system(size:37,weight:.light)).foregroundStyle(.tertiary)
                Text("无选择").font(.headline).foregroundStyle(.secondary).padding(.top,8)
                Spacer()
            }
        }.frame(maxWidth:.infinity,minHeight:160,maxHeight:.infinity)
    }
    var body: some View {
        HSplitView {
            sidebar
            VStack(spacing:0) {
                filterBar
                Divider()
                GeometryReader { pane in
                    VStack(spacing:0) {
                        requests.frame(height:max(110,min(pane.size.height-170,pane.size.height*tableRatio)))
                        Rectangle().fill(.quaternary).frame(height:6)
                            .contentShape(Rectangle())
                            .onHover { inside in if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() } }
                            .gesture(DragGesture(minimumDistance:0,coordinateSpace:.global)
                                .onChanged { drag in
                                    if startRatio == nil { startRatio = tableRatio }
                                    tableRatio = min(0.78,max(0.20,(startRatio ?? tableRatio) + drag.translation.height/max(1,pane.size.height)))
                                }.onEnded { _ in startRatio = nil })
                            .accessibilityLabel("调整请求列表高度")
                        detail
                    }
                }
                Divider()
                HStack {
                    Button("比较") { compare = true }.disabled(s.selected.count != 2).help("按住 ⌘ 选中两条请求")
                    if s.eviction && !s.viewingFile { Text("保留最近 500 条").foregroundStyle(.secondary) }
                    Spacer()
                    Text("选中 \(s.selected.count) / \(s.shown.count) 行").foregroundStyle(.secondary)
                    Divider().frame(height:11)
                    Button(s.endpoint.isEmpty ? (s.running ? "正在启动…" : "代理已停止") : s.endpoint) { config = true }.buttonStyle(.plain)
                }.font(.caption).padding(.horizontal,10).frame(height:31)
            }
        }.frame(minWidth:830,minHeight:480)
        .toolbar {
            ToolbarItemGroup(placement:.navigation) {
                Button { if s.running { s.toggle() } else { config = true } } label:{ Label(s.running ? "停止记录" : "开始记录",systemImage:s.running ? "pause.fill" : "record.circle") }
                Button { config = true } label:{ Label("接入设置",systemImage:"slider.horizontal.3") }
            }
            ToolbarItemGroup(placement:.primaryAction) {
                Button { s.openPanel() } label:{ Label("打开 HAR",systemImage:"folder") }
                Button { s.save(share:true) } label:{ Label("导出脱敏 HAR",systemImage:"square.and.arrow.up") }.disabled(s.flows.isEmpty)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:.init("trace.find"))) { _ in findFocus = true }
        .sheet(isPresented:$config) { SettingsPanel(s:s) }
        .sheet(isPresented:$compare) { Compare(pair:s.selected) }
        .sheet(isPresented:Binding(get:{noteID != nil},set:{if !$0 { noteID = nil }})) {
            VStack(alignment:.leading,spacing:12) {
                Text("标注请求").font(.headline)
                TextField("记录异常或复查原因",text:$noteText).frame(width:340)
                HStack { Spacer(); Button("取消") { noteID = nil }.keyboardShortcut(.cancelAction)
                    Button("保存") { if let id = noteID { s.annotate(noteText,id:id) }; noteID = nil }.keyboardShortcut(.defaultAction) }
            }.padding(20)
        }
        .alert("请求台",isPresented:Binding(get:{s.errorMessage != nil},set:{if !$0 { s.errorMessage = nil }})) { Button("好") { s.errorMessage = nil } } message:{ Text(s.errorMessage ?? "") }
    }
}
