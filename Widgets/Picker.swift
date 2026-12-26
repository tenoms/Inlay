import Intents

/// The names are what iOS looks for.
@objc(PickCardsIntentHandling) protocol PickCardsIntentHandling {
  @objc(provideCardsOptionsCollectionForPickCards:withCompletion:) func provideCards(for intent: PickCardsIntent, completion: @escaping (INObjectCollection<Choice>?, Error?) -> Void)
  @objc(defaultCardsForPickCards:) func defaultCards(for intent: PickCardsIntent) -> [Choice]?
}

/// Answers it with the cards there are.
@objc(Picker) final class Picker: INExtension, PickCardsIntentHandling {
  private let automatic = Choice(identifier: nil, display: String(localized: "自动"), subtitle: String(localized: "这个时间常用的卡"), image: nil)

  func defaultCards(for intent: PickCardsIntent) -> [Choice]? { [automatic] }
  func provideCards(for intent: PickCardsIntent, completion: @escaping (INObjectCollection<Choice>?, Error?) -> Void) {
    completion(INObjectCollection(items: [automatic] + (Store.saved ?? []).map { Choice(identifier: $0.id.uuidString, display: $0.title, subtitle: $0.chip.model, image: nil) }), nil)
  }
}
