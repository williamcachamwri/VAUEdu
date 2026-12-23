import SwiftUI
import VAUCore
import VAUDesignSystem

struct TuitionSummary: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Namespace private var selection
    let overview: TuitionOverview
    let language: AppLanguage
    let now: Date
    @Binding var filter: TuitionLedger.Filter
    var appeared: Bool

    var body: some View {
        let vi = language == .vi
        let total = overview.totalCourseSections
        let paid = overview.paidCourseSectionCount
        let dates = overview.courseSections.compactMap(\.outstandingDeadline)
        let overdue = dates.filter { $0 < now }.count
        let next = dates.filter { $0 >= now }.min()
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                layout {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(vi ? "Học phần đã đóng" : "Paid sections")
                            .font(.subheadline).foregroundStyle(palette.secondaryInk)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(String(paid))
                                .font(.system(size: 46, weight: .semibold, design: .rounded))
                                .contentTransition(.numericText())
                            Text("/ \(total)")
                                .font(.title3.monospacedDigit()).foregroundStyle(palette.secondaryInk)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    if let next {
                        VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 8) {
                            Text(vi ? "Hạn sắp tới" : "Next due")
                                .font(.subheadline).foregroundStyle(palette.secondaryInk)
                            Text(next, format: tuitionDateStyle(language))
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(palette.accentBlue)
                        }.accessibilityElement(children: .combine)
                    }
                }
                if total > 0 {
                    RunwayProgress(appeared || reduceMotion ? CGFloat(paid) / CGFloat(total) : 0, tint: palette.accentBlue)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)
            TicketSeam()
            layout {
                counter(.unpaid, max(0, total - paid), palette.primaryInk)
                counter(.extended, overview.extendedCourseSectionCount, palette.accentCopper)
                counter(.overdue, overdue, overdue > 0 ? palette.danger : palette.secondaryInk)
            }
            .padding(10)
        }
        .foregroundStyle(palette.primaryInk)
        .background(palette.surface, in: .rect(cornerRadius: 24))
        .animation(reduceMotion ? nil : VAUAnimation.smooth, value: paid)
        .animation(reduceMotion ? nil : VAUAnimation.smooth, value: filter)
    }

    private func counter(_ value: TuitionLedger.Filter, _ count: Int, _ color: Color) -> some View {
        let selected = filter == value
        return Button {
            filter = selected ? .all : value
        } label: {
            VStack(spacing: 4) {
                Text(String(count)).font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(color).contentTransition(.numericText())
                Text(value.label(language)).font(.subheadline)
                    .foregroundStyle(selected ? palette.accentBlue : palette.secondaryInk)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.vertical, 6)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 14).fill(palette.subtleBlueFill)
                        .matchedGeometryEffect(id: "filter", in: selection)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct TuitionControls: View {
    @Environment(\.vauPalette) private var palette
    let language: AppLanguage
    @Binding var ledger: TuitionLedger

    var body: some View {
        let vi = language == .vi
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                SectionHeader(vi ? "Học phần" : "Courses")
                Menu {
                    Picker(vi ? "Trạng thái" : "Status", selection: $ledger.filter) {
                        ForEach(TuitionLedger.Filter.allCases, id: \.self) { filter in
                            Text(filter.label(language)).tag(filter)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    HStack(spacing: 5) {
                        Text(ledger.filter.label(language)).font(.subheadline)
                        VAUIcon("chevron.down").font(.caption)
                    }
                    .foregroundStyle(palette.accentBlue)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.obsidianPressable)
            }
            HStack(spacing: 8) {
                VAUIcon("magnifyingglass", role: .row)
                TextField(vi ? "Tên hoặc mã học phần" : "Course name or code", text: $ledger.search)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !ledger.search.isEmpty {
                    Button { ledger.search = "" } label: {
                        VAUIcon("xmark.circle.fill").foregroundStyle(palette.secondaryInk)
                            .frame(width: 40, height: 44)
                    }
                    .accessibilityLabel(vi ? "Xóa tìm kiếm" : "Clear search")
                }
                Menu {
                    Picker(vi ? "Sắp xếp" : "Sort", selection: $ledger.order) {
                        ForEach(TuitionLedger.Order.allCases, id: \.self) { order in
                            Text(order.label(language)).tag(order)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    VAUIcon("arrow.up.arrow.down")
                        .foregroundStyle(ledger.order == .original ? palette.secondaryInk : palette.accentBlue)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.obsidianPressable)
                .accessibilityLabel(vi ? "Sắp xếp" : "Sort")
                .accessibilityValue(ledger.order.label(language))
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .padding(.vertical, 2)
            .background(palette.surface, in: .rect(cornerRadius: 16))
        }
    }
}
