// OpenFoodJournal — shared food summary row for Saved Foods and Containers.
// AGPL-3.0 License

import SwiftUI
import UIKit

/// Value-only display data. Container totals come from the tracking snapshot,
/// never from a SavedFood whose current nutrition may have changed.
struct FoodRowPresentation {
    struct Nutrition: Equatable {
        let calories: Double
        let protein: Double
        let carbs: Double
        let fat: Double

        init?(calories: Double?, protein: Double?, carbs: Double?, fat: Double?) {
            guard let calories, let protein, let carbs, let fat,
                  [calories, protein, carbs, fat].allSatisfy({ $0.isFinite && $0 >= 0 && $0 < Double(Int.max) })
            else { return nil }
            self.calories = calories
            self.protein = protein
            self.carbs = carbs
            self.fat = fat
        }
    }

    let name: String
    let brand: String?
    let detail: String?
    let nutrition: Nutrition?
    let kind: SavedFoodKind?
    let isOnShelf: Bool
    let ingredientCount: Int

    init(food: SavedFood) {
        name = food.name
        brand = food.brand
        detail = food.servingSize
        nutrition = Nutrition(calories: food.calories, protein: food.protein, carbs: food.carbs, fat: food.fat)
        kind = food.kind
        isOnShelf = food.isAvailableOnShelf()
        ingredientCount = food.calculatorIngredients.count
    }

    init(trackingFood food: SavedFood) {
        name = food.name
        brand = food.brand
        detail = nil
        nutrition = Nutrition(calories: food.calories, protein: food.protein, carbs: food.carbs, fat: food.fat)
        kind = nil
        isOnShelf = false
        ingredientCount = 0
    }

    init(container: TrackedContainer, now: Date = AppPresentationDate.now) {
        name = container.foodName
        brand = container.foodBrand
        kind = nil
        isOnShelf = false
        ingredientCount = 0
        if container.isActive {
            let days = max(0, Calendar.current.dateComponents([.day], from: container.startDate, to: now).day ?? 0)
            let tracking = days == 0 ? "Started today" : "\(days) day\(days == 1 ? "" : "s")"
            detail = "Start: \(Self.weight(container.startWeight)) · \(tracking)"
            nutrition = nil // No ending measurement: nothing consumed is known yet.
        } else {
            detail = container.consumedGrams.map { "Consumed \(Self.weight($0))" } ?? "Completed"
            nutrition = Nutrition(calories: container.consumedCalories, protein: container.consumedProtein,
                                  carbs: container.consumedCarbs, fat: container.consumedFat)
        }
    }

    private static func weight(_ grams: Double) -> String {
        guard grams.isFinite, grams >= 0 else { return "—" }
        return "\(grams.formatted(.number.precision(.fractionLength(0...1)))) g"
    }
}

struct SavedFoodRowView: View {
    let food: SavedFood
    var isSearchResult = false

    var body: some View {
        let summary = FoodRowPresentation(food: food)
        FoodSummaryRowView(summary: summary, iconFood: food, isSearchResult: isSearchResult) {
            FoodRowTrailingSummary(summary: summary)
        }
    }
}

/// Shared geometry, typography, icon preference and calorie presentation.
/// The caller supplies only its own trailing action or shared nutrition pill.
struct FoodSummaryRowView<Trailing: View>: View {
    let summary: FoodRowPresentation
    let iconFood: SavedFood?
    var isSearchResult = false
    @ViewBuilder let trailing: () -> Trailing
    @AppStorage(FoodBankEmojiSettings.useGeneratedIconImagesKey) private var useGeneratedIconImages = FoodBankEmojiSettings.defaultEnabled
    @State private var generatedIconAnimationTrigger = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .center, spacing: 2) {
                if useGeneratedIconImages {
                    if let data = iconFood?.generatedIconImageData, let image = UIImage(data: data) {
                        GeneratedFoodIconImage(image: image, animationTrigger: generatedIconAnimationTrigger)
                            .transition(.scale(scale: 0.82).combined(with: .opacity))
                    } else {
                        Image(systemName: "photo.circle")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .frame(width: FoodIconMetrics.imageSize, height: FoodIconMetrics.imageSize)
                    }
                    calorieCaption
                } else if let emoji = iconFood?.normalizedEmoji {
                    Text(emoji).font(.title3)
                    calorieCaption
                } else if summary.kind == .calculator {
                    Image(systemName: "slider.horizontal.3")
                        .font(.headline)
                        .foregroundStyle(.teal)
                    Text("\(summary.ingredientCount)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .ofjNumericTextTransition(value: summary.ingredientCount)
                } else if summary.kind == nil {
                    // Compact tracking rows use a neutral placeholder when no
                    // linked icon is available, without inventing food artwork.
                    Image(systemName: "fork.knife")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    calorieCaption
                } else if let nutrition = summary.nutrition {
                    Text("\(Int(nutrition.calories))")
                        .font(.headline)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .ofjNumericTextTransition(value: nutrition.calories)
                    Text("cal")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: FoodIconMetrics.columnWidth)

            foodDetails
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.vertical, 4)
        .animation(.smooth(duration: 0.2), value: iconFood?.hasGeneratedFoodIconImage ?? false)
        .onChange(of: iconFood?.generatedIconImageUpdatedAt) { _, newValue in
            guard useGeneratedIconImages, newValue != nil,
                  iconFood?.hasGeneratedFoodIconImage == true else { return }
            generatedIconAnimationTrigger += 1
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var calorieCaption: some View {
        if let nutrition = summary.nutrition {
            Text("\(Int(nutrition.calories)) cal")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .ofjNumericTextTransition(value: nutrition.calories)
        }
    }

    private var foodDetails: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let brand = summary.brand, !brand.isEmpty {
                Text(brand)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(isSearchResult ? 2 : 1)
            }

            let suffix = Text("(on shelf)").font(.caption).foregroundStyle(.secondary)
            let name = Text(verbatim: summary.name)
            (summary.isOnShelf ? Text("\(name) \(suffix)") : name)
                .font(.body.weight(.medium))
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)

            if summary.kind == .calculator {
                Label("Calculator · \(summary.ingredientCount) ingredient\(summary.ingredientCount == 1 ? "" : "s")", systemImage: "slider.horizontal.3")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if summary.kind == .composite {
                Label("Composite", systemImage: "square.stack.3d.up")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if let detail = summary.detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            }
        }
    }
}

struct FoodRowTrailingSummary: View {
    let summary: FoodRowPresentation

    var body: some View {
        if summary.kind == .calculator {
            Text("\(summary.ingredientCount) item\(summary.ingredientCount == 1 ? "" : "s")")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .ofjNumericTextTransition(value: summary.ingredientCount)
        } else if let nutrition = summary.nutrition {
            FoodMacroPill(protein: nutrition.protein, carbs: nutrition.carbs, fat: nutrition.fat)
        }
    }
}

enum FoodIconMetrics {
    static let imageSize: CGFloat = 51
    static let columnWidth: CGFloat = 58
    static let shineWidth: CGFloat = imageSize * 0.3
    static let shineHeight: CGFloat = imageSize * 1.7
    static let shineTravel: CGFloat = imageSize
    static let sparkleSize: CGFloat = 18
    static let sparkleOffset: CGFloat = imageSize * 0.15
}

private struct GeneratedFoodIconImage: View {
    let image: UIImage
    let animationTrigger: Int

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(
                width: FoodIconMetrics.imageSize,
                height: FoodIconMetrics.imageSize
            )
            .clipShape(Circle())
            .overlay {
                FoodIconShine(animationTrigger: animationTrigger)
                    .clipShape(Circle())
            }
            .overlay(alignment: .topTrailing) {
                FoodIconSparklePulse(animationTrigger: animationTrigger)
                    .offset(
                        x: FoodIconMetrics.sparkleOffset,
                        y: -FoodIconMetrics.sparkleOffset
                    )
            }
            .keyframeAnimator(
                initialValue: FoodIconRevealValues(),
                trigger: animationTrigger
            ) { content, value in
                content
                    .scaleEffect(value.scale)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    CubicKeyframe(1.1, duration: 0.14)
                    CubicKeyframe(0.98, duration: 0.12)
                    CubicKeyframe(1.0, duration: 0.14)
                }
            }
    }
}

private struct FoodIconRevealValues {
    var scale: CGFloat = 1
}

private struct FoodIconShine: View {
    let animationTrigger: Int

    var body: some View {
        Color.clear
            .overlay {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                .clear,
                                .white.opacity(0.72),
                                .clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(
                        width: FoodIconMetrics.shineWidth,
                        height: FoodIconMetrics.shineHeight
                    )
                    .rotationEffect(.degrees(28))
                    .keyframeAnimator(
                        initialValue: FoodIconShineValues(),
                        trigger: animationTrigger
                    ) { content, value in
                        content
                            .opacity(value.opacity)
                            .offset(x: value.xOffset)
                    } keyframes: { _ in
                        KeyframeTrack(\.opacity) {
                            LinearKeyframe(0, duration: 0.04)
                            CubicKeyframe(0.9, duration: 0.12)
                            CubicKeyframe(0, duration: 0.26)
                        }
                        KeyframeTrack(\.xOffset) {
                            LinearKeyframe(-FoodIconMetrics.shineTravel, duration: 0.04)
                            CubicKeyframe(FoodIconMetrics.shineTravel, duration: 0.38)
                        }
                    }
            }
    }
}

private struct FoodIconShineValues {
    var opacity: Double = 0
    var xOffset: CGFloat = -FoodIconMetrics.shineTravel
}

private struct FoodIconSparklePulse: View {
    let animationTrigger: Int

    var body: some View {
        Image(systemName: "sparkles")
            .font(.system(size: FoodIconMetrics.sparkleSize, weight: .semibold))
            .foregroundStyle(.yellow, .orange)
            .shadow(color: .orange.opacity(0.35), radius: 2)
            .frame(
                width: FoodIconMetrics.sparkleSize,
                height: FoodIconMetrics.sparkleSize
            )
            .accessibilityHidden(true)
            .keyframeAnimator(
                initialValue: FoodIconSparkleValues(),
                trigger: animationTrigger
            ) { content, value in
                content
                    .opacity(value.opacity)
                    .scaleEffect(value.scale)
                    .offset(y: value.yOffset)
            } keyframes: { _ in
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(0, duration: 0.03)
                    CubicKeyframe(1, duration: 0.12)
                    CubicKeyframe(0, duration: 0.34)
                }
                KeyframeTrack(\.scale) {
                    CubicKeyframe(0.7, duration: 0.03)
                    CubicKeyframe(1.18, duration: 0.18)
                    CubicKeyframe(0.85, duration: 0.28)
                }
                KeyframeTrack(\.yOffset) {
                    LinearKeyframe(2, duration: 0.03)
                    CubicKeyframe(-4, duration: 0.46)
                }
            }
    }
}

private struct FoodIconSparkleValues {
    var opacity: Double = 0
    var scale: CGFloat = 0.7
    var yOffset: CGFloat = 2
}
