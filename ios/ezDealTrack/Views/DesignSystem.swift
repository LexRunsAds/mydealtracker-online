import SwiftUI

enum EZTheme {
    static let background = Color(red: 0.035, green: 0.050, blue: 0.065)
    static let surface = Color(red: 0.075, green: 0.090, blue: 0.110)
    static let raised = Color(red: 0.110, green: 0.130, blue: 0.150)
    static let accent = Color(red: 0.69, green: 0.96, blue: 0.30)
    static let muted = Color(red: 0.62, green: 0.67, blue: 0.72)
    static let amber = Color(red: 1.0, green: 0.74, blue: 0.34)
    static let blue = Color(red: 0.41, green: 0.72, blue: 1.0)
    static let border = Color.white.opacity(0.075)

    static func statusColor(_ deal: Deal) -> Color {
        if deal.isComplete { return accent }
        if deal.status == "Issue / Needs Attention" { return .red }
        if deal.status == "Holding" { return amber }
        return deal.isDelivered ? accent : blue
    }
}

struct EZCard<Content: View>: View {
    var highlighted = false
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(highlighted ? EZTheme.accent.opacity(0.09) : EZTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(highlighted ? EZTheme.accent.opacity(0.19) : EZTheme.border, lineWidth: 1))
    }
}

struct SectionHeading: View {
    let title: String
    var subtitle: String? = nil
    var count: Int? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(.white)
                if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(EZTheme.muted) }
            }
            Spacer(minLength: 8)
            if let count {
                Text("\(count)").font(.caption.weight(.semibold)).monospacedDigit()
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(EZTheme.raised).clipShape(Capsule())
            }
        }
    }
}

struct EZPrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(EZTheme.background)
            .background(EZTheme.accent.opacity(configuration.isPressed ? 0.76 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

struct StatusBadge: View {
    let title: String
    var color: Color = EZTheme.accent

    var body: some View {
        Text(title)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(color.opacity(0.12))
            .clipShape(Capsule())
    }
}

struct MetricTile: View {
    let title: String
    let value: Int
    let symbol: String
    var color: Color = EZTheme.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol).font(.subheadline).foregroundStyle(color)
                .frame(minHeight: 22, alignment: .leading)
            Text("\(value)").font(.system(.title, design: .rounded).weight(.semibold)).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(EZTheme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
        .background(EZTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

struct EmptyCard: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        EZCard {
            VStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 30, weight: .light)).foregroundStyle(EZTheme.accent)
                Text(title).font(.headline)
                Text(message).font(.subheadline).foregroundStyle(EZTheme.muted).multilineTextAlignment(.center)
            }.frame(maxWidth: .infinity).padding(.vertical, 14)
        }
    }
}

struct InlineError: View {
    let message: String
    var body: some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.subheadline)
            .foregroundStyle(EZTheme.amber)
            .fixedSize(horizontal: false, vertical: true)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(EZTheme.amber.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .accessibilityIdentifier("errorMessage")
    }
}

struct DealRow: View {
    let deal: Deal

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13).fill(EZTheme.raised).frame(width: 44, height: 44)
                    Image(systemName: "car.side.fill").foregroundStyle(EZTheme.accent)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(deal.customerName).font(.headline).foregroundStyle(.white).multilineTextAlignment(.leading)
                    Text("\(deal.stockNumber.isEmpty ? "No stock #" : "#" + deal.stockNumber) · \(deal.vehicleType)")
                        .font(.caption).foregroundStyle(EZTheme.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(EZTheme.muted).padding(.top, 6)
            }
            HStack {
                StatusBadge(title: deal.isComplete ? "Complete" : deal.status, color: EZTheme.statusColor(deal))
                Spacer()
                Text("\(deal.completedCount)/7 done").font(.caption).foregroundStyle(EZTheme.muted).monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(EZTheme.raised)
                    Capsule().fill(EZTheme.statusColor(deal)).frame(width: geo.size.width * deal.checklistProgress)
                }
            }.frame(height: 4).accessibilityHidden(true)
        }
        .padding(17)
        .background(EZTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(EZTheme.border, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("dealRow_\(deal.id)")
    }
}

struct MonthPicker: View {
    @Binding var month: String
    let deals: [Deal]

    private var months: [String] {
        let existing = deals.map { String($0.saleDate.prefix(7)) }.filter { $0.count == 7 }
        return Array(Set(existing + [DateOnly.month(Date()), month])).sorted(by: >)
    }

    var body: some View {
        Menu {
            ForEach(months, id: \.self) { item in
                Button { month = item } label: {
                    if item == month { Label(DateOnly.monthLabel(item), systemImage: "checkmark") }
                    else { Text(DateOnly.monthLabel(item)) }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "calendar")
                Text(DateOnly.monthLabel(month)).fontWeight(.medium)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .font(.subheadline).foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 11)
            .background(EZTheme.surface).clipShape(Capsule())
        }
        .accessibilityLabel("Selected month, \(DateOnly.monthLabel(month))")
    }
}

extension View {
    func ezScreen() -> some View {
        self.background(EZTheme.background)
            .toolbarBackground(EZTheme.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}
