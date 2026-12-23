import SwiftUI
import VAUCore
import VAUDesignSystem

enum HomeScore {
    case gpa, conduct

    var route: AppRoute { self == .gpa ? .grades : .disciplineResults }
    var maximum: Double { self == .gpa ? 4 : 100 }

    func title(_ language: AppLanguage) -> String {
        switch self {
        case .gpa: language == .vi ? "GPA tích lũy" : "Cumulative GPA"
        case .conduct: language == .vi ? "Rèn luyện" : "Conduct"
        }
    }
}

struct ScoreReadout: Equatable {
    let value: Double?
    let detail: String
    let caption: String
    var tone: StatusPillTone = .neutral
    var stale = false

    private static func missing(_ language: AppLanguage, loading: Bool, failed: Bool) -> Self {
        let vi = language == .vi
        let detail = if loading {
            vi ? "Đang tải…" : "Loading…"
        } else if failed {
            vi ? "Chưa tải được" : "Unavailable"
        } else {
            vi ? "Chưa có điểm" : "No scores yet"
        }
        return Self(value: nil, detail: detail, caption: vi ? "Xem chi tiết" : "View details")
    }

    static func gpa(_ transcript: AcademicTranscript?, language: AppLanguage,
                    failed: Bool = false, stale: Bool = false) -> Self {
        guard let overview = transcript?.overview,
              overview.cumulativeGPA4.isFinite,
              overview.cumulativeGPA4 > 0 || overview.cumulativeGPA10 > 0 ||
              overview.cumulativeCredits > 0 || overview.debtCredits > 0 ||
              transcript?.semesters.contains(where: { $0.semesterGPA4 != nil }) == true
        else {
            return missing(language, loading: transcript == nil && !failed, failed: failed)
        }
        let vi = language == .vi
        let earned = String(overview.cumulativeCredits)
        let credits = overview.requiredCredits > 0 ? "\(earned)/\(overview.requiredCredits)" : earned
        let percent = overview.requiredCredits > 0
            ? " · \(Int((overview.creditCompletionRatio * 100).rounded()))%" : ""
        let ten = String(format: "%.2f", overview.cumulativeGPA10)
        return Self(value: overview.cumulativeGPA4,
                    detail: (vi ? "\(credits) tín chỉ" : "\(credits) credits") + percent,
                    caption: vi ? "Hệ 10: \(ten)" : "\(ten) / 10",
                    stale: stale || failed)
    }

    static func conduct(_ results: [DisciplineResultItem]?, language: AppLanguage,
                        failed: Bool = false) -> Self {
        guard let latest = results?.first, latest.totalScore.isFinite else {
            return missing(language, loading: results == nil && !failed, failed: failed)
        }
        let rank = DisciplineDateFormat.rankLabel(code: latest.rankCode, name: latest.rankName, language: language)
        let term = latest.semesterName.isEmpty ? (language == .vi ? "Kỳ gần nhất" : "Latest term") : latest.semesterName
        let caption = latest.hasActionableAppealWindow && !failed
            ? (language == .vi ? "Đang mở phúc khảo" : "Appeals open") : term
        return Self(value: latest.totalScore, detail: rank, caption: caption,
                    tone: DisciplineTone.forRank(code: latest.rankCode, score: latest.totalScore),
                    stale: failed)
    }
}

struct HomeScores: View {
    let grades: GradesStore
    let conduct: DisciplineResultsFeed
    let language: AppLanguage
    let visible: Bool
    let transition: Namespace.ID?
    let onSelect: (HomeScore) -> Void

    var body: some View {
        ScoreCards(
            gpa: .gpa(grades.transcript, language: language, failed: grades.refreshFailed, stale: grades.isStale),
            conduct: .conduct(conduct.results, language: language, failed: conduct.failed),
            language: language, visible: visible, transition: transition, onSelect: onSelect
        )
        .task(id: ObjectIdentifier(grades)) {
            await grades.load(forceRefresh: grades.isStale)
        }
        .task(id: ObjectIdentifier(conduct)) {
            _ = try? await conduct.load()
        }
    }
}

struct ScoreCards: View {
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tap = 0
    let gpa: ScoreReadout
    let conduct: ScoreReadout
    let language: AppLanguage
    var visible = true
    var transition: Namespace.ID?
    let onSelect: (HomeScore) -> Void

    var body: some View {
        let stacked = type >= .xxLarge
        Grid(horizontalSpacing: VAUSpacing.sm, verticalSpacing: VAUSpacing.sm) {
            if stacked {
                GridRow { card(.gpa, gpa) }
                GridRow { card(.conduct, conduct) }
            } else {
                GridRow {
                    card(.gpa, gpa)
                    card(.conduct, conduct)
                }
            }
        }
        .vauSensoryFeedback(trigger: tap, style: .selection)
    }

    @ViewBuilder
    private func card(_ score: HomeScore, _ data: ScoreReadout) -> some View {
        let button = Button {
            tap += 1
            onSelect(score)
        } label: {
            ScoreCard(score: score, data: data, language: language, visible: visible)
        }
        .buttonStyle(.obsidianPressable)
        .accessibilityIdentifier(score == .gpa ? "home.gpa" : "home.conduct")
        #if os(iOS)
        if let transition, !reduceMotion {
            button.matchedTransitionSource(id: score.route, in: transition) { source in
                source.clipShape(.rect(cornerRadius: 22))
            }
        } else {
            button
        }
        #else
        button
        #endif
    }
}

private struct ScoreCard: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var pointSize: CGFloat = 36
    let score: HomeScore
    let data: ScoreReadout
    let language: AppLanguage
    let visible: Bool

    private var number: String {
        guard let value = data.value else { return "—" }
        return score == .gpa ? String(format: "%.2f", value) : DisciplineDateFormat.formatScore(value)
    }

    var body: some View {
        let title = score.title(language)
        let maxText = String(Int(score.maximum))
        let caption = data.stale ? (language == .vi ? "Dữ liệu đã lưu" : "Saved data") : data.caption
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                VAUIcon(score.route.navigationSymbol)
                    .symbolVariant(.fill)
                    .font(.body)
                    .frame(width: 22, height: 22)
                    .foregroundStyle(palette.accentBlue)
                ViewThatFits(in: .horizontal) {
                    Text(title).fixedSize()
                    Text(score == .gpa ? (language == .vi ? "GPA" : "CGPA") : title)
                        .lineLimit(1).minimumScaleFactor(0.78)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.primaryInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                VAUIcon.disclosure
            }
            HStack(alignment: .lastTextBaseline, spacing: 5) {
                Text(visible ? number : "—")
                    .font(.system(size: min(pointSize, 60), weight: .semibold, design: .rounded))
                    .monospacedDigit().tracking(-1)
                    .foregroundStyle(palette.primaryInk)
                    .contentTransition(reduceMotion ? .opacity : .numericText())
                Text("/ \(maxText)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.secondaryInk)
            }
            .lineLimit(1).minimumScaleFactor(0.65)
            .animation(reduceMotion ? nil : VAUAnimation.smooth, value: visible ? data.value : nil)

            ScoreScale(fraction: visible ? (data.value ?? 0) / score.maximum : 0)
            VStack(alignment: .leading, spacing: 3) {
                Text(data.detail)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2).minimumScaleFactor(0.84).allowsTightening(true)
                    .foregroundStyle(data.tone == .neutral ? palette.primaryInk : data.tone.foreground(in: palette))
                Text(caption)
                    .font(.footnote)
                    .foregroundStyle(palette.secondaryInk)
            }
            .fixedSize(horizontal: false, vertical: true)
            .animation(reduceMotion ? nil : VAUAnimation.reducedCrossfade, value: data)
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 15)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.surface, in: .rect(cornerRadius: 22))
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([data.value == nil ? nil : "\(number) / \(maxText)", data.detail, caption]
            .compactMap { $0 }.joined(separator: ", "))
    }
}

/// Animate only the mask and marker, leaving both scales static.
private struct ScoreScale: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let fraction: Double

    var body: some View {
        let progress = min(1, max(0, fraction))
        RunwayScale()
            .foregroundStyle(palette.tertiaryInk.opacity(0.38))
            .overlay {
                RunwayScale()
                    .foregroundStyle(palette.accentBlue)
                    .mask { Rectangle().scaleEffect(x: progress, anchor: .leading) }
            }
            .overlay {
                GeometryReader { proxy in
                    Capsule()
                        .fill(palette.accentBlue)
                        .frame(width: 3, height: 16)
                        .offset(x: (proxy.size.width - 3) * progress, y: -3)
                        .opacity(progress > 0 ? 1 : 0)
                }
            }
            .frame(height: 10)
            .padding(.vertical, 3)
            .animation(reduceMotion ? nil : .smooth(duration: 0.68), value: progress)
            .accessibilityHidden(true)
    }
}
