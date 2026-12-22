import SwiftUI
import VAUDesignSystem

@MainActor @Observable
final class ToastQueue {
    struct Notice: Identifiable {
        let id = UUID()
        let message: String
        let failure: Bool
    }

    private(set) var notices = [Notice]()

    func show(_ message: String, failure: Bool = false) {
        notices.removeAll { $0.message == message }
        notices.insert(Notice(message: message, failure: failure), at: 0)
        if notices.count > 3 { notices.removeLast() }
    }

    func dismiss(_ id: UUID) { notices.removeAll { $0.id == id } }
}

extension View {
    func toastStack(_ queue: ToastQueue) -> some View {
        overlay(alignment: .top) { ToastStack(queue: queue) }
    }
}

private struct ToastStack: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    let queue: ToastQueue

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(Array(queue.notices.enumerated()), id: \.element.id) { i, notice in
                HStack(spacing: 11) {
                    Image(systemName: notice.failure ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .symbolRenderingMode(.hierarchical)
                        .font(.title2)
                        .foregroundStyle(notice.failure ? palette.danger : palette.success)
                        .symbolEffect(.bounce, value: reduceMotion ? nil : queue.notices.first?.id)
                    Text(notice.message)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button { queue.dismiss(notice.id) } label: {
                        Image(systemName: "xmark").font(.caption.bold())
                            .frame(width: 42, height: 44).contentShape(Rectangle())
                    }
                    .foregroundStyle(palette.secondaryInk).buttonStyle(.plain)
                    .accessibilityLabel(locale.language.languageCode?.identifier == "vi" ? "Đóng" : "Dismiss")
                }
                .padding(.leading, 16).padding(.trailing, 2).padding(.vertical, 5)
                .opacity(i == 0 ? 1 : 0)
                .frame(height: i == 0 ? nil : 54)
                .background(palette.surface.opacity(0.85), in: .rect(cornerRadius: 24))
                .vauFloatingGlass(in: RoundedRectangle(cornerRadius: 24))
                .scaleEffect(1 - CGFloat(i) * 0.06, anchor: .top)
                .offset(y: CGFloat(i) * 8)
                .zIndex(-Double(i))
                .allowsHitTesting(i == 0)
                .accessibilityHidden(i > 0)
                .gesture(DragGesture(minimumDistance: 10).onEnded { drag in
                    if drag.translation.height < -16 || abs(drag.translation.width) > 50 {
                        queue.dismiss(notice.id)
                    }
                })
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -32))
                    .combined(with: .scale(scale: 0.8, anchor: .top)))
                .task(id: i == 0) {
                    guard i == 0 else { return }
                    try? await Task.sleep(for: .seconds(notice.failure ? 5 : 3.2))
                    if !Task.isCancelled { queue.dismiss(notice.id) }
                }
            }
        }
        .frame(maxWidth: 440)
        .padding(.horizontal, 16).padding(.top, 8)
        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.21), value: queue.notices.map(\.id))
    }
}
