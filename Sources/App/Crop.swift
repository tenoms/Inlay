import SwiftUI

/// A photo behind the card, to be moved and scaled until the right part of it shows.
final class Crop: UIScrollView, UIScrollViewDelegate, Identifiable {
  private let photo = UIImageView()

  convenience init(_ image: UIImage) {
    self.init()
    addSubview(photo)
    (photo.image, photo.frame.size, contentSize, minimumZoomScale, delegate) = (image, image.size, image.size, 0, self)
    (contentInsetAdjustmentBehavior, showsVerticalScrollIndicator, showsHorizontalScrollIndicator) = (.never, false, false)
  }

  func viewForZooming(in scrollView: UIScrollView) -> UIView? { photo }

  /// Starts with the middle of the photo, as large as the card.
  override func layoutSubviews() {
    super.layoutSubviews()
    guard let size = photo.image?.size, bounds.width > 0, minimumZoomScale == 0 else { return }
    let least = max(bounds.width / size.width, bounds.height / size.height)
    (minimumZoomScale, maximumZoomScale, zoomScale) = (least, least * 6, least)
    contentOffset = CGPoint(x: (contentSize.width - bounds.width) / 2, y: (contentSize.height - bounds.height) / 2)
  }

  /// The part that shows. Widgets refuse pictures that are much larger.
  var cover: Tag.Cover {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 900 / bounds.width
    return .photo(UIGraphicsImageRenderer(bounds: bounds, format: format).jpegData(withCompressionQuality: 0.8) { _ in photo.image?.draw(in: photo.frame) })
  }
}

struct CropView: View {
  let crop: Crop
  @Binding var tag: Tag
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    var glass = tag
    glass.cover = .photo(Data())  // all of the card but its photo
    return NavigationStack {
      VStack(spacing: 20) {
        CardFace(tag: glass).allowsHitTesting(false).background { Pane(crop: crop).clipShape(CardFace.shape) }
        Text("拖动或双指缩放，选择卡面上显示的部分").font(.footnote).foregroundStyle(.secondary)
      }
      .padding(16).navigationTitle("调整照片").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) { Button("完成") { tag.cover = crop.cover; dismiss() } }
      }
    }
  }

  private struct Pane: UIViewRepresentable {
    let crop: Crop
    func makeUIView(context: Context) -> Crop { crop }
    func updateUIView(_ crop: Crop, context: Context) {}
  }
}
