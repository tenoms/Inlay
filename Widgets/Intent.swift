import Intents

/// The question behind "Edit Widget". Cards.intentdefinition tells the system the rest of it.
@objc(PickCardsIntent) final class PickCardsIntent: INIntent { @NSManaged var cards: [Choice]? }
@objc(Choice) final class Choice: INObject {}
