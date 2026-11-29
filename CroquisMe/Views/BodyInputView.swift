import SwiftUI

/// Measurements for one croquis. The figure is built from what is typed here.
struct BodyInputView: View {
    @Bindable var croquis: Croquis
    @Environment(\.dismiss) private var dismiss
    @AppStorage(UnitPreference.key) private var unitRaw = LengthUnit.inches.rawValue
    @State private var texts: [BodyMeasurements.Field: String] = [:]
    @State private var showExtras = false

    private var unit: LengthUnit { LengthUnit(rawValue: unitRaw) ?? .inches }

    /// Side by side only when the form keeps about 380pt beside the 320pt preview, so labels stay on one line.
    private let sideBySideMinWidth: CGFloat = 700
    private let previewColumnWidth: CGFloat = 320

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                Group {
                    if geo.size.width >= sideBySideMinWidth {
                        HStack(alignment: .top, spacing: 0) {
                            measurementForm
                            figurePreview.frame(width: previewColumnWidth)
                        }
                    } else {
                        VStack(spacing: 0) {
                            figurePreview.frame(height: 220)
                            measurementForm
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            }
            .navigationTitle("Measurements")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { commitAll(); dismiss() } }
            }
            .onAppear(perform: loadTexts)
            .onChange(of: unitRaw) { _, _ in loadTexts() }
        }
    }

    private var measurementForm: some View {
        Form {
            measurementSection
            sourcesSection
        }
    }

    private var figurePreview: some View {
        FrontBackPreview(croquis: croquis)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Studio.linen)
    }

    // MARK: Measurements

    private var measurementSection: some View {
        Section {
            Picker("Units", selection: $unitRaw) {
                ForEach(LengthUnit.allCases) { Text($0.displayName).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            ForEach(BodyMeasurements.Field.allCases.filter(\.isCore)) { field in fieldRow(field) }
            DisclosureGroup("More measurements (optional)", isExpanded: $showExtras) {
                ForEach(BodyMeasurements.Field.allCases.filter { !$0.isCore }) { field in fieldRow(field) }
            }
        } header: {
            Text("Measurements")
        } footer: {
            Text("Leave a field empty to use the average figure for that proportion.")
        }
    }

    private func fieldRow(_ field: BodyMeasurements.Field) -> some View {
        let heightInFeet = field == .height && unit == .inches
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(field.label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .layoutPriority(1)
                Spacer(minLength: 12)
                TextField("", text: binding(for: field))
                    .keyboardType(heightInFeet ? .default : .decimalPad)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.trailing)
                    .frame(minWidth: 72, maxWidth: heightInFeet ? 180 : 140)
                    .onSubmit { commit(field) }
                if !heightInFeet {
                    Text(unit.shortLabel)
                        .foregroundStyle(Studio.inkSecondary)
                        .lineLimit(1)
                        .frame(width: 28, alignment: .leading)
                }
            }
            Text(helpText(field)).font(.caption2).foregroundStyle(Studio.inkSecondary)
            if let warning = warning(for: field) { Text(warning).font(.caption2).foregroundStyle(Studio.madder) }
        }
    }

    private func helpText(_ field: BodyMeasurements.Field) -> String {
        if field == .height, unit == .inches {
            return "\(field.help) Feet and inches, such as 5 ft 7 in or 5'7\"."
        }
        return field.help
    }

    private func binding(for field: BodyMeasurements.Field) -> Binding<String> {
        Binding(get: { texts[field] ?? "" }, set: { texts[field] = $0; commit(field) })
    }

    private func parsedInches(_ field: BodyMeasurements.Field, _ text: String) -> Double? {
        field == .height ? unit.parseHeight(text) : unit.parse(text)
    }

    private func warning(for field: BodyMeasurements.Field) -> String? {
        guard let text = texts[field], !text.isEmpty else { return nil }
        guard let inches = parsedInches(field, text) else { return "Not a number" }
        return field.plausibleInches.contains(inches) ? nil : "That looks unusual; check the unit."
    }

    private func commit(_ field: BodyMeasurements.Field) {
        let text = texts[field] ?? ""
        var m = croquis.measurements
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            m[field] = nil
        } else if let inches = parsedInches(field, text), field.plausibleInches.contains(inches) {
            m[field] = inches
        } else {
            return
        }
        croquis.measurements = m
    }

    private func commitAll() { for field in BodyMeasurements.Field.allCases { commit(field) } }

    private func loadTexts() {
        var result: [BodyMeasurements.Field: String] = [:]
        for field in BodyMeasurements.Field.allCases {
            if let inches = croquis.measurements[field] {
                if field == .height, unit == .inches {
                    result[field] = LengthUnit.feetAndInches(fromInches: inches)
                } else {
                    result[field] = unit.number(fromInches: inches)
                }
            }
        }
        texts = result
    }

    // MARK: Sources

    private var sourcesSection: some View {
        Section("Where each proportion comes from") {
            let resolved = croquis.resolved
            DisclosureGroup("Show details") {
                ForEach(ProportionKey.allCases) { key in
                    HStack {
                        Text(key.label)
                        Spacer()
                        Text(resolved.sources[key]?.label ?? "").foregroundStyle(Studio.inkSecondary).font(.caption)
                    }
                }
            }
            Text("Figure is \(String(format: "%.1f", resolved.proportions.headsTall)) heads tall in true-to-body mode.")
                .font(.caption).foregroundStyle(Studio.inkSecondary)
        }
    }
}
