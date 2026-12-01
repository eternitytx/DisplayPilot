import AppKit
import SwiftUI

@main enum PilotApp {
  static func main() {
    let app = NSApplication.shared
    let menu = GlassMenu()
    app.setActivationPolicy(.accessory)
    app.delegate = menu
    withExtendedLifetime(menu) { app.run() }
  }
}

struct Panel: View {
  @ObservedObject var model: PanelModel
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Label(
          model.settings ? "设置" : "外接显示器",
          systemImage: model.settings ? "slider.horizontal.3" : "display.2"
        )
        .font(.system(size: 15, weight: .semibold))
        Spacer()
        Button {
          model.settings.toggle()
        } label: {
          Image(systemName: model.settings ? "checkmark" : "gearshape").frame(width: 20, height: 20)
        }.pilotButton()
          .accessibilityLabel(model.settings ? "完成设置" : "设置")
      }
      .padding(.bottom, 14)
      Divider()
      if model.settings {
        preferences.padding(.top, 14)
      } else {
        if model.rows.isEmpty {
          Text(model.loaded ? "未连接外接显示器" : "正在读取显示器…").foregroundStyle(.secondary).padding(.top, 18)
        }
        ForEach(model.rows) { row in
          device(row).padding(.top, 16)
          if row.id != model.rows.last?.id { Divider().padding(.top, 15) }
        }
        if model.canRepair {
          Button("恢复 KTC 扩展显示") { model.fix() }.pilotButton().disabled(model.busy).padding(
            .top, 10)
        }
      }
      if !model.notice.isEmpty {
        HStack(alignment: .top) {
          if model.busy { ProgressView().controlSize(.small) }
          Text(model.notice).font(.callout).fixedSize(horizontal: false, vertical: true)
          Spacer()
          if !model.busy {
            Button {
              model.notice = ""
            } label: {
              Image(systemName: "xmark.circle")
            }.buttonStyle(.plain).accessibilityLabel("收起提示")
          }
        }.padding(.top, 10)
      }
    }
    .padding(20).frame(width: 356)
    .onAppear { model.refresh() }
  }

  private func device(_ row: DisplayRow) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 6) {
            Text(row.name).font(.system(size: 18, weight: .semibold))
            if row.hdr == false, let level = model.levels[row.id], let u = model.undo[row.id],
              u.value != level
            {
              Button {
                model.reverse(row)
              } label: {
                Image(systemName: "arrow.uturn.backward").frame(width: 20, height: 18)
              }
              .buttonStyle(.borderless).disabled(model.busy)
              .accessibilityLabel("恢复 \(row.name) 亮度 \(u.value)%").help("恢复到 \(u.value)%")
            }
          }
          Text(row.mode + (row.hdr.map { $0 ? " · HDR" : " · SDR" } ?? ""))
            .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        Spacer(minLength: 2)
        if row.rate.hasSuffix(" Hz") {
          (Text(String(row.rate.dropLast(3))).font(
            .system(size: 23, weight: .medium, design: .rounded))
            + Text(" Hz").font(.system(size: 11, weight: .medium))).monospacedDigit()
        } else {
          Text(row.rate).font(.callout)
        }
      }
      if row.hdr == false, let v = model.levels[row.id] {
        LightControl(
          name: row.name, level: v, change: { model.change(row, $0) }
        )
        .disabled(model.busy)
      } else if row.hdr == true {
        Label("HDR 已锁定背光", systemImage: "lock").font(.callout).foregroundStyle(.secondary)
      }
      if !row.path.isEmpty {
        TuningSection(row:row, model:model.tuning).disabled(model.busy)
      }
      if row.ktc, let cap = row.cap {
        Toggle("限制单显示管线", isOn: Binding(
          get: { cap },
          set: { on in
            model.preset(on ? "cap144" : "native160", on ? "正在切换到 144 Hz" : "正在恢复 160 Hz")
          }))
          .font(.callout).toggleStyle(.switch).controlSize(.small)
          .help("开启后将刷新率封顶到 144 Hz，关闭后恢复 160 Hz。").disabled(model.busy)
      }
    }
  }

  private var preferences: some View {
    VStack(alignment: .leading, spacing: 16) {
      pref("登录时启动", "power", Binding(get: { model.login }, set: model.loginSwitch))
      pref("亮度键跟随光标", "keyboard", Binding(get: { model.enabledKeys }, set: model.keySwitch))
      if model.enabledKeys && !model.keyActive {
        HStack {
          Text("F1/F2 需要辅助功能权限").font(.callout)
          Spacer()
          Button("打开设置") { model.authorize() }.pilotButton()
        }
      }
      if model.rows.count == 1, model.rows.first?.ktc == true {
        Button("单屏 160 Hz HDR") { model.preset("solo", "正在开启单屏 HDR") }.pilotButton().disabled(
          model.busy)
      }
      Divider()
      HStack {
        Menu("诊断") {
          Button("导出显示报告…") { model.exportReport() }
          Button("重新读取显示器") { model.refresh() }
          Button("打开配置目录") { NSWorkspace.shared.open(Local.config) }
          Button("查看日志") {
            NSWorkspace.shared.open(
              [Local.log],
              withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Console.app"),
              configuration: .init())
          }
        }.fixedSize()
        Spacer()
        Button("退出 DisplayPilot") { NSApp.terminate(nil) }.pilotButton().disabled(model.busy)
      }
    }
  }
  private func pref(_ title: String, _ symbol: String, _ binding: Binding<Bool>) -> some View {
    Toggle(isOn: binding) { Label(title, systemImage: symbol) }
      .toggleStyle(.switch).controlSize(.small)
  }
}

private struct LightControl: View {
  let name: String, level: Int, change: (Int) -> Void
  var body: some View {
    HStack {
      Label("亮度", systemImage: "sun.max").font(.callout)
      Slider(
        value: Binding(get: { Double(level) }, set: { change(Int($0.rounded())) }),
        in: 0...100, step: 1
      ) { Text("\(name) 亮度") }
        .labelsHidden()
        .accessibilityValue("\(level)%")
      Text("\(level)%").font(.callout).monospacedDigit().frame(width: 38, alignment: .trailing)
    }
  }
}

private extension View {
  @ViewBuilder func pilotButton() -> some View {
    if #available(macOS 26, *) { self.buttonStyle(.glass) }
    else { self.buttonStyle(.bordered) }
  }
}
