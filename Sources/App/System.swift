import Foundation

/// Parts of iOS that have no public header, checked on iOS 16.3.1.
enum System {
  private static func load(_ framework: String) -> UnsafeMutableRawPointer? { dlopen("/System/Library/PrivateFrameworks/\(framework).framework/\(framework)", RTLD_LAZY) }

  /// A class, seen through a protocol that lists only what is used of it.
  static func type<T>(_ name: String, in framework: String, as type: T.Type) -> T? {
    _ = load(framework)
    return NSClassFromString(name).map { unsafeBitCast($0, to: type) }
  }
  static func function<T>(_ name: String, in framework: String, as type: T.Type) -> T? {
    _ = load(framework)
    return dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
  }
}
