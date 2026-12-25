import UIKit

enum ComicPageSide {
    case single
    case left
    case right
}

final class ZoomablePageViewController: UIViewController, UIScrollViewDelegate {
    let spreadIndex: Int
    let pageIndex: Int?
    let side: ComicPageSide
    let cache: PageImageCache
    let theme: ReaderTheme
    let warmPaperLevel: Double
    let pageDimLevel: Double

    private let scrollView = UIScrollView()
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let warmOverlay = UIView()
    private let dimOverlay = UIView()
    private let gutterLayer = CAGradientLayer()

    let doubleTapRecognizer = UITapGestureRecognizer()

    init(
        spreadIndex: Int,
        pageIndex: Int?,
        side: ComicPageSide,
        cache: PageImageCache,
        theme: ReaderTheme,
        warmPaperLevel: Double,
        pageDimLevel: Double
    ) {
        self.spreadIndex = spreadIndex
        self.pageIndex = pageIndex
        self.side = side
        self.cache = cache
        self.theme = theme
        self.warmPaperLevel = warmPaperLevel
        self.pageDimLevel = pageDimLevel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = theme.uiBackgroundColor
        view.clipsToBounds = true

        scrollView.frame = view.bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.delegate = self
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 4.0
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        // Keep disabled at 1x so single-finger swipes immediately flip pages
        scrollView.isScrollEnabled = false
        scrollView.backgroundColor = theme.uiBackgroundColor
        view.addSubview(scrollView)

        imageView.frame = scrollView.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        imageView.backgroundColor = .clear
        scrollView.addSubview(imageView)

        warmOverlay.frame = view.bounds
        warmOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        warmOverlay.isUserInteractionEnabled = false
        warmOverlay.backgroundColor = UIColor(red: 0.96, green: 0.80, blue: 0.50, alpha: CGFloat(warmPaperLevel))
        warmOverlay.isHidden = pageIndex == nil || warmPaperLevel <= 0.005
        view.addSubview(warmOverlay)

        dimOverlay.frame = view.bounds
        dimOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dimOverlay.isUserInteractionEnabled = false
        dimOverlay.backgroundColor = UIColor(white: 0.0, alpha: CGFloat(pageDimLevel))
        dimOverlay.isHidden = pageIndex == nil || pageDimLevel <= 0.005
        view.addSubview(dimOverlay)

        setupGutterShadow()

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = theme.isDark ? .lightGray : .gray
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])

        doubleTapRecognizer.numberOfTapsRequired = 2
        doubleTapRecognizer.addTarget(self, action: #selector(handleDoubleTap(_:)))
        scrollView.addGestureRecognizer(doubleTapRecognizer)

        loadImage()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if scrollView.zoomScale <= 1.01 {
            imageView.frame = scrollView.bounds
            scrollView.contentSize = scrollView.bounds.size
        }
        layoutGutterShadow()
    }

    private func setupGutterShadow() {
        guard pageIndex != nil, side != .single else { return }
        if side == .left {
            gutterLayer.colors = [
                UIColor.clear.cgColor,
                UIColor(white: 0.0, alpha: 0.22).cgColor
            ]
            gutterLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
            gutterLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        } else {
            gutterLayer.colors = [
                UIColor(white: 0.0, alpha: 0.22).cgColor,
                UIColor.clear.cgColor
            ]
            gutterLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
            gutterLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        }
        view.layer.addSublayer(gutterLayer)
    }

    private func layoutGutterShadow() {
        guard pageIndex != nil, side != .single else { return }
        let width: CGFloat = min(28, view.bounds.width * 0.055)
        if side == .left {
            gutterLayer.frame = CGRect(x: view.bounds.width - width, y: 0, width: width, height: view.bounds.height)
        } else {
            gutterLayer.frame = CGRect(x: 0, y: 0, width: width, height: view.bounds.height)
        }
    }

    private func loadImage() {
        guard let idx = pageIndex else {
            imageView.image = nil
            return
        }
        if let cached = cache.cachedImage(at: idx) {
            imageView.image = cached
            return
        }
        spinner.startAnimating()
        cache.loadPage(at: idx) { [weak self] img in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            self.imageView.image = img
        }
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        guard pageIndex != nil else { return }
        if scrollView.zoomScale > 1.05 {
            scrollView.setZoomScale(1.0, animated: true)
        } else {
            let point = gesture.location(in: imageView)
            let zoomScale: CGFloat = 2.2
            let w = scrollView.bounds.width / zoomScale
            let h = scrollView.bounds.height / zoomScale
            let zoomRect = CGRect(x: point.x - w / 2.0, y: point.y - h / 2.0, width: w, height: h)
            scrollView.zoom(to: zoomRect, animated: true)
        }
    }

    func resetZoom() {
        if scrollView.zoomScale > 1.01 {
            scrollView.setZoomScale(1.0, animated: false)
        }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        pageIndex == nil ? nil : imageView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        scrollView.isScrollEnabled = scrollView.zoomScale > 1.01
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        scrollView.isScrollEnabled = scale > 1.01
    }
}

/// Hosts one spread (1 or 2 pages side-by-side) for horizontal `.scroll` transition mode.
final class SpreadScrollPageViewController: UIViewController {
    let spreadIndex: Int
    private let leftVC: ZoomablePageViewController?
    private let rightVC: ZoomablePageViewController?
    private let isTwoPage: Bool
    private let backgroundColor: UIColor

    var doubleTapRecognizers: [UITapGestureRecognizer] {
        [leftVC?.doubleTapRecognizer, rightVC?.doubleTapRecognizer].compactMap { $0 }
    }

    init(
        spreadIndex: Int,
        leftVC: ZoomablePageViewController?,
        rightVC: ZoomablePageViewController?,
        isTwoPage: Bool,
        backgroundColor: UIColor
    ) {
        self.spreadIndex = spreadIndex
        self.leftVC = leftVC
        self.rightVC = rightVC
        self.isTwoPage = isTwoPage
        self.backgroundColor = backgroundColor
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = backgroundColor

        if isTwoPage, let l = leftVC, let r = rightVC {
            let stack = UIStackView()
            stack.axis = .horizontal
            stack.distribution = .fillEqually
            stack.alignment = .fill
            stack.spacing = 0
            stack.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                stack.topAnchor.constraint(equalTo: view.topAnchor),
                stack.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
            addChild(l)
            addChild(r)
            stack.addArrangedSubview(l.view)
            stack.addArrangedSubview(r.view)
            l.didMove(toParent: self)
            r.didMove(toParent: self)
        } else if let single = leftVC ?? rightVC {
            addChild(single)
            single.view.frame = view.bounds
            single.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(single.view)
            single.didMove(toParent: self)
        }
    }
}
