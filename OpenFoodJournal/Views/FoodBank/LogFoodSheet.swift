// OpenFoodJournal — LogFoodSheet
// Presented when the user taps a saved food in the Food Bank.
// Shows the food's nutrition details and lets the user pick a meal type,
// then logs it to today's journal with one tap.
// AGPL-3.0 License

import SwiftUI
import SwiftData
import UIKit

extension EnvironmentValues {
    // Archive and the Journal food picker can each present Log Food inside another sheet.
    @Entry var closeFoodBrowsersForAssistant: () -> Void = {}
}

struct LogFoodSheet: View {
    // ── Environment ───────────────────────────────────────────────
    @Environment(\.dismiss) private var dismiss
    @Environment(NutritionStore.self) private var nutritionStore
    @Environment(UserGoals.self) private var goals
    @Environment(MealTimeSettings.self) private var mealTimeSettings
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.ofjAccentTheme) private var accentTheme
    @AppStorage(FoodBankEmojiSettings.useGeneratedIconImagesKey) private var useGeneratedIconImages = FoodBankEmojiSettings.defaultEnabled

    // ── Input: the saved food to potentially log ──────────────────
    let food: SavedFood
    /// The date to log this food to (passed from DailyLogView's selected date)
    @State private var entryDate: Date
    @State private var selectedMealType: MealType?
    @State private var didApplyLastUsedServing = false
    @AppStorage(LogFoodArtworkLayout.manualResizeKey) private var manualResize = false
    @State private var artworkLayout = LogFoodArtworkLayout()
    private var expanded: Bool { artworkLayout.expanded }
    @State private var fullIcon: UIImage?
    @State private var headerScroll = LogFoodHeaderScrollState()
    @State private var readingPosition = LogFoodEditReadingPosition()
    @State private var compactHeaderHeight: CGFloat = Self.compactArtSize
    @State private var expandedTitleHeight: CGFloat = 52
    @State private var pinnedControlsHeight: CGFloat = 88
    @State private var expandedStepperWidth: CGFloat = 132
    @ScaledMetric(relativeTo: .title3) private var expandedStepperHeight: CGFloat = 44
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    static let assistantHintSeenKey = "logFood.assistantMicronutrientHintSeen"
    @AppStorage(LogFoodSheet.assistantHintSeenKey) private var assistantHintSeen = false
    @Environment(OFJToastCenter.self) private var toastCenter
    @Environment(AppNavigationRouter.self) private var navigation
    @Environment(\.closeFoodBrowsersForAssistant) private var closeFoodBrowsersForAssistant
    @Environment(\.preferredMealType) private var preferredMealType
    @Environment(\.foodCollectionName) private var foodCollectionName
    @State private var toastAnchor = UUID()
    @State private var isEditing: Bool
    @State private var draft: LogFoodEditDraft
    @State private var confirmsDiscard = false
    @State private var confirmsDelete = false
    @State private var confirmsAssistant = false
    @State private var showSaveError = false

    @Namespace private var headerGeometry
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // Quantity of this food the user wants to log (in the selected unit)
    @State private var quantity: Double
    // Text backing for the quantity field — avoids cursor-jump with direct Double binding
    @State private var quantityText: String
    @State private var quantityIsFocused = false
    // The unit the user has selected for this log (may differ from the food's stored unit)
    @State private var selectedUnit: String
    // Controls the nested Edit Food sheet
    @State private var showEditFood = false
    @State private var showAddMapping = false
    private var converter: ServingConverter { ServingConverter(food: food) }

    init(
        food: SavedFood,
        logDate: Date = AppPresentationDate.now,
        initialQuantity: Double? = nil,
        initialUnit: String? = nil,
        startsEditing: Bool = false
    ) {
        self.food = food
        _isEditing = State(initialValue: startsEditing && food.kind == .single)
        _draft = State(initialValue: LogFoodEditDraft(food: food))
        let clock = Calendar.current.dateComponents([.hour, .minute, .second], from: AppPresentationDate.now)
        _entryDate = State(initialValue: Calendar.current.date(bySettingHour: clock.hour ?? 0,
            minute: clock.minute ?? 0, second: clock.second ?? 0, of: logDate) ?? logDate)
        let templateQuantity = food.servingQuantity ?? 1.0
        let templateUnit = food.servingUnit ?? "serving"
        let suggestedQuantity = initialQuantity.flatMap { $0 > 0 ? $0 : nil }
        let qty = suggestedQuantity ?? templateQuantity
        let unit = initialUnit?.isEmpty == false ? initialUnit! : templateUnit
        _quantity = State(initialValue: qty)
        _quantityText = State(initialValue: qty.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", qty) : String(format: "%.2f", qty))
        _selectedUnit = State(initialValue: unit)
        _didApplyLastUsedServing = State(initialValue: suggestedQuantity != nil && initialUnit?.isEmpty == false)
    }

    // MARK: - Serving computed helpers (delegated to ServingConverter)

    private var availableUnits: [String] { LogFoodPresentation.orderedUnits(converter.availableUnits, baseUnit: converter.baseUnit) }
    private var scaledCalories: Double { converter.scaledCalories(quantity: quantity, unit: selectedUnit) }
    private var scaledProtein: Double { converter.scaledProtein(quantity: quantity, unit: selectedUnit) }
    private var scaledCarbs: Double { converter.scaledCarbs(quantity: quantity, unit: selectedUnit) }
    private var scaledFat: Double { converter.scaledFat(quantity: quantity, unit: selectedUnit) }
    private var scaledMicronutrients: [String: MicronutrientValue] {
        converter.scaledMicronutrients(
            food.micronutrients,
            quantity: quantity,
            unit: selectedUnit
        )
    }
    private var canvasColor: Color {
        OFJColor.logFoodCanvas(for: accentTheme, colorScheme: colorScheme)
    }
    private var dayTotals: JournalDayTotals {
        _ = nutritionStore.changeCount
        return JournalDayTotals(entries: nutritionStore.fetchLog(for: entryDate)?.safeEntries ?? [])
    }

    var body: some View {
        NavigationStack {
            scrollBody
            .background(canvasColor.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isEditing ? "Edit Food" : expanded ? food.name : "Log food")
            .navigationSubtitle(expanded && !isEditing ? (foodBrand ?? "") : "")
            .toolbar(removing: expanded && !isEditing && !headerScroll.showsToolbarIdentity ? .title : nil)
            .navigationBarTitleDisplayMode(.inline)
            .scrollEdgeEffectStyle(.soft, for: .all)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                logButton
                    .padding(.horizontal, OFJSpace.s16)
                    .padding(.bottom, OFJSpace.s8)
                    .ofjToastAnchor(toastAnchor)
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    if expanded && !isEditing {
                        LogFoodToolbarIdentity(name: food.name, brand: foodBrand, scroll: headerScroll)
                    } else {
                        Text(isEditing ? "Edit Food" : "Log food")
                            .font(.headline)
                            .contentTransition(.opacity)
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    if showsCloseButton {
                        Button(action: close) { Label("Cancel", systemImage: "xmark") }
                            .accessibilityIdentifier("log-food.close")
                            .labelStyle(.iconOnly)
                            .confirmationDialog("Discard changes?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                                Button("Discard Changes", role: .destructive, action: endEditing)
                                Button("Keep Editing", role: .cancel) {}
                            }
                            .transition(.identity)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        UIApplication.shared.sendAction(
                            #selector(UIResponder.resignFirstResponder),
                            to: nil, from: nil, for: nil
                        )
                    }
                }
            }
            .sheet(isPresented: $showEditFood, onDismiss: refreshLoggingValues) {
                if food.kind == .calculator {
                    NutritionCalculatorEditorView(calculator: food)
                } else if food.kind == .composite {
                    CompositeFoodBuilderView(food: food)
                }
            }
            .task(id: artworkSource) { await resolveArtwork(artworkSource) }
            .onChange(of: manualResize) { _, enabled in
                if !enabled { artworkLayout.expanded = true }
            }
            .onAppear {
                applyLastUsedServingIfNeeded()
            }
        }
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(isEditing && draft.hasChanges)
        .onChange(of: isEditing, initial: true) { _, editing in
            if editing { showAssistantHint() } else { toastCenter.cancel(placement: .above(toastAnchor)) }
        }
        .onDisappear { toastCenter.cancel(placement: .above(toastAnchor)) }
        .onChange(of: confirmsAssistant) { _, isPresented in
            if isPresented { toastCenter.cancel(placement: .above(toastAnchor)) }
        }
        .onChange(of: showAddMapping) { _, showing in
            if showing { toastCenter.cancel(placement: .above(toastAnchor)) }
        }
        .confirmationDialog("Save changes before asking the Assistant?", isPresented: $confirmsAssistant, titleVisibility: .visible) {
            Button("Save and Ask") {
                if saveChanges() { openAssistant() }
            }
            .disabled(!draft.canSave)
            Button("Discard and Ask", role: .destructive, action: openAssistant)
            Button("Cancel", role: .cancel) {}
        }
        .alert("Couldn’t save changes", isPresented: $showSaveError) {
            Button("OK") {}
        } message: {
            Text("Your edits are still here. Try saving again.")
        }
        .disabled(showAddMapping)
        .accessibilityHidden(showAddMapping)
        .overlay {
            if showAddMapping {
                LogFoodMappingAlert(foodName: isEditing ? draft.name : food.name,
                                    source: isEditing ? draft.mappingSource : mappingSource,
                                    weightOnly: !isEditing && needsWeight,
                                    existingUnits: isEditing ? draft.mappingUnits : availableUnits,
                                    cancel: { showAddMapping = false }) { mapping in
                    if isEditing {
                        draft.addMapping(mapping)
                        showAddMapping = false
                        return
                    }
                    let selection = LogFoodPresentation.addUnit(mapping, to: food, store: nutritionStore,
                                                                quantity: quantity, unit: selectedUnit)
                    selectedUnit = selection.unit
                    quantity = selection.quantity
                    quantityText = formattedQuantity(quantity)
                    showAddMapping = false
                }
            }
        }
        .tint(accentTheme.accentColor)
    }

    // The art extends beneath the glass card; controls and text reserve their
    // actual height. The same artwork stays mounted through both states.
    private static let compactArtSize: CGFloat = 62
    private static let expandedArtSize = LogFoodArtworkLayout.expandedSide

    /// Logging closes with the grabber. Editing keeps its X, which cancels and
    /// anchors the discard question. iPad keeps it for pointer and keyboard
    /// use; check the device, because a form sheet there reports compact width.
    private var showsCloseButton: Bool {
        isEditing || horizontalSizeClass == .regular || UIDevice.current.userInterfaceIdiom == .pad
    }

    // MARK: - Header and Scroll

    private var foodBrand: String? {
        let brand = food.brand?.trimmingCharacters(in: .whitespacesAndNewlines)
        return brand?.isEmpty == false ? brand : nil
    }

    /// Logging shows the whole illustration. Editing lets the card cover its
    /// lower part, which leaves more room for the fields above the keyboard.
    private var expandedArtRowHeight: CGFloat {
        if isEditing { return max(100, pinnedControlsHeight + OFJSpace.s12) }
        let art = LogFoodArtworkLayout.expandedSide
        let controls = LogFoodArtworkLayout.stepperTop(stepperHeight: expandedStepperTotalHeight) + pinnedControlsHeight
        // The stack adds its own gap before the card.
        return max(art, controls) + LogFoodArtworkLayout.cardClearance - OFJSpace.s16
    }

    private var expandedStepperTotalHeight: CGFloat { max(44, expandedStepperHeight) }

    private func headerTop(_ viewport: GeometryProxy) -> CGFloat {
        LogFoodArtworkLayout.headerTop(
            safeAreaTop: viewport.safeAreaInsets.top,
            showsBarButtons: showsCloseButton || !expanded
        )
    }

    private var expandedHeaderHeight: CGFloat {
        expandedTitleHeight + OFJSpace.s8 + expandedArtRowHeight
    }

    private var scrollBody: some View {
        GeometryReader { viewport in
            let headerTop = headerTop(viewport)
            ZStack(alignment: .top) {
                headerArtwork(viewportWidth: viewport.size.width, headerTop: headerTop,
                              safeAreaTop: viewport.safeAreaInsets.top)
                if expanded && !isEditing {
                    expandedPinnedHeader(top: headerTop)
                        .transition(.identity)
                }

                ScrollView {
                    VStack(spacing: OFJSpace.s16) {
                        if expanded {
                            if isEditing {
                                VStack(spacing: OFJSpace.s8) {
                                    editableIdentity
                                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                                            if height > 0 { expandedTitleHeight = height }
                                        }
                                    Color.clear.frame(height: expandedArtRowHeight)
                                        .accessibilityHidden(true)
                                }
                                .transition(.identity)
                            } else {
                                headerIdentity
                                    .frame(height: expandedHeaderHeight)
                                    .transition(.identity)
                            }
                        } else {
                            headerSection
                                .transition(.identity)
                        }
                        GlassEffectContainer(spacing: 0) {
                            VStack(spacing: OFJSpace.s16) {
                                nutritionSection
                                    .background(LogFoodReadingMarker(position: readingPosition, editing: isEditing))
                                VStack(spacing: OFJSpace.s16) {
                                    if !expanded || isEditing {
                                        servingSection
                                            .transition(.identity)
                                    }
                                    mealOrDeleteCard
                                }
                            }
                        }
                    }
                    .padding(.horizontal, OFJSpace.s16)
                    .padding(.top, headerTop)
                    .padding(.bottom, OFJSpace.s16)
                    // On short content, still allow travel far enough for
                    // the macro card to pass over the pinned header.
                    .frame(minHeight: expanded
                           ? viewport.size.height + expandedHeaderHeight
                           : nil, alignment: .top)

                }
                .accessibilityIdentifier("log-food.scroll")
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top
                } action: { _, offset in
                    // Keep the logging toolbar in its original configuration
                    // until the card is back under that same toolbar.
                    headerScroll.update(offset: offset, updatesLoggingTitle: !isEditing && !readingPosition.isRestoring)
                    if expanded && offset >= OFJSpace.s40 && quantityIsFocused {
                        quantityIsFocused = false
                    }
                }
                .scrollBounceBehavior(expanded ? .always : .automatic, axes: .vertical)
            }
            .overlay(alignment: .topTrailing) {
                // Controls are interactive above the transparent spacer. Their
                // visibility and hit testing end before the macro glass
                // reaches them; the art itself remains behind the cards.
                if expanded && !isEditing {
                    GlassEffectContainer(spacing: 0) {
                        expandedQuantityControls
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        if height > 0 { pinnedControlsHeight = height }
                    }
                    .modifier(LogFoodPinnedControlsMotion(scroll: headerScroll))
                    .padding(.top, headerTop + expandedTitleHeight + OFJSpace.s8
                             + LogFoodArtworkLayout.stepperTop(stepperHeight: expandedStepperTotalHeight))
                    .padding(.trailing, OFJSpace.s16)
                    .transition(.identity)
                }
            }
        }
        .onChange(of: quantityText) { _, value in
            if let amount = OFJNumericInput.parse(value), amount >= 0 {
                quantity = amount
            }
        }
        .onChange(of: quantityIsFocused) { _, focused in
            if !focused && (OFJNumericInput.parse(quantityText).map { $0 >= 0 } != true) {
                quantityText = formattedQuantity(quantity)
            }
        }
        .onChange(of: isEditing) { _, editing in
            if editing { quantityIsFocused = false }
        }
    }

    private func headerArtwork(viewportWidth: CGFloat, headerTop: CGFloat, safeAreaTop: CGFloat) -> some View {
        let large = expanded
        let art = foodArt(size: Self.expandedArtSize)
        let scale = large ? 1 : Self.compactArtSize / Self.expandedArtSize
        let top = large ? expandedTitleHeight + OFJSpace.s8 : (compactHeaderHeight - Self.compactArtSize) / 2
        // Animate one image between the leading row slot and the center of the sheet.
        // Drawing behind the scroll view lets the nutrition card pass over the pinned art.
        return art.background {
            art.scaleEffect(1.16).blur(radius: 35).opacity(large ? 0.55 : 0)
        }
        .scaleEffect(scale, anchor: .top)
        .modifier(LogFoodArtScrollMotion(scroll: headerScroll, expanded: large, artHeight: Self.expandedArtSize))
        .frame(width: large ? viewportWidth : Self.compactArtSize + 2 * OFJSpace.s16)
        .offset(y: top + headerTop + safeAreaTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        // Clip at the top of the sheet, not below the bar, so the glow is whole.
        .padding(.top, -safeAreaTop)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func expandedPinnedHeader(top: CGFloat) -> some View {
        VStack(spacing: OFJSpace.s3) {
            Text(food.name)
                .font(.title.weight(.bold))
                .lineLimit(2)
                .truncationMode(.tail)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .matchedGeometryEffect(id: "name", in: headerGeometry, properties: .position)
            if let brand = foodBrand {
                Text(brand)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .matchedGeometryEffect(id: "brand", in: headerGeometry, properties: .position)
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            if height > 0 { expandedTitleHeight = height }
        }
        .modifier(LogFoodPinnedNameMotion(scroll: headerScroll))
        .padding(.horizontal, OFJSpace.s16)
        .padding(.top, top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var headerSection: some View {
        HStack(spacing: OFJSpace.s12) {
            Color.clear.frame(width: Self.compactArtSize, height: Self.compactArtSize)
            VStack(alignment: .leading, spacing: OFJSpace.s3) {
                if isEditing {
                    editableIdentity
                } else {
                    Text(food.name)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                        .matchedGeometryEffect(id: "name", in: headerGeometry, properties: .position)
                        .accessibilityHidden(true)
                        .transition(.identity)
                    if let brand = foodBrand {
                        Text(brand)
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(.secondary)
                            .matchedGeometryEffect(id: "brand", in: headerGeometry, properties: .position)
                            .accessibilityHidden(true)
                            .transition(.identity)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            if height > 0 { compactHeaderHeight = height }
        }
        .overlay {
            if !isEditing { headerIdentity }
        }
    }

    private var editableIdentity: some View {
        VStack(alignment: expanded ? .center : .leading, spacing: OFJSpace.s3) {
            TextField("Food name", text: $draft.name, axis: expanded ? .vertical : .horizontal)
                .font(expanded ? .title.weight(.bold) : .headline)
                .lineLimit(expanded ? 2 : 1)
                .padding(.horizontal, OFJSpace.s8)
                .padding(.vertical, expanded ? 0 : OFJSpace.s4)
                .ofjFieldSurface()
                .accessibilityIdentifier("log-food.edit.name")
                .matchedGeometryEffect(id: "name", in: headerGeometry, properties: .position)
            TextField("Brand (optional)", text: $draft.brand)
                .font(expanded ? .subheadline : .caption)
                .padding(.horizontal, OFJSpace.s8)
                .padding(.vertical, expanded ? 0 : OFJSpace.s4)
                .ofjFieldSurface()
                .accessibilityIdentifier("log-food.edit.brand")
                .matchedGeometryEffect(id: "brand", in: headerGeometry, properties: .position)
        }
        .textFieldStyle(.plain)
        .multilineTextAlignment(expanded ? .center : .leading)
        .transition(.identity)
    }

    @ViewBuilder
    private var headerIdentity: some View {
        if manualResize {
            resizeButton
        } else {
            Color.clear
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([food.name, foodBrand].compactMap { $0 }.joined(separator: ", "))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(expanded ? "log-food.artwork.expanded" : "log-food.artwork.compact")
        }
    }

    private var resizeButton: some View {
        Button {
            quantityIsFocused = false
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.6, bounce: 0.15)) {
                artworkLayout.expanded.toggle()
            }
        } label: {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(expanded ? "Show smaller food image" : "Show larger food image")
        .accessibilityValue([food.name, foodBrand].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("log-food.header")
    }

    private var artworkSource: LogFoodArtworkSource {
        LogFoodArtworkSource(food: food, useGenerated: useGeneratedIconImages)
    }

    private func resolveArtwork(_ source: LogFoodArtworkSource) async {
        fullIcon = nil
        let inlinePixels = LogFoodArtworkSource.pixelLength(source.inline)
        guard source.hasOriginal, let bytes = try? await nutritionStore.iconStore?.iconOriginal(for: food),
              !Task.isCancelled, let image = UIImage(data: bytes) else {
            return
        }
        let originalPixels = LogFoodArtworkSource.pixelLength(bytes)
        if originalPixels >= inlinePixels {
            fullIcon = image
        }
    }

    private func foodArt(size: CGFloat) -> some View {
        LogFoodHeaderIcon(food: food, size: size, useGenerated: useGeneratedIconImages,
                          fullIcon: fullIcon)
    }

    // MARK: - Nutrition

    private var nutritionSection: some View {
        LogFoodNutritionCard(
            calories: scaledCalories,
            fat: scaledFat,
            carbs: scaledCarbs,
            protein: scaledProtein,
            currentDayTotals: dayTotals,
            accentColor: accentTheme.accentColor,
            editDraft: isEditing ? draft : nil,
            scaledMicronutrients: scaledMicronutrients,
            onEdit: editAction
        )
    }

    private var editAction: (() -> Void)? {
        guard !isEditing else { return nil }
        return { beginEditing() }
    }

    private var mealTypeForLog: MealType { selectedMealType ?? preferredMealType ?? mealTimeSettings.mealType(for: entryDate) }

    // Keep the glass surface mounted as the two mode-specific controls swap.
    // Its position and size travel with the other cards in the shared layout.
    private var mealOrDeleteCard: some View {
        VStack(spacing: 0) {
            if isEditing {
                deleteFoodButton
                    .transition(.identity)
            } else {
                mealPicker
                    .transition(.identity)
            }
        }
        .modifier(NutritionSurface())
    }

    private var mealPicker: some View {
        VStack(spacing: 0) {
            Menu {
                Picker("Meal", selection: Binding(get: { mealTypeForLog }, set: { selectedMealType = $0 })) {
                    ForEach(MealType.allCases) { meal in Text(meal.rawValue.capitalized).tag(meal) }
                }
            } label: {
                detailRow("Meal", value: mealTypeForLog.rawValue.capitalized)
            }
            Divider()
            DatePicker("Date", selection: $entryDate)
                .datePickerStyle(.compact)
                .accessibilityIdentifier("log-food.date")
                .font(.subheadline)
                .frame(minHeight: 52)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }

    private func detailRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
        }
        .font(.subheadline)
        .foregroundStyle(.primary)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    // MARK: - Log Button

    private var logButton: some View {
        Button {
            if isEditing { _ = saveChanges() } else { logFood() }
        } label: {
            Text(isEditing ? "Save Changes" : "Add to \(mealTypeForLog.rawValue.capitalized)")
                .contentTransition(.opacity)
                .transaction(value: isEditing) { transaction in
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, OFJSpace.s6)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.roundedRectangle(radius: 28))
        .controlSize(.extraLarge)
        .tint(accentTheme.accentColor.opacity(0.82))
        .disabled(isEditing ? !draft.canSave : quantity <= 0)
        .accessibilityIdentifier("log-food.submit")
        .accessibilityHint(isEditing ? "Updates the saved food" : "Logs this amount to the selected meal")
    }

    private var deleteFoodButton: some View {
        Button("Delete Food", systemImage: "trash", role: .destructive) {
            toastCenter.cancel(placement: .above(toastAnchor))
            confirmsDelete = true
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .confirmationDialog("Delete \(food.name)?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                nutritionStore.delete(food)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This food will be removed from \(foodCollectionName.title). Journal entries that used it won't be affected.")
        }
    }

    private var editAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.35)
    }

    private func beginEditing() {
        guard food.kind == .single else { showEditFood = true; return }
        readingPosition.remember()
        draft = LogFoodEditDraft(food: food)
        withAnimation(editAnimation) { isEditing = true }
    }

    private func close() {
        guard isEditing else { dismiss(); return }
        guard draft.hasChanges else { endEditing(); return }
        toastCenter.cancel(placement: .above(toastAnchor))
        confirmsDiscard = true
    }

    private func endEditing() {
        // Swap mutually exclusive controls immediately; let the shared card
        // layout and the mounted nutrient bars animate into their new positions.
        let returnID = readingPosition.willReturnToLogging()
        withAnimation(editAnimation, completionCriteria: .removed) {
            isEditing = false
        } completion: {
            readingPosition.finishReturnToLogging(returnID)
        }
    }

    private func refreshLoggingValues() {
        guard food.modelContext != nil, !food.isDeleted else { dismiss(); return }
        if !availableUnits.contains(selectedUnit) { selectUnit(converter.baseUnit) }
    }

    private func saveChanges() -> Bool {
        let baseAmount = LogFoodPresentation.convertedQuantity(
            quantity, from: selectedUnit, to: converter.baseUnit, using: converter
        )
        guard draft.save(to: food, store: nutritionStore) else {
            showSaveError = true
            return false
        }
        if !availableUnits.contains(selectedUnit) {
            selectedUnit = converter.baseUnit
            quantity = baseAmount
            quantityText = formattedQuantity(baseAmount)
        }
        refreshLoggingValues()
        endEditing()
        return true
    }

    private func showAssistantHint() {
        guard !assistantHintSeen else { return }
        toastCenter.present(OFJToast(
            icon: .asset("AssistantTab"),
            title: "Let the Assistant fill these in",
            message: "It searches the web for this food’s nutrition facts and updates the micronutrient values for you.",
            action: .init(label: "Ask Assistant") {
                if draft.hasChanges { confirmsAssistant = true } else { openAssistant() }
            },
            dismissible: true
        ), placement: .above(toastAnchor)) { reason in
            if reason == .dismissed { assistantHintSeen = true }
        }
    }

    private func openAssistant() {
        let id = food.id.uuidString
        let serving = food.servingSize ?? "\(converter.baseQuantity.formatted()) \(converter.baseUnit)"
        // The draft stays local until Save. A discarded name or serving must never enter a prompt.
        let prompt = """
        Look up the micronutrients per serving for this saved food using reliable web sources.
        Use update_food for food_id \(id) with the supported amounts and units. Preserve the other nutrition values.
        Food: \(food.name)
        Brand: \(food.brand ?? "Unspecified")
        Serving: \(serving)
        """
        assistantHintSeen = true
        dismiss()
        closeFoodBrowsersForAssistant()
        navigation.openAssistant(with: prompt)
    }

    private func logFood() {
        let entry = food.toNutritionEntry(mealType: mealTypeForLog)
        entry.calories = scaledCalories
        entry.protein = scaledProtein
        entry.carbs = scaledCarbs
        entry.fat = scaledFat
        entry.micronutrients = scaledMicronutrients
        // Persist the user's display unit as the new baseline for future edits
        // and repeat logs; NutritionStore retains the linked Food Bank ID.
        entry.servingQuantity = quantity
        entry.servingUnit = selectedUnit
        entry.timestamp = entryDate
        if nutritionStore.log(entry, to: entryDate) { dismiss() }
    }

    private var servingSection: some View {
        VStack(spacing: 0) {
            if isEditing {
                LogFoodServingEditorCard(draft: draft) { showAddMapping = true }
                    .transition(.identity)
            } else {
                loggingServingControls
                    .transition(.identity)
            }
        }
        .padding(OFJSpace.s16)
        .modifier(NutritionSurface())
    }

    private var loggingServingControls: some View {
        HStack(spacing: OFJSpace.s16) {
            HStack(spacing: 0) {
                quantityAdjustmentButton(
                    systemImage: "minus",
                    accessibilityLabel: "Decrease quantity",
                    action: decrementQuantity
                )

                OFJNumericTextField(
                    placeholder: "Amount",
                    text: $quantityText,
                    isFocused: $quantityIsFocused,
                    font: .monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .title2).pointSize, weight: .bold),
                    textAlignment: .center,
                    textColor: quantityIsFocused ? .label : .clear,
                    minWidth: 62
                )
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 62)
                    .overlay {
                        if !quantityIsFocused {
                            Text(quantityText)
                                .font(.title2.weight(.bold).monospacedDigit())
                                .ofjNumericTextTransition(value: quantity)
                                .allowsHitTesting(false)
                        }
                    }

                quantityAdjustmentButton(
                    systemImage: "plus",
                    accessibilityLabel: "Increase quantity",
                    action: incrementQuantity
                )
            }
            .frame(height: 56)
            .overlay {
                RoundedRectangle(cornerRadius: OFJRadius.control)
                    .stroke(Color.secondary.opacity(0.14), lineWidth: 1)
            }

            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 3) {
                unitMenu()
                if let quantityTotalText {
                    Text(quantityTotalText).font(.caption).foregroundStyle(.secondary)
                        .ofjNumericTextTransition(value: quantity)
                }
            }
        }
    }

    private var expandedQuantityControls: some View {
        VStack(spacing: OFJSpace.s2) {
            HStack(spacing: 0) {
                quantityAdjustmentButton(systemImage: "minus", accessibilityLabel: "Decrease quantity",
                                         width: 44, expanded: true, action: decrementQuantity)
                expandedQuantityValue
                quantityAdjustmentButton(systemImage: "plus", accessibilityLabel: "Increase quantity",
                                         width: 44, expanded: true, action: incrementQuantity)
            }
            .frame(height: expandedStepperTotalHeight)
            .fixedSize(horizontal: true, vertical: false)
            .glassEffect(.regular.interactive(), in: .capsule)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                if width > 0 { expandedStepperWidth = width }
            }

            unitMenu(useShortLabel: true)
                .font(.subheadline.weight(.semibold))
                .frame(width: expandedStepperWidth)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    // The invisible width guide fits up to six characters, so the pill can
    // grow towards the art without letting a very long value crowd the sheet.
    private var expandedQuantityValue: some View {
        let font = Font.title3.weight(.semibold).monospacedDigit()
        return Text(String(quantityText.prefix(6)))
            .font(font)
            .lineLimit(1)
            .padding(.horizontal, OFJSpace.s4)
            .frame(minWidth: 44, minHeight: 44)
            .fixedSize(horizontal: true, vertical: false)
            .hidden()
            .accessibilityHidden(true)
            .overlay {
                if quantityIsFocused {
                    OFJNumericTextField(
                        placeholder: "Amount",
                        text: $quantityText,
                        isFocused: $quantityIsFocused,
                        font: .monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .title3).pointSize, weight: .semibold),
                        textAlignment: .center,
                        minWidth: 44
                    )
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("log-food.quantity.value")
                } else {
                    Button { quantityIsFocused = true } label: {
                        Text(quantityText)
                            .font(font)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .monospacedDigit()
                            .ofjNumericTextTransition(value: quantity)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Quantity")
                    .accessibilityValue("\(quantityText) \(LogFoodPresentation.unitLabel(selectedUnit, quantity: quantity))")
                    .accessibilityHint("Double tap to enter an amount")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: incrementQuantity()
                        case .decrement: decrementQuantity()
                        @unknown default: break
                        }
                    }
                    .accessibilityIdentifier("log-food.quantity.value")
                }
            }
    }

    private func unitMenu(useShortLabel: Bool = false) -> some View {
        Menu {
            ForEach(standardUnits, id: \.self) { unit in unitChoice(unit, mapped: false) }
            let mapped = availableUnits.filter { !standardUnits.contains($0) }
            if !mapped.isEmpty {
                Section {
                    ForEach(mapped, id: \.self) { unit in unitChoice(unit, mapped: true) }
                }
            }
            Divider()
            Button { showAddMapping = true } label: {
                Label(needsWeight ? "Add a weight unit…" : "Add Unit", systemImage: "plus")
            }
        } label: {
            HStack(spacing: OFJSpace.s5) {
                Text(useShortLabel
                     ? LogFoodPresentation.shortUnitLabel(selectedUnit, quantity: quantity)
                     : LogFoodPresentation.unitLabel(selectedUnit, quantity: quantity))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.bold())
                    .fixedSize()
            }
            .frame(minHeight: 44)
        }
        .foregroundStyle(accentTheme.accentColor)
        .accessibilityIdentifier("log-food.unit-menu")
        .accessibilityValue(selectedUnit)
    }

    private var standardUnits: [String] {
        let unit = converter.baseUnit
        let dimension = ServingSize.volumeUnits.contains(unit) ? ServingSize.volumeUnits
            : ServingSize.massUnits.contains(unit) ? ServingSize.massUnits : (food.serving?.availableUnits ?? [])
        return [unit] + dimension.filter { $0 != unit && availableUnits.contains($0) }
    }

    private var needsWeight: Bool { availableUnits.contains("cup") && !availableUnits.contains("g") }
    private var mappingSource: String { availableUnits.contains("cup") ? "cup" : converter.baseUnit }

    private func unitChoice(_ unit: String, mapped: Bool) -> some View {
        Button { selectUnit(unit) } label: {
            let title = unit == "cup" || unit == "serving" ? LogFoodPresentation.unitPickerLabel(unit) : unit
            if selectedUnit == unit { Label(title, systemImage: "checkmark") } else { Text(title) }
            if let description = LogFoodPresentation.unitDescription(unit, mappings: food.servingMappings) {
                Text(description)
            } else if mapped {
                let factor = converter.factorFor(unit) / converter.factorFor(mappingSource)
                Text("1 \(mappingSource) = \(factor.formatted(.number.precision(.fractionLength(0...1)))) \(unit)")
            }
        }
    }

    private func quantityAdjustmentButton(
        systemImage: String,
        accessibilityLabel: String,
        width: CGFloat = 52,
        expanded: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                // The symbol remains visually compact while the button owns a
                // consistent full-height column. This makes the entire area
                // beside the amount field tappable, not just the glyph.
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .frame(maxHeight: .infinity)
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .foregroundStyle(expanded ? .primary : .secondary)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHidden(expanded && voiceOverEnabled)
        .accessibilityIdentifier(systemImage == "plus" ? "log-food.quantity.increment" : "log-food.quantity.decrement")
    }

    private func selectUnit(_ newUnit: String) {
        guard selectedUnit != newUnit else { return }
        let converted = LogFoodPresentation.convertedQuantity(
            quantity,
            from: selectedUnit,
            to: newUnit,
            using: converter
        )
        selectedUnit = newUnit
        quantity = converted
        quantityText = formattedQuantity(converted)
    }

    private func incrementQuantity() {
        quantity = LogFoodPresentation.incrementedQuantity(
            quantity,
            unit: selectedUnit
        )
        quantityText = formattedQuantity(quantity)
    }

    private func decrementQuantity() {
        quantity = LogFoodPresentation.decrementedQuantity(
            quantity,
            unit: selectedUnit
        )
        quantityText = formattedQuantity(quantity)
    }

    private var quantityTotalText: String? {
        guard selectedUnit.caseInsensitiveCompare("g") != .orderedSame else { return nil }
        if let grams = LogFoodPresentation.convertedAmount(
            quantity,
            from: selectedUnit,
            to: "g",
            using: converter
        ) {
            return "\(formattedQuantity(grams)) g total"
        }

        guard selectedUnit.caseInsensitiveCompare(converter.baseUnit) != .orderedSame else { return nil }
        let baseAmount = LogFoodPresentation.convertedQuantity(
            quantity,
            from: selectedUnit,
            to: converter.baseUnit,
            using: converter
        )
        return "\(formattedQuantity(baseAmount)) "
            + "\(LogFoodPresentation.unitLabel(converter.baseUnit, quantity: baseAmount)) total"
    }

    /// Repeated logs should open exactly where the user left off. If mappings
    /// changed and the old unit is no longer valid, preserve the template
    /// quantity and unit rather than applying a partially compatible default.
    private func applyLastUsedServingIfNeeded() {
        guard !didApplyLastUsedServing else { return }
        didApplyLastUsedServing = true
        guard let last = nutritionStore.lastUsedServing(for: food),
              availableUnits.contains(last.unit) else {
            return
        }

        quantity = last.quantity
        quantityText = formattedQuantity(last.quantity)
        if selectedUnit != last.unit {
            selectedUnit = last.unit
        }
    }

    private func formattedQuantity(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", value)
            : String(format: "%.2f", value)
    }

}

/// Pure presentation rules for the Log Food surface. Keeping unit ordering,
/// pluralization, conversion, and progress math outside SwiftUI makes the
/// visual layer deterministic and independently testable.
enum LogFoodPresentation {
    private static let preferredMicronutrientOrder = [
        "saturated_fat",
        "sodium",
        "calcium",
        "vitamin_a",
        "iron",
        "potassium",
        "fiber",
        "cholesterol",
        "added_sugars",
    ]

    static func orderedUnits(_ units: [String], baseUnit: String) -> [String] {
        let preferred = [
            baseUnit,
            "serving",
            "cup",
            "g",
            "mL",
            "tbsp",
            "tsp",
            "oz",
            "kg",
            "lb",
        ]
        let unique = Array(Set(units))
        return unique.sorted { lhs, rhs in
            let leftIndex = preferred.firstIndex(of: lhs) ?? Int.max
            let rightIndex = preferred.firstIndex(of: rhs) ?? Int.max
            if leftIndex != rightIndex {
                return leftIndex < rightIndex
            }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
    }

    static func unitPickerLabel(_ unit: String) -> String {
        switch unit.lowercased() {
        case "g": "grams"
        case "ml": "mL"
        case "oz": "ounces"
        case "kg": "kilograms"
        case "lb": "pounds"
        case "serving": "servings"
        case "cup": "cups"
        default: unit
        }
    }

    static func unitLabel(_ unit: String, quantity: Double) -> String {
        guard abs(quantity - 1) > 0.000_1 else {
            return switch unit.lowercased() {
            case "g": "g"
            case "ml": "mL"
            case "oz": "oz"
            case "kg": "kg"
            case "lb": "lb"
            default: unit
            }
        }
        return unitPickerLabel(unit)
    }

    /// Keep the pinned label concise even when a quantity is plural. The
    /// actual selectable unit identifiers are unchanged.
    static func shortUnitLabel(_ unit: String, quantity: Double) -> String {
        switch unit.lowercased() {
        case "g": "g"
        case "ml": "mL"
        case "oz": "oz"
        case "fl oz": "fl oz"
        case "kg": "kg"
        case "lb": "lb"
        case "l": "L"
        case "tbsp", "tsp": unit
        default: unitLabel(unit, quantity: quantity)
        }
    }

    /// A mapping endpoint's optional description explains the unit without
    /// changing its actual label or conversion identity.
    static func unitDescription(_ unit: String, mappings: [ServingMapping]) -> String? {
        for mapping in mappings {
            for endpoint in [mapping.from, mapping.to] where endpoint.unit == unit {
                if let description = endpoint.unitDescription?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !description.isEmpty {
                    return description
                }
            }
        }
        return nil
    }

    static func quantityStep(for unit: String) -> Double {
        switch unit.lowercased() {
        case "g": 5
        case "ml": 10
        case "oz", "fl oz", "tbsp", "tsp": 0.5
        case "cup": 0.25
        case "kg", "lb": 0.1
        default: 1
        }
    }

    static func addUnit(_ mapping: ServingMapping, to food: SavedFood, store: NutritionStore,
                        quantity: Double, unit: String) -> (unit: String, quantity: Double) {
        store.addMapping(mapping, to: food)
        let converted = convertedQuantity(quantity, from: unit, to: mapping.to.unit, using: ServingConverter(food: food))
        return (mapping.to.unit, converted)
    }

    static func roundedQuantity(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    static func incrementedQuantity(_ quantity: Double, unit: String) -> Double {
        roundedQuantity(quantity + quantityStep(for: unit))
    }

    static func decrementedQuantity(_ quantity: Double, unit: String) -> Double {
        roundedQuantity(max(0, quantity - quantityStep(for: unit)))
    }

    static func convertedQuantity(
        _ quantity: Double,
        from sourceUnit: String,
        to targetUnit: String,
        using converter: ServingConverter
    ) -> Double {
        let sourceFactor = converter.factorFor(sourceUnit)
        let targetFactor = converter.factorFor(targetUnit)
        guard sourceFactor > 0, targetFactor > 0 else { return quantity }
        return roundedQuantity(quantity / sourceFactor * targetFactor)
    }

    static func convertedAmount(
        _ quantity: Double,
        from sourceUnit: String,
        to targetUnit: String,
        using converter: ServingConverter
    ) -> Double? {
        guard converter.availableUnits.contains(targetUnit) else { return nil }
        return convertedQuantity(
            quantity,
            from: sourceUnit,
            to: targetUnit,
            using: converter
        )
    }

    static func calorieShare(
        grams: Double,
        caloriesPerGram: Double,
        totalCalories: Double
    ) -> Double {
        guard totalCalories > 0 else { return 0 }
        return max(0, min((grams * caloriesPerGram) / totalCalories, 1))
    }

    static func orderedMicronutrientKeys(_ keys: [String]) -> [String] {
        keys.sorted { lhs, rhs in
            let leftID = KnownMicronutrients.find(lhs)?.id ?? lhs
            let rightID = KnownMicronutrients.find(rhs)?.id ?? rhs
            let leftIndex = preferredMicronutrientOrder.firstIndex(of: leftID) ?? Int.max
            let rightIndex = preferredMicronutrientOrder.firstIndex(of: rightID) ?? Int.max
            if leftIndex != rightIndex {
                return leftIndex < rightIndex
            }
            let leftName = KnownMicronutrients.find(lhs)?.name ?? lhs
            let rightName = KnownMicronutrients.find(rhs)?.name ?? rhs
            return leftName.localizedCaseInsensitiveCompare(rightName) == .orderedAscending
        }
    }
}

private struct LogFoodHeaderIcon: View {
    let food: SavedFood
    let size: CGFloat
    let useGenerated: Bool
    let fullIcon: UIImage?

    var body: some View {
        let usesBitmap = useGenerated || food.normalizedEmoji == nil
        let bitmap = usesBitmap ? (fullIcon ?? food.generatedIconImageData.flatMap { UIImage(data: $0) }) : nil
        ZStack {
            if let bitmap {
                Image(uiImage: bitmap).resizable().scaledToFit()
            } else if let emoji = food.normalizedEmoji {
                Text(emoji).font(.system(size: size * 0.75))
            } else {
                Image(systemName: "fork.knife").font(.system(size: size * 0.55)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size, alignment: .top)
        .accessibilityHidden(true)
    }
}

// MARK: - Add Serving Mapping Sheet

/// A compact form for defining or editing a unit conversion for a food.
/// For example: "1 cup → 244 g" means the user can later enter "1 cup"
/// in the quantity picker and the app will scale macros accordingly.
/// The caller receives the completed `ServingMapping` via the `onSave` closure.
/// Internal (not private) so EditEntryView can reuse the same sheet.
struct AddServingMappingSheet: View {
    @Environment(\.dismiss) private var dismiss

    // Callback — parent handles the actual model mutation
    let onSave: (ServingMapping) -> Void

    /// Optional existing mapping to edit. When nil, the sheet is in "add" mode.
    let existing: ServingMapping?

    // ── From side ─────────────────────────────────────────────────
    @State private var fromValue: String
    @State private var fromUnit: String

    // ── To side ───────────────────────────────────────────────────
    @State private var toValue: String
    @State private var toUnit: String

    /// Convenience init for adding a new mapping (backward-compatible call site)
    init(onAdd: @escaping (ServingMapping) -> Void) {
        self.onSave = onAdd
        self.existing = nil
        _fromValue = State(initialValue: "1")
        _fromUnit = State(initialValue: "serving")
        _toValue = State(initialValue: "")
        _toUnit = State(initialValue: "g")
    }

    /// Init for editing an existing mapping — pre-fills fields
    init(existing: ServingMapping, onSave: @escaping (ServingMapping) -> Void) {
        self.onSave = onSave
        self.existing = existing
        let fv = existing.from.value
        _fromValue = State(initialValue: fv.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", fv) : String(format: "%.2f", fv))
        _fromUnit = State(initialValue: existing.from.unit)
        let tv = existing.to.value
        _toValue = State(initialValue: tv.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", tv) : String(format: "%.2f", tv))
        _toUnit = State(initialValue: existing.to.unit)
    }

    private var isEditing: Bool { existing != nil }

    /// True when both sides have a valid positive number (enables Save button)
    private var isValid: Bool {
        guard let from = OFJNumericInput.parse(fromValue), let to = OFJNumericInput.parse(toValue),
              from > 0, to > 0,
              !fromUnit.trimmingCharacters(in: .whitespaces).isEmpty,
              !toUnit.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        return true
    }

    var body: some View {
        NavigationStack {
            Form {
                // "From" side — user's input unit (e.g. 1 cup)
                Section {
                    HStack {
                        OFJNumericTextField(placeholder: "Amount", text: $fromValue)
                            .ofjEditableField()
                            .frame(width: 80)
                        Divider()
                        TextField("Unit (e.g. cup, slice)", text: $fromUnit)
                            .ofjEditableField()
                    }
                } header: {
                    Text("From")
                } footer: {
                    Text("The unit you measure or describe the food in.")
                }

                // "To" side — equivalent in a standard unit (e.g. 244 g)
                Section {
                    HStack {
                        OFJNumericTextField(placeholder: "Amount", text: $toValue)
                            .ofjEditableField()
                            .frame(width: 80)
                        Divider()
                        TextField("Unit (e.g. g, mL)", text: $toUnit)
                            .ofjEditableField()
                    }
                } header: {
                    Text("To")
                } footer: {
                    Text("The equivalent amount in a standard unit like grams or mL.")
                }

                // Preview — shows what the mapping will look like once saved
                if isValid {
                    Section("Preview") {
                        HStack(spacing: 6) {
                            Text("\(fromValue) \(fromUnit)")
                                .fontWeight(.medium)
                            Image(systemName: "arrow.right")
                                .foregroundStyle(.secondary)
                            Text("\(toValue) \(toUnit)")
                        }
                        .font(.subheadline)
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Unit Mapping" : "Add Unit Mapping")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let fromLabel = fromUnit.trimmingCharacters(in: .whitespaces)
                        let toLabel = toUnit.trimmingCharacters(in: .whitespaces)
                        let from = ServingAmount(value: OFJNumericInput.parse(fromValue) ?? 1,
                                                 unit: fromLabel,
                                                 unitDescription: existing?.from.unit == fromLabel ? existing?.from.unitDescription : nil)
                        let to = ServingAmount(value: OFJNumericInput.parse(toValue) ?? 0,
                                               unit: toLabel,
                                               unitDescription: existing?.to.unit == toLabel ? existing?.to.unitDescription : nil)
                        let mapping = ServingMapping(from: from, to: to)
                        onSave(mapping)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!isValid)
                }
            }
        }
    }
}
