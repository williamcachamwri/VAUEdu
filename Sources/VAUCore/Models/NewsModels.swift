import Foundation

public struct NewsCategory: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let slug: String
    public let localizationKey: String
    public let fallbackTitle: String

    public init(
        id: String,
        slug: String,
        localizationKey: String,
        fallbackTitle: String
    ) {
        self.id = id
        self.slug = slug
        self.localizationKey = localizationKey
        self.fallbackTitle = fallbackTitle
    }

    public static let allStandard: [NewsCategory] = [
        NewsCategory(id: "thong-bao", slug: "thong_bao", localizationKey: "news.cat_thong_bao", fallbackTitle: "Thông báo"),
        NewsCategory(id: "dao-tao", slug: "dao_tao", localizationKey: "news.cat_dao_tao", fallbackTitle: "Đào tạo"),
        NewsCategory(id: "ctsv", slug: "ctsv", localizationKey: "news.cat_ctsv", fallbackTitle: "Công tác sinh viên"),
        NewsCategory(id: "hoc-bong", slug: "hoc_bong", localizationKey: "news.cat_hoc_bong", fallbackTitle: "Học bổng"),
        NewsCategory(id: "lich", slug: "lich", localizationKey: "news.cat_lich", fallbackTitle: "Lịch học - Lịch thi"),
        NewsCategory(id: "su-kien", slug: "su_kien", localizationKey: "news.cat_su_kien", fallbackTitle: "Sự kiện"),
        NewsCategory(id: "khao-sat", slug: "khao_sat", localizationKey: "news.cat_khao_sat", fallbackTitle: "Khảo sát"),
        NewsCategory(id: "bieu-mau", slug: "bieu_mau", localizationKey: "news.cat_bieu_mau", fallbackTitle: "Biểu mẫu"),
        NewsCategory(id: "huong-dan", slug: "huong_dan", localizationKey: "news.cat_huong_dan", fallbackTitle: "Hướng dẫn"),
        NewsCategory(id: "tuyen-sinh", slug: "tuyen_sinh", localizationKey: "news.cat_tuyen_sinh", fallbackTitle: "Tuyển sinh"),
    ]
}

public struct NewsAttachment: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let fileName: String
    public let fileURL: URL
    public let fileSizeBytes: Int64?
    public let mimeType: String?

    public init(
        id: String,
        fileName: String,
        fileURL: URL,
        fileSizeBytes: Int64? = nil,
        mimeType: String? = nil
    ) {
        self.id = id
        self.fileName = fileName
        self.fileURL = fileURL
        self.fileSizeBytes = fileSizeBytes
        self.mimeType = mimeType
    }
}

public struct NewsArticleSummary: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let excerpt: String?
    public let categoryID: String?
    public let categoryName: String?
    public let publishedAt: Date
    public let thumbnailURL: URL?
    public let slug: String?
    public let isPinned: Bool

    public init(
        id: String,
        title: String,
        excerpt: String? = nil,
        categoryID: String? = nil,
        categoryName: String? = nil,
        publishedAt: Date,
        thumbnailURL: URL? = nil,
        slug: String? = nil,
        isPinned: Bool = false
    ) {
        self.id = id
        self.title = title
        self.excerpt = excerpt
        self.categoryID = categoryID
        self.categoryName = categoryName
        self.publishedAt = publishedAt
        self.thumbnailURL = thumbnailURL
        self.slug = slug
        self.isPinned = isPinned
    }
}

public struct NewsArticleDetail: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let categoryID: String?
    public let categoryName: String?
    public let publishedAt: Date
    public let htmlContent: String
    public let plainTextContent: String
    public let shareURL: URL?
    public let attachments: [NewsAttachment]
    public let relatedArticles: [NewsArticleSummary]

    public init(
        id: String,
        title: String,
        categoryID: String? = nil,
        categoryName: String? = nil,
        publishedAt: Date,
        htmlContent: String,
        plainTextContent: String,
        shareURL: URL? = nil,
        attachments: [NewsAttachment] = [],
        relatedArticles: [NewsArticleSummary] = []
    ) {
        self.id = id
        self.title = title
        self.categoryID = categoryID
        self.categoryName = categoryName
        self.publishedAt = publishedAt
        self.htmlContent = htmlContent
        self.plainTextContent = plainTextContent
        self.shareURL = shareURL
        self.attachments = attachments
        self.relatedArticles = relatedArticles
    }
}

public struct NewsPage: Codable, Hashable, Sendable {
    public let items: [NewsArticleSummary]
    public let pageNumber: Int
    public let pageSize: Int
    public let totalItems: Int
    public let totalPages: Int

    public init(
        items: [NewsArticleSummary],
        pageNumber: Int,
        pageSize: Int,
        totalItems: Int,
        totalPages: Int
    ) {
        self.items = items
        self.pageNumber = max(1, pageNumber)
        self.pageSize = max(1, pageSize)
        self.totalItems = max(0, totalItems)
        self.totalPages = max(0, totalPages)
    }

    public var hasNextPage: Bool {
        pageNumber < totalPages
    }
}

public struct LocalStudyReminder: Codable, Hashable, Sendable, Identifiable {
    public static let supportedLeadMinutes = [15, 30, 60]

    public let id: String
    public let scheduleEntryID: String
    public let subjectName: String
    public let roomCode: String?
    public let classStartDate: Date
    public let triggerDate: Date
    public let leadMinutes: Int
    public let isExam: Bool

    public init(
        id: String,
        scheduleEntryID: String,
        subjectName: String,
        roomCode: String? = nil,
        classStartDate: Date,
        triggerDate: Date,
        leadMinutes: Int,
        isExam: Bool = false
    ) {
        self.id = id
        self.scheduleEntryID = scheduleEntryID
        self.subjectName = subjectName
        self.roomCode = roomCode
        self.classStartDate = classStartDate
        self.triggerDate = triggerDate
        self.leadMinutes = leadMinutes
        self.isExam = isExam
    }
}
