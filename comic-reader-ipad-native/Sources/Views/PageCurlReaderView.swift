import SwiftUI
import UIKit

enum ReaderNavAction: Equatable {
    case next
    case previous
    case jumpTo(Int)
}

struct ReaderNavCommand: Equatable {
    let id: UUID = UUID()
    let action: ReaderNavAction
}

struct SpreadPair {
    let left: Int?
    let right: Int?

    var primaryPage: Int {
        left ?? right ?? 0
    }

    func contains(_ page: Int) -> Bool {
        left == page || right == page
    }
}

struct PageCurlReaderView: UIViewControllerRepresentable {
    let cache: PageImageCache
    let usePageCurl: Bool
    let isTwoPage: Bool
    let isRightToLeft: Bool
    let coverSinglePage: Bool
    let theme: ReaderTheme
    let warmPaperLevel: Double
    let pageDimLevel: Double
    let tapEdgesToTurn: Bool
    let initialPage: Int
    let navCommand: ReaderNavCommand?
    let onPageChanged: (Int) -> Void
    let onToggleHUD: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let style: UIPageViewController.TransitionStyle = usePageCurl ? .pageCurl : .scroll
        let options: [UIPageViewController.OptionsKey: Any]
        if usePageCurl {
            let spineValue: UIPageViewController.SpineLocation = isTwoPage ? .mid : .min
            options = [.spineLocation: NSNumber(value: spineValue.rawValue)]
        } else {
            options = [.interPageSpacing: NSNumber(value: 0)]
        }

        let pageVC = UIPageViewController(
            transitionStyle: style,
            navigationOrientation: .horizontal,
            options: options
        )
        pageVC.isDoubleSided = (usePageCurl && isTwoPage)
        pageVC.view.backgroundColor = theme.uiBackgroundColor
        pageVC.dataSource = context.coordinator
        pageVC.delegate = context.coordinator

        // Disable UIKit's built-in tap gesture recognizers on pageCurl so our single tap
        // handler doesn't collide and trigger the curl animation 2-3 times.
        if usePageCurl {
            for gr in pageVC.gestureRecognizers where gr is UITapGestureRecognizer {
                gr.isEnabled = false
            }
        }

        let coordinator = context.coordinator
        coordinator.pageVC = pageVC
        coordinator.rebuildSpreads()

        let startSpread = coordinator.spreadIndex(forPage: initialPage)
        coordinator.currentSpread = startSpread
        let initialControllers = coordinator.controllers(forSpread: startSpread)
        pageVC.setViewControllers(initialControllers, direction: .forward, animated: false)
        coordinator.attachTapGesture(to: pageVC.view)
        cache.prefetch(around: initialPage)

        return pageVC
    }

    func updateUIViewController(_ uiViewController: UIPageViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        uiViewController.view.backgroundColor = theme.uiBackgroundColor

        if let cmd = navCommand, cmd.id != coordinator.lastCommandID {
            coordinator.lastCommandID = cmd.id
            coordinator.execute(cmd.action)
        }
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
        var parent: PageCurlReaderView
        weak var pageVC: UIPageViewController?
        var spreads: [SpreadPair] = []
        var currentSpread: Int = 0
        var lastCommandID: UUID?
        private var tapRecognizer: UITapGestureRecognizer?
        private var isTransitioning = false
        private var lastTurnTime: Date = .distantPast

        init(parent: PageCurlReaderView) {
            self.parent = parent
        }

        func rebuildSpreads() {
            let total = parent.cache.pageCount
            guard total > 0 else {
                spreads = []
                return
            }

            if !parent.isTwoPage {
                spreads = (0..<total).map { SpreadPair(left: $0, right: nil) }
                return
            }

            var pairs: [SpreadPair] = []
            var cursor = 0

            if parent.coverSinglePage {
                if parent.isRightToLeft {
                    pairs.append(SpreadPair(left: 0, right: nil))
                } else {
                    pairs.append(SpreadPair(left: nil, right: 0))
                }
                cursor = 1
            }

            while cursor < total {
                let first = cursor
                let second: Int? = (cursor + 1 < total) ? cursor + 1 : nil
                if parent.isRightToLeft {
                    pairs.append(SpreadPair(left: second, right: first))
                } else {
                    pairs.append(SpreadPair(left: first, right: second))
                }
                cursor += 2
            }
            spreads = pairs
        }

        func spreadIndex(forPage page: Int) -> Int {
            guard !spreads.isEmpty else { return 0 }
            if let idx = spreads.firstIndex(where: { $0.contains(page) }) {
                return idx
            }
            return max(0, min(spreads.count - 1, page))
        }

        func makePageVC(spreadIndex: Int, pageIndex: Int?, side: ComicPageSide) -> ZoomablePageViewController {
            let vc = ZoomablePageViewController(
                spreadIndex: spreadIndex,
                pageIndex: pageIndex,
                side: side,
                cache: parent.cache,
                theme: parent.theme,
                warmPaperLevel: parent.warmPaperLevel,
                pageDimLevel: parent.pageDimLevel
            )
            if let tap = tapRecognizer {
                tap.require(toFail: vc.doubleTapRecognizer)
            }
            return vc
        }

        func controllers(forSpread idx: Int) -> [UIViewController] {
            guard idx >= 0, idx < spreads.count else { return [] }
            let pair = spreads[idx]

            if parent.usePageCurl {
                if parent.isTwoPage {
                    let l = makePageVC(spreadIndex: idx, pageIndex: pair.left, side: .left)
                    let r = makePageVC(spreadIndex: idx, pageIndex: pair.right, side: .right)
                    return [l, r]
                } else {
                    let p = pair.left ?? pair.right
                    return [makePageVC(spreadIndex: idx, pageIndex: p, side: .single)]
                }
            } else {
                if parent.isTwoPage {
                    let l = makePageVC(spreadIndex: idx, pageIndex: pair.left, side: .left)
                    let r = makePageVC(spreadIndex: idx, pageIndex: pair.right, side: .right)
                    let container = SpreadScrollPageViewController(
                        spreadIndex: idx,
                        leftVC: l,
                        rightVC: r,
                        isTwoPage: true,
                        backgroundColor: parent.theme.uiBackgroundColor
                    )
                    return [container]
                } else {
                    let p = pair.left ?? pair.right
                    let s = makePageVC(spreadIndex: idx, pageIndex: p, side: .single)
                    let container = SpreadScrollPageViewController(
                        spreadIndex: idx,
                        leftVC: s,
                        rightVC: nil,
                        isTwoPage: false,
                        backgroundColor: parent.theme.uiBackgroundColor
                    )
                    return [container]
                }
            }
        }

        func attachTapGesture(to view: UIView) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            tap.numberOfTapsRequired = 1
            tap.cancelsTouchesInView = true
            tap.delegate = self
            view.addGestureRecognizer(tap)
            self.tapRecognizer = tap
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, let host = gesture.view else { return }
            let x = gesture.location(in: host).x
            let width = max(1, host.bounds.width)
            let ratio = x / width

            if parent.tapEdgesToTurn {
                if ratio < 0.22 || ratio > 0.78 {
                    let now = Date()
                    guard !isTransitioning, now.timeIntervalSince(lastTurnTime) >= 0.25 else { return }
                    lastTurnTime = now
                    if ratio < 0.22 {
                        execute(parent.isRightToLeft ? .next : .previous)
                    } else {
                        execute(parent.isRightToLeft ? .previous : .next)
                    }
                    return
                }
            }
            parent.onToggleHUD()
        }

        func execute(_ action: ReaderNavAction) {
            guard let pageVC = pageVC, !spreads.isEmpty, !isTransitioning else { return }

            let targetSpread: Int
            let direction: UIPageViewController.NavigationDirection
            let animated: Bool

            switch action {
            case .next:
                targetSpread = currentSpread + 1
                guard targetSpread < spreads.count else { return }
                direction = parent.isRightToLeft ? .reverse : .forward
                animated = true
            case .previous:
                targetSpread = currentSpread - 1
                guard targetSpread >= 0 else { return }
                direction = parent.isRightToLeft ? .forward : .reverse
                animated = true
            case .jumpTo(let page):
                targetSpread = spreadIndex(forPage: page)
                guard targetSpread != currentSpread else { return }
                direction = targetSpread > currentSpread ? .forward : .reverse
                animated = false
            }

            let vcs = controllers(forSpread: targetSpread)
            guard !vcs.isEmpty else { return }
            isTransitioning = true
            lastTurnTime = Date()
            pageVC.setViewControllers(vcs, direction: direction, animated: animated) { [weak self] _ in
                guard let self = self else { return }
                self.isTransitioning = false
                self.currentSpread = targetSpread
                let primary = self.spreads[targetSpread].primaryPage
                self.parent.cache.prefetch(around: primary)
                self.parent.onPageChanged(primary)
            }
        }

        // MARK: - UIPageViewControllerDataSource

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerBefore viewController: UIViewController
        ) -> UIViewController? {
            if let scrollVC = viewController as? SpreadScrollPageViewController {
                let target = parent.isRightToLeft ? scrollVC.spreadIndex + 1 : scrollVC.spreadIndex - 1
                guard target >= 0, target < spreads.count else { return nil }
                return controllers(forSpread: target).first
            }

            guard let vc = viewController as? ZoomablePageViewController else { return nil }

            if parent.usePageCurl && parent.isTwoPage {
                if vc.side == .right {
                    return makePageVC(spreadIndex: vc.spreadIndex, pageIndex: spreads[vc.spreadIndex].left, side: .left)
                } else {
                    let prevSpread = vc.spreadIndex - 1
                    guard prevSpread >= 0 else { return nil }
                    return makePageVC(spreadIndex: prevSpread, pageIndex: spreads[prevSpread].right, side: .right)
                }
            } else {
                let target = parent.isRightToLeft ? vc.spreadIndex + 1 : vc.spreadIndex - 1
                guard target >= 0, target < spreads.count else { return nil }
                let pair = spreads[target]
                return makePageVC(spreadIndex: target, pageIndex: pair.left ?? pair.right, side: .single)
            }
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerAfter viewController: UIViewController
        ) -> UIViewController? {
            if let scrollVC = viewController as? SpreadScrollPageViewController {
                let target = parent.isRightToLeft ? scrollVC.spreadIndex - 1 : scrollVC.spreadIndex + 1
                guard target >= 0, target < spreads.count else { return nil }
                return controllers(forSpread: target).first
            }

            guard let vc = viewController as? ZoomablePageViewController else { return nil }

            if parent.usePageCurl && parent.isTwoPage {
                if vc.side == .left {
                    return makePageVC(spreadIndex: vc.spreadIndex, pageIndex: spreads[vc.spreadIndex].right, side: .right)
                } else {
                    let nextSpread = vc.spreadIndex + 1
                    guard nextSpread < spreads.count else { return nil }
                    return makePageVC(spreadIndex: nextSpread, pageIndex: spreads[nextSpread].left, side: .left)
                }
            } else {
                let target = parent.isRightToLeft ? vc.spreadIndex - 1 : vc.spreadIndex + 1
                guard target >= 0, target < spreads.count else { return nil }
                let pair = spreads[target]
                return makePageVC(spreadIndex: target, pageIndex: pair.left ?? pair.right, side: .single)
            }
        }

        // MARK: - UIPageViewControllerDelegate

        func pageViewController(
            _ pageViewController: UIPageViewController,
            willTransitionTo pendingViewControllers: [UIViewController]
        ) {
            isTransitioning = true
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            didFinishAnimating finished: Bool,
            previousViewControllers: [UIViewController],
            transitionCompleted completed: Bool
        ) {
            isTransitioning = false
            guard completed, let current = pageViewController.viewControllers?.first else { return }

            let newSpread: Int
            if let scrollVC = current as? SpreadScrollPageViewController {
                newSpread = scrollVC.spreadIndex
            } else if let zoomVC = current as? ZoomablePageViewController {
                newSpread = zoomVC.spreadIndex
            } else {
                return
            }

            guard newSpread >= 0, newSpread < spreads.count else { return }
            currentSpread = newSpread
            let primary = spreads[newSpread].primaryPage
            parent.cache.prefetch(around: primary)
            parent.onPageChanged(primary)
        }
    }
}
