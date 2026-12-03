import AVKit
import SwiftUI

/// A single immutable payload drives both presentation and the activity controller's first render.
struct ShareRequest: Identifiable {
    let id = UUID()
    let items: [Any]

    init(files: [URL] = [], links: String) {
        var payload: [Any] = files.map { $0 as Any }
        payload += links.split(separator: "\n").compactMap { URL(string: String($0)) }.map { $0 as Any }
        items = payload
    }
}

private struct ExportDay: Identifiable {
    let date: Date
    let records: [PhotoRec]
    var id: Date { date }
    var title: String {
        if Calendar.current.isDateInToday(date) { return AppLanguage.text("Hôm nay") }
        if Calendar.current.isDateInYesterday(date) { return AppLanguage.text("Hôm qua") }
        let format = DateFormatter(); format.locale = AppLanguage.locale; format.dateFormat = "dd/MM/yyyy"
        return format.string(from: date)
    }
}

struct GalleryView: View {
    @Environment(\.dismiss) private var dismiss
    let model: CameraModel
    @State private var records = CameraModel.loadRecs().sorted { $0.time > $1.time }
    @State private var selection = Set<String>()
    @State private var last: PhotoRec?
    @State private var request: ShareRequest?
    @State private var preparing = false
    @State private var message: String?
    @State private var showLinks = false
    @State private var confirmDelete = false
    @State private var viewingRecord: PhotoRec?
    private let accent = Color(red: 0, green: 0.58, blue: 0.95)

    private var chosen: [PhotoRec] { records.filter { selection.contains($0.id) } }
    private var links: String { model.batchText(chosen) }
    private var days: [ExportDay] {
        Dictionary(grouping: records) { Calendar.current.startOfDay(for: $0.time) }
            .map { ExportDay(date: $0.key, records: $0.value) }.sorted { $0.date > $1.date }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if records.isEmpty { Text(AppLanguage.text("Chưa có ảnh/video. Hãy chụp hoặc quay trước.")).foregroundColor(.secondary).padding(40) }
                ForEach(days) { day in
                    VStack(spacing: 8) {
                        Button {
                            let ids = Set(day.records.map { $0.id })
                            if ids.isSubset(of: selection) { selection.subtract(ids) } else { selection.formUnion(ids) }
                        } label: {
                            HStack {
                                Text("\(day.title) (\(day.records.count))").font(.headline).foregroundColor(.primary)
                                Spacer()
                                Image(systemName: Set(day.records.map { $0.id }).isSubset(of: selection) ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(accent).font(.title2)
                            }.padding(.horizontal).padding(.top, 12)
                        }.buttonStyle(.plain)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                            ForEach(day.records) { record in
                                Thumb(file: record.file, video: record.video == true).aspectRatio(1, contentMode: .fit)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        last = record
                                        viewingRecord = record
                                    }
                                    .overlay(alignment: .bottomLeading) {
                                        if record.video == true {
                                            Image(systemName: "play.circle.fill")
                                                .font(.title2)
                                                .foregroundColor(.white)
                                                .shadow(radius: 2)
                                                .padding(6)
                                                .allowsHitTesting(false)
                                        }
                                    }
                                    .overlay(alignment: .topTrailing) {
                                        Button {
                                            toggleSelection(record)
                                        } label: {
                                            Image(systemName: selection.contains(record.id) ? "checkmark.circle.fill" : "circle")
                                                .font(.title2)
                                                .foregroundColor(selection.contains(record.id) ? accent : .white)
                                                .background(Circle().fill(Color.black.opacity(0.3)))
                                                .padding(8)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(selection.contains(record.id) ? AppLanguage.text("Bỏ chọn") : AppLanguage.text("Chọn"))
                                    }
                                    .accessibilityLabel(record.video == true ? "Video" : AppLanguage.text("Ảnh"))
                                    .accessibilityAddTraits(selection.contains(record.id) ? [.isButton, .isSelected] : [.isButton])
                            }
                        }
                    }
                }
            }
            .navigationTitle(AppLanguage.text("Xuất & Chia sẻ")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppLanguage.text("Đóng")) { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button(selection.count == records.count ? AppLanguage.text("Bỏ chọn tất cả") : AppLanguage.text("Chọn tất cả")) {
                            selection = selection.count == records.count ? [] : Set(records.map { $0.id })
                        }
                        Button(AppLanguage.text("Chọn cùng vị trí")) {
                            guard let ref = last else { return }
                            records.filter { $0.id == ref.id || CameraModel.near(ref, $0) }.forEach { selection.insert($0.id) }
                        }.disabled(last == nil)
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .safeAreaInset(edge: .bottom) { exportActions }
            .disabled(preparing)
        }
        .confirmationDialog(
            AppLanguage.text("Xóa ảnh/video"),
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button(
                AppLanguage.text("Xóa") + " (\(selection.count))",
                role: .destructive
            ) {
                deleteSelected()
            }

            Button(AppLanguage.text("Hủy"), role: .cancel) {}
        } message: {
            Text(AppLanguage.text("Xóa các ảnh/video đã chọn khỏi Camera HT?"))
        }
        .sheet(item: $request) { payload in ShareSheet(items: payload.items) }
        .sheet(isPresented: $showLinks) { linksPanel }
        .fullScreenCover(item: $viewingRecord) { initial in
            MediaViewerView(
                records: records,
                initialID: initial.id,
                model: model,
                selection: $selection,
                onDelete: { record in deleteSingle(record) }
            )
        }
        .alert(AppLanguage.text("Xuất & Chia sẻ"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button(AppLanguage.text("Đóng"), role: .cancel) { message = nil }
        } message: { Text(message ?? "") }
    }

    private var exportActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(AppLanguage.text("{0} ảnh/video đã chọn", String(describing: (chosen.count)))).font(.headline)
            if !selection.isEmpty {
                Text(links.isEmpty ? AppLanguage.text("Tệp đã chọn không có vị trí GPS.") : AppLanguage.text("Link Maps sẽ kèm theo và được chép sẵn để dán nếu ứng dụng nhận chỉ lấy ảnh/video."))
                    .font(.caption).foregroundColor(.secondary)
            }
            if preparing { ProgressView(AppLanguage.text("Đang chuẩn bị tệp…")) }
            HStack(spacing: 12) {
                Button { prepareShare() } label: { Label(AppLanguage.text("Chia sẻ"), systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).tint(accent).disabled(selection.isEmpty || preparing)
                Button {
                    confirmDelete = true
                } label: {
                    Label(AppLanguage.text("Xóa"), systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .disabled(selection.isEmpty || preparing)

                Button { showLinks = true } label: { Label(AppLanguage.text("Liên kết Maps"), systemImage: "link").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered).disabled(links.isEmpty || preparing)
            }
        }.padding().frame(maxWidth: .infinity, alignment: .leading).background(.bar)
    }

    private var linksPanel: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(links).textSelection(.enabled).font(.callout)
                    Button(AppLanguage.text("Sao chép link Maps")) { UIPasteboard.general.string = links }.buttonStyle(.borderedProminent)
                    ShareLink(item: links) { Label(AppLanguage.text("Chia sẻ link Maps"), systemImage: "square.and.arrow.up") }.buttonStyle(.bordered)
                    Text(AppLanguage.text("Nếu ứng dụng nhận chỉ gửi ảnh/video, dán link này vào cuộc trò chuyện sau khi gửi.")).font(.caption).foregroundColor(.secondary)
                }.padding()
            }.navigationTitle(AppLanguage.text("Liên kết Maps")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(AppLanguage.text("Xong")) { showLinks = false } } }
        }.presentationDetents([.medium, .large])
    }

    private func toggleSelection(_ record: PhotoRec) {
        if selection.contains(record.id) { selection.remove(record.id) } else { selection.insert(record.id) }
        last = record
    }

    private func deleteSingle(_ record: PhotoRec) {
        do {
            _ = try CameraModel.deleteRecords([record])
            records = CameraModel.loadRecs().sorted { $0.time > $1.time }
            selection.remove(record.id)
            if last?.id == record.id { last = nil }
        } catch {
            records = CameraModel.loadRecs().sorted { $0.time > $1.time }
            selection = selection.intersection(Set(records.map(\.id)))
            message = AppLanguage.text("Không thể xóa một số tệp.")
        }
    }

    private func deleteSelected() {
        guard !preparing, !chosen.isEmpty else { return }

        let selected = chosen

        do {
            let count = try CameraModel.deleteRecords(selected)

            records = CameraModel.loadRecs()
                .sorted { $0.time > $1.time }

            selection.removeAll()
            last = nil

            message = AppLanguage.text("Đã xóa") + " \(count)"
        } catch {
            records = CameraModel.loadRecs()
                .sorted { $0.time > $1.time }

            selection = selection.intersection(
                Set(records.map(\.id))
            )

            message = AppLanguage.text("Không thể xóa một số tệp.")
        }
    }
    private func prepareShare() {
        guard !preparing, !chosen.isEmpty else { return }
        // Freeze selection and links before any asynchronous work or sheet presentation.
        let selected = chosen
        let linkText = model.batchText(selected)
        preparing = true
        Task { @MainActor in
            let files = selected.map { CameraModel.photosDir.appendingPathComponent($0.file) }
            let valid = await Task.detached(priority: .userInitiated) {
                files.allSatisfy { url in
                    guard FileManager.default.isReadableFile(atPath: url.path),
                          let values = try? url.resourceValues(forKeys: [.fileSizeKey]) else { return false }
                    return (values.fileSize ?? 0) > 0
                }
            }.value
            preparing = false
            guard valid else { message = AppLanguage.text("Một tệp đã chọn không còn đọc được. Hãy bỏ chọn tệp đó rồi thử lại."); return }
            UIPasteboard.general.string = linkText
            request = ShareRequest(files: files, links: linkText)
        }
    }
}

private struct MediaViewerView: View {
    @Environment(\.dismiss) private var dismiss
    let records: [PhotoRec]
    let model: CameraModel
    @Binding var selection: Set<String>
    let onDelete: (PhotoRec) -> Void

    @State private var currentID: String
    @State private var shareRequest: ShareRequest?
    @State private var confirmDelete = false
    @State private var alertMessage: String?
    private let accent = Color(red: 0, green: 0.58, blue: 0.95)

    init(records: [PhotoRec], initialID: String, model: CameraModel, selection: Binding<Set<String>>, onDelete: @escaping (PhotoRec) -> Void) {
        self.records = records
        self.model = model
        self._selection = selection
        self.onDelete = onDelete
        self._currentID = State(initialValue: initialID)
    }

    private var currentIndex: Int? { records.firstIndex { $0.id == currentID } }
    private var currentRecord: PhotoRec? { currentIndex.map { records[$0] } }
    private var currentLinks: String { currentRecord.map { model.batchText([$0]) } ?? "" }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd/MM/yyyy HH:mm"
        return f
    }()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if records.isEmpty {
                VStack(spacing: 12) {
                    Text(AppLanguage.text("Chưa có ảnh/video. Hãy chụp hoặc quay trước."))
                        .foregroundColor(.white.opacity(0.8))
                    Button(AppLanguage.text("Đóng")) { dismiss() }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                TabView(selection: $currentID) {
                    ForEach(records) { record in
                        let url = CameraModel.photosDir.appendingPathComponent(record.file)
                        Group {
                            if record.video == true {
                                MediaVideoPlayerView(url: url, isActive: currentID == record.id)
                            } else {
                                ZoomablePhotoView(url: url)
                            }
                        }
                        .tag(record.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
        }
        .safeAreaInset(edge: .top) { topBar }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .onChange(of: records.map(\.id)) { newIDs in
            if newIDs.isEmpty {
                dismiss()
            } else if !newIDs.contains(currentID), let first = newIDs.first {
                currentID = first
            }
        }
        .confirmationDialog(
            AppLanguage.text("Xóa ảnh/video"),
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button(AppLanguage.text("Xóa"), role: .destructive) {
                guard let rec = currentRecord else { return }
                let idx = currentIndex ?? 0
                let remaining = records.filter { $0.id != rec.id }
                if let next = remaining.indices.contains(idx) ? remaining[idx] : remaining.last {
                    currentID = next.id
                }
                onDelete(rec)
                if remaining.isEmpty { dismiss() }
            }
            Button(AppLanguage.text("Hủy"), role: .cancel) {}
        } message: {
            Text(AppLanguage.text("Xóa ảnh/video này khỏi Camera HT?"))
        }
        .sheet(item: $shareRequest) { payload in ShareSheet(items: payload.items) }
        .alert(AppLanguage.text("Xem ảnh/video"), isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button(AppLanguage.text("Đóng"), role: .cancel) { alertMessage = nil }
        } message: { Text(alertMessage ?? "") }
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Label(AppLanguage.text("Đóng"), systemImage: "xmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.white.opacity(0.16)))
            }
            Spacer()
            if let rec = currentRecord, let idx = currentIndex {
                VStack(spacing: 2) {
                    Text("\(idx + 1) / \(records.count)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                    Text(Self.timeFormatter.string(from: rec.time))
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.75))
                }
            }
            Spacer()
            if let rec = currentRecord {
                let isSelected = selection.contains(rec.id)
                Button {
                    if isSelected { selection.remove(rec.id) } else { selection.insert(rec.id) }
                } label: {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundColor(isSelected ? accent : .white)
                        .padding(6)
                }
                .accessibilityLabel(isSelected ? AppLanguage.text("Bỏ chọn") : AppLanguage.text("Chọn"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.65))
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button { shareCurrent() } label: {
                Label(AppLanguage.text("Chia sẻ"), systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
            .disabled(currentRecord == nil)

            Button { confirmDelete = true } label: {
                Label(AppLanguage.text("Xóa"), systemImage: "trash")
            }
            .buttonStyle(.bordered)
            .tint(.red)
            .disabled(currentRecord == nil)

            Button {
                guard !currentLinks.isEmpty else { return }
                UIPasteboard.general.string = currentLinks
                alertMessage = AppLanguage.text("Đã chép link Maps")
            } label: {
                Label(AppLanguage.text("Liên kết Maps"), systemImage: "link")
            }
            .buttonStyle(.bordered)
            .tint(.white)
            .disabled(currentLinks.isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.75))
    }

    private func shareCurrent() {
        guard let rec = currentRecord else { return }
        let url = CameraModel.photosDir.appendingPathComponent(rec.file)
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            alertMessage = AppLanguage.text("Không thể đọc tệp ảnh/video này.")
            return
        }
        let linkText = model.batchText([rec])
        if !linkText.isEmpty { UIPasteboard.general.string = linkText }
        shareRequest = ShareRequest(files: [url], links: linkText)
    }
}

private struct ZoomablePhotoView: View {
    let url: URL
    @State private var image: UIImage?
    @State private var loadFailed = false
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let image = image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .scaleEffect(scale)
                        .offset(offset)
                        .gesture(
                            MagnificationGesture()
                                .onChanged { value in
                                    let next = min(max(lastScale * value, 1), 5)
                                    scale = next
                                    if next <= 1.01 { offset = .zero; lastOffset = .zero }
                                }
                                .onEnded { _ in
                                    lastScale = scale
                                    if scale <= 1.01 {
                                        withAnimation(.easeOut(duration: 0.2)) {
                                            scale = 1; lastScale = 1; offset = .zero; lastOffset = .zero
                                        }
                                    }
                                }
                        )
                        .simultaneousGesture(
                            scale > 1.01 ? DragGesture()
                                .onChanged { value in
                                    offset = CGSize(
                                        width: lastOffset.width + value.translation.width,
                                        height: lastOffset.height + value.translation.height
                                    )
                                }
                                .onEnded { _ in lastOffset = offset }
                            : nil
                        )
                        .onTapGesture(count: 2) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                if scale > 1.01 {
                                    scale = 1; lastScale = 1; offset = .zero; lastOffset = .zero
                                } else {
                                    scale = 2.5; lastScale = 2.5
                                }
                            }
                        }
                } else if loadFailed {
                    VStack(spacing: 8) {
                        Image(systemName: "photo")
                            .font(.largeTitle)
                            .foregroundColor(.white.opacity(0.6))
                        Text(AppLanguage.text("Không thể đọc tệp ảnh/video này."))
                            .font(.callout)
                            .foregroundColor(.white.opacity(0.8))
                    }
                } else {
                    ProgressView().tint(.white)
                }
            }
        }
        .task(id: url) {
            scale = 1; lastScale = 1; offset = .zero; lastOffset = .zero; loadFailed = false
            let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return UIImage(data: data)
            }.value
            image = loaded
            if loaded == nil { loadFailed = true }
        }
    }
}

private struct MediaVideoPlayerView: View {
    let url: URL
    let isActive: Bool
    @State private var player: AVPlayer?
    @State private var missing = false

    var body: some View {
        ZStack {
            Color.black
            if let player = player {
                VideoPlayer(player: player)
            } else if missing {
                VStack(spacing: 8) {
                    Image(systemName: "video.slash")
                        .font(.largeTitle)
                        .foregroundColor(.white.opacity(0.6))
                    Text(AppLanguage.text("Không thể đọc tệp ảnh/video này."))
                        .font(.callout)
                        .foregroundColor(.white.opacity(0.8))
                }
            } else {
                ProgressView().tint(.white)
            }
        }
        .onAppear {
            guard FileManager.default.isReadableFile(atPath: url.path) else {
                missing = true
                return
            }
            if player == nil { player = AVPlayer(url: url) }
        }
        .onChange(of: isActive) { active in
            if !active { player?.pause() }
        }
        .onDisappear {
            player?.pause()
        }
    }
}

