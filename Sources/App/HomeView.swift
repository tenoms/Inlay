import SwiftUI

/// The collection as a stack. A tap takes a card out right where it lies, a long press picks it up to put it somewhere else.
struct HomeView: View {
  @EnvironmentObject private var store: Store
  @State private var path: [Tag.ID] = []
  @State private var query = ""
  @State private var isImporting = false
  @State private var isSetting = false
  /// The card in the hand, how far it was moved, and the order it makes.
  @State private var held: (id: Tag.ID, from: Int)?
  @State private var pull = CGSize.zero
  @State private var order: [Tag]?
  private let step: CGFloat = 106

  var body: some View {
    NavigationStack(path: $path) {
      GeometryReader { space in
        ScrollViewReader { scroll in ScrollView { stack(width: space.size.width - 32, scroll).padding(.horizontal, 16).padding(.vertical, 24) }.scrollDisabled(held != nil) }
      }
      .overlay { if store.tags.isEmpty { empty } }
      .navigationTitle("卡片").searchable(text: $query, prompt: "名称、UID 或型号")
      .navigationDestination(for: Tag.ID.self) { id in if let tag = store[id] { TagView(tag: Binding { store[id] ?? tag } set: { new in store.update(id) { $0 = new } }) } }
      .safeAreaInset(edge: .bottom) { bar }
      .toolbar { Button { isSetting = true } label: { Label("设置", systemImage: "gearshape") } }.sheet(isPresented: $isSetting) { SettingsView() }
      .fileImporter(isPresented: $isImporting, allowedContentTypes: [.item], allowsMultipleSelection: true) { store.load((try? $0.get()) ?? []) }
    }
  }

  private func stack(width: CGFloat, _ scroll: ScrollViewProxy) -> some View {
    let cards = order ?? store.tags.filter { $0.matches(query) }, hidden = width / CardFace.ratio - step, out = store.job?.card
    return VStack(spacing: -hidden) {
      ForEach(Array(cards.enumerated()), id: \.element.id) { place, card in
        let isHeld = held?.id == card.id, isOut = out == card.id
        CardFace(tag: card, job: isOut ? store.job : nil)
          .overlay(alignment: .topTrailing) {
            Button { path = [card.id] } label: { Image(systemName: "ellipsis").font(.title3.weight(.bold)).foregroundStyle(Board(cover: card.cover).ink.opacity(0.8)).frame(width: 84, height: 84).contentShape(Rectangle()) }
              .accessibilityLabel("详情")
          }
          .shadow(color: .black.opacity(isHeld ? 0.4 : 0.16), radius: isHeld ? 24 : 5, y: isHeld ? 16 : -2)
          .brightness(out == nil || isOut ? 0 : -0.18).saturation(out == nil || isOut ? 1 : 0.6)
          .rotation3DEffect(.degrees(isHeld ? pull.width / 10 : 0), axis: (0, 1, 0), perspective: 0.6)
          .scaleEffect(isHeld ? 1.05 : isOut ? 1.03 : 1)
          .offset(x: isHeld ? pull.width * 0.4 : 0, y: isHeld ? pull.height + CGFloat(held!.from - place) * step : 0)
          .onTapGesture {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            Job(card: card.id).toggle()
          }
          .gesture(hold(card, at: place, scroll), including: query.isEmpty ? .all : .subviews)
          .accessibilityAddTraits(.isButton)
          .padding(.bottom, isOut && place < cards.count - 1 ? hidden + 18 : 0).zIndex(isHeld ? 1 : 0)  // the ones below make way
      }
    }
    .animation(.spring(response: 0.42, dampingFraction: 0.76), value: cards.map(\.id)).animation(.spring(response: 0.42, dampingFraction: 0.76), value: store.job)
    .onChange(of: out) { card in if let card { withAnimation { scroll.scrollTo(card) } } }
  }

  private func hold(_ card: Tag, at place: Int, _ scroll: ScrollViewProxy) -> some Gesture {
    LongPressGesture(minimumDuration: 0.25).sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global)).onChanged { value in
      guard case .second(true, let drag) = value else { return }
      if held == nil {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.65)) { (held, order) = ((card.id, place), store.tags) }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
      }
      guard let drag, let from = held?.from, var cards = order, let now = cards.firstIndex(where: { $0.id == card.id }) else { return }
      withAnimation(.interactiveSpring()) { pull = drag.translation }
      let next = min(max(Int((CGFloat(from) + drag.translation.height / step).rounded()), 0), cards.count - 1)
      guard next != now else { return }
      cards.insert(cards.remove(at: now), at: next)
      order = cards
      UISelectionFeedbackGenerator().selectionChanged()
      withAnimation { scroll.scrollTo(cards[max(0, min(next + (next > now ? 1 : -1), cards.count - 1))].id) }  // so that there is more to come
    }
    .onEnded { _ in
      if let order { store.change { tags in tags.sort { a, b in (order.firstIndex { $0.id == a.id } ?? 0) < (order.firstIndex { $0.id == b.id } ?? 0) } } }
      withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { (held, order, pull) = (nil, nil, .zero) }
      UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
    }
  }

  private var empty: some View {
    VStack(spacing: 22) {
      Board(cover: .mask(.green)).aspectRatio(CardFace.ratio, contentMode: .fit).clipShape(CardFace.shape).frame(maxWidth: 240).rotationEffect(.degrees(-6)).shadow(radius: 18, y: 12)
      Text("扫描一张实体标签，或新建一张卡").foregroundStyle(.secondary)
    }
  }

  private var bar: some View {
    let isScanning = store.job?.kind == .scan
    return HStack(spacing: 12) {
      Button { Job(kind: .scan).toggle() } label: { Label(isScanning ? "停止" : "扫描标签", systemImage: isScanning ? "stop.fill" : "wave.3.right") }.buttonStyle(Pill())
      Menu {
        Button { Job(kind: .scan, isRepeated: true).ask() } label: { Label("连续扫描", systemImage: "square.stack.3d.down.right") }
        Button { let card = Tag(); store.change { $0.insert(card, at: 0) }; path = [card.id] } label: { Label("新建卡片", systemImage: "square.and.pencil") }
        Button { isImporting = true } label: { Label("从文件导入", systemImage: "folder") }
      } label: { Image(systemName: "plus").font(.title3.weight(.semibold)).frame(width: 54, height: 54).background(Color(uiColor: .secondarySystemBackground), in: Circle()).contentShape(Circle()) }
        .buttonStyle(.plain).accessibilityLabel("添加")
    }
    .padding(.horizontal, 20).padding(.vertical, 10)
    .background { LinearGradient(colors: [Color(uiColor: .systemBackground).opacity(0), Color(uiColor: .systemBackground)], startPoint: .top, endPoint: .center).ignoresSafeArea() }
  }
}
