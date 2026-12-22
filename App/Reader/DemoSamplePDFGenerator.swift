import Foundation
import UIKit
import VAUCore
import VAUNetworking

@MainActor
enum DemoSamplePDFGenerator {
    private static let pageBounds = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
    private static let margin: CGFloat = 52
    private static let contentWidth: CGFloat = 595.2 - 104

    static func generatePDF(
        for book: LibraryBook,
        toc: [LibraryTOCItem]
    ) -> Data {
        let totalPages = min(
            max(6, book.pageCount ?? 10, toc.map(\.pageNumber).max() ?? 1),
            20
        )

        let meta: [String: Any] = [
            kCGPDFContextTitle as String: book.title,
            kCGPDFContextAuthor as String: book.author ?? "Học viện Hàng không Việt Nam",
            kCGPDFContextCreator as String: "VAU Edu Native iOS",
        ]
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = meta

        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds, format: format)
        let chaptersByPage = Dictionary(
            toc.map { ($0.pageNumber, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        return renderer.pdfData { context in
            for pageNumber in 1...totalPages {
                context.beginPage()
                if pageNumber == 1 {
                    drawCoverPage(book: book, toc: toc, totalPages: totalPages)
                } else {
                    let activeChapter = toc.last(where: { $0.pageNumber <= pageNumber })
                    drawContentPage(
                        book: book,
                        chapter: activeChapter,
                        isChapterStart: chaptersByPage[pageNumber] != nil,
                        pageNumber: pageNumber,
                        totalPages: totalPages
                    )
                }
            }
        }
    }

    private static func drawCoverPage(
        book: LibraryBook,
        toc: [LibraryTOCItem],
        totalPages: Int
    ) {
        let navy = UIColor(red: 0.063, green: 0.145, blue: 0.267, alpha: 1.0)
        let copper = UIColor(red: 0.635, green: 0.337, blue: 0.145, alpha: 1.0)
        let ink = UIColor(red: 0.11, green: 0.14, blue: 0.19, alpha: 1.0)
        let muted = UIColor(red: 0.36, green: 0.40, blue: 0.48, alpha: 1.0)
        let hairline = UIColor(red: 0.063, green: 0.145, blue: 0.267, alpha: 0.16)

        // Top accent bar.
        copper.setFill()
        UIRectFill(CGRect(x: margin, y: 48, width: contentWidth, height: 3))

        drawText(
            "HỌC VIỆN HÀNG KHÔNG VIỆT NAM  ·  THƯ VIỆN SỐ VAU",
            font: .systemFont(ofSize: 10, weight: .semibold),
            color: copper,
            rect: CGRect(x: margin, y: 62, width: contentWidth, height: 18)
        )

        var y: CGFloat = 112
        y = drawWrappedText(
            book.title,
            font: .systemFont(ofSize: 26, weight: .bold),
            color: navy,
            originY: y,
            lineSpacing: 5
        )
        y += 14

        if let author = book.author, !author.isEmpty {
            y = drawWrappedText(
                author,
                font: .systemFont(ofSize: 15, weight: .medium),
                color: ink,
                originY: y,
                lineSpacing: 3
            )
            y += 6
        }

        let metaLines = [
            book.publisher.map { "Nhà xuất bản: \($0)" },
            book.publicationYear.map { "Năm xuất bản: \($0)" },
            book.isbn.map { "ISBN: \($0)" },
            book.location.map { "Vị trí lưu trữ: \($0)" },
        ].compactMap { $0 }

        if !metaLines.isEmpty {
            y += 6
            for line in metaLines {
                y = drawWrappedText(
                    line,
                    font: .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular),
                    color: muted,
                    originY: y,
                    lineSpacing: 2
                )
                y += 3
            }
        }

        y += 14
        hairline.setFill()
        UIRectFill(CGRect(x: margin, y: y, width: contentWidth, height: 1))
        y += 18

        if let description = book.description, !description.isEmpty {
            y = drawWrappedText(
                "TÓM TẮT ẤN PHẨM",
                font: .systemFont(ofSize: 10.5, weight: .bold),
                color: copper,
                originY: y,
                lineSpacing: 2
            )
            y += 6
            y = drawWrappedText(
                description,
                font: .systemFont(ofSize: 12.5, weight: .regular),
                color: ink,
                originY: y,
                lineSpacing: 5
            )
            y += 22
        }

        if !toc.isEmpty {
            y = drawWrappedText(
                "MỤC LỤC CHÍNH",
                font: .systemFont(ofSize: 10.5, weight: .bold),
                color: copper,
                originY: y,
                lineSpacing: 2
            )
            y += 10

            for item in toc {
                let rowRect = CGRect(x: margin, y: y, width: contentWidth - 48, height: 22)
                drawText(
                    item.title,
                    font: .systemFont(ofSize: 12, weight: .medium),
                    color: ink,
                    rect: rowRect
                )
                let pageRect = CGRect(x: margin + contentWidth - 46, y: y, width: 46, height: 22)
                drawText(
                    "Tr. \(item.pageNumber)",
                    font: .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
                    color: navy,
                    rect: pageRect,
                    alignment: .right
                )
                y += 24
            }
        }

        drawFooter(pageNumber: 1, totalPages: totalPages)
    }

    private static func drawContentPage(
        book: LibraryBook,
        chapter: LibraryTOCItem?,
        isChapterStart: Bool,
        pageNumber: Int,
        totalPages: Int
    ) {
        let navy = UIColor(red: 0.063, green: 0.145, blue: 0.267, alpha: 1.0)
        let copper = UIColor(red: 0.635, green: 0.337, blue: 0.145, alpha: 1.0)
        let ink = UIColor(red: 0.12, green: 0.15, blue: 0.20, alpha: 1.0)
        let muted = UIColor(red: 0.42, green: 0.46, blue: 0.54, alpha: 1.0)
        let hairline = UIColor(red: 0.063, green: 0.145, blue: 0.267, alpha: 0.14)
        let calloutFill = UIColor(red: 0.955, green: 0.963, blue: 0.980, alpha: 1.0)

        // Running header.
        drawText(
            book.title.uppercased(),
            font: .systemFont(ofSize: 9, weight: .semibold),
            color: muted,
            rect: CGRect(x: margin, y: 38, width: contentWidth, height: 14)
        )
        hairline.setFill()
        UIRectFill(CGRect(x: margin, y: 56, width: contentWidth, height: 0.75))

        var y: CGFloat = 78

        if let chapter {
            if isChapterStart {
                y = drawWrappedText(
                    "PHẦN NỘI DUNG CHUYÊN ĐỀ",
                    font: .systemFont(ofSize: 10, weight: .bold),
                    color: copper,
                    originY: y,
                    lineSpacing: 2
                )
                y += 6
            }
            y = drawWrappedText(
                chapter.title,
                font: .systemFont(ofSize: isChapterStart ? 20 : 14, weight: .bold),
                color: navy,
                originY: y,
                lineSpacing: 4
            )
            y += 16
        }

        let sectionTitle = "Mục \(pageNumber - 1).1  Kiến thức trọng tâm và tiêu chuẩn áp dụng"
        y = drawWrappedText(
            sectionTitle,
            font: .systemFont(ofSize: 13.5, weight: .semibold),
            color: ink,
            originY: y,
            lineSpacing: 3
        )
        y += 10

        let paragraphs = sampleParagraphs(for: book, pageNumber: pageNumber)
        for paragraph in paragraphs {
            y = drawWrappedText(
                paragraph,
                font: .systemFont(ofSize: 12, weight: .regular),
                color: ink,
                originY: y,
                lineSpacing: 6
            )
            y += 14
        }

        // Structured reference box.
        let boxHeight: CGFloat = 112
        let boxRect = CGRect(x: margin, y: y + 6, width: contentWidth, height: boxHeight)
        calloutFill.setFill()
        UIBezierPath(roundedRect: boxRect, cornerRadius: 8).fill()
        copper.setFill()
        UIRectFill(CGRect(x: boxRect.minX, y: boxRect.minY, width: 3.5, height: boxHeight))

        drawText(
            "GHI CHÚ THỰC HÀNH TẠI CƠ SỞ 1 & CƠ SỞ 2 VAU",
            font: .systemFont(ofSize: 10, weight: .bold),
            color: copper,
            rect: CGRect(x: boxRect.minX + 16, y: boxRect.minY + 14, width: contentWidth - 32, height: 16)
        )
        drawText(
            "Sinh viên có thể tra cứu tài liệu bản in tại Thư viện Cơ sở 2 (18A/1 Cộng Hòa) hoặc đối chiếu lịch học, phòng thí nghiệm và mã học phần trực tiếp trên ứng dụng VAU Edu. Chế độ đọc PDF hỗ trợ chuyển đổi Sáng, Giấy ấm và Obsidian Tối.",
            font: .systemFont(ofSize: 11.5, weight: .regular),
            color: ink,
            rect: CGRect(x: boxRect.minX + 16, y: boxRect.minY + 36, width: contentWidth - 32, height: 68)
        )

        drawFooter(pageNumber: pageNumber, totalPages: totalPages)
    }

    private static func drawFooter(pageNumber: Int, totalPages: Int) {
        let hairline = UIColor(red: 0.063, green: 0.145, blue: 0.267, alpha: 0.14)
        let muted = UIColor(red: 0.42, green: 0.46, blue: 0.54, alpha: 1.0)
        hairline.setFill()
        UIRectFill(CGRect(x: margin, y: pageBounds.height - 56, width: contentWidth, height: 0.75))

        drawText(
            "VAU Edu · Offline Demo Document",
            font: .systemFont(ofSize: 9.5, weight: .regular),
            color: muted,
            rect: CGRect(x: margin, y: pageBounds.height - 46, width: contentWidth * 0.6, height: 16)
        )
        drawText(
            "Trang \(pageNumber) / \(totalPages)",
            font: .monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold),
            color: muted,
            rect: CGRect(x: margin + contentWidth * 0.6, y: pageBounds.height - 46, width: contentWidth * 0.4, height: 16),
            alignment: .right
        )
    }

    private static func drawText(
        _ text: String,
        font: UIFont,
        color: UIColor,
        rect: CGRect,
        alignment: NSTextAlignment = .left
    ) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byWordWrapping
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
        ]
        (text as NSString).draw(in: rect, withAttributes: attributes)
    }

    @discardableResult
    private static func drawWrappedText(
        _ text: String,
        font: UIFont,
        color: UIColor,
        originY: CGFloat,
        lineSpacing: CGFloat
    ) -> CGFloat {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        style.lineBreakMode = .byWordWrapping
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
        ]
        let nsText = text as NSString
        let bounding = nsText.boundingRect(
            with: CGSize(width: contentWidth, height: 600),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes,
            context: nil
        )
        let targetRect = CGRect(
            x: margin,
            y: originY,
            width: contentWidth,
            height: ceil(bounding.height) + 4
        )
        nsText.draw(in: targetRect, withAttributes: attributes)
        return targetRect.maxY
    }

    private static func sampleParagraphs(for book: LibraryBook, pageNumber: Int) -> [String] {
        [
            "Tài liệu \"\(book.title)\" trình bày hệ thống kiến thức cốt lõi dành cho sinh viên Học viện Hàng không Việt Nam theo chuẩn đào tạo tín chỉ hiện hành. Tại trang \(pageNumber), người học tập trung phân tích mối liên hệ giữa quy trình vận hành chuẩn, tính toàn vẹn dữ liệu và tiêu chuẩn an toàn trong thực tế khai thác.",
            "Trong quá trình ôn tập học phần, sinh viên cần nắm vững cấu trúc các mô hình tham chiếu, phân tích định lượng thông số đầu vào và kiểm chứng giả thuyết qua bài tập tình huống. Các biểu đồ, bảng quy đổi và ví dụ tính toán được sắp xếp theo trình tự từ nguyên lý nền tảng đến triển khai hệ thống hoàn chỉnh.",
            "Khi thực hành tại phòng máy Cơ sở 1 (A113, E01) và giảng đường Cơ sở 2 (Tòa G, Tòa K, Hội trường F100), nhóm sinh viên đối chiếu kết quả đo đạc với yêu cầu kỹ thuật của giảng viên hướng dẫn, ghi nhận biên bản thực nghiệm và tổng hợp báo cáo trước kỳ đánh giá quá trình.",
        ]
    }
}

actor IOSDemoStudentRepository: StudentDataRepository {
    private let base: DemoStudentRepository

    init(base: DemoStudentRepository = DemoStudentRepository()) {
        self.base = base
    }

    func fetchSummaryProfile() async throws -> CacheEnvelope<StudentSummaryProfile> {
        try await base.fetchSummaryProfile()
    }

    func fetchFullProfile() async throws -> CacheEnvelope<StudentFullProfile> {
        try await base.fetchFullProfile()
    }

    func fetchAvatarData() async throws -> Data? {
        try await base.fetchAvatarData()
    }

    func fetchProfileConfirmationStatus() async throws -> ProfileConfirmationStatus {
        try await base.fetchProfileConfirmationStatus()
    }

    func fetchSemesters() async throws -> CacheEnvelope<[SemesterInfo]> {
        try await base.fetchSemesters()
    }

    func fetchWeeklySchedule(
        date: Date,
        isMonthly: Bool,
        language: AppLanguage
    ) async throws -> CacheEnvelope<[ScheduleEntry]> {
        try await base.fetchWeeklySchedule(date: date, isMonthly: isMonthly, language: language)
    }

    func fetchSemesterSchedule(semesterID: Int) async throws -> CacheEnvelope<[ScheduleEntry]> {
        try await base.fetchSemesterSchedule(semesterID: semesterID)
    }

    func fetchExamSchedule() async throws -> CacheEnvelope<[ScheduleEntry]> {
        try await base.fetchExamSchedule()
    }

    func fetchAcademicTranscript() async throws -> CacheEnvelope<AcademicTranscript> {
        try await base.fetchAcademicTranscript()
    }

    func fetchAttendanceHistory() async throws -> CacheEnvelope<AttendanceHistory> {
        try await base.fetchAttendanceHistory()
    }

    func fetchAttendanceAuditLog(recordID: String) async throws -> [AttendanceAuditEntry] {
        try await base.fetchAttendanceAuditLog(recordID: recordID)
    }

    func submitAttendanceComplaint(recordID: String, content: String) async throws -> AttendanceComplaint {
        try await base.submitAttendanceComplaint(recordID: recordID, content: content)
    }

    func fetchTuitionOverview(studentCode: String, semesterID: Int) async throws -> CacheEnvelope<TuitionOverview> {
        try await base.fetchTuitionOverview(studentCode: studentCode, semesterID: semesterID)
    }

    func updateTuitionExtensions(
        studentCode: String,
        items: [TuitionExtensionUpdateItem]
    ) async throws -> TuitionExtensionUpdateResult {
        try await base.updateTuitionExtensions(studentCode: studentCode, items: items)
    }

    func fetchNewsCategories() async throws -> [NewsCategory] {
        try await base.fetchNewsCategories()
    }

    func fetchNewsPage(
        pageNumber: Int,
        pageSize: Int,
        categoryID: String?,
        search: String?
    ) async throws -> CacheEnvelope<NewsPage> {
        try await base.fetchNewsPage(
            pageNumber: pageNumber,
            pageSize: pageSize,
            categoryID: categoryID,
            search: search
        )
    }

    func fetchNewsDetail(articleID: String) async throws -> CacheEnvelope<NewsArticleDetail> {
        try await base.fetchNewsDetail(articleID: articleID)
    }

    func fetchLibraryBooks(
        page: Int,
        pageSize: Int,
        search: String?
    ) async throws -> CacheEnvelope<LibraryPage> {
        try await base.fetchLibraryBooks(page: page, pageSize: pageSize, search: search)
    }

    func fetchLibraryTOC(bookID: String) async throws -> (source: LibraryTOCSource, items: [LibraryTOCItem]) {
        try await base.fetchLibraryTOC(bookID: bookID)
    }

    func startLibraryReadSession(bookID: String) async throws -> LibraryReadSession {
        try await base.startLibraryReadSession(bookID: bookID)
    }

    func fetchLibraryPDFData(bookID: String, session: LibraryReadSession) async throws -> Data {
        guard session.isValidNativeSession else {
            throw LibraryEndpointError.invalidReadSession
        }
        let book = DemoFixtures.libraryBooks.first(where: { $0.id == bookID })
            ?? DemoFixtures.libraryBooks[0]
        let toc = DemoFixtures.libraryTOC(for: book.id)
        return await DemoSamplePDFGenerator.generatePDF(for: book, toc: toc)
    }

    func endLibraryReadSession(bookID: String, sessionID: String, durationSeconds: Int) async throws -> Bool {
        try await base.endLibraryReadSession(
            bookID: bookID,
            sessionID: sessionID,
            durationSeconds: durationSeconds
        )
    }

    func verifyAdmissionEligibility(encryptedStudentCode: String) async throws -> Bool {
        try await base.verifyAdmissionEligibility(encryptedStudentCode: encryptedStudentCode)
    }
}
