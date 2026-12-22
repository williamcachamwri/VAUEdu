import SwiftUI
import Charts
import VAUCore
import VAUDesignSystem

extension SemesterTranscript {
    // An empty semester is different from a completed semester with all F grades.
    var displayedGPA: (four: Double?, ten: Double?) {
        let weighted = courses.filter { $0.credits > 0 }
        func average(_ maximum: Double, _ get: (CourseGrade) -> Double?) -> Double? {
            var sum = 0.0
            var credits = 0
            for course in weighted {
                guard let value = get(course), (0...maximum).contains(value) else { continue }
                sum += Double(course.credits) * value
                credits += course.credits
            }
            return credits > 0 ? sum / Double(credits) : nil
        }
        let four = semesterGPA4.flatMap { (0...4).contains($0) ? $0 : nil }
            ?? average(4) { $0.score4 ?? $0.parsedLetterGrade?.gradePoint4 }
        let ten = semesterGPA10.flatMap { (0...10).contains($0) ? $0 : nil }
            ?? average(10) { $0.totalScore10 ?? $0.parsedLetterGrade?.representativeScore10 }
        return (four, ten)
    }
}

/// Plot older terms on the left when the transcript arrives newest first.
struct SemesterPlot: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: Int?
    @State private var drawn = false
    let semesters: [SemesterTranscript]
    let language: AppLanguage

    struct Point: Identifiable {
        let id: String
        let name: String
        let gpa: Double
    }

    static func points(_ semesters: [SemesterTranscript]) -> [Point] {
        func order(_ term: SemesterTranscript) -> [Int] {
            let year = term.academicYear.split(whereSeparator: { !$0.isNumber }).first.flatMap { Int($0) }
            let parts = term.semesterName.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            return [year ?? parts.first(where: { $0 >= 1900 }) ?? 0,
                    parts.first(where: { (1...9).contains($0) }) ?? 0]
        }
        return semesters.sorted { order($0).lexicographicallyPrecedes(order($1)) }.compactMap { semester in
            guard let gpa = semester.displayedGPA.four else { return nil }
            return Point(id: semester.id, name: semester.semesterName, gpa: gpa)
        }
    }

    var body: some View {
        let data = Self.points(semesters)
        if !data.isEmpty {
            let active = min(max(0, selection ?? data.count - 1), data.count - 1)
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(data[active].name).font(.footnote.weight(.medium))
                        .foregroundStyle(palette.secondaryInk)
                    Spacer()
                    Text(String(format: "%.2f", data[active].gpa))
                        .font(.headline.monospacedDigit()).foregroundStyle(palette.accentBlue)
                        .contentTransition(reduceMotion ? .opacity : .numericText())
                }
                Group {
                    if data.count == 1 {
                        VStack(spacing: 5) {
                            GeometryReader { frame in
                                let width = max(0, frame.size.width - 12)
                                let filled = width * data[0].gpa / 4
                                ZStack(alignment: .leading) {
                                    Capsule().fill(palette.secondaryInk.opacity(0.15)).frame(height: 4)
                                    Capsule().fill(palette.accentBlue).frame(width: filled + 6, height: 4)
                                    Circle().fill(palette.accentBlue).frame(width: 12).offset(x: filled)
                                }
                            }.frame(height: 12)
                            HStack(spacing: 0) {
                                ForEach(0...4, id: \.self) { i in
                                    if i > 0 { Spacer() }
                                    Text(String(i)).frame(width: 12)
                                }
                            }.font(.caption.monospacedDigit()).foregroundStyle(palette.secondaryInk)
                        }
                        .accessibilityHidden(true)
                    } else {
                        Chart {
                            ForEach(Array(data.enumerated()), id: \.element.id) { index, term in
                                LineMark(x: .value("Semester", index), y: .value("GPA", term.gpa))
                                    .interpolationMethod(.monotone)
                                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                    .foregroundStyle(palette.accentBlue)
                                    .accessibilityHidden(true)
                                PointMark(x: .value("Semester", index), y: .value("GPA", term.gpa))
                                    .symbolSize(index == active ? 95 : 28)
                                    .foregroundStyle(palette.accentBlue)
                                    .accessibilityLabel(term.name)
                                    .accessibilityValue(String(format: "%.2f", term.gpa))
                            }
                            RuleMark(x: .value("Selection", active))
                                .foregroundStyle(palette.accentBlue.opacity(0.35))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                                .accessibilityHidden(true)
                        }
                        .chartXSelection(value: $selection)
                        .chartYScale(domain: 0...4, range: .plotDimension(startPadding: 10, endPadding: 10))
                        .chartXScale(range: .plotDimension(startPadding: 8, endPadding: 8))
                        .chartXAxis(.hidden)
                        .chartYAxis { AxisMarks(position: .leading, values: [0, 2, 4]) { AxisGridLine(); AxisValueLabel() } }
                        .frame(height: 116)
                        .mask(alignment: .leading) { Rectangle().scaleEffect(x: drawn || reduceMotion ? 1 : 0, anchor: .leading) }
                        .animation(reduceMotion ? nil : .smooth(duration: 0.65), value: drawn)
                        .sensoryFeedback(.selection, trigger: active)
                    }
                }
                .onAppear { drawn = true }
            }
        }
    }
}
