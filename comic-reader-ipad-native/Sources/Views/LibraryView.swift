import SwiftUI
import UniformTypeIdentifiers

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all
    case reading
    case unread
    case done

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "Tất cả"
        case .reading: return "Đang đọc"
        case .unread: return "Chưa đọc"
        case .done: return "Đã xong"
        }
    }
}

struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var settings: ReaderSettings
    @Environment(\.horizontalSizeClass) private var hSizeClass

    @State private var searchText: String = ""
    @State private var filter: LibraryFilter = .all
    @State private var activeBook: ComicBook?
    @State private var showFileImporter: Bool = false
    @State private var showFolderImporter: Bool = false
    @State private var showStatusToast: Bool = false

    private var isCompact: Bool {
        hSizeClass == .compact
    }

    private var deviceFolderLabel: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "Trên iPad của tôi" : "Trên iPhone của tôi"
    }

    private var gridColumns: [GridItem] {
        if isCompact {
            return [GridItem(.adaptive(minimum: 108, maximum: 155), spacing: 12)]
        }
        return [GridItem(.adaptive(minimum: 155, maximum: 195), spacing: 18)]
    }

    private var filteredBooks: [ComicBook] {
        library.books.filter { book in
            let matchesSearch = searchText.trimmingCharacters(in: .whitespaces).isEmpty
                || book.title.localizedCaseInsensitiveContains(searchText)
            guard matchesSearch else { return false }

            let prog = library.progress(for: book)
            switch filter {
            case .all:
                return true
            case .reading:
                return prog != nil && !(prog?.isCompleted ?? false)
            case .unread:
                return prog == nil
            case .done:
                return prog?.isCompleted ?? false
            }
        }
    }

    private var importContentTypes: [UTType] {
        var types: [UTType] = [.pdf, .zip]
        if let cbz = UTType(filenameExtension: "cbz") {
            types.append(cbz)
        }
        return types
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                settings.theme.backgroundColor
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: isCompact ? 14 : 20) {
                        if let recent = library.recentBook, let prog = library.progress(for: recent), searchText.isEmpty && filter == .all {
                            ContinueReadingBanner(book: recent, progress: prog, isCompact: isCompact) {
                                activeBook = recent
                            }
                        }

                        filterBar

                        if library.books.isEmpty {
                            emptyStateView
                        } else if filteredBooks.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 38))
                                    .foregroundColor(.secondary)
                                Text("Không tìm thấy tập phù hợp")
                                    .font(.headline)
                                    .foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 60)
                        } else {
                            LazyVGrid(columns: gridColumns, spacing: isCompact ? 14 : 20) {
                                ForEach(filteredBooks) { book in
                                    BookCoverCard(
                                        book: book,
                                        progress: library.progress(for: book)
                                    )
                                    .onTapGesture {
                                        activeBook = book
                                    }
                                    .contextMenu {
                                        Button {
                                            activeBook = book
                                        } label: {
                                            Label("Đọc tiếp", systemImage: "book.fill")
                                        }

                                        Button {
                                            library.resetProgress(bookId: book.id)
                                            activeBook = book
                                        } label: {
                                            Label("Đọc từ đầu", systemImage: "arrow.counterclockwise")
                                        }

                                        let isDone = library.progress(for: book)?.isCompleted ?? false
                                        Button {
                                            library.markCompleted(bookId: book.id, totalPages: book.pageCount, completed: !isDone)
                                        } label: {
                                            Label(isDone ? "Đánh dấu chưa xong" : "Đánh dấu đã đọc", systemImage: isDone ? "circle" : "checkmark.circle.fill")
                                        }

                                        if !book.isExternalBookmark {
                                            Divider()
                                            Button(role: .destructive) {
                                                library.deleteBook(book)
                                            } label: {
                                                Label("Xóa truyện", systemImage: "trash")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, isCompact ? 14 : 20)
                    .padding(.vertical, isCompact ? 12 : 16)
                }
                .refreshable {
                    library.rescan()
                }

                if showStatusToast, let msg = library.statusMessage {
                    Text(msg)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .shadow(radius: 8)
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("Đọc Truyện")
            .searchable(text: $searchText, prompt: "Tìm tập truyện...")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Text("\(library.books.count) tập")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button {
                        library.rescan()
                    } label: {
                        if library.isScanning {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }

                    Menu {
                        Button {
                            showFileImporter = true
                        } label: {
                            Label("Thêm file PDF / CBZ / ZIP", systemImage: "doc.badge.plus")
                        }

                        Button {
                            showFolderImporter = true
                        } label: {
                            Label("Liên kết cả thư mục truyện", systemImage: "folder.badge.plus")
                        }
                    } label: {
                        Label("Thêm truyện", systemImage: "plus.circle.fill")
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: importContentTypes,
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                library.importFiles(urls: urls)
            }
        }
        .fileImporter(
            isPresented: $showFolderImporter,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result {
                library.importFiles(urls: urls)
            }
        }
        .onChange(of: library.statusMessage) { newVal in
            guard newVal != nil else { return }
            withAnimation { showStatusToast = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
                withAnimation { showStatusToast = false }
            }
        }
        .fullScreenCover(item: $activeBook) { book in
            ReaderContainerView(
                book: book,
                onClose: {
                    activeBook = nil
                },
                onSwitchBook: { next in
                    activeBook = next
                }
            )
            .environmentObject(library)
            .environmentObject(settings)
            .id(book.id)
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(LibraryFilter.allCases) { item in
                    let active = filter == item
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            filter = item
                        }
                    } label: {
                        Text(item.label)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(active ? Color.accentColor : Color.secondary.opacity(0.18), in: Capsule())
                            .foregroundColor(active ? .white : .primary)
                    }
                }
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "books.vertical.fill")
                .font(.system(size: 58))
                .foregroundColor(.accentColor)

            Text("Kệ sách đang trống")
                .font(.title2.bold())

            Text("Chép toàn bộ file **PDF / CBZ** vào ứng dụng **Tệp (Files) → \(deviceFolderLabel) → Đọc Truyện**, hoặc bấm **+ Thêm truyện** để chọn file / liên kết thẳng cả thư mục truyện.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)

            if isCompact {
                VStack(spacing: 10) {
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Chọn file PDF / CBZ", systemImage: "doc.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        showFolderImporter = true
                    } label: {
                        Label("Liên kết thư mục", systemImage: "folder.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                HStack(spacing: 14) {
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Chọn file PDF / CBZ", systemImage: "doc.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        showFolderImporter = true
                    } label: {
                        Label("Liên kết thư mục", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, isCompact ? 48 : 72)
        .padding(.horizontal, isCompact ? 16 : 24)
    }
}

private struct ContinueReadingBanner: View {
    @EnvironmentObject private var library: LibraryStore
    let book: ComicBook
    let progress: ReadingProgress
    let isCompact: Bool
    let onTap: () -> Void

    @State private var thumb: UIImage?

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: isCompact ? 12 : 16) {
                Group {
                    if let img = thumb {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.secondary.opacity(0.2)
                            .overlay(Image(systemName: "book.closed").foregroundColor(.secondary))
                    }
                }
                .frame(width: isCompact ? 56 : 68, height: isCompact ? 80 : 96)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: isCompact ? 4 : 6) {
                    Text("ĐỌC TIẾP")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.accentColor)
                    Text(book.title)
                        .font(isCompact ? .headline : .title3.bold())
                        .foregroundColor(.primary)
                        .lineLimit(2)
                    Text("Trang \(progress.currentPage + 1) / \(max(1, progress.totalPages)) • \(Int(progress.ratio * 100))%")
                        .font(isCompact ? .caption : .subheadline)
                        .foregroundColor(.secondary)
                    ProgressView(value: progress.ratio)
                        .tint(.accentColor)
                }

                Spacer()

                Image(systemName: "play.circle.fill")
                    .font(.system(size: isCompact ? 30 : 36))
                    .foregroundColor(.accentColor)
            }
            .padding(isCompact ? 12 : 16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: isCompact ? 14 : 18))
            .overlay(
                RoundedRectangle(cornerRadius: isCompact ? 14 : 18)
                    .stroke(Color.accentColor.opacity(0.25), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onAppear {
            library.loadThumbnail(for: book) { img in
                thumb = img
            }
        }
    }
}

private struct BookCoverCard: View {
    @EnvironmentObject private var library: LibraryStore
    let book: ComicBook
    let progress: ReadingProgress?

    @State private var thumb: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let img = thumb {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Color.secondary.opacity(0.18)
                                .overlay(
                                    ProgressView()
                                        .tint(.secondary)
                                )
                        }
                    }
                    .aspectRatio(0.68, contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .clipped()

                    if let prog = progress, prog.isCompleted {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 20))
                            .foregroundColor(.green)
                            .background(Circle().fill(Color.white).padding(2))
                            .padding(8)
                    } else if book.pageCount > 0 {
                        Text("\(book.pageCount) tr")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.68), in: Capsule())
                            .padding(8)
                    }
                }

                if let prog = progress, !prog.isCompleted, prog.ratio > 0 {
                    GeometryReader { geo in
                        VStack {
                            Spacer()
                            ZStack(alignment: .leading) {
                                Rectangle()
                                    .fill(Color.black.opacity(0.45))
                                    .frame(height: 5)
                                Rectangle()
                                    .fill(Color.accentColor)
                                    .frame(width: geo.size.width * prog.ratio, height: 5)
                            }
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .shadow(color: .black.opacity(0.28), radius: 8, y: 4)

            VStack(alignment: .leading, spacing: 2) {
                Text(book.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .foregroundColor(.primary)

                HStack {
                    if let prog = progress, !prog.isCompleted {
                        Text("Trang \(prog.currentPage + 1)/\(max(1, prog.totalPages))")
                            .foregroundColor(.accentColor)
                    } else {
                        Text(book.formattedSize)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .font(.caption)
            }
        }
        .onAppear {
            if thumb == nil {
                library.loadThumbnail(for: book) { img in
                    thumb = img
                }
            }
        }
    }
}
