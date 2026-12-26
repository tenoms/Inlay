import Foundation

extension Job {
  /// What every tap does: starts it, or puts it away if it is out already. A card is out whatever is done with it.
  func toggle() {
    if let out = Store.now, out.end > Date(), card == nil ? kind == out.kind : card == out.card { Store.put(nil) } else { ask() }
  }

  /// Has it done in a process of its own, over whatever is on the screen. One that is running already takes it over.
  func ask() {
    Store.put(self)
    let here = Bundle.main.bundleURL, keeper = (here.lastPathComponent == "Runner.app" ? here.deletingLastPathComponent() : here).appendingPathComponent("keeper").path
    var process: pid_t = 0, arguments = [strdup(keeper), strdup(Store.desk.path), strdup(Store.news), nil]
    signal(SIGCHLD, SIG_IGN)  // nobody waits for it to end
    if posix_spawn(&process, keeper, nil, nil, &arguments, environ) != 0 { Store.put(nil) }
    arguments.forEach { free($0) }
  }
}
