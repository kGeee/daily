import SwiftUI
import SwiftData
import AVKit

/// Add or edit a photo check-in.
struct CheckInSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    let entry: JournalEntry?

    @State private var photo: Data?
    /// A short clip; `photo` then holds a still from it.
    @State private var video: Data?
    @State private var player: AVPlayer?
    @State private var caption: String
    @State private var mood: Mood?
    @State private var date: Date
    @State private var confirmDelete = false
    @State private var shareCard: Image?
    @State private var videoFile: URL?

    init(entry: JournalEntry? = nil, photo: Data? = nil) {
        self.entry = entry
        _photo = State(initialValue: entry?.photo ?? photo)
        _caption = State(initialValue: entry?.caption ?? "")
        _mood = State(initialValue: entry?.mood)
        _date = State(initialValue: entry?.date ?? Date())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    photoArea
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel(text: "How's it going?")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Mood.allCases) { m in
                                    ChoiceChip(title: m.title, symbol: m.symbol, isOn: mood == m, tint: m.color) {
                                        withAnimation(.snappy) { mood = mood == m ? nil : m }
                                    }
                                }
                            }
                        }
                        Rectangle().fill(Palette.line).frame(height: 1)
                        TextField("A line about today (optional)", text: $caption, axis: .vertical)
                            .lineLimit(2...6)
                            .foregroundStyle(Palette.ink)
                    }
                    .padding(16)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                    DatePicker("When", selection: $date)
                        .padding(.horizontal, 16)
                        .frame(height: 54)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                    if entry != nil {
                        DetailDeleteButton(title: "Delete check-in") { confirmDelete = true }
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle(entry == nil ? "Check-in · " + date.formatted(date: .omitted, time: .shortened) : "Check-in")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(photo == nil && caption.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if photo != nil || !caption.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        shareMenu
                    }
                }
            }
            .onAppear(perform: loadVideo)
            .onDisappear { player?.pause() }
            .confirmationDialog("Delete this check-in?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let entry { context.delete(entry) }
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder
    private var photoArea: some View {
        if let player {
            VideoPlayer(player: player)
                .frame(height: 420)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Menu {
                        Button("Remove video", systemImage: "trash", role: .destructive) {
                            withAnimation { clearMedia() }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.daily(size: 15, weight: .bold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 36, height: 36)
                            .background(Palette.card.opacity(0.92), in: Circle())
                    }
                    .padding(12)
                }
        } else if let photo {
            PhotoThumbnail(data: photo, maxPixel: 1400)
                .frame(height: 340)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    Menu {
                        Button("Remove photo", systemImage: "trash", role: .destructive) {
                            withAnimation { clearMedia() }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.daily(size: 15, weight: .bold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 36, height: 36)
                            .background(Palette.card.opacity(0.92), in: Circle())
                    }
                    .padding(12)
                }
        } else {
            VStack(spacing: 14) {
                Image(systemName: "camera.fill")
                    .font(.daily(size: 28, weight: .semibold))
                    .foregroundStyle(Palette.focus)
                    .frame(width: 64, height: 64)
                    .background(Palette.focusTint, in: Circle())
                Text("Snap a photo or a short clip (up to 30 seconds)")
                    .font(.daily(.subheadline).weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
                PhotoSourceButtons(tint: Palette.focus, onPhoto: { data in
                    withAnimation(.snappy) { photo = data }
                    renderCard()
                }, onVideo: { clip, still in
                    withAnimation(.snappy) {
                        video = clip
                        photo = still
                    }
                    loadVideo()
                    renderCard()
                })
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 260)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    // MARK: Video and sharing

    /// Shows the saved clip (or the one just added) in a player.
    private func loadVideo() {
        if video == nil, let entry, entry.hasVideo { video = entry.video }
        guard let video, let url = VideoTools.file(for: video, name: "Daily check-in") else {
            player = nil
            videoFile = nil
            return
        }
        videoFile = url
        player = AVPlayer(url: url)
        renderCard()
    }

    private func clearMedia() {
        player?.pause()
        player = nil
        video = nil
        videoFile = nil
        photo = nil
        shareCard = nil
    }

    private func renderCard() {
        let still = photo.flatMap { ImageTools.cgImage(from: $0, maxDimension: 1920) }
        shareCard = ShareCard.render(JournalShareCard(photo: still, caption: caption.trimmingCharacters(in: .whitespaces),
                                                      date: date, mood: mood, isVideo: video != nil))
    }

    private var shareMenu: some View {
        Menu {
            if let shareCard {
                ShareLink(item: shareCard, preview: SharePreview("Check-in", image: shareCard)) {
                    Label("Share as a story card", systemImage: "rectangle.portrait")
                }
            }
            if let videoFile {
                ShareLink(item: videoFile) {
                    Label("Share the video", systemImage: "video")
                }
            } else if let photo, let cg = ImageTools.cgImage(from: photo) {
                let image = Image(decorative: cg, scale: 1)
                ShareLink(item: image, preview: SharePreview("Photo", image: image)) {
                    Label("Share the photo", systemImage: "photo")
                }
            }
        } label: {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        .onAppear { if shareCard == nil { renderCard() } }
        .onChange(of: mood) { _, _ in renderCard() }
    }

    private func save() {
        let text = caption.trimmingCharacters(in: .whitespaces)
        player?.pause()
        if let entry {
            entry.photo = photo
            entry.setVideo(video)
            entry.caption = text
            entry.moodRaw = mood?.rawValue ?? ""
            entry.date = date
        } else {
            let new = JournalEntry(date: date, photo: photo, caption: text, mood: mood)
            new.setVideo(video)
            context.insert(new)
        }
        dismiss()
    }
}

/// Today's prompt to check in, plus this week's photos.
struct CheckInCard: View {
    let entries: [JournalEntry]
    let meals: [FoodEntry]
    let now: Date
    var onOpenJournal: () -> Void
    var onPhoto: (Data) -> Void

    init(entries: [JournalEntry], meals: [FoodEntry], now: Date,
         onOpenJournal: @escaping () -> Void, onPhoto: @escaping (Data) -> Void) {
        self.entries = entries
        self.meals = meals
        self.now = now
        self.onOpenJournal = onOpenJournal
        self.onPhoto = onPhoto
    }

    private var weekItems: [JournalItem] {
        guard let week = Calendar.current.dateInterval(of: .weekOfYear, for: now) else { return [] }
        return JournalItem.days(entries: entries.filter { week.contains($0.date) },
                                meals: meals.filter { week.contains($0.date) })
            .flatMap(\.items).filter { $0.photo != nil }
    }

    var body: some View {
        let prompt = CheckIn.shouldPrompt(at: now, entries: entries)
        let photos = weekItems
        if prompt || !photos.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if prompt {
                    HStack(spacing: 12) {
                        Image(systemName: "camera.fill")
                            .font(.daily(size: 18, weight: .semibold))
                            .foregroundStyle(Palette.focus)
                            .frame(width: 44, height: 44)
                            .background(Palette.focusTint, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Midday check-in")
                                .font(.daily(.headline))
                                .foregroundStyle(Palette.ink)
                            Text("How's today going? Snap whatever's in front of you.")
                                .font(.daily(.caption))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    PhotoSourceButtons(tint: Palette.focus, onPhoto: onPhoto)
                }
                if !photos.isEmpty {
                    if prompt { Rectangle().fill(Palette.line).frame(height: 1) }
                    Button(action: onOpenJournal) {
                        HStack {
                            SectionLabel(text: "This week")
                            Spacer()
                            Text("Journal")
                                .font(.daily(.subheadline).weight(.bold))
                                .foregroundStyle(Palette.commuteText)
                            Image(systemName: "chevron.right")
                                .font(.daily(.caption).weight(.bold))
                                .foregroundStyle(Palette.commuteText)
                        }
                    }
                    .buttonStyle(.plain)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(photos.prefix(12)) { item in
                                if let data = item.photo {
                                    Button(action: onOpenJournal) {
                                        PhotoThumbnail(data: data, maxPixel: 200)
                                            .frame(width: 62, height: 62)
                                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                            .overlay(alignment: .bottomLeading) {
                                                Text(item.date.formatted(.dateTime.weekday(.abbreviated)))
                                                    .font(.daily(size: 10, weight: .bold))
                                                    .foregroundStyle(Palette.onAccent)
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 2)
                                                    .background(Palette.ink.opacity(0.55), in: Capsule())
                                                    .padding(4)
                                            }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .card()
        }
    }
}

/// Every check-in and meal photo, by day.
struct JournalView: View {
    enum Layout: String, CaseIterable { case feed = "Feed", grid = "Grid" }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    @Query(sort: \JournalEntry.date, order: .reverse) private var entries: [JournalEntry]
    @Query(sort: \FoodEntry.date, order: .reverse) private var meals: [FoodEntry]
    @Query private var restaurants: [Restaurant]

    @State private var layout: Layout = .feed
    @State private var editing: JournalEntry?
    @State private var newPhoto: PhotoDraft?
    @State private var editingMeal: LogDraft?

    struct PhotoDraft: Identifiable {
        let id = UUID()
        let data: Data?
    }

    var body: some View {
        let days = JournalItem.days(entries: entries, meals: meals)
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    header
                    if days.isEmpty {
                        emptyState
                    } else {
                        weekStrip
                        PillSegment(Layout.allCases, selection: $layout) { $0.rawValue }
                        if layout == .feed {
                            ForEach(days, id: \.day) { day in
                                daySection(day.day, items: day.items)
                            }
                        } else {
                            grid(days.flatMap(\.items).filter { $0.photo != nil })
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
            }
            .background(Palette.bg.ignoresSafeArea())
            .toolbar {
                // Only when it was opened from Today; as a tab there's nothing to close.
                // Leading, so it never stacks over the Check in button on the right.
                if isPresented {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
        .sheet(item: $editing) { e in CheckInSheet(entry: e) }
        .sheet(item: $newPhoto) { draft in CheckInSheet(photo: draft.data) }
        .sheet(item: $editingMeal) { d in LogMealSheet(draft: d) }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .bottom) {
            ScreenHeader(eyebrow: Date().formatted(.dateTime.month(.wide).year()), title: "Journal")
            Spacer()
            Button {
                newPhoto = PhotoDraft(data: nil)
            } label: {
                Label("Check in", systemImage: "camera.fill")
                    .font(.daily(.subheadline).weight(.bold))
                    .foregroundStyle(Palette.onAccent)
                    .padding(.horizontal, 16)
                    .frame(height: 40)
                    .background(Palette.ink, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    /// Seven little circles: a photo-filled ring for days with photos, the mood color otherwise.
    private var weekStrip: some View {
        let week = JournalWeekDay.lastSeven(entries: entries, meals: meals)
        let checkIns = week.reduce(0) { $0 + $1.checkIns }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: "Last 7 days")
                Spacer()
                Text(checkIns == 1 ? "1 check-in" : "\(checkIns) check-ins")
                    .font(.daily(.caption).weight(.bold))
                    .foregroundStyle(Palette.muted)
            }
            HStack(spacing: 0) {
                ForEach(week) { d in
                    VStack(spacing: 6) {
                        ZStack {
                            Circle()
                                .fill(d.mood?.color.opacity(0.18) ?? Palette.circle)
                            if let mood = d.mood {
                                Image(systemName: mood.symbol)
                                    .font(.daily(size: 13, weight: .semibold))
                                    .foregroundStyle(mood.color)
                            } else if d.photoCount > 0 {
                                Image(systemName: "photo")
                                    .font(.daily(size: 12, weight: .semibold))
                                    .foregroundStyle(Palette.muted)
                            }
                        }
                        .frame(width: 34, height: 34)
                        .overlay {
                            if d.photoCount > 0 {
                                Circle().strokeBorder(Palette.focus, lineWidth: 2)
                            }
                        }
                        Text(d.day.formatted(.dateTime.weekday(.narrow)))
                            .font(.daily(.caption2).weight(.bold))
                            .foregroundStyle(Calendar.current.isDateInToday(d.day) ? Palette.ink : Palette.faint)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .card()
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.on.rectangle")
                .font(.daily(size: 30, weight: .semibold))
                .foregroundStyle(Palette.focus)
                .frame(width: 66, height: 66)
                .background(Palette.focusTint, in: Circle())
            Text("Your days, in photos")
                .font(.daily(.headline))
                .foregroundStyle(Palette.ink)
            Text("Check in around midday with whatever's in front of you. Meal photos show up here too.")
                .font(.daily(.subheadline))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
            DetailPrimaryButton(title: "First check-in", symbol: "camera.fill", fill: Palette.focus) {
                newPhoto = PhotoDraft(data: nil)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(22)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    // MARK: Feed

    private func daySection(_ day: Date, items: [JournalItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(JournalItem.dayLabel(for: day))
                    .font(.daily(.title3).weight(.heavy))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text(items.count == 1 ? "1 moment" : "\(items.count) moments")
                    .font(.daily(.caption).weight(.semibold))
                    .foregroundStyle(Palette.faint)
            }
            .padding(.top, 6)
            ForEach(items) { item in
                Button { open(item) } label: {
                    if item.photo != nil {
                        photoCard(item)
                    } else {
                        noteCard(item)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Full-width square photo with the time, mood or place, and caption laid over a dark fade.
    private func photoCard(_ item: JournalItem) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let data = item.photo {
                    PhotoThumbnail(data: data, maxPixel: 1200)
                }
            }
            .overlay {
                if item.hasVideo {
                    Image(systemName: "play.fill")
                        .font(.daily(size: 22, weight: .bold))
                        .foregroundStyle(Palette.heroOn)
                        .frame(width: 58, height: 58)
                        .background(Palette.scrim.opacity(0.45), in: Circle())
                }
            }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [Palette.scrim.opacity(0), Palette.scrim.opacity(0.65)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 150)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(item.date.formatted(date: .omitted, time: .shortened))
                            .font(.daily(.caption).weight(.bold))
                            .foregroundStyle(Palette.heroOn.opacity(0.85))
                        tag(item, onPhoto: true)
                    }
                    if !item.caption.isEmpty {
                        Text(item.caption)
                            .font(.daily(.headline))
                            .foregroundStyle(Palette.heroOn)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                }
                .padding(16)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    /// A check-in without a photo: the words, with a stripe in the mood's color.
    private func noteCard(_ item: JournalItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(item.mood?.color ?? Palette.idle)
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(item.date.formatted(date: .omitted, time: .shortened))
                        .font(.daily(.caption).weight(.bold))
                        .foregroundStyle(Palette.muted)
                    tag(item, onPhoto: false)
                }
                Text(item.caption.isEmpty ? "Checked in" : item.caption)
                    .font(.daily(.body).weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder
    private func tag(_ item: JournalItem, onPhoto: Bool) -> some View {
        switch item.kind {
        case .checkIn(let e):
            if let mood = e.mood {
                Label(mood.title, systemImage: mood.symbol)
                    .font(.daily(.caption2).weight(.bold))
                    .foregroundStyle(onPhoto ? Palette.heroOn : mood.color)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(onPhoto ? mood.color.opacity(0.85) : mood.color.opacity(0.14), in: Capsule())
            }
        case .meal(let m):
            let place = m.restaurantID.flatMap { id in restaurants.first { $0.id == id }?.name }
            Label(place ?? m.slot.title, systemImage: "fork.knife")
                .font(.daily(.caption2).weight(.bold))
                .foregroundStyle(onPhoto ? Palette.heroOn : Palette.foodText)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(onPhoto ? Palette.food.opacity(0.85) : Palette.foodTint, in: Capsule())
        }
    }

    // MARK: Grid

    @ViewBuilder
    private func grid(_ items: [JournalItem]) -> some View {
        if items.isEmpty {
            Text("No photos yet. Check-ins without a photo show in Feed.")
                .font(.daily(.subheadline))
                .foregroundStyle(Palette.muted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                ForEach(items) { item in
                    Button { open(item) } label: {
                        // A fixed square that the photo fills and is clipped to, so tiles never overlap.
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .overlay {
                                if let data = item.photo {
                                    PhotoThumbnail(data: data, maxPixel: 360)
                                }
                            }
                            .overlay(alignment: .topTrailing) {
                                if item.hasVideo {
                                    Image(systemName: "play.fill")
                                        .font(.daily(size: 9, weight: .bold))
                                        .foregroundStyle(Palette.heroOn)
                                        .frame(width: 20, height: 20)
                                        .background(Palette.scrim.opacity(0.45), in: Circle())
                                        .padding(5)
                                } else if item.isMeal {
                                    Image(systemName: "fork.knife")
                                        .font(.daily(size: 9, weight: .bold))
                                        .foregroundStyle(Palette.heroOn)
                                        .frame(width: 20, height: 20)
                                        .background(Palette.scrim.opacity(0.45), in: Circle())
                                        .padding(5)
                                } else if let mood = item.mood {
                                    Circle().fill(mood.color).frame(width: 10, height: 10)
                                        .overlay(Circle().strokeBorder(Palette.heroOn, lineWidth: 1.5))
                                        .padding(6)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.caption.isEmpty ? "Photo" : item.caption)
                }
            }
        }
    }

    private func open(_ item: JournalItem) {
        switch item.kind {
        case .checkIn(let e): editing = e
        case .meal(let m):
            editingMeal = LogDraft(slot: m.slot, source: m.source, name: m.name, entry: m, restaurantID: m.restaurantID)
        }
    }
}
