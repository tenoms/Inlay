import Charts
import ContactsUI
import PhotosUI
import SwiftUI

/// All about one card. What can be changed is changed right here.
struct TagView: View {
  @Binding var tag: Tag
  @EnvironmentObject private var store: Store
  @Environment(\.dismiss) private var dismiss
  @State private var photo: PhotosPickerItem?
  @State private var crop: Crop?
  @FocusState private var isNaming: Bool
  @State private var isPickingContact = false
  @State private var showsAll = false

  var body: some View {
    let job = store.job?.card == tag.id ? store.job : nil
    Form {
      Section {
        CardFace(tag: tag, job: job).padding(.bottom, 12).animation(.spring(response: 0.4, dampingFraction: 0.75), value: job)
        HStack(spacing: 12) {
          Button { Job(card: tag.id).toggle() } label: { Label(job == nil ? "使用" : "停止", systemImage: job == nil ? "wave.3.right" : "stop.fill") }.buttonStyle(Pill())
          Menu {
            Button("写入一张标签") { Job(kind: .write, card: tag.id).ask() }
            Button("连续写入多张") { Job(kind: .write, card: tag.id, isRepeated: true).ask() }
            Menu("写入并锁定") { Button("永久锁定，无法恢复", role: .destructive) { Job(kind: .lock, card: tag.id).ask() } }
          } label: { Label("写入", systemImage: "square.and.arrow.down").pill() }.buttonStyle(.plain)
        }
      }
      .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
      Section {
        TextField("名称", text: $tag.name).focused($isNaming).onChange(of: isNaming) { if !$0 { tag.trim() } }
          .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidChangeNotification)) { if isNaming, ($0.object as? UITextField)?.markedTextRange == nil { tag.trim() } }  // pinyin may be longer
        HStack {
          ForEach(Tag.Mask.allCases, id: \.self) { mask in
            Circle().fill(mask.colors.base).overlay { Circle().strokeBorder(.primary, lineWidth: tag.cover == .mask(mask) ? 2.5 : 0.3) }.frame(width: 30).onTapGesture { tag.cover = .mask(mask) }.frame(maxWidth: .infinity)
          }
          PhotosPicker(selection: $photo, matching: .images) { Image(systemName: "photo.circle").font(.title) }
        }
        Toggle("允许读卡器改写", isOn: Binding { tag.room?.writable == true } set: { tag.room = .init(writable: $0, capacity: tag.room?.capacity ?? 8190) })
      }
      if let uses = tag.uses, !uses.isEmpty { history(uses) }
      Section {
        ForEach($tag.records) { $record in RecordRow(record: $record) }
          .onDelete { tag.records.remove(atOffsets: $0) }.onMove { tag.records.move(fromOffsets: $0, toOffset: $1) }
        Menu {
          ForEach(["https://", "tel:", "sms:", "mailto:", "geo:"], id: \.self) { start in Button(start) { tag.records.append(Record(.link(start))) } }
          Button("文本") { tag.records.append(Record(.text(""))) }
          Button("Wi-Fi") { tag.records.append(Record(.wifi(name: "", password: ""))) }
          Button("名片") { isPickingContact = true }
          Button("自定义") { tag.records.append(Record("text/plain", Data())) }
        } label: { Label("添加内容", systemImage: "plus") }
      } header: { Text("内容") } footer: { Text(tag.room.map { "\(tag.used) / \($0.capacity)" } ?? "\(tag.used)") + Text(" 字节") }
      Section("芯片") {
        LabeledContent("UID") { HexField(data: $tag.chip.uid, sizes: [4, 7, 8, 10]) }
        ForEach(facts, id: \.1) { fact in LabeledContent(fact.0) { Text(fact.1).textSelection(.enabled) } }
        if let memory = tag.memory { DisclosureGroup("内存") { Text(memory.dump).font(.caption2.monospaced()).textSelection(.enabled) } }
      }
    }
    .navigationTitle(tag.title).navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ShareLink(item: file, preview: SharePreview(tag.title))
      Menu {
        Button("复制一张") { store.change { $0.insert(tag.copy, at: 0) }; dismiss() }
        Menu("清空一张标签") { Button("清空它的全部数据", role: .destructive) { Job(kind: .format, card: tag.id).ask() } }
        Menu("删除") { Button("删除这张卡", role: .destructive) { dismiss(); store.change { $0.removeAll { $0.id == tag.id } } } }
      } label: { Label("更多", systemImage: "ellipsis.circle") }
    }
    .onChange(of: photo) { item in
      Task {
        if let data = try? await item?.loadTransferable(type: Data.self), let image = await UIImage(data: data)?.byPreparingForDisplay() { crop = Crop(image) }
        photo = nil  // or the same one could not be picked again
      }
    }
    .fullScreenCover(item: $crop) { CropView(crop: $0, tag: $tag) }
    .sheet(isPresented: $isPickingContact) { ContactPicker { tag.records.append(Record("text/vcard", $0)) }.ignoresSafeArea() }
  }

  /// When it was used: every dot is a day and a time, so habits show as lines. The gray ones met no reader.
  private func history(_ uses: [Tag.Use]) -> some View {
    let shown = Array(uses.reversed().prefix(showsAll ? uses.count : 3))
    return Section {
      Chart(uses.suffix(300), id: \.self) { use in
        PointMark(x: .value("日期", use.date), y: .value("时间", use.date.timeIntervalSince(Calendar.current.startOfDay(for: use.date)) / 3600)).symbolSize(28).foregroundStyle(use.reach == .away ? Color.gray.opacity(0.5) : .brand)
      }
      .chartYScale(domain: 0...24).chartYAxis { AxisMarks(values: [0, 6, 12, 18, 24]) }.frame(height: 130).padding(.vertical, 6)
      ForEach(shown, id: \.self) { use in
        HStack {
          Text(use.date, format: .dateTime.month().day().weekday().hour().minute().second()).monospacedDigit()
          Spacer()
          Text(use.reach.words).foregroundStyle(use.reach == .away ? .secondary : Color.brand)
        }
        .font(.callout)
      }
      .onDelete { places in tag.uses?.removeAll { use in places.contains { shown[$0] == use } } }
      if uses.count > 3, !showsAll { Button("全部 \(uses.count) 次") { showsAll = true } }
      Menu("清空记录") { Button("清空 \(uses.count) 次记录", role: .destructive) { tag.uses = nil } }
    } header: { Text("用卡记录") } footer: { Text("只认卡号的门禁读完不一定有回应，会记为“靠近了读卡器”。") }
  }

  private var facts: [(LocalizedStringKey, String)] {
    let chip = tag.chip, codes = [chip.atqa.map { Data($0.reversed()).hex() }, chip.sak.map { Data([$0]).hex() }].compactMap { $0 }.joined(separator: " / ")
    let all: [(LocalizedStringKey, String?)] = [("型号", chip.model == chip.standard ? nil : chip.model), ("厂商", chip.maker), ("标准", chip.standard), ("ATQA / SAK", codes), ("历史字节", chip.history?.hex(" ")), ("PMm / DSFID", chip.extra?.hex(" "))]
    return all.compactMap { name, value in value.flatMap { $0.isEmpty ? nil : (name, $0) } }
  }

  private var file: URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(tag.title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") + ".inlay")
    try? JSONEncoder().encode(tag).write(to: url)
    return url
  }
}

private struct RecordRow: View {
  @Binding var record: Record

  var body: some View {
    switch record.content {
    case .link(let link): row("link") { TextField("链接", text: text(link) { .link($0) }, axis: .vertical).keyboardType(.URL) }
    case .text(let words): row("text.alignleft") { TextField("文本", text: text(words) { .text($0) }, axis: .vertical) }
    case .wifi(let name, let password):
      row("wifi") {
        TextField("网络名称", text: text(name) { .wifi(name: $0, password: password) })
        TextField("密码", text: text(password) { .wifi(name: name, password: $0) })
      }
    case .contact(let name): row("person.crop.rectangle") { Text(name) }
    case .other: row("curlybraces") {
      TextField("类型", text: Binding { String(decoding: record.type, as: UTF8.self) } set: { record.type = Data($0.utf8) })
      HexField(data: $record.payload)
    }
    }
  }

  private func text(_ now: String, _ content: @escaping (String) -> Content) -> Binding<String> { Binding { now } set: { record.content = content($0) } }
  private func row(_ symbol: String, @ViewBuilder _ fields: () -> some View) -> some View {
    HStack(spacing: 14) { Image(systemName: symbol).foregroundStyle(.tint).frame(width: 24); VStack(alignment: .leading, spacing: 10, content: fields) }.autocorrectionDisabled().textInputAutocapitalization(.never)
  }
}

/// Bytes in hexadecimal. Only what is complete is taken over.
private struct HexField: View {
  @Binding var data: Data
  var sizes: Set<Int>?
  @State private var text = ""

  var body: some View {
    let isWhole = Data(hex: text).map { sizes?.contains($0.count) ?? true } == true
    TextField("00 A1 B2", text: $text, axis: .vertical).font(.callout.monospaced()).multilineTextAlignment(sizes == nil ? .leading : .trailing).foregroundStyle(isWhole ? Color.primary : .red).autocorrectionDisabled()
      .onAppear { text = data.hex(sizes == nil ? " " : ":") }.onChange(of: text) { if isWhole || Data(hex: $0) != nil, let new = Data(hex: $0), sizes?.contains(new.count) ?? true { data = new } }
  }
}

/// Picks a person from Contacts. The app never sees the others.
private struct ContactPicker: UIViewControllerRepresentable {
  let pick: (Data) -> Void

  final class Coordinator: NSObject, CNContactPickerDelegate {
    var pick: ((Data) -> Void)?
    func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) { if let card = try? CNContactVCardSerialization.data(with: [contact]) { pick?(card) } }
  }
  func makeCoordinator() -> Coordinator { Coordinator() }
  func makeUIViewController(context: Context) -> CNContactPickerViewController {
    let picker = CNContactPickerViewController()
    (picker.delegate, context.coordinator.pick) = (context.coordinator, pick)
    return picker
  }
  func updateUIViewController(_ picker: CNContactPickerViewController, context: Context) {}
}

extension Tag.Use.Reach {
  fileprivate var words: LocalizedStringKey { [.away: "没有读卡器", .near: "靠近了读卡器", .known: "读了卡号", .read: "读了内容"][self]! }
}

extension Data {
  /// Pages of four bytes with their number.
  fileprivate var dump: String { stride(from: 0, to: count, by: 4).map { String(format: "%02X  ", $0 / 4) + dropFirst($0).prefix(4).hex(" ") }.joined(separator: "\n") }
}
