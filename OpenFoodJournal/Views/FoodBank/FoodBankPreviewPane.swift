// OpenFoodJournal — iPad Food Bank nutrition preview (Design A)
// AGPL-3.0 License
//
// On a wide iPad window the Food Bank list selects instead of immediately
// opening the log sheet; this pane previews the selected saved food against
// the day it would be logged to. Logging and editing are explicit, labeled
// buttons that open the same sheets the iPhone row tap and context menu use.

import SwiftUI
import UIKit

struct FoodBankPreviewPane: View {
    let food: SavedFood
    let logDate: Date
    let onLog: () -> Void
    let onEdit: () -> Void
    let onToggleShelf: () -> Void

    @Environment(NutritionStore.self) private var nutritionStore
    @Environment(UserGoals.self) private var goals

    var body: some View {
        _ = nutritionStore.changeCount
        let dayTotals = JournalDayTotals(entries: nutritionStore.fetchLog(for: logDate)?.safeEntries ?? [])
        return ScrollView {
            VStack(alignment: .leading, spacing: OFJSpace.s20) {
                header
                actionRow
                macroCard(dayTotals: dayTotals)
                if !food.micronutrients.isEmpty {
                    micronutrientCard
                }
            }
            .padding(OFJSpace.s20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("food-bank.preview")
    }

    // MARK: - Sections

    private var header: some View {
        HStack(alignment: .top, spacing: OFJSpace.s16) {
            icon
                .frame(width: 64, height: 64)
                .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 16))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: OFJSpace.s4) {
                if let brand = food.brand, !brand.isEmpty {
                    Text(brand)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                // On Shelf follows the name inline (same text run), so a short
                // name keeps it on the first line and a long one wraps naturally.
                nameWithShelfBadge
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: OFJSpace.s8) {
                    Text(servingText)
                    if food.kind != .single {
                        Text(food.kind == .composite ? "Composite" : "Calculator")
                            .padding(.horizontal, OFJSpace.s6)
                            .padding(.vertical, OFJSpace.s2)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            }
        }
    }

    private var nameWithShelfBadge: Text {
        let name = Text(food.name).font(.title2.weight(.bold))
        guard food.isOnShelf else { return name }
        let badge = Text("\(Image(systemName: "cabinet.fill")) On Shelf")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.green)
        return Text("\(name)  \(badge)")
    }

    @ViewBuilder
    private var icon: some View {
        if let data = food.generatedIconImageData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .padding(OFJSpace.s6)
        } else {
            Text(food.emoji ?? "🍽️")
                .font(.system(size: 36))
        }
    }

    private var actionRow: some View {
        VStack(spacing: OFJSpace.s8) {
            Button(action: onLog) {
                Label("Log to Journal", systemImage: "plus.circle.fill")
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .accessibilityIdentifier("food-bank.preview.log")

            HStack(spacing: OFJSpace.s8) {
                Button(action: onEdit) {
                    Label(food.kind == .single ? "Edit Food" : "Edit Template", systemImage: "pencil")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .accessibilityHint("Changes this saved food for future logs. Past journal entries are unchanged.")
                .accessibilityIdentifier("food-bank.preview.edit")

                Button(action: onToggleShelf) {
                    Label(food.isOnShelf ? "Remove from Shelf" : "Add to Shelf",
                          systemImage: food.isOnShelf ? "cabinet.fill" : "cabinet")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .accessibilityIdentifier("food-bank.preview.shelf")
            }
            .controlSize(.regular)
        }
    }

    private func macroCard(dayTotals: JournalDayTotals) -> some View {
        VStack(alignment: .leading, spacing: OFJSpace.s14) {
            HStack(alignment: .firstTextBaseline, spacing: OFJSpace.s6) {
                Text(NutritionFormat.number(food.calories))
                    .font(OFJType.nutritionDisplay)
                Text("kcal per \(servingText.lowercased())")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text(dayLabel)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            previewRow(label: "Calories", unit: "kcal", amount: food.calories, eaten: dayTotals.calories,
                       goal: goals.dailyCalories, color: OFJColor.calories)
            previewRow(label: "Protein", unit: "g", amount: food.protein, eaten: dayTotals.protein,
                       goal: goals.dailyProtein, color: OFJColor.journalProtein)
            previewRow(label: "Carbs", unit: "g", amount: food.carbs, eaten: dayTotals.carbs,
                       goal: goals.dailyCarbs, color: OFJColor.journalCarbohydrates)
            previewRow(label: "Fat", unit: "g", amount: food.fat, eaten: dayTotals.fat,
                       goal: goals.dailyFat, color: OFJColor.journalFat)
        }
        .padding(OFJSpace.s16)
        .modifier(JournalOverviewSurface())
    }

    /// Shows what is already eaten on the log day and, as a lighter segment,
    /// what one serving of this food would add.
    private func previewRow(label: String, unit: String, amount: Double, eaten: Double, goal: Double, color: Color) -> some View {
        let after = eaten + amount
        return VStack(alignment: .leading, spacing: OFJSpace.s6) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).font(.subheadline.weight(.semibold))
                Text("+\(NutritionFormat.number(amount)) \(unit)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(color)
                Spacer()
                Text("\(NutritionFormat.number(eaten)) → \(NutritionFormat.number(after)) of \(NutritionFormat.number(goal))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            GeometryReader { proxy in
                let width = proxy.size.width
                let scale = max(goal, after, 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule().fill(color.opacity(0.35)).frame(width: width * min(1, after / scale))
                    Capsule().fill(color.gradient).frame(width: width * min(1, eaten / scale))
                    if goal > 0, after > goal {
                        Rectangle().fill(Color.primary.opacity(0.55)).frame(width: 2)
                            .offset(x: width * goal / scale - 1)
                    }
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), adds \(NutritionFormat.number(amount)) \(JournalNutrientGoal.spokenUnit(unit)). \(NutritionFormat.number(eaten)) eaten, \(NutritionFormat.number(after)) after logging, goal \(NutritionFormat.number(goal)).")
    }

    private var micronutrientCard: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s8) {
            Text("Recorded micronutrients")
                .font(.headline)
            ForEach(food.micronutrients.keys.sorted(), id: \.self) { key in
                if let value = food.micronutrients[key] {
                    HStack {
                        Text(KnownMicronutrients.nutrient(forID: key)?.name ?? key.capitalized)
                        Spacer()
                        Text("\(NutritionFormat.number(value.value)) \(value.unit)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    .frame(minHeight: 28)
                }
            }
        }
        .padding(OFJSpace.s16)
        .modifier(JournalOverviewSurface())
    }

    // MARK: - Text

    private var servingText: String {
        let quantity = (food.servingQuantity ?? 1).formatted(.number.precision(.fractionLength(0...2)))
        return "\(quantity) \(food.servingUnit ?? "serving")"
    }

    private var dayLabel: String {
        if Calendar.current.isDate(logDate, inSameDayAs: AppPresentationDate.now) {
            return "Adds to today"
        }
        return "Adds to \(logDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))"
    }
}
