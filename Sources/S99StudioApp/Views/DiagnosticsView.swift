import SwiftUI
import S99Core

struct DiagnosticsView: View {
    @ObservedObject var vm: AppViewModel
    @State private var request = Preset.battery.bytes
    @State private var response = ""

    private struct Preset {
        let title: String
        let bytes: String
        static let battery = Preset(title: "电量", bytes: "00 00 1A 06 00 00 00")
        static let all = [
            battery,
            Preset(title: "固件版本", bytes: "00 00 03 18 18 00 00"),
            Preset(title: "设置前半", bytes: "00 00 05 18 00 00 00"),
            Preset(title: "设置后半", bytes: "00 00 05 18 18 00 00")
        ]
    }

    var body: some View {
        VStack(spacing: 16) {
            devices
            console
            log
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .frame(maxWidth: 940)
        .frame(maxWidth: .infinity)
    }

    private var devices: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("接口").font(.headline)
            if vm.detectedDevices.isEmpty {
                Text("没有找到 VGN 设备").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(vm.detectedDevices) { device in
                HStack(spacing: 10) {
                    Circle().fill(device.isControl ? Color.green : Color.secondary.opacity(0.5)).frame(width: 7, height: 7)
                    Text(device.productName)
                    Text(!device.isS99 ? "不是 S99，不读写" : device.isControl ? "设置通道" : "按键通道").foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%@  %04X:%04X  %d/%d", device.transport, device.vendorID, device.productID, device.maxInputReportSize, device.maxOutputReportSize))
                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                .font(.callout)
            }
            let raw = vm.deviceState.rawFunctionBuffer
            if vm.deviceState.loaded.contains(.functionInfo), raw.count > 32 {
                Text("灯条原始值：模式 \(raw[26]) · 亮度 \(raw[29]) · 速度 \(raw[30]) · 炫彩 \(raw[31]) · 颜色 \(raw[32])")
                    .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private var console: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("读取报文").font(.headline)
                Text("只能发送读取命令，不会改动键盘").font(.callout).foregroundStyle(.secondary)
                Spacer()
                ForEach(Preset.all, id: \.title) { preset in Button(preset.title) { request = preset.bytes }.glassButton().controlSize(.small) }
            }
            HStack(spacing: 10) {
                TextField("十六进制", text: $request)
                    .textFieldStyle(.plain)
                    .font(.callout.monospaced())
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                Button("发送") {
                    Task { response = await vm.diagnosticRead(request) }
                }
                .glassButton(prominent: true)
                .disabled(!vm.isReachable || vm.isDemo || vm.isBusy)
            }
            if !response.isEmpty { Text(response).font(.caption.monospaced()).textSelection(.enabled) }
        }
        .padding(18)
        .glassPanel()
    }

    private var log: some View { TrafficView(traffic: vm.traffic) }
}

private struct TrafficView: View {
    @ObservedObject var traffic: TrafficLog
    @State private var follows = true

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("通信日志").font(.headline)
                Spacer()
                Toggle("跟随最新", isOn: $follows).toggleStyle(.switch).controlSize(.mini).font(.callout)
                Button("清空") { traffic.entries.removeAll() }.glassButton().controlSize(.small).disabled(traffic.entries.isEmpty)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(traffic.entries) { entry in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(entry.timestamp.formatted(.dateTime.hour().minute().second())).foregroundStyle(.tertiary)
                                Text(entry.direction.rawValue).fontWeight(.bold).foregroundStyle(tint(entry.direction)).frame(width: 36, alignment: .leading)
                                Text(entry.summary)
                                Text(entry.hexPayload).foregroundStyle(.secondary)
                            }
                            .id(entry.id)
                        }
                    }
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // By the last entry rather than their number, which stays the same once the oldest are dropped.
                .onChange(of: traffic.entries.last?.id) { _, last in if follows, let last { proxy.scrollTo(last, anchor: .bottom) } }
                .onChange(of: follows) { _, follows in if follows, let last = traffic.entries.last { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
            .overlay { if traffic.entries.isEmpty { Text("还没有通信").font(.callout).foregroundStyle(.secondary) } }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassPanel()
    }

    private func tint(_ direction: HIDLogEntry.Direction) -> Color {
        switch direction {
        case .tx: return Theme.accent
        case .rx: return .green
        case .info: return .secondary
        case .error: return Theme.pending
        }
    }
}
