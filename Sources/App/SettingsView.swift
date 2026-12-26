import SwiftUI

struct SettingsView: View {
  @EnvironmentObject private var store: Store
  @Environment(\.dismiss) private var dismiss
  @State private var settings = Store.settings

  var body: some View {
    let count = store.tags.reduce(0) { $0 + $1.uses.count }
    NavigationStack {
      Form {
        Section {
          Picker("倒计时", selection: $settings.seconds) { ForEach([5, 10, 15, 20, 30, 60], id: \.self) { Text("\($0) 秒") } }
        } footer: { Text("这么久没有遇到读卡器，就自动结束。") }
        Section {
          Picker("每张卡保留", selection: $settings.uses) { ForEach([20, 50, 100, 200, 500, 1000], id: \.self) { Text("\($0) 次") } }
          Menu("清空全部记录") { Button("清空 \(count) 次记录", role: .destructive) { store.change { tags in for place in tags.indices { tags[place].uses = [] } } } }.disabled(count == 0)
        } header: { Text("用卡记录") } footer: { Text("存满以后，新的会覆盖最早的。") }
        if Gap.cutout.height > 0 {
          Section { Toggle("点亮灵动岛中间", isOn: $settings.showsGap) } footer: { Text("两个开孔之间的屏幕一直显示原来的画面，不再是黑色。") }
        }
      }
      .navigationTitle("设置").navigationBarTitleDisplayMode(.inline).toolbar { Button("完成") { dismiss() } }
    }
    .onChange(of: settings) {
      Store.settings = $0
      Gap.update()
    }
    .presentationDetents([.medium, .large])
  }
}
