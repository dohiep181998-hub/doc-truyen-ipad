import SwiftUI
import UniformTypeIdentifiers

enum LibraryTab: String, CaseIterable, Identifiable {
    case shelves
    case allBooks

    var id: String { rawValue }

    var label: String {
        switch self {
        case .shelves: return "Tủ truyện"
        case .allBooks: return "Tất cả tập"
        }
    }
}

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

    @State private var activeTab: LibraryTab = .shelves
    @State private var searchText: String = ""
    @State private var filter: LibraryFilter = .all
    @State private var activeBook: ComicBook?
    @State private var showFileImporter: Bool = false
    @State private var showFolderImporter: Bool = false
    @State private var showStatusToast: Bool = false

    // Shelf alerts & sheets
    @State private var showCreateShelfAlert: Bool = false
    @State private var newShelfName: String = ""
    @State private var renameShelfTarget: ComicShelf?
    @State private var renameShelfText: String = ""
    @State private var booksToMove: [ComicBook] = []
    @State private var showMoveSheet: Bool = false

    // Multi-select (for All Books tab)
    @State private var isSelecting: Bool = false
    @State private var selectedIDs: Set<String> = []

    private var isCompact: Bool {
        hSizeClass == .compact
    }

    private var deviceFolderLabel: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "Trên iPad của tôi" : "Trên iPhone của tôi"
    }

    private var bookGridColumns: [GridItem] {
        if isCompact {
            return [GridItem(.adaptive(minimum: 108, maximum: 155), spacing: 12)]
        }
        return [GridItem(.adaptive(minimum: 155, maximum: 195), spacing: 18)]
    }

    private var shelfGridColumns: [GridItem] {
        if isCompact {
            return [GridItem(.adaptive(minimum: 145, maximum: 190), spacing: 14)]
        }
        return [GridItem(.adaptive(minimum: 195, maximum: 245), spacing: 20)]
    }

    private var importContentTypes: [UTType] {
        var types: [UTType] = [.pdf, .zip]
        if let cbz = UTType(filenameExtension: "cbz") {
            types.append(cbz)
        }
        return types
    }

    private var filteredShelves: [ComicShelf] {
        let q = searchText.trimmingCharacters(in: .whitespaces)
        if q.isEmpty {
            return library.shelves
        }
        return library.shelves.filter {
            $0.displayName.localizedCaseInsensitiveContains(q)
                || $0.books.contains(where: { $0.title.localizedCaseInsensitiveContains(q) })
        }
    }

    private var filteredBooks: [ComicBook] {
        library.books.filter { book in
            let matchesSearch = searchText.trimmingCharacters(in: .whitespaces).isEmpty
                || book.title.localizedCaseInsensitiveContains(searchText)
                || book.shelfName.localizedCaseInsensitiveContains(searchText)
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

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                settings.theme.backgroundColor
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: isCompact ? 14 : 20) {
                        if let recent = library.recentBook, let prog = library.progress(for: recent), searchText.isEmpty && !isSelecting {
                            ContinueReadingBanner(book: recent, progress: prog, isCompact: isCompact) {
                                activeBook = recent
                            }
                        }

                        Picker("Chế độ xem", selection: $activeTab) {
                            ForEach(LibraryTab.allCases) { tab in
                                Text(tab.label).tag(tab)
                            }
                        }
                        .pickerStyle(.segmented)

                        if activeTab == .shelves {
                            shelvesContent
                        } else {
                            allBooksContent
                        }
                    }
                    .padding(.horizontal, isCompact ? 14 : 20)
                    .padding(.vertical, isCompact ? 12 : 16)
                    .padding(.bottom, isSelecting ? 72 : 12)
                }
                .refreshable {
                    library.rescan()
                }

                if isSelecting && activeTab == .allBooks {
                    selectionActionBar
                }

                if showStatusToast, let msg = library.statusMessage {
                    Text(msg)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .shadow(radius: 8)
                        .padding(.bottom, isSelecting ? 82 : 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("Đọc Truyện")
            .toolbarColorScheme(settings.theme.isDark ? .dark : .light, for: .navigationBar)
            .searchable(text: $searchText, prompt: activeTab == .shelves ? "Tìm tủ hoặc tập truyện..." : "Tìm tập truyện...")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Text("\(library.books.count) tập")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if activeTab == .allBooks && !library.books.isEmpty {
                        Button(isSelecting ? "Xong" : "Chọn") {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                isSelecting.toggle()
                                if !isSelecting { selectedIDs.removeAll() }
                            }
                        }
                    }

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
                            newShelfName = ""
                            showCreateShelfAlert = true
                        } label: {
                            Label("Tạo tủ truyện mới", systemImage: "folder.badge.plus")
                        }

                        Divider()

                        Button {
                            showFileImporter = true
                        } label: {
                            Label("Thêm file PDF / CBZ / ZIP", systemImage: "doc.badge.plus")
                        }

                        Button {
                            showFolderImporter = true
                        } label: {
                            Label("Liên kết thư mục ngoài", systemImage: "link.badge.plus")
                        }
                    } label: {
                        Label("Thêm", systemImage: "plus.circle.fill")
                    }
                }
            }
        }
        .preferredColorScheme(settings.theme.preferredColorScheme)
        .onChange(of: activeTab) { _ in
            isSelecting = false
            selectedIDs.removeAll()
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
        .alert("Tạo tủ truyện mới", isPresented: $showCreateShelfAlert) {
            TextField("Ví dụ: Thần Đồng Đất Việt", text: $newShelfName)
            Button("Hủy", role: .cancel) {}
            Button("Tạo tủ") {
                library.createShelf(named: newShelfName)
            }
        } message: {
            Text("Ứng dụng sẽ tạo một thư mục riêng trong Tệp (Files) → \(deviceFolderLabel) → Đọc Truyện.")
        }
        .alert("Đổi tên tủ truyện", isPresented: Binding(
            get: { renameShelfTarget != nil },
            set: { if !$0 { renameShelfTarget = nil } }
        )) {
            TextField("Tên tủ mới", text: $renameShelfText)
            Button("Hủy", role: .cancel) { renameShelfTarget = nil }
            Button("Lưu") {
                if let target = renameShelfTarget {
                    library.renameShelf(oldName: target.name, newName: renameShelfText)
                }
                renameShelfTarget = nil
            }
        }
        .sheet(isPresented: $showMoveSheet) {
            MoveToShelfSheet(books: booksToMove) {
                selectedIDs.removeAll()
                isSelecting = false
            }
            .environmentObject(library)
            .environmentObject(settings)
            .preferredColorScheme(settings.theme.preferredColorScheme)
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
            .preferredColorScheme(settings.theme.preferredColorScheme)
            .id(book.id)
        }
    }

    @ViewBuilder
    private var shelvesContent: some View {
        if library.shelves.isEmpty {
            emptyStateView
        } else if filteredShelves.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 38))
                    .foregroundColor(.secondary)
                Text("Không tìm thấy tủ truyện phù hợp")
                    .font(.headline)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 60)
        } else {
            LazyVGrid(columns: shelfGridColumns, spacing: isCompact ? 16 : 22) {
                ForEach(filteredShelves) { shelf in
                    NavigationLink(destination: ShelfDetailView(shelfName: shelf.name, displayName: shelf.displayName)) {
                        ShelfCard(shelf: shelf, doneCount: library.completedCount(in: shelf))
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if !shelf.isUncategorized {
                            Button {
                                renameShelfTarget = shelf
                                renameShelfText = shelf.name
                            } label: {
                                Label("Đổi tên tủ", systemImage: "pencil")
                            }

                            Button {
                                library.deleteShelf(name: shelf.name, deleteBooks: false)
                            } label: {
                                Label("Xóa tủ (giữ lại truyện)", systemImage: "folder.badge.minus")
                            }

                            Divider()

                            Button(role: .destructive) {
                                library.deleteShelf(name: shelf.name, deleteBooks: true)
                            } label: {
                                Label("Xóa tủ và toàn bộ truyện", systemImage: "trash")
                            }
                        } else if !shelf.books.isEmpty {
                            Button {
                                booksToMove = shelf.books
                                showMoveSheet = true
                            } label: {
                                Label("Gom tất cả vào tủ mới...", systemImage: "folder.badge.plus")
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var allBooksContent: some View {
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
            LazyVGrid(columns: bookGridColumns, spacing: isCompact ? 14 : 20) {
                ForEach(filteredBooks) { book in
                    let isSelected = selectedIDs.contains(book.id)
                    BookCoverCard(
                        book: book,
                        progress: library.progress(for: book),
                        showShelfBadge: true,
                        isSelecting: isSelecting,
                        isSelected: isSelected
                    )
                    .onTapGesture {
                        if isSelecting {
                            toggleSelection(book.id)
                        } else {
                            activeBook = book
                        }
                    }
                    .contextMenu {
                        if !isSelecting {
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

                            if !book.isExternalBookmark {
                                Button {
                                    booksToMove = [book]
                                    showMoveSheet = true
                                } label: {
                                    Label("Chuyển sang tủ khác...", systemImage: "folder")
                                }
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
    }

    private var selectionActionBar: some View {
        let targets = library.books.filter { selectedIDs.contains($0.id) }
        return HStack(spacing: 12) {
            Button(selectedIDs.count == filteredBooks.count ? "Bỏ chọn" : "Chọn tất cả") {
                if selectedIDs.count == filteredBooks.count {
                    selectedIDs.removeAll()
                } else {
                    selectedIDs = Set(filteredBooks.map { $0.id })
                }
            }
            .font(.subheadline.weight(.semibold))

            Spacer()

            Button {
                booksToMove = targets
                showMoveSheet = true
            } label: {
                Label("Chuyển tủ (\(targets.count))", systemImage: "folder.fill")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .disabled(targets.isEmpty)

            Button(role: .destructive) {
                library.deleteBooks(targets)
                selectedIDs.removeAll()
                isSelecting = false
            } label: {
                Image(systemName: "trash")
                    .font(.subheadline.weight(.semibold))
                    .padding(8)
            }
            .disabled(targets.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    private func toggleSelection(_ id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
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

            Text("Tạo từng thư mục riêng theo tên truyện trong **Tệp (Files) → \(deviceFolderLabel) → Đọc Truyện** (hoặc **3uTools → File Sharing**) — app sẽ tự chia thành từng **Tủ truyện** gọn gàng!")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)

            if isCompact {
                VStack(spacing: 10) {
                    Button {
                        newShelfName = ""
                        showCreateShelfAlert = true
                    } label: {
                        Label("Tạo tủ truyện mới", systemImage: "folder.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Chọn file PDF / CBZ", systemImage: "doc.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                HStack(spacing: 14) {
                    Button {
                        newShelfName = ""
                        showCreateShelfAlert = true
                    } label: {
                        Label("Tạo tủ truyện mới", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Chọn file PDF / CBZ", systemImage: "doc.badge.plus")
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

struct ShelfDetailView: View {
    let shelfName: String
    let displayName: String

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var settings: ReaderSettings
    @Environment(\.horizontalSizeClass) private var hSizeClass

    @State private var searchText: String = ""
    @State private var filter: LibraryFilter = .all
    @State private var activeBook: ComicBook?
    @State private var isSelecting: Bool = false
    @State private var selectedIDs: Set<String> = []
    @State private var showFileImporter: Bool = false
    @State private var booksToMove: [ComicBook] = []
    @State private var showMoveSheet: Bool = false

    private var isCompact: Bool {
        hSizeClass == .compact
    }

    private var gridColumns: [GridItem] {
        if isCompact {
            return [GridItem(.adaptive(minimum: 108, maximum: 155), spacing: 12)]
        }
        return [GridItem(.adaptive(minimum: 155, maximum: 195), spacing: 18)]
    }

    private var shelfBooks: [ComicBook] {
        library.books(inShelf: shelfName).filter { book in
            let matchesSearch = searchText.trimmingCharacters(in: .whitespaces).isEmpty
                || book.title.localizedCaseInsensitiveContains(searchText)
            guard matchesSearch else { return false }

            let prog = library.progress(for: book)
            switch filter {
            case .all: return true
            case .reading: return prog != nil && !(prog?.isCompleted ?? false)
            case .unread: return prog == nil
            case .done: return prog?.isCompleted ?? false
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
        ZStack(alignment: .bottom) {
            settings.theme.backgroundColor
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: isCompact ? 14 : 18) {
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

                    if shelfBooks.isEmpty {
                        VStack(spacing: 14) {
                            Image(systemName: "folder")
                                .font(.system(size: 48))
                                .foregroundColor(.secondary)
                            Text(searchText.isEmpty ? "Tủ truyện này đang trống" : "Không tìm thấy tập phù hợp")
                                .font(.headline)
                                .foregroundColor(.secondary)
                            if searchText.isEmpty {
                                Button {
                                    showFileImporter = true
                                } label: {
                                    Label("Thêm truyện vào tủ này", systemImage: "doc.badge.plus")
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 60)
                    } else {
                        LazyVGrid(columns: gridColumns, spacing: isCompact ? 14 : 20) {
                            ForEach(shelfBooks) { book in
                                let isSelected = selectedIDs.contains(book.id)
                                BookCoverCard(
                                    book: book,
                                    progress: library.progress(for: book),
                                    showShelfBadge: false,
                                    isSelecting: isSelecting,
                                    isSelected: isSelected
                                )
                                .onTapGesture {
                                    if isSelecting {
                                        if selectedIDs.contains(book.id) {
                                            selectedIDs.remove(book.id)
                                        } else {
                                            selectedIDs.insert(book.id)
                                        }
                                    } else {
                                        activeBook = book
                                    }
                                }
                                .contextMenu {
                                    if !isSelecting {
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

                                        if !book.isExternalBookmark {
                                            Button {
                                                booksToMove = [book]
                                                showMoveSheet = true
                                            } label: {
                                                Label("Chuyển sang tủ khác...", systemImage: "folder")
                                            }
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
                }
                .padding(.horizontal, isCompact ? 14 : 20)
                .padding(.vertical, isCompact ? 12 : 16)
                .padding(.bottom, isSelecting ? 72 : 12)
            }
            .refreshable {
                library.rescan()
            }

            if isSelecting {
                let targets = shelfBooks.filter { selectedIDs.contains($0.id) }
                HStack(spacing: 12) {
                    Button(selectedIDs.count == shelfBooks.count ? "Bỏ chọn" : "Chọn tất cả") {
                        if selectedIDs.count == shelfBooks.count {
                            selectedIDs.removeAll()
                        } else {
                            selectedIDs = Set(shelfBooks.map { $0.id })
                        }
                    }
                    .font(.subheadline.weight(.semibold))

                    Spacer()

                    Button {
                        booksToMove = targets
                        showMoveSheet = true
                    } label: {
                        Label("Chuyển tủ (\(targets.count))", systemImage: "folder.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(targets.isEmpty)

                    Button(role: .destructive) {
                        library.deleteBooks(targets)
                        selectedIDs.removeAll()
                        isSelecting = false
                    } label: {
                        Image(systemName: "trash")
                            .font(.subheadline.weight(.semibold))
                            .padding(8)
                    }
                    .disabled(targets.isEmpty)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial)
            }
        }
        .navigationTitle(displayName)
        .toolbarColorScheme(settings.theme.isDark ? .dark : .light, for: .navigationBar)
        .searchable(text: $searchText, prompt: "Tìm trong tủ...")
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if !shelfBooks.isEmpty {
                    Button(isSelecting ? "Xong" : "Chọn") {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            isSelecting.toggle()
                            if !isSelecting { selectedIDs.removeAll() }
                        }
                    }
                }

                Button {
                    showFileImporter = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: importContentTypes,
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                library.importFiles(urls: urls, intoShelf: shelfName.isEmpty ? nil : shelfName)
            }
        }
        .sheet(isPresented: $showMoveSheet) {
            MoveToShelfSheet(books: booksToMove) {
                selectedIDs.removeAll()
                isSelecting = false
            }
            .environmentObject(library)
            .environmentObject(settings)
            .preferredColorScheme(settings.theme.preferredColorScheme)
        }
        .fullScreenCover(item: $activeBook) { book in
            ReaderContainerView(
                book: book,
                onClose: { activeBook = nil },
                onSwitchBook: { next in activeBook = next }
            )
            .environmentObject(library)
            .environmentObject(settings)
            .preferredColorScheme(settings.theme.preferredColorScheme)
            .id(book.id)
        }
    }
}

private struct MoveToShelfSheet: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    let books: [ComicBook]
    let onDone: () -> Void

    @State private var newShelfName: String = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Tạo tủ mới & chuyển vào") {
                    HStack {
                        TextField("Tên tủ truyện mới...", text: $newShelfName)
                        Button("Tạo & chuyển") {
                            if let created = library.createShelf(named: newShelfName) {
                                library.moveBooks(books, toShelf: created)
                                onDone()
                                dismiss()
                            }
                        }
                        .disabled(newShelfName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                if !library.shelfNames.isEmpty {
                    Section("Chọn tủ có sẵn") {
                        ForEach(library.shelfNames, id: \.self) { name in
                            Button {
                                library.moveBooks(books, toShelf: name)
                                onDone()
                                dismiss()
                            } label: {
                                Label(name, systemImage: "folder.fill")
                                    .foregroundColor(.primary)
                            }
                        }
                    }
                }

                Section {
                    Button {
                        library.moveBooks(books, toShelf: "")
                        onDone()
                        dismiss()
                    } label: {
                        Label("Đưa về \"Chưa phân loại\"", systemImage: "tray")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("Chuyển \(books.count) tập vào tủ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
            }
        }
    }
}

private struct ShelfCard: View {
    @EnvironmentObject private var library: LibraryStore
    let shelf: ComicShelf
    let doneCount: Int

    @State private var thumb: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.secondary.opacity(0.16))
                    .offset(x: 5, y: -5)

                ZStack {
                    if let img = thumb {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(
                            colors: shelf.isUncategorized
                                ? [Color.gray.opacity(0.35), Color.gray.opacity(0.15)]
                                : [Color.accentColor.opacity(0.45), Color.accentColor.opacity(0.18)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .overlay(
                            Image(systemName: shelf.isUncategorized ? "tray.full.fill" : "folder.fill")
                                .font(.system(size: 40))
                                .foregroundColor(.white.opacity(0.85))
                        )
                    }
                }
                .aspectRatio(0.82, contentMode: .fill)
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay(
                    LinearGradient(
                        colors: [.clear, Color.black.opacity(0.72)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                )

                VStack(alignment: .leading, spacing: 2) {
                    Label(shelf.totalPagesLabel, systemImage: shelf.isUncategorized ? "tray.fill" : "books.vertical.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.white.opacity(0.92))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.55), in: Capsule())
                }
                .padding(10)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .shadow(color: .black.opacity(0.28), radius: 8, y: 4)

            VStack(alignment: .leading, spacing: 2) {
                Text(shelf.displayName)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(2)
                    .foregroundColor(.primary)

                Text(shelf.books.isEmpty ? "Chưa có tập nào" : "Đã xong \(doneCount)/\(shelf.books.count) tập")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .onAppear {
            if thumb == nil, let cover = shelf.coverBook {
                library.loadThumbnail(for: cover) { img in
                    thumb = img
                }
            }
        }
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
                    Text(book.shelfName.isEmpty ? "ĐỌC TIẾP" : "ĐỌC TIẾP • \(book.shelfName.uppercased())")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.accentColor)
                        .lineLimit(1)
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
    let showShelfBadge: Bool
    let isSelecting: Bool
    let isSelected: Bool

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
                    .overlay(isSelected ? Color.accentColor.opacity(0.28) : Color.clear)

                    if isSelecting {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 24))
                            .foregroundColor(isSelected ? .accentColor : .white)
                            .shadow(color: .black.opacity(0.5), radius: 2)
                            .padding(8)
                    } else if let prog = progress, prog.isCompleted {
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
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2.5)
            )
            .shadow(color: .black.opacity(0.28), radius: 8, y: 4)

            VStack(alignment: .leading, spacing: 2) {
                Text(book.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .foregroundColor(.primary)

                HStack(spacing: 4) {
                    if let prog = progress, !prog.isCompleted {
                        Text("Trang \(prog.currentPage + 1)/\(max(1, prog.totalPages))")
                            .foregroundColor(.accentColor)
                    } else if showShelfBadge && !book.shelfName.isEmpty {
                        Text(book.shelfName)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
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
