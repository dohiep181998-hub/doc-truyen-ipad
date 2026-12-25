import SwiftUI

struct ReaderContainerView: View {
    let book: ComicBook
    let onClose: () -> Void
    let onSwitchBook: (ComicBook) -> Void

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var settings: ReaderSettings
    @Environment(\.horizontalSizeClass) private var hSizeClass

    @State private var pageCache: PageImageCache?
    @State private var loadError: String?
    @State private var currentPage: Int = 0
    @State private var scrubberValue: Double = 1
    @State private var isScrubbing: Bool = false
    @State private var showHUD: Bool = true
    @State private var showSettings: Bool = false
    @State private var navCommand: ReaderNavCommand?
    @State private var verticalJumpTarget: Int?

    private var isCompact: Bool {
        hSizeClass == .compact
    }

    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    private var totalPages: Int {
        pageCache?.pageCount ?? book.pageCount
    }

    var body: some View {
        ZStack {
            settings.theme.backgroundColor
                .ignoresSafeArea()

            if let cache = pageCache {
                GeometryReader { geo in
                    let isLandscape = geo.size.width > geo.size.height
                    let isTwoPage: Bool = {
                        switch settings.spreadPreference {
                        case .auto: return isPad && isLandscape && geo.size.width >= 700
                        case .single: return false
                        case .double: return true
                        }
                    }()

                    let readerIdentity = "\(book.id)_\(settings.readingMode.rawValue)_\(isTwoPage)_\(settings.isRightToLeft)_\(settings.coverSinglePage)_\(settings.theme.rawValue)_\(String(format: "%.2f_%.2f", settings.effectiveWarmth, settings.pageDimLevel))_\(settings.enhancementSignature)"

                    Group {
                        if settings.readingMode == .vertical {
                            VerticalScrollReaderView(
                                cache: cache,
                                theme: settings.theme,
                                warmPaperLevel: settings.effectiveWarmth,
                                pageDimLevel: settings.pageDimLevel,
                                initialPage: currentPage,
                                jumpTargetPage: verticalJumpTarget,
                                onPageChanged: { newPage in
                                    handlePageChange(newPage)
                                },
                                onToggleHUD: {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        showHUD.toggle()
                                    }
                                }
                            )
                            .id("vert_\(book.id)_\(settings.theme.rawValue)_\(String(format: "%.2f_%.2f", settings.effectiveWarmth, settings.pageDimLevel))_\(settings.enhancementSignature)")
                        } else {
                            PageCurlReaderView(
                                cache: cache,
                                usePageCurl: settings.readingMode == .pageCurl,
                                isTwoPage: isTwoPage,
                                isRightToLeft: settings.isRightToLeft,
                                coverSinglePage: settings.coverSinglePage,
                                theme: settings.theme,
                                warmPaperLevel: settings.effectiveWarmth,
                                pageDimLevel: settings.pageDimLevel,
                                tapEdgesToTurn: settings.tapEdgesToTurn,
                                initialPage: currentPage,
                                navCommand: navCommand,
                                onPageChanged: { newPage in
                                    handlePageChange(newPage)
                                },
                                onToggleHUD: {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        showHUD.toggle()
                                    }
                                }
                            )
                            .id(readerIdentity)
                        }
                    }
                    .ignoresSafeArea()
                }
            } else if let err = loadError {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 46))
                        .foregroundColor(.orange)
                    Text("Không thể mở truyện")
                        .font(.title2.bold())
                        .foregroundColor(settings.theme.isDark ? .white : .black)
                    Text(err)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Button("Quay lại kệ sách", action: onClose)
                        .buttonStyle(.borderedProminent)
                }
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                        .scaleEffect(1.3)
                    Text("Đang mở \(book.title)...")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }

            if showHUD {
                hudOverlay
                    .transition(.opacity)
            }

            // Hidden hardware keyboard shortcuts for iPad Magic Keyboard / Bluetooth keyboards
            keyboardShortcutsLayer
        }
        .preferredColorScheme(settings.theme.preferredColorScheme)
        .statusBar(hidden: !showHUD)
        .persistentSystemOverlays(showHUD ? .automatic : .hidden)
        .sheet(isPresented: $showSettings) {
            ReaderSettingsSheet()
                .environmentObject(settings)
                .preferredColorScheme(settings.theme.preferredColorScheme)
                .presentationDetents([.medium, .large])
        }
        .onAppear {
            openBook()
            UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: settings.keepScreenAwake) { awake in
            UIApplication.shared.isIdleTimerDisabled = awake
        }
        .onChange(of: settings.inkContrast) { _ in
            pageCache?.updateEnhancements(contrast: settings.inkContrast, sharpness: settings.inkSharpness, invert: settings.invertPages)
        }
        .onChange(of: settings.inkSharpness) { _ in
            pageCache?.updateEnhancements(contrast: settings.inkContrast, sharpness: settings.inkSharpness, invert: settings.invertPages)
        }
        .onChange(of: settings.invertPages) { _ in
            pageCache?.updateEnhancements(contrast: settings.inkContrast, sharpness: settings.inkSharpness, invert: settings.invertPages)
        }
    }

    private var hudOverlay: some View {
        VStack {
            // Top bar
            HStack(spacing: isCompact ? 8 : 12) {
                Button(action: onClose) {
                    if isCompact {
                        Image(systemName: "chevron.left")
                            .font(.subheadline.weight(.semibold))
                            .padding(10)
                            .background(.ultraThinMaterial, in: Circle())
                    } else {
                        Label("Kệ sách", systemImage: "chevron.left")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                }
                .foregroundColor(.primary)

                Text(book.title)
                    .font(isCompact ? .subheadline.weight(.semibold) : .headline)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, isCompact ? 4 : 8)

                Button {
                    settings.readingMode = settings.readingMode.next
                } label: {
                    if isCompact {
                        Image(systemName: settings.readingMode.iconName)
                            .font(.subheadline.weight(.semibold))
                            .padding(10)
                            .background(.ultraThinMaterial, in: Circle())
                    } else {
                        Label(settings.readingMode.shortLabel, systemImage: settings.readingMode.iconName)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                }
                .foregroundColor(.primary)

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .padding(10)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .foregroundColor(.primary)
            }
            .padding(.horizontal, isCompact ? 12 : 18)
            .padding(.top, isCompact ? 8 : 12)
            .padding(.bottom, 10)
            .background(.ultraThinMaterial)

            Spacer()

            // Bottom bar
            VStack(spacing: isCompact ? 8 : 10) {
                HStack(spacing: isCompact ? 10 : 14) {
                    if let prevBook = library.previousBook(before: book) {
                        Button {
                            onSwitchBook(prevBook)
                        } label: {
                            if isCompact {
                                Image(systemName: "chevron.backward.to.line")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(6)
                            } else {
                                Label("Tập trước", systemImage: "chevron.backward.to.line")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                    } else if isCompact {
                        Image(systemName: "chevron.backward.to.line")
                            .font(.subheadline)
                            .foregroundColor(.secondary.opacity(0.4))
                            .padding(6)
                    } else {
                        Text("Tập đầu")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Slider(
                        value: $scrubberValue,
                        in: 1...Double(max(1, totalPages)),
                        step: 1,
                        onEditingChanged: { editing in
                            isScrubbing = editing
                            if !editing {
                                let target = max(0, min(max(0, totalPages - 1), Int(scrubberValue) - 1))
                                jumpToPage(target)
                            }
                        }
                    )

                    if let nextBook = library.nextBook(after: book) {
                        Button {
                            onSwitchBook(nextBook)
                        } label: {
                            if isCompact {
                                Image(systemName: "chevron.forward.to.line")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(6)
                            } else {
                                Label("Tập sau", systemImage: "chevron.forward.to.line")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                    } else if isCompact {
                        Image(systemName: "chevron.forward.to.line")
                            .font(.subheadline)
                            .foregroundColor(.secondary.opacity(0.4))
                            .padding(6)
                    } else {
                        Text("Tập cuối")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                HStack {
                    Button {
                        stepPage(forward: false)
                    } label: {
                        Label(isCompact ? "Trước" : "Trang trước", systemImage: "arrow.left")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, isCompact ? 10 : 14)
                            .padding(.vertical, 6)
                    }
                    .disabled(currentPage <= 0)

                    Spacer()

                    Text(
                        isCompact
                            ? "\(min(totalPages, Int(isScrubbing ? scrubberValue : Double(currentPage + 1)))) / \(max(1, totalPages))"
                            : "Trang \(min(totalPages, Int(isScrubbing ? scrubberValue : Double(currentPage + 1)))) / \(max(1, totalPages))"
                    )
                    .font(.subheadline.monospacedDigit().weight(.semibold))

                    Spacer()

                    Button {
                        stepPage(forward: true)
                    } label: {
                        Label(isCompact ? "Sau" : "Trang sau", systemImage: "arrow.right")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, isCompact ? 10 : 14)
                            .padding(.vertical, 6)
                    }
                    .disabled(currentPage >= max(0, totalPages - 1))
                }
            }
            .padding(.horizontal, isCompact ? 14 : 20)
            .padding(.vertical, isCompact ? 10 : 12)
            .background(.ultraThinMaterial)
        }
    }

    private var keyboardShortcutsLayer: some View {
        ZStack {
            Button("") { stepPage(forward: true) }
                .keyboardShortcut(.rightArrow, modifiers: [])
            Button("") { stepPage(forward: false) }
                .keyboardShortcut(.leftArrow, modifiers: [])
            Button("") { stepPage(forward: true) }
                .keyboardShortcut(.space, modifiers: [])
            Button("") { onClose() }
                .keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func openBook() {
        let saved = library.progress(for: book)?.currentPage ?? 0
        currentPage = max(0, min(max(0, book.pageCount - 1), saved))
        scrubberValue = Double(currentPage + 1)

        let pad = isPad
        let maxDim: CGFloat = pad ? 1900 : 1500
        let memMB: Int = pad ? 180 : 90
        let contrast = settings.inkContrast
        let sharpness = settings.inkSharpness
        let invert = settings.invertPages

        DispatchQueue.global(qos: .userInitiated).async {
            if let doc = ComicDocumentFactory.open(book: book) {
                let cache = PageImageCache(
                    document: doc,
                    maxDimension: maxDim,
                    memoryLimitMB: memMB,
                    contrast: contrast,
                    sharpness: sharpness,
                    invert: invert
                )
                DispatchQueue.main.async {
                    self.pageCache = cache
                    self.currentPage = max(0, min(max(0, cache.pageCount - 1), saved))
                    self.scrubberValue = Double(self.currentPage + 1)
                    cache.prefetch(around: self.currentPage)
                }
            } else {
                DispatchQueue.main.async {
                    self.loadError = "File PDF/CBZ bị lỗi hoặc không còn quyền truy cập."
                }
            }
        }
    }

    private func handlePageChange(_ newPage: Int) {
        let clamped = max(0, min(max(0, totalPages - 1), newPage))
        currentPage = clamped
        if !isScrubbing {
            scrubberValue = Double(clamped + 1)
        }
        library.updateProgress(bookId: book.id, page: clamped, totalPages: totalPages)
    }

    private func stepPage(forward: Bool) {
        if settings.readingMode == .vertical {
            let next = forward ? min(max(0, totalPages - 1), currentPage + 1) : max(0, currentPage - 1)
            jumpToPage(next)
        } else {
            navCommand = ReaderNavCommand(action: forward ? .next : .previous)
        }
    }

    private func jumpToPage(_ target: Int) {
        let clamped = max(0, min(max(0, totalPages - 1), target))
        currentPage = clamped
        scrubberValue = Double(clamped + 1)
        library.updateProgress(bookId: book.id, page: clamped, totalPages: totalPages)
        if settings.readingMode == .vertical {
            verticalJumpTarget = clamped
        } else {
            navCommand = ReaderNavCommand(action: .jumpTo(clamped))
        }
    }
}

struct ReaderSettingsSheet: View {
    @EnvironmentObject private var settings: ReaderSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Chế độ đọc") {
                    Picker("Kiểu lật trang", selection: $settings.readingMode) {
                        ForEach(ReadingMode.allCases) { mode in
                            Label(mode.label, systemImage: mode.iconName).tag(mode)
                        }
                    }

                    Picker("Bố cục trang", selection: $settings.spreadPreference) {
                        ForEach(SpreadPreference.allCases) { sp in
                            Text(sp.label).tag(sp)
                        }
                    }

                    Toggle("Đọc từ phải sang trái (Manga)", isOn: $settings.isRightToLeft)
                    Toggle("Bìa đầu hiển thị 1 mặt riêng", isOn: $settings.coverSinglePage)
                }

                Section("Giao diện & Chế độ ban đêm") {
                    Picker("Màu nền", selection: $settings.theme) {
                        ForEach(ReaderTheme.allCases) { theme in
                            Text(theme.label).tag(theme)
                        }
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Giảm chói trang (Ban đêm)")
                            Spacer()
                            Text("\(Int(settings.pageDimLevel * 100))%")
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $settings.pageDimLevel, in: 0.0...0.65)
                    }

                    Toggle("Đảo màu trang (Nền đen chữ trắng)", isOn: $settings.invertPages)

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Ánh sáng ấm (Giấy cũ)")
                            Spacer()
                            Text("\(Int(settings.warmPaperLevel * 100))%")
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $settings.warmPaperLevel, in: 0.0...0.45)
                    }
                }

                Section("Tối ưu mực in & độ nét") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Độ đậm mực (Contrast)")
                            Spacer()
                            Text(String(format: "%.2f×", settings.inkContrast))
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $settings.inkContrast, in: 1.0...1.6)
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Độ sắc nét (Sharpness)")
                            Spacer()
                            Text("\(Int(settings.inkSharpness * 100))%")
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $settings.inkSharpness, in: 0.0...1.0)
                    }

                    Button("Đặt lại thông số ảnh") {
                        settings.resetEnhancements()
                    }
                }

                Section("Điều khiển") {
                    Toggle("Chạm 2 mép màn hình để lật trang", isOn: $settings.tapEdgesToTurn)
                    Toggle("Giữ sáng màn hình khi đọc", isOn: $settings.keepScreenAwake)
                }
            }
            .navigationTitle("Cài đặt đọc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                }
            }
        }
        .preferredColorScheme(settings.theme.preferredColorScheme)
    }
}
