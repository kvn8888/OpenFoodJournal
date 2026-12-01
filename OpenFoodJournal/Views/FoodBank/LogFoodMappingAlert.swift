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
        return ServingMapping(from: ServingAmount(value: 1, unit: source), to: ServingAmount(value: value, unit: unit))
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
