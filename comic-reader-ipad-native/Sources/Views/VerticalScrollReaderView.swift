import SwiftUI

struct VerticalScrollReaderView: View {
    let cache: PageImageCache
    let theme: ReaderTheme
    let warmPaperLevel: Double
    let pageDimLevel: Double
    let initialPage: Int
    let jumpTargetPage: Int?
    let onPageChanged: (Int) -> Void
    let onToggleHUD: () -> Void

    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var hasScrolledInitially = false

    var body: some View {
        GeometryReader { geo in
            let optimalWidth = min(geo.size.width, 940)
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 8) {
                        ForEach(0..<cache.pageCount, id: \.self) { idx in
                            VerticalPageRow(
                                index: idx,
                                cache: cache,
                                width: optimalWidth * scale,
                                warmPaperLevel: warmPaperLevel,
                                pageDimLevel: pageDimLevel,
                                onAppearPage: {
                                    onPageChanged(idx)
                                    cache.prefetch(around: idx)
                                }
                            )
                            .id(idx)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .background(theme.backgroundColor)
                .contentShape(Rectangle())
                .onTapGesture {
                    onToggleHUD()
                }
                .gesture(
                    MagnificationGesture()
                        .onChanged { value in
                            let next = lastScale * value
                            scale = min(2.4, max(0.8, next))
                        }
                        .onEnded { _ in
                            lastScale = scale
                        }
                )
                .onAppear {
                    guard !hasScrolledInitially else { return }
                    hasScrolledInitially = true
                    DispatchQueue.main.async {
                        proxy.scrollTo(initialPage, anchor: .top)
                    }
                }
                .onChange(of: jumpTargetPage) { target in
                    guard let target = target else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(target, anchor: .top)
                    }
                }
            }
        }
        .background(theme.backgroundColor)
    }
}

private struct VerticalPageRow: View {
    let index: Int
    let cache: PageImageCache
    let width: CGFloat
    let warmPaperLevel: Double
    let pageDimLevel: Double
    let onAppearPage: () -> Void

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let img = image {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(width: width)
                    .overlay(
                        Color(red: 0.96, green: 0.80, blue: 0.50)
                            .opacity(warmPaperLevel)
                            .allowsHitTesting(false)
                    )
                    .overlay(
                        Color.black
                            .opacity(pageDimLevel)
                            .allowsHitTesting(false)
                    )
            } else {
                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(width: width, height: width * 1.48)
                    .overlay(
                        ProgressView()
                            .tint(.gray)
                    )
            }
        }
        .shadow(color: .black.opacity(0.32), radius: 6, y: 2)
        .onAppear {
            onAppearPage()
            if image == nil {
                if let cached = cache.cachedImage(at: index) {
                    image = cached
                } else {
                    cache.loadPage(at: index) { loaded in
                        image = loaded
                    }
                }
            }
        }
    }
}
