#if os(iOS)
import SwiftUI
import SwiftData

/// Today's photo and a line. Saved as a check-in, so it shows in Month and in the journal.
struct OnePhotoPage: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \JournalEntry.date, order: .reverse) private var entries: [JournalEntry]
    @State private var photo: Data?
    @State private var caption = ""
    @State private var editing: JournalEntry?
    @State private var confirmDelete = false
    @State private var toast: OneToast?

    init() {}

    private var today: JournalEntry? {
        entries.first { Calendar.current.isDateInToday($0.date) }
    }

    private var words: String { caption.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let entry = today
        OnePage("Today’s photo", fill: Palette.spotButtonInk) {
            if let entry { kept(entry) } else { draft }
        } action: {
            if entry == nil { saveButton }
        }
        .oneToast($toast)
        .sheet(item: $editing) { entry in CheckInSheet(entry: entry) }
        .confirmationDialog("Delete today’s photo and line?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                // The Undo from saving would delete it a second time.
                toast = nil
                if let entry { context.delete(entry) }
            }
        }
    }

    // MARK: A new one

    @ViewBuilder
    private var draft: some View {
        if let photo {
            large(photo)
            HStack {
                Spacer(minLength: 0)
                OneQuietButton("Pick another") { withAnimation(.snappy) { self.photo = nil } }
                Spacer(minLength: 0)
            }
        } else {
            VStack(spacing: 16) {
                Image(systemName: "camera.fill")
                    .font(.daily(size: 40, weight: .semibold))
                    .foregroundStyle(Palette.heroOn)
                    .accessibilityHidden(true)
                OneNote("A photo and a line, if you like.")
                PhotoSourceButtons(onPhoto: { data in
                    withAnimation(.snappy) { photo = data }
                })
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 320)
            .background(Palette.heroOn.opacity(0.1), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        }
        captionField
    }

    private var captionField: some View {
        TextField("", text: $caption,
                  prompt: Text("A line about today, if you like").foregroundStyle(Palette.heroOn.opacity(0.65)),
                  axis: .vertical)
            .lineLimit(1...5)
            .font(.daily(size: 20, weight: .semibold))
            .foregroundStyle(Palette.heroOn)
            .tint(Palette.heroOn)
            .padding(16)
            .frame(minHeight: 70, alignment: .top)
            .background(Palette.heroOn.opacity(0.12), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .accessibilityLabel("A line about today")
    }

    private var saveButton: some View {
        let empty = photo == nil && words.isEmpty
        return Button("Save", action: save)
            .buttonStyle(SpotButtonStyle())
            .disabled(empty)
            .opacity(empty ? 0.4 : 1)
    }

    private func save() {
        let picture = photo
        let line = words
        let entry = JournalEntry(photo: picture, caption: line)
        context.insert(entry)
        photo = nil
        caption = ""
        toast = OneToast("Saved") {
            context.delete(entry)
            photo = picture
            caption = line
        }
    }

    // MARK: Already saved

    @ViewBuilder
    private func kept(_ entry: JournalEntry) -> some View {
        if let saved = entry.photo { large(saved) }
        if !entry.caption.isEmpty {
            Text(entry.caption)
                .font(.daily(size: 23, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
        OneNote("Saved at " + OneWeeks.time(entry.date) + ". You’ll see it in Month.")
        HStack(spacing: 8) {
            Button("Edit") {
                // The sheet can delete the check-in, and the Undo from saving would delete it again.
                toast = nil
                editing = entry
            }
            Button("Delete") { confirmDelete = true }
        }
        .buttonStyle(SpotPillStyle(fill: Palette.heroOn.opacity(0.16), ink: Palette.heroOn))
    }

    private func large(_ photo: Data) -> some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        return Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 400)
            .overlay { PhotoThumbnail(data: photo, maxPixel: 1400) }
            .clipShape(shape)
            .accessibilityElement()
            .accessibilityLabel("Today’s photo")
            .accessibilityAddTraits(.isImage)
    }
}
#endif
