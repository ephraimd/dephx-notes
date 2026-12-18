import DephxKit
import SwiftUI
import UIKit

/// Responsive 3-size Preaching Assistant overlay over the writing page:
/// - `.minimized`: small floating corner pill showing live listening status and active verse
/// - `.floating`: floating card on wide windows (top-right, draggable), adapting to a compact
///   bottom card on narrow Split View / Slide Over windows (< 760pt)
/// - `.expanded`: full writing-area pulpit view with larger readable text and one-tap shrink back
///
/// Sits as a sibling overlay over `CanvasView` so touches outside the pill/card go straight to
/// the Apple Pencil canvas with zero delay.
struct PreachingAssistantOverlay: View {
    @Bindable var session: PreachingSession
    var toolPaletteVisible: Bool = true
    let onReturnFocus: () -> Void

    @AppStorage(Preferences.themeKey) private var theme = AppTheme.standard
    @State private var translationPickerReference: String?
    @State private var dragOffset: CGSize = .zero

    private static let compactBreakpoint: CGFloat = 760

    var body: some View {
        GeometryReader { geo in
            let isCompact = geo.size.width < Self.compactBreakpoint
            ZStack(alignment: alignment(isCompact: isCompact)) {
                switch session.mode {
                case .hidden:
                    EmptyView()
                case .minimized:
                    minimizedPill
                        .padding(.trailing, 18)
                        .padding(.bottom, toolPaletteVisible ? 104 : 22)
                case .floating:
                    floatingCard(in: geo.size, isCompact: isCompact)
                case .expanded:
                    expandedFullView(in: geo.size, isCompact: isCompact)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment(isCompact: isCompact))
        }
        .tint(theme.accent)
        .sheet(isPresented: $session.showingSettings, onDismiss: onReturnFocus) {
            NavigationStack {
                PreachingSettingsView(session: session, showsDoneButton: true, onDone: onReturnFocus)
            }
            .tint(theme.accent)
        }
        .sheet(item: $session.bibleGatewayTarget, onDismiss: onReturnFocus) { target in
            if let url = target.url {
                BibleGatewaySheet(url: url, tintColor: UIColor(theme.accent))
                    .ignoresSafeArea()
            }
        }
        .sheet(item: Binding(
            get: { translationPickerReference.map(VerseSelection.init) },
            set: { translationPickerReference = $0?.reference }
        ), onDismiss: onReturnFocus) { selection in
            TranslationPickerSheet(reference: selection.reference) { translation in
                session.openTranslation(translation, for: selection.reference)
            }
            .tint(theme.accent)
        }
    }

    private func alignment(isCompact: Bool) -> Alignment {
        switch session.mode {
        case .hidden, .minimized:
            return .bottomTrailing
        case .floating:
            return isCompact ? .bottom : .topTrailing
        case .expanded:
            return .center
        }
    }

    // MARK: - Minimized Corner Pill

    private var minimizedPill: some View {
        HStack(spacing: 8) {
            Button {
                session.mode = .floating
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(session.isListening ? Color.green : Color.secondary.opacity(0.6))
                        .frame(width: 9, height: 9)
                    Text(session.activePrimaryVerse?.reference ?? (session.isListening ? "Listening" : "Assistant"))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if session.queuedInsight != nil {
                        Text("New")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.tint.opacity(0.2), in: Capsule())
                    }
                }
                .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)

            Divider().frame(height: 18)

            Button {
                session.toggleListening()
            } label: {
                Image(systemName: session.isListening ? "pause.fill" : "mic.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(session.isListening ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(session.isListening ? "Pause listening" : "Start listening")
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.accent.opacity(session.isListening ? 0.65 : 0.25), lineWidth: 1.5))
        .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
    }

    // MARK: - Floating Card (Regular) & Compact Bottom Card (Narrow Split View)

    private func floatingCard(in container: CGSize, isCompact: Bool) -> some View {
        let bottomClearance: CGFloat = toolPaletteVisible ? 108 : 16
        let cardWidth: CGFloat = isCompact
            ? max(280, container.width - 16)
            : min(400, max(320, container.width * 0.44))
        let cardMaxHeight: CGFloat = isCompact
            ? min(max(260, (container.height - bottomClearance) * 0.62), 460)
            : max(300, container.height - bottomClearance - 20)
        let clampedOffset = isCompact ? .zero : clampDrag(dragOffset, cardWidth: cardWidth, container: container)

        return cardContainer(expanded: false, isCompact: isCompact)
            .frame(width: cardWidth)
            .frame(maxHeight: cardMaxHeight)
            .background(Color(.systemBackground).opacity(0.97), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(theme.accent.opacity(0.32), lineWidth: 1))
            .shadow(color: .black.opacity(0.16), radius: 18, y: 8)
            .padding(isCompact ? EdgeInsets(top: 0, leading: 8, bottom: bottomClearance, trailing: 8)
                               : EdgeInsets(top: 12, leading: 14, bottom: bottomClearance, trailing: 14))
            .offset(clampedOffset)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        guard !isCompact else { return }
                        dragOffset = CGSize(
                            width: clampedOffset.width + value.translation.width * 0.35,
                            height: clampedOffset.height + value.translation.height * 0.35
                        )
                    }
            )
    }

    private func clampDrag(_ offset: CGSize, cardWidth: CGFloat, container: CGSize) -> CGSize {
        let minX = -(container.width - cardWidth - 28)
        let maxY = max(0, container.height * 0.35)
        return CGSize(
            width: min(0, max(minX, offset.width)),
            height: min(maxY, max(0, offset.height))
        )
    }

    // MARK: - Expanded Full-Page Pulpit View

    private func expandedFullView(in container: CGSize, isCompact: Bool) -> some View {
        cardContainer(expanded: true, isCompact: isCompact)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: isCompact ? 16 : 22))
            .overlay(RoundedRectangle(cornerRadius: isCompact ? 16 : 22).strokeBorder(Color(.separator).opacity(0.6)))
            .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
            .padding(isCompact ? 6 : 14)
    }

    // MARK: - Shared Card Interior

    private func cardContainer(expanded: Bool, isCompact: Bool) -> some View {
        VStack(spacing: 0) {
            headerBar(expanded: expanded, isCompact: isCompact)
            Divider()
            statusBanner
            ScrollView {
                VStack(alignment: .leading, spacing: expanded ? 18 : 14) {
                    if let insight = session.currentInsight {
                        insightContent(insight, expanded: expanded, isCompact: isCompact)
                    } else {
                        emptyPrompt(expanded: expanded)
                    }
                }
                .padding(expanded ? 22 : 14)
            }
            if !session.history.isEmpty {
                Divider()
                historyStrip
            }
        }
    }

    // MARK: - Header Bar (Explicit Pause/Listen + Hold + Expand/Shrink + Settings + Minimize)

    private func headerBar(expanded: Bool, isCompact: Bool) -> some View {
        HStack(spacing: isCompact ? 6 : 8) {
            // Explicit Pause / Listen button: stops or starts the microphone completely.
            Button {
                session.toggleListening()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: session.isListening ? "pause.fill" : "mic.fill")
                        .font(.caption.weight(.bold))
                    Text(session.isListening ? "Pause" : "Listen")
                        .font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(session.isListening ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.secondarySystemFill)),
                            in: Capsule())
                .foregroundStyle(session.isListening ? Color.white : Color.primary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(session.isListening ? "Pause listening" : "Start listening")

            // Separate Hold button: keeps listening quietly while locking the current card on screen.
            Button {
                session.toggleHold()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: session.isHeld ? "pin.fill" : "pin")
                        .font(.caption)
                    Text(session.isHeld ? "Held" : "Hold")
                        .font(.subheadline.weight(.medium))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(session.isHeld ? Color.orange.opacity(0.18) : Color(.secondarySystemFill), in: Capsule())
                .foregroundStyle(session.isHeld ? Color.orange : Color.primary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(session.isHeld ? "Release hold" : "Hold current verse")

            if session.isThinking {
                ProgressView()
                    .controlSize(.small)
                    .padding(.leading, 2)
            }

            Spacer(minLength: 4)

            // Expand to full writing area / Shrink back to floating card.
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    session.toggleExpanded()
                }
            } label: {
                Image(systemName: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .font(.subheadline)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel(expanded ? "Shrink to floating card" : "Expand to full page")

            Button {
                session.showingSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.subheadline)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Preaching Assistant settings")

            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    session.minimize()
                }
            } label: {
                Image(systemName: "minus")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Minimize to floating icon")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    // MARK: - Calm Status Strip

    @ViewBuilder
    private var statusBanner: some View {
        if let queued = session.queuedInsight {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.tint)
                Text("New match ready: \(queued.headlineReference)")
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Spacer()
                Button("Show now") { session.applyQueuedInsight() }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(theme.accent.opacity(0.10))
            Divider()
        } else if let note = session.statusNote {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(.orange)
                Text(note)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if session.needsMicrophoneSettings {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else if session.needsAPIKey {
                    Button("Add Key") { session.showingSettings = true }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.orange.opacity(0.10))
            Divider()
        }
    }

    // MARK: - Insight Body (Single and Multiple Primary Verses)

    @ViewBuilder
    private func insightContent(_ insight: ScriptureInsight, expanded: Bool, isCompact: Bool) -> some View {
        if !insight.triggeredBy.isEmpty || !insight.theologicalPoint.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Heard in your sermon")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tint)
                    .textCase(.uppercase)
                if !insight.triggeredBy.isEmpty {
                    Text("\"\(insight.triggeredBy)\"")
                        .font(expanded ? .subheadline.italic() : .caption.italic())
                        .foregroundStyle(.primary.opacity(0.84))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !insight.theologicalPoint.isEmpty {
                    Text(insight.theologicalPoint)
                        .font(expanded ? .caption : .caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }

        if expanded && !isCompact && insight.primaryVerses.count > 1 {
            // In full-page pulpit mode on a wide screen, show all main verses together clearly.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 18, alignment: .top)],
                      alignment: .leading, spacing: 18) {
                ForEach(Array(insight.primaryVerses.enumerated()), id: \.element.id) { idx, primary in
                    primaryVerseColumn(primary, indexBadge: "\(idx + 1) of \(insight.primaryVerses.count)", expanded: true)
                }
            }
        } else {
            // In floating card (or narrow expanded view), show clean tabs only when 2 or 3 main verses exist.
            if insight.primaryVerses.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(insight.primaryVerses.enumerated()), id: \.element.id) { idx, primary in
                            let selected = idx == min(session.selectedPrimaryIndex, insight.primaryVerses.count - 1)
                            Button {
                                session.selectedPrimaryIndex = idx
                            } label: {
                                Text("\(idx + 1). \(primary.reference)")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.secondarySystemFill)),
                                                in: Capsule())
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if let primary = session.activePrimaryVerse {
                primaryVerseColumn(primary, indexBadge: nil, expanded: expanded)
            }
        }
    }

    private func primaryVerseColumn(_ primary: PrimaryVerseAnalysis, indexBadge: String?, expanded: Bool) -> some View {
        VStack(alignment: .leading, spacing: expanded ? 14 : 12) {
            // Primary Scripture Card
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(indexBadge.map { "Primary Scripture (\($0))" } ?? "Primary Scripture")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tint)
                            .textCase(.uppercase)
                        Text(primary.reference)
                            .font(expanded ? .title3.bold() : .headline)
                            .foregroundStyle(.primary)
                    }
                    Spacer(minLength: 4)
                    translationButton(for: primary.reference)
                }

                Text(primary.text)
                    .font(expanded ? .title3 : .body)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                if !primary.why.isEmpty {
                    Divider()
                    Text(primary.why)
                        .font(expanded ? .subheadline : .caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(expanded ? 16 : 13)
            .background(Color(.secondarySystemBackground).opacity(0.75), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.accent.opacity(0.32), lineWidth: 1))

            // Prophetic Root Card
            if session.includePropheticAngle, let prophetic = primary.propheticAngle {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Prophetic Root")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tint)
                                .textCase(.uppercase)
                            Text(prophetic.reference)
                                .font(expanded ? .headline : .subheadline.weight(.bold))
                        }
                        Spacer(minLength: 4)
                        translationButton(for: prophetic.reference)
                    }

                    Text("\"\(prophetic.text)\"")
                        .font(expanded ? .subheadline.italic() : .caption.italic())
                        .foregroundStyle(.primary.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)

                    Text(prophetic.explanation)
                        .font(expanded ? .body : .subheadline)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(expanded ? 16 : 13)
                .background(theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.accent.opacity(0.22), lineWidth: 1))
            }

            // Supporting Verses ("Comparing Scripture with Scripture")
            if !primary.supportingVerses.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Comparing Scripture with Scripture")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                        .padding(.leading, 2)

                    ForEach(primary.supportingVerses) { sup in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(sup.reference)
                                    .font(expanded ? .headline : .subheadline.weight(.semibold))
                                Spacer(minLength: 4)
                                translationButton(for: sup.reference)
                            }
                            Text(sup.text)
                                .font(expanded ? .body : .subheadline)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                            if !sup.why.isEmpty {
                                Text(sup.why)
                                    .font(expanded ? .subheadline : .caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(expanded ? 14 : 11)
                        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(.separator).opacity(0.5)))
                    }
                }
            }
        }
    }

    private func translationButton(for reference: String) -> some View {
        Button {
            translationPickerReference = reference
        } label: {
            HStack(spacing: 4) {
                Text("KJV")
                    .font(.caption.weight(.bold))
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(theme.accent.opacity(0.14), in: Capsule())
            .foregroundStyle(.tint)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Choose translation for \(reference)")
    }

    // MARK: - Empty Ready State

    private func emptyPrompt(expanded: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(session.isListening ? "Listening for Scripture" : "Preaching Assistant",
                  systemImage: session.isListening ? "waveform" : "text.book.closed")
                .font(expanded ? .title3.bold() : .headline)
                .foregroundStyle(.tint)

            Text(session.isListening
                 ? "Speak naturally as you preach. Matching verses, context, and prophetic roots will appear here as you teach. Audience remarks and background music are ignored."
                 : "Tap Listen when you are ready to preach. You can pause at any time so nothing is listened to, and no audio is ever saved.")
                .font(expanded ? .body : .subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if !session.hasKey {
                Button("Add OpenAI Key in Settings") {
                    session.showingSettings = true
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(expanded ? 20 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Recent History Strip

    private var historyStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Text("Recent")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(session.history) { item in
                    let active = item.id == session.currentInsight?.id
                    Button {
                        session.selectFromHistory(item)
                    } label: {
                        Text(item.headlineReference)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(active ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.secondarySystemFill)),
                                        in: Capsule())
                            .foregroundStyle(active ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
    }
}

private struct VerseSelection: Identifiable {
    let reference: String
    var id: String { reference }
}
