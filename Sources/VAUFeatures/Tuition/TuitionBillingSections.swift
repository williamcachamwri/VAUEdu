import SwiftUI
import VAUCore
import VAUDesignSystem

extension TuitionBillingView {
    @ViewBuilder func installments(_ data: TuitionBilling.Schedule) -> some View {
        if let payment = data.openPayment {
            Button { model.show(payment) } label: {
                VStack(spacing: 12) {
                    amountCard(BillingText.status(payment, vi: vi), payment.amount, symbol: "qrcode",
                               left: (vi ? "Khởi tạo" : "Created", BillingText.date(payment.createdAt)),
                               right: (vi ? "Hết hạn" : "Expires", payment.expiresAt.map(BillingText.date) ?? "—"))
                    HStack {
                        Text(vi ? "Xem mã và trạng thái" : "View QR and status").font(.headline)
                        Spacer()
                        VAUIcon("chevron.right").font(.footnote)
                    }
                    .foregroundStyle(palette.accentBlue)
                    .padding(.horizontal, 16).frame(minHeight: 44)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.obsidianPressable)
            .disabled(model.loading || model.writing)
        } else {
            let count = model.selected.count
            let canCreate = model.total > 0 && !model.loading && !model.writing
            amountCard(vi ? "Tổng cần đóng" : "Amount due",
                       data.totalAmount, symbol: "calendar",
                       left: (vi ? "Đã chọn" : "Selected", vi ? "\(count) / \(data.items.count) khoản" : "\(count) / \(data.items.count) items"),
                       right: (vi ? "Số tiền đã chọn" : "Selected amount", BillingText.money(model.total)),
                       progress: data.items.isEmpty ? nil : CGFloat(count) / CGFloat(data.items.count))
            if data.items.isEmpty {
                Text(vi ? "Chưa có khoản thu để chọn." : "No items available for payment.")
                    .foregroundStyle(palette.secondaryInk)
            } else {
                HStack {
                    heading(vi ? "Khoản cần đóng" : "Payable items")
                    Spacer()
                    let all = model.selected.count == data.items.count
                    Button(all ? (vi ? "Bỏ chọn" : "Clear") : (vi ? "Chọn tất cả" : "Select all")) {
                        model.selection = Set(data.items.filter { !all || $0.isMandatory }.map(\.key))
                    }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.obsidianPressable)
                    .foregroundStyle(palette.accentBlue)
                    .disabled(model.writing || model.loading || data.items.allSatisfy(\.isMandatory))
                }
                ObsidianCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(data.items) { item in
                            if item.id != data.items.first?.id { ObsidianDivider(inset: 48) }
                            selectRow(item)
                        }
                    }
                }
                Button {
                    confirming = true
                } label: {
                    HStack {
                        if model.writing { ProgressView() } else { VAUIcon("qrcode") }
                        Text(vi ? "Tạo mã thanh toán" : "Create payment QR").font(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(canCreate ? palette.canvas : palette.secondaryInk)
                    .background(canCreate ? palette.primaryInk : palette.surface, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.obsidianPressable)
                .disabled(!canCreate)
                .confirmationDialog(vi ? "Xác nhận tạo mã" : "Confirm payment QR", isPresented: $confirming, titleVisibility: .visible) {
                    Button(vi ? "Tạo mã" : "Create QR") { Task { await model.create() } }
                    Button(vi ? "Quay lại" : "Back", role: .cancel) {}
                } message: {
                    Text((vi ? "\(model.selected.count) khoản · " : "\(model.selected.count) items · ") +
                         BillingText.money(model.total) + "\n" +
                         (vi ? "Tạo mã chưa chuyển tiền." : "Creating a QR does not transfer money."))
                }
            }
        }
        credit(data.credit)
        if let plan = data.plan, !plan.installments.isEmpty {
            TuitionPlanRows(plan: plan, vi: vi)
        }
    }

    private func selectRow(_ item: TuitionBilling.Item) -> some View {
        let checked = item.isMandatory || model.selection.contains(item.key)
        return Button {
            if checked { model.selection.remove(item.key) } else { model.selection.insert(item.key) }
        } label: {
            HStack(spacing: 12) {
                VAUIcon(checked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(checked ? palette.accentBlue : palette.tertiaryInk)
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.description ?? item.feeTypeName ?? item.code)
                        .font(.subheadline.weight(.medium)).foregroundStyle(palette.primaryInk)
                    Text([item.code, item.semesterName, item.dueDate.map(BillingText.date),
                          item.isMandatory ? (vi ? "Bắt buộc" : "Required") : nil]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(item.isOverdue ? palette.danger : palette.secondaryInk)
                    Text(BillingText.money(item.amount)).monospacedDigit().foregroundStyle(palette.primaryInk)
                }
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading).padding(16).contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable)
        .accessibilityAddTraits(checked ? .isSelected : [])
        .disabled(item.isMandatory || model.loading || model.writing)
    }

    @ViewBuilder func debtList(_ data: TuitionBilling.Debts) -> some View {
        let courses = data.courseFees.filter { (semester == nil || $0.semesterId == semester) && (!onlyDue || $0.debt > 0) }
        let other = data.otherFees.filter { !onlyDue || $0.debt > 0 }
        amountCard(vi ? "Tổng công nợ" : "Total outstanding", data.courseDebtTotal + data.otherDebtTotal,
                   symbol: "doc.text.magnifyingglass",
                   left: (vi ? "Học phần" : "Courses", BillingText.money(data.courseDebtTotal)),
                   right: (vi ? "Khoản khác" : "Other fees", BillingText.money(data.otherDebtTotal)))
        credit(data.credit)
        HStack {
            FlightFilter(vi ? "Tất cả" : "All", selected: !onlyDue) { onlyDue = false }
            FlightFilter(vi ? "Còn nợ" : "Outstanding", selected: onlyDue) { onlyDue = true }
        }
        BillingPair {
            heading(vi ? "Học phần" : "Course fees")
        } trailing: {
            semesterMenu(data)
        }
        feeRows(courses, showTerm: semester == nil)
        heading(vi ? "Khoản thu khác" : "Other fees")
        feeRows(other, showTerm: true)
    }

    private func semesterMenu(_ data: TuitionBilling.Debts) -> some View {
        let all = vi ? "Tất cả học kỳ" : "All semesters"
        let selected = data.semesters.first { $0.id == semester }?.name ?? all
        return Menu {
            Picker(vi ? "Học kỳ" : "Semester", selection: $semester) {
                Text(all).tag(nil as Int?)
                ForEach(data.semesters) { term in Text(term.name).tag(Optional(term.id)) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(selected).lineLimit(1).minimumScaleFactor(0.76)
                VAUIcon("chevron.up.chevron.down").font(.caption2.weight(.semibold))
            }
            .font(.subheadline.weight(.medium)).foregroundStyle(palette.accentBlue)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(palette.surface, in: Capsule()).frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(vi ? "Học kỳ" : "Semester")
        .accessibilityValue(selected)
        .onChange(of: data.semesters.map(\.id), initial: true) { _, ids in
            if let semester, !ids.contains(semester) { self.semester = nil }
        }
    }

    @ViewBuilder private func feeRows(_ rows: [TuitionBilling.Fee], showTerm: Bool) -> some View {
        if rows.isEmpty {
            Text(vi ? "Không có khoản phù hợp." : "No matching fees.").foregroundStyle(palette.secondaryInk)
        } else {
            TuitionFeeRows(rows: rows, showTerm: showTerm, vi: vi)
        }
    }
}

struct TuitionFeeRows: View {
    @Environment(\.vauPalette) private var palette
    let rows: [TuitionBilling.Fee]
    let showTerm: Bool
    let vi: Bool

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, fee in
                if index > 0 { ObsidianDivider(inset: 16) }
                BillingDisclosure(vi: vi) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(fee.name)
                            .font(.body.weight(.semibold))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text([fee.courseSectionCode ?? fee.code, showTerm ? fee.semesterName ?? fee.schoolYear : nil]
                             .compactMap { $0 }.joined(separator: " · "))
                            .font(.caption.monospacedDigit()).foregroundStyle(palette.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                        if fee.debt > 0 {
                            Text((vi ? "Còn nợ " : "Due ") + BillingText.money(fee.debt))
                                .foregroundStyle(palette.accentCopper)
                        } else if fee.debt < 0 {
                            Text((vi ? "Đóng dư " : "Overpayment ") + BillingText.money(abs(fee.debt)))
                        } else if fee.isPaid && fee.paidAmount > 0 {
                            Text((vi ? "Đã đóng " : "Paid ") + BillingText.money(fee.paidAmount))
                                .foregroundStyle(palette.success)
                        } else {
                            Text(vi ? "Không còn nợ" : "No outstanding balance").foregroundStyle(palette.secondaryInk)
                        }
                    }.font(.footnote.weight(.medium).monospacedDigit())
                } detail: {
                    VStack(alignment: .leading, spacing: 8) {
                        Divider()
                        if let status = fee.registrationStatus { Text(status) }
                        if let tuition = fee.tuition { LabeledContent(vi ? "Học phí" : "Tuition", value: BillingText.money(tuition)) }
                        LabeledContent(vi ? "Phải đóng" : "Required", value: BillingText.money(fee.amountRequired))
                        LabeledContent(vi ? "Đã đóng" : "Paid", value: BillingText.money(fee.paidAmount))
                        if let date = fee.paidDate { LabeledContent(vi ? "Ngày đóng" : "Paid on", value: BillingText.date(date)) }
                        if let value = fee.offsetIn, value != 0 { LabeledContent(vi ? "Bù trừ vào" : "Offset in", value: BillingText.money(value)) }
                        if let value = fee.offsetOut, value != 0 { LabeledContent(vi ? "Bù trừ ra" : "Offset out", value: BillingText.money(value)) }
                        LabeledContent(vi ? "Hoàn trả" : "Refund", value: BillingText.money(fee.refundAmount))
                    }.font(.subheadline).monospacedDigit()
                }
                .id([fee.semesterName ?? fee.schoolYear ?? "", fee.courseSectionCode ?? fee.code])
            }
        }
        .background(palette.surface, in: .rect(cornerRadius: 20))
    }
}
