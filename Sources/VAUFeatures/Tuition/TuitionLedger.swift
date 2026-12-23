import Foundation
import VAUCore

func tuitionDateStyle(_ language: AppLanguage) -> Date.FormatStyle {
    var style = Date.FormatStyle.dateTime.day(.twoDigits).month(.twoDigits).year()
    style.locale = Locale(identifier: language == .vi ? "vi_VN" : "en_GB")
    style.timeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .gmt
    return style
}

struct TuitionLedger: Equatable {
    enum Filter: CaseIterable {
        case all, unpaid, paid, extended, overdue

        func label(_ language: AppLanguage) -> String {
            let vi = language == .vi
            switch self {
            case .all: return vi ? "Tất cả" : "All"
            case .unpaid: return vi ? "Chưa đóng" : "Unpaid"
            case .paid: return vi ? "Đã đóng" : "Paid"
            case .extended: return vi ? "Gia hạn" : "Extended"
            case .overdue: return vi ? "Quá hạn" : "Overdue"
            }
        }
    }

    enum Order: CaseIterable {
        case original, deadline, name

        func label(_ language: AppLanguage) -> String {
            switch self {
            case .original: language == .vi ? "Thứ tự của trường" : "School order"
            case .deadline: language == .vi ? "Hạn đóng gần nhất" : "Earliest due date"
            case .name: language == .vi ? "Tên học phần" : "Course name"
            }
        }
    }

    var filter: Filter = .all
    var order: Order = .original
    var search = ""

    func rows(_ sections: [TuitionSectionItem], now: Date) -> [TuitionSectionItem] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "đ", with: "d", options: .caseInsensitive)
        let rows = sections.filter { item in
            let matches: Bool = switch filter {
            case .all: true
            case .unpaid: !item.isPaid
            case .paid: item.isPaid
            case .extended: item.hasTuitionExtension
            case .overdue: item.outstandingDeadline.map { $0 < now } ?? false
            }
            guard matches else { return false }
            if term.isEmpty { return true }
            return [item.subjectName, item.subjectCode, item.courseSectionCode].contains {
                $0.replacingOccurrences(of: "đ", with: "d", options: .caseInsensitive)
                    .range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
        switch order {
        case .original: return rows
        case .deadline:
            return rows.sorted {
                ($0.outstandingDeadline ?? .distantFuture) < ($1.outstandingDeadline ?? .distantFuture)
            }
        case .name:
            return rows.sorted { $0.subjectName.localizedStandardCompare($1.subjectName) == .orderedAscending }
        }
    }
}
