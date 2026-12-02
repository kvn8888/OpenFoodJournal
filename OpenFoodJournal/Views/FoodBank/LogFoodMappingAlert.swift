import SwiftUI

/// A native alert cannot host a unit picker alongside its numeric field.
struct LogFoodMappingAlert: View {
    let foodName: String
    let source: String
    let weightOnly: Bool
    let existingUnits: [String]
    let cancel: () -> Void
    let save: (ServingMapping) -> Void

    @State private var amount = ""
    @State private var selected = ""
    @State private var customUnit = ""
    @State private var customDescription = ""
    @FocusState private var editing: Bool
    @Environment(\.ofjAccentTheme) private var theme

    private var choices: [String] {
        let standard = weightOnly ? ServingSize.massUnits : ServingSize.massUnits + ServingSize.volumeUnits
        return standard.filter { !existingUnits.contains($0) }
    }

    private var unit: String {
        selected == "Other…" ? customUnit.trimmingCharacters(in: .whitespacesAndNewlines) : selected
    }

    private var mapping: ServingMapping? {
        guard let value = OFJNumericInput.parse(amount), value.isFinite, value > 0, !unit.isEmpty,
              !existingUnits.contains(where: { $0.caseInsensitiveCompare(unit) == .orderedSame }) else { return nil }
        let description = selected == "Other…" ? customDescription.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return ServingMapping(
            from: ServingAmount(value: 1, unit: source),
            to: ServingAmount(value: value, unit: unit, unitDescription: description.isEmpty ? nil : description)
        )
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
            VStack(spacing: 14) {
                Text(weightOnly ? "Add a weight unit" : "Add Unit").font(.headline)
                Text(weightOnly ? "Pour one cup and weigh it so you can log \(foodName) by weight."
                     : "Enter an equivalent amount for one \(source) of \(foodName).")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                HStack {
                    Text("1 \(source) =")
                    TextField(weightOnly ? "247" : "Amount", text: $amount)
                        .keyboardType(OFJNumericInput.defaultKeyboardType)
                        .textFieldStyle(.roundedBorder)
                        .focused($editing)
                        .accessibilityLabel("Equivalent amount")
                    Picker("New unit", selection: $selected) {
                        ForEach(choices, id: \.self) { Text($0).tag($0) }
                        if !weightOnly { Text("Other…").tag("Other…") }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
                if selected == "Other…" {
                    TextField("Unit name", text: $customUnit).textFieldStyle(.roundedBorder)
                    TextField("Description (optional)", text: $customDescription)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("log-food.mapping-description")
                }
                HStack {
                    Button("Cancel", action: cancel).frame(maxWidth: .infinity)
                    Button {
                        if let mapping { save(mapping) }
                    } label: { Text("Add").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .disabled(mapping == nil)
                }
                .buttonBorderShape(.capsule)
                .controlSize(.large)
            }
            .padding(20)
            .frame(maxWidth: 325)
            .background(.regularMaterial, in: .rect(cornerRadius: 28))
            .padding(.horizontal, 16)
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, cancel)
        .onAppear {
            selected = choices.first ?? "Other…"
            editing = true
        }
    }
}

/// Inline equivalent of the logging quantity card. Both the serving label
/// and mapping rows are editable but only change the session draft.
struct LogFoodServingEditorCard: View {
    @Bindable var draft: LogFoodEditDraft
    let onAddUnit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s12) {
            HStack(spacing: OFJSpace.s12) {
                Text("Serving size")
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                TextField("e.g. 1 cup, 170 g", text: $draft.servingSize)
                    .font(.subheadline)
                    .multilineTextAlignment(.trailing)
                    .padding(OFJSpace.s8)
                    .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: OFJRadius.badge))
                    .accessibilityLabel("Serving size")
                    .accessibilityIdentifier("log-food.edit.serving-size")
            }
            Divider()
            Text("Units")
                .font(.subheadline.weight(.semibold))
            ForEach($draft.mappings) { $mapping in
                LogFoodMappingEditRow(mapping: $mapping) {
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.35)) {
                        draft.removeMapping(mapping.id)
                    }
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
            Button(action: onAddUnit) {
                Label("Add Unit", systemImage: "plus.circle")
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .accessibilityIdentifier("log-food.edit.add-unit")
        }
    }
}

private struct LogFoodMappingEditRow: View {
    @Binding var mapping: LogFoodMappingDraft
    let onDelete: () -> Void

    private var hasDescription: Bool {
        !mapping.toDescription.isEmpty ||
            !(ServingSize.massUnits + ServingSize.volumeUnits).contains(where: {
                $0.caseInsensitiveCompare(mapping.toUnit) == .orderedSame
            })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s4) {
            HStack(spacing: OFJSpace.s8) {
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(.red)
                        .font(.title3)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove mapping from \(mapping.from.displayString)")

                Text("\(mapping.from.displayString) =")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)

                Spacer(minLength: 0)
                TextField("Amount", text: $mapping.toAmount)
                    .keyboardType(OFJNumericInput.defaultKeyboardType)
                    .font(.subheadline.monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .padding(OFJSpace.s6)
                    .frame(minWidth: 48, idealWidth: 70, maxWidth: 84)
                    .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: OFJRadius.badge))
                    .accessibilityLabel("Equivalent amount for \(mapping.from.displayString)")
                TextField("Unit", text: $mapping.toUnit)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(OFJSpace.s6)
                    .frame(minWidth: 40, idealWidth: 54, maxWidth: 72)
                    .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: OFJRadius.badge))
                    .accessibilityLabel("Equivalent unit for \(mapping.from.displayString)")
            }
            if hasDescription {
                TextField("Unit description (optional)", text: $mapping.toDescription)
                    .font(.caption)
                    .padding(OFJSpace.s6)
                    .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: OFJRadius.badge))
                    .padding(.leading, 44 + OFJSpace.s8)
                    .accessibilityLabel("Unit description")
            }
        }
    }
}

// The calculator and composite editors retain their existing mapping sheets.
/// Edit a draft so cancelling the parent editor also cancels unit changes.
struct FoodMappingEditorSection: View {
    @Binding var mappings: [ServingMapping]
    @State private var editing: ServingMapping?

    var body: some View {
        if !mappings.isEmpty {
            Section("Unit conversions") {
                ForEach(mappings, id: \.self) { mapping in
                    Button {
                        editing = mapping
                    } label: {
                        HStack {
                            Text("\(mapping.from.displayString) = \(mapping.to.displayString)")
                            Spacer()
                            Image(systemName: "pencil")
                        }
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { mappings.removeAll { $0 == mapping } }
                    }
                }
            }
            .sheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
                if let editing {
                    AddServingMappingSheet(existing: editing) { replacement in
                        if let index = mappings.firstIndex(of: editing) { mappings[index] = replacement }
                    }
                }
            }
        }
    }
}
