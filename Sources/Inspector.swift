import SwiftUI

private func connectionError(_ raw: String) -> String {
    switch raw {
    case "Destination outside registered loopback services.": return "目标地址不在已登记的本机服务中。"
    case "TLS handshake failed": return "TLS 握手失败。"
    default: return "连接失败。原始错误：" + raw
    }
}

struct MonoText: View {
    let text: String
    var body: some View {
        ScrollView([.horizontal,.vertical]) {
            Text(text).font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                .frame(maxWidth:.infinity,alignment:.leading).padding(10)
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}

struct HeaderGrid: View {
    let rows: [Object]
    var body: some View {
        ScrollView {
            Grid(alignment:.leading,horizontalSpacing:16,verticalSpacing:9) {
                GridRow { Text("键"); Text("值").frame(maxWidth:.infinity,alignment:.leading) }.foregroundStyle(.secondary)
                Divider()
                ForEach(Array(rows.enumerated()),id:\.offset) { _,item in
                    GridRow(alignment:.top) {
                        Text(item["name"] as? String ?? "").fontWeight(.medium)
                        Text(item["value"] as? String ?? "").textSelection(.enabled)
                    }
                }
            }.font(.system(size:11,design:.monospaced)).padding(10)
        }
    }
}

struct BodyPreview: View {
    let payload: Object
    var text: String { payload["text"] as? String ?? "" }
    var mime: String { payload["mimeType"] as? String ?? "" }
    var data: Data? {
        if payload["encoding"] as? String == "base64" { return Data(base64Encoded:text) }
        return text.data(using:.utf8)
    }
    var body: some View {
        if mime.hasPrefix("image/"), let data, let image = NSImage(data:data) {
            Image(nsImage:image).resizable().interpolation(.none).scaledToFit().frame(maxWidth:260,maxHeight:220).padding()
        } else if mime.contains("json"), let data, let object = try? JSONSerialization.jsonObject(with:data, options:.fragmentsAllowed),
                  let pretty = try? JSONSerialization.data(withJSONObject:object,options:[.prettyPrinted,.sortedKeys,.fragmentsAllowed]) {
            MonoText(text:String(decoding:pretty,as:UTF8.self))
        } else if mime.contains("x-www-form-urlencoded") {
            let params = payload["params"] as? [Object] ?? []
            if !params.isEmpty { HeaderGrid(rows:params) } else { MonoText(text:text) }
        } else { MonoText(text:text.isEmpty ? "无正文" : text) }
    }
}

struct TimingView: View {
    let flow: Flow
    let stages = [("dns","DNS 查询"),("connect","建立连接"),("ssl","TLS 握手"),("send","发送请求"),("wait","等待响应"),("receive","接收正文")]
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                Text(flow.stamp).font(.caption.monospaced()).foregroundStyle(.secondary)
                if let error = flow.res["_error"] as? String { Label(connectionError(error),systemImage:"exclamationmark.triangle").foregroundStyle(.red).textSelection(.enabled) }
                ForEach(stages,id:\.0) { k,name in
                    let ms = flow.timings[k] ?? -1
                    HStack {
                        Text(name).frame(width:66,alignment:.leading)
                        GeometryReader { box in
                            if ms >= 0 {
                                Capsule().fill(k == "wait" ? Color.orange : .accentColor)
                                    .frame(width:max(2,box.size.width*min(1,ms/max(1,flow.duration))),height:5)
                                    .frame(maxHeight:.infinity,alignment:.center)
                            }
                        }.frame(height:16)
                        Text(ms < 0 ? "—" : String(format:"%.1f ms",ms)).monospacedDigit().frame(width:76,alignment:.trailing)
                    }
                }
                Divider()
                Text(String(format:"总耗时  %.1f ms",flow.duration)).fontWeight(.semibold)
            }.font(.system(size:12)).padding()
        }
    }
}

struct DetailsPane: View {
    let flow: Flow
    let request: Bool
    @State private var tab = "头部"
    var side: Object { request ? flow.req : flow.res }
    var tabs: [String] { request ? ["头部","查询","正文","时间线"] : ["头部","正文","时间线"] + (flow.isWS ? ["消息"] : []) }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:7) {
                Text(request ? "请求" : "响应").fontWeight(.bold)
                ForEach(tabs,id:\.self) { label in
                    Button(label) { tab = label }.buttonStyle(.plain).foregroundStyle(tab == label ? Color.accentColor : .secondary)
                        .accessibilityLabel((request ? "请求" : "响应")+label)
                }
            }.font(.system(size:12)).padding(.horizontal,10).frame(height:32)
            Divider()
            switch tab {
            case "时间线": TimingView(flow:flow)
            case "查询": HeaderGrid(rows:flow.req["queryString"] as? [Object] ?? [])
            case "正文": BodyPreview(payload:request ? flow.post : flow.content)
            case "消息" where flow.isWS:
                MonoText(text:flow.frames.map { row in
                    let date = Date(timeIntervalSince1970:row["time"] as? Double ?? 0)
                    return "\(date.formatted(date:.omitted,time:.standard))  \(row["type"] as? String == "send" ? "发送 →" : "接收 ←")  \(row["data"] as? String ?? "")"
                }.joined(separator:"\n\n"))
            default: HeaderGrid(rows:side["headers"] as? [Object] ?? [])
            }
            Spacer(minLength:0)
        }.frame(minWidth:200,maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
         .onChange(of:flow.id) { if !tabs.contains(tab) { tab = "头部" } }
    }
}

struct StatusTag: View {
    let flow: Flow
    var body: some View {
        Text(flow.status == 0 ? "连接失败" : String(flow.status))
            .font(.system(size:11,weight:.semibold,design:.monospaced))
            .foregroundStyle(flow.failed ? Color.red : Color.green)
            .padding(.horizontal,6).padding(.vertical,2)
            .background((flow.failed ? Color.red : Color.green).opacity(0.12),in:RoundedRectangle(cornerRadius:4))
    }
}

struct Compare: View {
    let pair: [Flow]
    @State private var mode = "响应正文"
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Text("比较两条请求").font(.headline)
                Spacer()
                Picker("",selection:$mode) { ForEach(["请求头","请求正文","响应头","响应正文","时间线"],id:\.self) { Text($0) } }.labelsHidden().pickerStyle(.segmented).fixedSize()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }.padding()
            Divider()
            HStack(spacing:0) {
                ForEach(pair) { f in
                    VStack(alignment:.leading,spacing:0) {
                        HStack { StatusTag(flow:f); Text(f.method); Text(String(format:"%.1f ms",f.duration)) }.font(.caption.monospaced()).padding([.top,.horizontal])
                        Text(f.url).font(.system(size:12,design:.monospaced)).textSelection(.enabled).padding(10)
                        Divider()
                        switch mode {
                        case "请求头","响应头": HeaderGrid(rows:(mode == "请求头" ? f.req : f.res)["headers"] as? [Object] ?? [])
                        case "时间线": TimingView(flow:f)
                        default: BodyPreview(payload:mode == "请求正文" ? f.post : f.content)
                        }
                        Spacer(minLength:0)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                    if f.id == pair.first?.id { Divider() }
                }
            }
        }.frame(minWidth:760,minHeight:410)
    }
}
