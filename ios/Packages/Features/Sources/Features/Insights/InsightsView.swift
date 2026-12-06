import SwiftUI
import AI
import Domain
import DesignSystem

/// A month of money at a glance: what went out and came in, how it
/// compares with before, and who you paid most. Numbers are worked out in
/// Swift from your transactions (docs/PROJECT.md, "Smart insights").
public struct InsightsView: View {
    @Environment(\.koshScreen) private var screen
    @AppStorage(KoshSettingsKey.hideBalances) private var hideBalances = false
    @State private var viewModel: InsightsViewModel
    private let onAskAssistant: @MainActor () -> Void

    public init(tools: AssistantTools, onAskAssistant: @escaping @MainActor () -> Void) {
        _viewModel = State(initialValue: InsightsViewModel(tools: tools))
        self.onAskAssistant = onAskAssistant
    }

    public var body: some View {
        @Bindable var viewModel = viewModel
        ScrollView {
            VStack(alignment: .leading, spacing: screen.h(KoshSpacing.l)) {
                Picker("Month", selection: $viewModel.month) {
                    ForEach(InsightsViewModel.Month.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                if let message = viewModel.errorMessage {
                    InfoBanner(.error, message: message, actionTitle: "Try again") {
                        Task { await viewModel.load() }
                    }
                }

                if let insight = viewModel.insight {
                    if insight.summary.transactionCount == 0 {
                        ContentUnavailableView(
                            "No payments yet",
                            systemImage: "chart.pie",
                            description: Text("Nothing moved in \(insight.summary.periodTitle). Insights show up once you pay or get paid.")
                        )
                    } else {
                        content(insight)
                    }
                } else if viewModel.errorMessage == nil {
                    placeholder
                }
            }
            .koshContentColumn()
            .padding(.vertical, screen.h(KoshSpacing.m))
        }
        .background(KoshColor.background)
        .navigationTitle("Insights")
        .refreshable { await viewModel.load() }
        // Runs on appear (fresh after a payment) and again when the month changes.
        .task(id: viewModel.month) { await viewModel.load() }
    }

    // MARK: - Sections

    @ViewBuilder
    private func content(_ insight: MonthInsight) -> some View {
        totalsCard(insight)
        if !insight.paidPeople.isEmpty {
            whoYouPaid(insight)
        }
        AICard {
            Text("What stands out")
                .font(KoshFont.headline(screen))
                .foregroundStyle(KoshColor.textPrimary)
            if hideBalances {
                Text("Amounts are hidden. Turn off Hide balances in Settings to see these.")
                    .font(KoshFont.subhead(screen))
                    .foregroundStyle(KoshColor.textSecondary)
            } else {
                ForEach(insight.notes, id: \.self) { note in
                    Label {
                        Text(note).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(KoshColor.aiAccent)
                    }
                    .font(KoshFont.subhead(screen))
                    .foregroundStyle(KoshColor.textPrimary)
                }
            }
        }
        SecondaryButton("Ask about your spending") { onAskAssistant() }
    }

    private func totalsCard(_ insight: MonthInsight) -> some View {
        let summary = insight.summary
        return VStack(alignment: .leading, spacing: screen.h(KoshSpacing.s)) {
            Text(summary.periodTitle)
                .font(KoshFont.headline(screen))
                .foregroundStyle(KoshColor.textPrimary)
            VStack(alignment: .leading, spacing: KoshSpacing.xxs) {
                Text("Sent")
                    .font(KoshFont.subhead(screen))
                    .foregroundStyle(KoshColor.textSecondary)
                AmountText(paise: summary.totalSent.paise, size: screen.font(34), weight: .bold, isHidden: hideBalances)
                    .foregroundStyle(KoshColor.moneyOut)
            }
            .accessibilityElement(children: .combine)
            if let percent = insight.sentChangePercent {
                changeChip(percent, comparedWith: insight.comparisonTitle)
            }
            Divider().overlay(KoshColor.divider)
            DetailRow("Received") {
                AmountText(paise: summary.totalReceived.paise, size: screen.font(15), weight: .medium, sign: .plusIfPositive, isHidden: hideBalances)
                    .foregroundStyle(KoshColor.success)
            }
            DetailRow("Payments", text: "\(summary.transactionCount)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .koshCard(padding: screen.w(KoshSpacing.l))
    }

    /// Up is amber, not red: spending more isn't an error.
    private func changeChip(_ percent: Int, comparedWith title: String) -> some View {
        let isUp = percent > 0
        let text = percent == 0 ? "Same as \(title)" : "\(abs(percent))% \(isUp ? "more" : "less") than \(title)"
        return Label(text, systemImage: percent == 0 ? "equal" : (isUp ? "arrow.up.right" : "arrow.down.right"))
            .font(KoshFont.caption(screen).weight(.semibold))
            .foregroundStyle(isUp ? KoshColor.onWarningContainer : KoshColor.onSuccessContainer)
            .padding(.horizontal, KoshSpacing.s)
            .padding(.vertical, KoshSpacing.xxs)
            .background(isUp ? KoshColor.warningContainer : KoshColor.successContainer, in: Capsule())
    }

    private func whoYouPaid(_ insight: MonthInsight) -> some View {
        let people = Array(insight.paidPeople.prefix(5))
        let top = max(people.first?.sent.paise ?? 1, 1)
        return VStack(alignment: .leading, spacing: screen.h(KoshSpacing.s)) {
            Text("Who you paid")
                .font(KoshFont.headline(screen))
                .foregroundStyle(KoshColor.textPrimary)
            ForEach(people) { total in
                VStack(alignment: .leading, spacing: KoshSpacing.xxs) {
                    HStack(spacing: KoshSpacing.s) {
                        InitialsAvatar(name: total.person.name, size: screen.square(32))
                        Text(total.person.name)
                            .font(KoshFont.subhead(screen))
                            .foregroundStyle(KoshColor.textPrimary)
                        Spacer(minLength: 0)
                        AmountText(paise: total.sent.paise, size: screen.font(15), isHidden: hideBalances)
                            .foregroundStyle(KoshColor.moneyOut)
                    }
                    // Bar length is this person's share of the top amount.
                    GeometryReader { proxy in
                        Capsule()
                            .fill(KoshColor.primary.opacity(0.8))
                            .frame(width: max(proxy.size.width * CGFloat(total.sent.paise) / CGFloat(top), 6))
                    }
                    .frame(height: 6)
                    .background(KoshColor.divider, in: Capsule())
                    .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .koshCard(padding: screen.w(KoshSpacing.l))
    }

    private var placeholder: some View {
        VStack(alignment: .leading, spacing: screen.h(KoshSpacing.s)) {
            Text("December").font(KoshFont.headline(screen))
            Text("Sent").font(KoshFont.subhead(screen))
            AmountText(paise: 0, size: screen.font(34), weight: .bold)
            Text("Received ₹ 0.00 · Payments 0").font(KoshFont.subhead(screen))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .koshCard(padding: screen.w(KoshSpacing.l))
        .redacted(reason: .placeholder)
    }
}
