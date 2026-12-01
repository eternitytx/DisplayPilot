import DisplayPilotCore
import SwiftUI

final class TuningModel: ObservableObject {
  typealias Values = [PictureControl: PictureValue]
  struct Target: Equatable {
    let id: UInt32, path: String, name: String
    init(_ row: DisplayRow) {
      id = row.id
      path = row.path
      name = row.name
    }
    func screen() throws -> Screen {
      guard
        let s = try Screen.all().first(where: {
          $0.edid.name == name && $0.path == path && (try? $0.cgID()) == id
        })
      else { throw PilotError("显示器已断开") }
      return s
    }
  }
  @Published private(set) var target: Target?
  @Published private(set) var values: Values = [:]
  @Published private(set) var drafts: [PictureControl: Int] = [:]
  @Published private(set) var working = false
  @Published private(set) var message = ""
  private var originals: [PictureControl: Int] = [:]
  private var timer: DispatchWorkItem?
  private let queue: DispatchQueue
  init(queue: DispatchQueue) { self.queue = queue }

  func toggle(_ row: DisplayRow) {
    guard !working, drafts.isEmpty else { return }
    let next = Target(row)
    if target == next {
      target = nil
      return
    }
    target = next
    working = true
    values = [:]
    originals = [:]
    message = ""
    queue.async {
      let result = Result { () throws -> Values in
        let s = try next.screen()
        var v: Values = [:]
        for c in PictureControl.allCases { v[c] = try? s.picture(c) }
        return v
      }
      DispatchQueue.main.async {
        self.working = false
        switch result {
        case .success(let v):
          self.values = v
          self.originals = v.mapValues(\.current)
          if v.isEmpty { self.message = "当前模式下无法读取调色参数" }
        case .failure(let error): self.message = String(describing: error)
        }
      }
    }
  }
  var canRestore: Bool {
    values.contains { originals[$0.key] != $0.value.current }
  }
  func edit(_ c: PictureControl, _ v: Int) {
    guard values[c] != nil else { return }
    drafts[c] = v
    message = ""
    timer?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.flush() }
    timer = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
  }
  func restore() {
    guard !working else { return }
    timer?.cancel()
    drafts = originals.filter { values[$0.key]?.current != $0.value }
    flush()
  }
  private func flush() {
    guard !working, let dest = target, !drafts.isEmpty else { return }
    let batch = drafts
    working = true
    queue.async {
      var confirmed: Values = [:]
      var errors = [String]()
      do {
        let screen = try dest.screen()
        for c in PictureControl.allCases {
          guard let v = batch[c] else { continue }
          do { confirmed[c] = try screen.setPicture(c, raw: v) } catch {
            confirmed[c] = try? screen.picture(c)
            errors.append("\(error)")
          }
        }
      } catch { errors.append("\(error)") }
      DispatchQueue.main.async {
        for (c, v) in batch {
          self.values[c] = confirmed[c]
          if self.drafts[c] == v || confirmed[c] == nil { self.drafts[c] = nil }
        }
        self.working = false
        self.message = errors.joined(separator: "；")
        if !self.message.isEmpty { Local.record(self.message) }
        self.flush()
      }
    }
  }
}

struct TuningSection: View {
  let row: DisplayRow
  @ObservedObject var model: TuningModel
  var body: some View {
    let open = model.target == TuningModel.Target(row)
    DisclosureGroup(isExpanded: Binding(
      get: { open },
      set: { expanded in
        if expanded != open { model.toggle(row) }
      }
    )) {
      VStack(alignment: .leading, spacing: 7) {
        if model.canRestore {
          Button("恢复本次调节前的值") { model.restore() }.buttonStyle(.borderless).font(.caption)
            .disabled(model.working || !model.drafts.isEmpty)
        }
        if model.values.isEmpty, model.working { ProgressView().controlSize(.small) }
        ForEach(PictureControl.allCases, id: \.self) { c in
          if let val = model.values[c] {
            HStack {
              Text(c.label).font(.callout).frame(width: 46, alignment: .leading)
              Slider(
                value: Binding(
                  get: { Double(model.drafts[c] ?? val.current) },
                  set: { model.edit(c, Int($0.rounded())) }), in: 0...Double(val.maximum)
              )
              .accessibilityLabel("\(row.name) \(c.label)")
              Text("\(model.drafts[c] ?? val.current)").monospacedDigit().frame(
                width: 30, alignment: .trailing)
            }
          }
        }
        if !model.message.isEmpty {
          Text(model.message).font(.caption).fixedSize(horizontal: false, vertical: true)
        }
      }
    } label: {
      Text("调色").font(.callout).accessibilityLabel("\(row.name) 调色")
    }
  }
}
