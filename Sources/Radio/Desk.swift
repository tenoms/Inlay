import Foundation

extension Job {
  /// What every tap does: starts it, or puts it away if it is out already. A card is out whatever is done with it.
  func toggle() {
    if let out = Store.now, out.end > Date(), card == nil ? kind == out.kind : card == out.card { Store.put(nil) } else { ask() }
  }

  /// Has it done in a process of its own, over whatever is on the screen. One that is running already takes it over.
  func ask() {
    Store.put(self)
    if !System.start("keeper", [Store.desk.path, Store.news]) { Store.put(nil) }
  }
}
