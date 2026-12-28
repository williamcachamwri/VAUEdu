import Foundation
import os
import UserNotifications
import VAUCore

nonisolated struct StudyReminderScheduler: Sendable {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "StudyReminderScheduler"
    )
    private static let identifierPrefix = "vau.study.reminder."
    private static let lmsIdentifierPrefix = "vau.lms.deadline."
    private static let lmsImmediateIdentifierPrefix = "vau.lms.new."
    private static let examIdentifierPrefix = "vau.exam.upcoming."
    private static let examImmediateIdentifierPrefix = "vau.exam.open_reg."

    // Strictly stay within iOS's 64 pending local notification limit: 34 + 18 + 12 = 64.
    private static let maxScheduledCount = 34
    private static let maxLMSScheduledCount = 18
    private static let maxExamScheduledCount = 12

    private enum PayloadKey {
        static let reminderID = "reminder_id"
        static let scheduleEntryID = "schedule_entry_id"
        static let subjectName = "subject_name"
        static let roomCode = "room_code"
        static let classStartTimestamp = "class_start_timestamp"
        static let triggerTimestamp = "trigger_timestamp"
        static let leadMinutes = "lead_minutes"
        static let isExam = "is_exam"
        static let lmsDeadlineID = "lms_deadline_id"
        static let lmsKind = "lms_kind"
        static let lmsEventKind = "lms_event_kind"
        static let lmsCourseTitle = "lms_course_title"
        static let lmsDueTimestamp = "lms_due_timestamp"
    }

    // MARK: - Study & Schedule Exam Reminders

    func syncReminders(_ reminders: [LocalStudyReminder]) async throws {
        let center = UNUserNotificationCenter.current()
        let authorized = try await requestAuthorizationIfNeeded(center: center)
        await cancelAllReminders()
        guard authorized else {
            Self.logger.notice("Skipping study reminder scheduling because notification permission was not granted")
            return
        }

        let now = Date()
        let calendar = Calendar.current
        let upcoming = reminders
            .filter { $0.triggerDate > now }
            .sorted { $0.triggerDate < $1.triggerDate }
            .prefix(Self.maxScheduledCount)

        for reminder in upcoming {
            let content = UNMutableNotificationContent()
            content.title = reminder.isExam
                ? "Lịch thi sắp diễn ra"
                : "Sắp đến giờ học"
            content.subtitle = reminder.subjectName

            if let room = reminder.roomCode?.trimmingCharacters(in: .whitespacesAndNewlines),
               !room.isEmpty
            {
                content.body = "Phòng \(room) · Còn \(reminder.leadMinutes) phút"
            } else {
                content.body = "Bắt đầu sau \(reminder.leadMinutes) phút"
            }

            content.sound = .default
            content.userInfo = makeUserInfo(for: reminder)

            let triggerComponents = calendar.dateComponents(
                [.year, .month, .day, .hour, .minute, .second],
                from: reminder.triggerDate
            )
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: triggerComponents,
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: "\(Self.identifierPrefix)\(reminder.id)",
                content: content,
                trigger: trigger
            )
            try await center.add(request)
        }

        Self.logger.info("Scheduled \(upcoming.count, privacy: .public) study reminders")
    }

    func listScheduledReminders() async -> [LocalStudyReminder] {
        let center = UNUserNotificationCenter.current()
        let requests = await center.pendingNotificationRequests()
        let reminders = requests.compactMap { request -> LocalStudyReminder? in
            guard request.identifier.hasPrefix(Self.identifierPrefix) else {
                return nil
            }
            return parseReminder(from: request)
        }
        return reminders.sorted { $0.triggerDate < $1.triggerDate }
    }

    func cancelAllReminders() async {
        await removePending(withPrefix: Self.identifierPrefix)
    }

    // MARK: - LMS Deadline, Open-Time & Newly-Posted Notifications

    func syncLMSDeadlineReminders(_ reminders: [LocalLMSDeadlineReminder]) async throws {
        let center = UNUserNotificationCenter.current()
        let authorized = try await requestAuthorizationIfNeeded(center: center)
        await cancelAllLMSDeadlineReminders()
        guard authorized else {
            Self.logger.notice("Skipping LMS deadline reminder scheduling because notification permission was not granted")
            return
        }

        let now = Date()
        let calendar = Calendar.current
        let dueFormatter = DateFormatter()
        dueFormatter.locale = Locale(identifier: "vi_VN")
        dueFormatter.dateFormat = "HH:mm dd/MM"

        let upcoming = reminders
            .filter { $0.triggerDate > now }
            .sorted { $0.triggerDate < $1.triggerDate }
            .prefix(Self.maxLMSScheduledCount)

        for reminder in upcoming {
            let content = UNMutableNotificationContent()
            switch reminder.eventKind {
            case .opened:
                content.title = reminder.kind == .quiz
                    ? "Bài trắc nghiệm LMS đã mở"
                    : "Bài tập LMS đã mở nộp"
                content.subtitle = reminder.courseTitle
                if reminder.dueDate > reminder.triggerDate {
                    content.body = "\(reminder.title) · Hạn \(dueFormatter.string(from: reminder.dueDate))"
                } else {
                    content.body = "\(reminder.title) đã mở để thực hiện"
                }
            case .deadline, .newlyPosted:
                switch reminder.kind {
                case .assignment:
                    content.title = "Sắp đến hạn nộp bài tập"
                case .quiz:
                    content.title = "Sắp đóng bài trắc nghiệm LMS"
                case .forum:
                    content.title = "Sắp đến hạn thảo luận LMS"
                case .attendance:
                    content.title = "Sắp đến giờ điểm danh LMS"
                case .other:
                    content.title = "Nhắc nhở hạn nộp VAU LMS"
                }
                content.subtitle = reminder.courseTitle
                let leadText = reminder.leadMinutes > 0
                    ? "Còn \(LMSReminderFormatter.formatLead(minutes: reminder.leadMinutes, language: .vi)) · "
                    : ""
                content.body = "\(reminder.title) · \(leadText)Hạn \(dueFormatter.string(from: reminder.dueDate))"
            }

            content.sound = .default
            content.userInfo = makeLMSUserInfo(for: reminder)

            let triggerComponents = calendar.dateComponents(
                [.year, .month, .day, .hour, .minute, .second],
                from: reminder.triggerDate
            )
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: triggerComponents,
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: "\(Self.lmsIdentifierPrefix)\(reminder.id)",
                content: content,
                trigger: trigger
            )
            try await center.add(request)
        }

        Self.logger.info("Scheduled \(upcoming.count, privacy: .public) LMS deadline & open reminders")
    }

    func postImmediateLMSNotifications(_ alerts: [LocalLMSDeadlineReminder]) async throws {
        guard !alerts.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        guard try await requestAuthorizationIfNeeded(center: center) else { return }

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "vi_VN")
        dateFormatter.dateFormat = "HH:mm dd/MM"

        for (index, alert) in alerts.prefix(8).enumerated() {
            let content = UNMutableNotificationContent()
            content.title = alert.kind == .quiz
                ? "Bài trắc nghiệm mới trên VAU LMS"
                : "Bài tập mới trên VAU LMS"
            content.subtitle = alert.courseTitle

            if alert.leadMinutes > 0 {
                content.body = "\(alert.title) · Mở lúc \(dateFormatter.string(from: alert.triggerDate))"
            } else if alert.dueDate > Date() {
                content.body = "\(alert.title) · Hạn \(dateFormatter.string(from: alert.dueDate))"
            } else {
                content.body = alert.title
            }

            content.sound = .default
            content.userInfo = makeLMSUserInfo(for: alert)

            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: TimeInterval(max(1, 1 + index)),
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: "\(Self.lmsImmediateIdentifierPrefix)\(alert.id)",
                content: content,
                trigger: trigger
            )
            try await center.add(request)
        }
        Self.logger.info("Posted \(min(alerts.count, 8), privacy: .public) immediate new-LMS notifications")
    }

    func listScheduledLMSDeadlineReminders() async -> [LocalLMSDeadlineReminder] {
        let center = UNUserNotificationCenter.current()
        let requests = await center.pendingNotificationRequests()
        return requests.compactMap { request -> LocalLMSDeadlineReminder? in
            guard request.identifier.hasPrefix(Self.lmsIdentifierPrefix) else { return nil }
            let info = request.content.userInfo
            guard
                let id = info[PayloadKey.reminderID] as? String,
                let deadlineID = info[PayloadKey.lmsDeadlineID] as? String,
                let title = info[PayloadKey.subjectName] as? String,
                let courseTitle = info[PayloadKey.lmsCourseTitle] as? String,
                let dueTS = info[PayloadKey.lmsDueTimestamp] as? Double,
                let triggerTS = info[PayloadKey.triggerTimestamp] as? Double
            else { return nil }
            let kind = (info[PayloadKey.lmsKind] as? String).flatMap(LMSDeadlineKind.init(rawValue:)) ?? .assignment
            let eventKind = (info[PayloadKey.lmsEventKind] as? String).flatMap(LMSReminderEventKind.init(rawValue:)) ?? .deadline
            let courseIdentifier = info[NotificationNavigationTarget.Key.courseIdentifier] as? String
            let lead = info[PayloadKey.leadMinutes] as? Int ?? 30
            return LocalLMSDeadlineReminder(
                id: id,
                deadlineID: deadlineID,
                title: title,
                courseTitle: courseTitle,
                courseIdentifier: courseIdentifier,
                kind: kind,
                eventKind: eventKind,
                dueDate: Date(timeIntervalSince1970: dueTS),
                triggerDate: Date(timeIntervalSince1970: triggerTS),
                leadMinutes: lead
            )
        }.sorted { $0.triggerDate < $1.triggerDate }
    }

    func cancelAllLMSDeadlineReminders() async {
        await removePending(withPrefix: Self.lmsIdentifierPrefix)
    }

    // MARK: - Exam Portal (Upcoming Exams & Open Registration Alerts)

    func syncExamPortalReminders(_ reminders: [LocalExamPortalReminder]) async throws {
        let center = UNUserNotificationCenter.current()
        let authorized = try await requestAuthorizationIfNeeded(center: center)
        await cancelAllExamPortalReminders()
        guard authorized else { return }

        let now = Date()
        let calendar = Calendar.current
        let clockFormatter = DateFormatter()
        clockFormatter.locale = Locale(identifier: "vi_VN")
        clockFormatter.dateFormat = "HH:mm dd/MM"

        let upcoming = reminders
            .filter { $0.triggerDate > now }
            .sorted { $0.triggerDate < $1.triggerDate }
            .prefix(Self.maxExamScheduledCount)

        for reminder in upcoming {
            let content = UNMutableNotificationContent()
            let navTab: ExamPortalInitialTab

            switch reminder.kind {
            case .upcomingExam:
                navTab = .schedule
                content.title = reminder.leadMinutes >= 1440
                    ? "Ngày mai có lịch thi VAU"
                    : "Sắp đến giờ thi VAU"
                content.subtitle = reminder.courseSectionName
                var parts: [String] = []
                if let room = reminder.roomName, !room.isEmpty {
                    parts.append("Phòng \(room)")
                }
                if let pc = reminder.computerName, !pc.isEmpty {
                    parts.append("Máy \(pc)")
                }
                parts.append(clockFormatter.string(from: reminder.eventDate))
                content.body = parts.joined(separator: " · ")

            case .registrationOpened, .newRegistrationOpen:
                navTab = .register
                content.title = "Cổng đăng ký ca thi đã mở"
                content.subtitle = reminder.courseSectionName
                let closeNote = reminder.eventDate > reminder.triggerDate
                    ? " · Hạn ĐK \(clockFormatter.string(from: reminder.eventDate))"
                    : ""
                content.body = "\(reminder.examPeriodName) đã mở chọn khung giờ\(closeNote)"

            case .registrationApproved:
                navTab = .schedule
                content.title = "Ca thi đã được duyệt"
                content.subtitle = reminder.courseSectionName
                content.body = Self.approvalBody(for: reminder, fallback: "\(reminder.examPeriodName) · Chạm để xem lịch thi chính thức")

            case .registrationRejected:
                navTab = .register
                content.title = "Đăng ký ca thi bị từ chối"
                content.subtitle = reminder.courseSectionName
                content.body = reminder.detail?.isEmpty == false
                    ? "\(reminder.examPeriodName) · \(reminder.detail!)"
                    : "\(reminder.examPeriodName) · Chạm để đăng ký lại ca thi"

            case .eligibilityApproved:
                navTab = .schedule
                content.title = "Đã duyệt điều kiện dự thi"
                content.subtitle = reminder.courseSectionName
                content.body = Self.approvalBody(for: reminder, fallback: "\(reminder.examPeriodName) · Bạn đủ điều kiện dự thi")

            case .eligibilityBlocked:
                navTab = .schedule
                content.title = "Cập nhật điều kiện dự thi"
                content.subtitle = reminder.courseSectionName
                content.body = reminder.detail?.isEmpty == false
                    ? "\(reminder.examPeriodName) · \(reminder.detail!)"
                    : "\(reminder.examPeriodName) · Kiểm tra trạng thái dự thi"
            }

            content.sound = .default
            content.userInfo = NotificationNavigationTarget.examPortal(tab: navTab).userInfoDictionary()

            let triggerComponents = calendar.dateComponents(
                [.year, .month, .day, .hour, .minute, .second],
                from: reminder.triggerDate
            )
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: triggerComponents,
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: "\(Self.examIdentifierPrefix)\(reminder.id)",
                content: content,
                trigger: trigger
            )
            try await center.add(request)
        }

        Self.logger.info("Scheduled \(upcoming.count, privacy: .public) Exam Portal reminders")
    }

    func postImmediateExamPortalNotifications(_ alerts: [LocalExamPortalReminder]) async throws {
        guard !alerts.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        guard try await requestAuthorizationIfNeeded(center: center) else { return }

        let clockFormatter = DateFormatter()
        clockFormatter.locale = Locale(identifier: "vi_VN")
        clockFormatter.dateFormat = "HH:mm dd/MM"

        for (index, alert) in alerts.prefix(6).enumerated() {
            let content = UNMutableNotificationContent()
            let navTab: ExamPortalInitialTab

            switch alert.kind {
            case .upcomingExam:
                navTab = .schedule
                content.title = "Sắp đến giờ thi VAU"
                content.subtitle = alert.courseSectionName
                content.body = Self.approvalBody(for: alert, fallback: alert.examPeriodName)

            case .registrationOpened, .newRegistrationOpen:
                navTab = .register
                content.title = "Mở đăng ký ca thi mới"
                content.subtitle = alert.courseSectionName
                let closeSuffix = alert.eventDate > Date()
                    ? " · Hạn ĐK \(clockFormatter.string(from: alert.eventDate))"
                    : ""
                content.body = "\(alert.examPeriodName) · Chạm để chọn ngày & khung giờ thi\(closeSuffix)"

            case .registrationApproved:
                navTab = .schedule
                content.title = "Ca thi đã được duyệt"
                content.subtitle = alert.courseSectionName
                content.body = Self.approvalBody(for: alert, fallback: "\(alert.examPeriodName) · Chạm để xem lịch thi và số máy")

            case .registrationRejected:
                navTab = .register
                content.title = "Đăng ký ca thi bị từ chối"
                content.subtitle = alert.courseSectionName
                content.body = alert.detail?.isEmpty == false
                    ? "\(alert.examPeriodName) · \(alert.detail!)"
                    : "\(alert.examPeriodName) · Chạm để đăng ký lại nếu đợt còn mở"

            case .eligibilityApproved:
                navTab = .schedule
                content.title = "Đã duyệt điều kiện dự thi"
                content.subtitle = alert.courseSectionName
                content.body = Self.approvalBody(for: alert, fallback: "\(alert.examPeriodName) · Bạn đủ điều kiện dự thi")

            case .eligibilityBlocked:
                navTab = .schedule
                content.title = "Cảnh báo điều kiện dự thi"
                content.subtitle = alert.courseSectionName
                content.body = alert.detail?.isEmpty == false
                    ? "\(alert.examPeriodName) · \(alert.detail!)"
                    : "\(alert.examPeriodName) · Vui lòng kiểm tra trạng thái dự thi"
            }

            content.sound = .default
            content.userInfo = NotificationNavigationTarget.examPortal(tab: navTab).userInfoDictionary()

            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: TimeInterval(max(1, 1 + index)),
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: "\(Self.examImmediateIdentifierPrefix)\(alert.id)",
                content: content,
                trigger: trigger
            )
            try await center.add(request)
        }

        Self.logger.info("Posted \(min(alerts.count, 6), privacy: .public) immediate Exam Portal notifications")
    }

    private static func approvalBody(for reminder: LocalExamPortalReminder, fallback: String) -> String {
        var parts: [String] = []
        if let room = reminder.roomName, !room.isEmpty {
            parts.append("Phòng \(room)")
        }
        if let pc = reminder.computerName, !pc.isEmpty {
            parts.append("Máy \(pc)")
        }
        if parts.isEmpty {
            return fallback
        }
        return "\(reminder.examPeriodName) · " + parts.joined(separator: " · ")
    }

    func cancelAllExamPortalReminders() async {
        await removePending(withPrefix: Self.examIdentifierPrefix)
    }

    // MARK: - Helpers

    private func requestAuthorizationIfNeeded(center: UNUserNotificationCenter) async throws -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    private func removePending(withPrefix prefix: String) async {
        let center = UNUserNotificationCenter.current()
        let requests = await center.pendingNotificationRequests()
        let ownedIDs = requests
            .map(\.identifier)
            .filter { $0.hasPrefix(prefix) }
        guard !ownedIDs.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: ownedIDs)
    }

    private func makeUserInfo(for reminder: LocalStudyReminder) -> [AnyHashable: Any] {
        var info: [AnyHashable: Any] = NotificationNavigationTarget
            .schedule(date: reminder.classStartDate)
            .userInfoDictionary()
        info[PayloadKey.reminderID] = reminder.id
        info[PayloadKey.scheduleEntryID] = reminder.scheduleEntryID
        info[PayloadKey.subjectName] = reminder.subjectName
        info[PayloadKey.classStartTimestamp] = reminder.classStartDate.timeIntervalSince1970
        info[PayloadKey.triggerTimestamp] = reminder.triggerDate.timeIntervalSince1970
        info[PayloadKey.leadMinutes] = reminder.leadMinutes
        info[PayloadKey.isExam] = reminder.isExam
        if let roomCode = reminder.roomCode, !roomCode.isEmpty {
            info[PayloadKey.roomCode] = roomCode
        }
        return info
    }

    private func makeLMSUserInfo(for reminder: LocalLMSDeadlineReminder) -> [AnyHashable: Any] {
        var info: [AnyHashable: Any] = NotificationNavigationTarget
            .lms(
                courseIdentifier: reminder.courseIdentifier,
                preferTasksTab: reminder.courseIdentifier == nil
            )
            .userInfoDictionary()
        info[PayloadKey.reminderID] = reminder.id
        info[PayloadKey.lmsDeadlineID] = reminder.deadlineID
        info[PayloadKey.subjectName] = reminder.title
        info[PayloadKey.lmsCourseTitle] = reminder.courseTitle
        info[PayloadKey.lmsKind] = reminder.kind.rawValue
        info[PayloadKey.lmsEventKind] = reminder.eventKind.rawValue
        info[PayloadKey.lmsDueTimestamp] = reminder.dueDate.timeIntervalSince1970
        info[PayloadKey.triggerTimestamp] = reminder.triggerDate.timeIntervalSince1970
        info[PayloadKey.leadMinutes] = reminder.leadMinutes
        return info
    }

    private func parseReminder(from request: UNNotificationRequest) -> LocalStudyReminder? {
        let info = request.content.userInfo
        guard
            let reminderID = info[PayloadKey.reminderID] as? String,
            let scheduleEntryID = info[PayloadKey.scheduleEntryID] as? String,
            let subjectName = info[PayloadKey.subjectName] as? String,
            let classStartTimestamp = info[PayloadKey.classStartTimestamp] as? Double,
            let triggerTimestamp = info[PayloadKey.triggerTimestamp] as? Double
        else {
            return nil
        }

        let leadMinutes = info[PayloadKey.leadMinutes] as? Int ?? 30
        let isExam = info[PayloadKey.isExam] as? Bool ?? false
        let roomCode = info[PayloadKey.roomCode] as? String

        return LocalStudyReminder(
            id: reminderID,
            scheduleEntryID: scheduleEntryID,
            subjectName: subjectName,
            roomCode: roomCode,
            classStartDate: Date(timeIntervalSince1970: classStartTimestamp),
            triggerDate: Date(timeIntervalSince1970: triggerTimestamp),
            leadMinutes: leadMinutes,
            isExam: isExam
        )
    }
}
