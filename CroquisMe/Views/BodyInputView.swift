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
        VStack(spacing: 6) {
            FrontBackPreview(croquis: croquis)
            Text(figureHeightCaption)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Studio.ink)
                .accessibilityIdentifier("height-figure-caption")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Studio.linen)
    }

    private var figureHeightCaption: String {
        if let inches = croquis.measurements.height {
            return unit.formatHeight(inches: inches)
        }
        return "Height not set"
    }

    // MARK: Measurements

    private var measurementSection: some View {
        Section {
            Picker("Units", selection: $unitRaw) {
                ForEach(LengthUnit.allCases) { Text($0.displayName).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            if unit == .inches {
                heightEditor
            }
            ForEach(BodyMeasurements.Field.allCases.filter { field in
                field.isCore && (field != .height || unit != .inches)
            }) { field in fieldRow(field) }
            DisclosureGroup("More measurements (optional)", isExpanded: $showExtras) {
                ForEach(BodyMeasurements.Field.allCases.filter { !$0.isCore }) { field in fieldRow(field) }
            }
        } header: {
            Text("Measurements")
        } footer: {
            Text("Leave a field empty to use the average figure for that proportion.")
        }
    }

    /// Inches-mode height is feet and inches steppers, not one string such as "5 ft 7 in".
    /// That string is hard to change on iPad: the cursor sits in the words, and the keyboard covers the row.
    private var heightEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let total = croquis.measurements.height {
                let parts = HeightAdjust.parts(of: total)
                HStack {
                    Text("Height")
                        .lineLimit(1)
                        .layoutPriority(1)
                    Spacer(minLength: 12)
                    Text(LengthUnit.feetAndInches(fromInches: total))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .accessibilityIdentifier("height-readout")
                }
                Stepper(value: heightFeet, in: HeightAdjust.feetRange) {
                    HStack {
                        Text("Feet").lineLimit(1)
                        Spacer(minLength: 12)
                        Text(LengthUnit.feetPartLabel(parts.feet))
                            .foregroundStyle(Studio.inkSecondary)
                            .monospacedDigit()
                    }
                }
                .controlSize(.large)
                .accessibilityIdentifier("height-feet-stepper")
                Stepper(
                    value: heightInches,
                    in: HeightAdjust.inchesRange(feet: parts.feet, current: parts.inches),
                    step: 1
                ) {
                    HStack {
                        Text("Inches").lineLimit(1)
                        Spacer(minLength: 12)
                        Text(LengthUnit.inchesPartLabel(parts.inches))
                            .foregroundStyle(Studio.inkSecondary)
                            .monospacedDigit()
                    }
                }
                .controlSize(.large)
                .accessibilityIdentifier("height-inches-stepper")
                Button("Clear height", action: { setHeight(nil) })
                    .buttonStyle(.borderless)
                    .foregroundStyle(Studio.inkSecondary)
                    .accessibilityIdentifier("height-clear")
            } else {
                Button {
                    setHeight(ProportionResolver.assumedHeightInches)
                } label: {
                    HStack {
                        Text("Height")
                            .foregroundStyle(Studio.ink)
                            .lineLimit(1)
                        Spacer(minLength: 12)
                        Text("Set \(LengthUnit.feetAndInches(fromInches: ProportionResolver.assumedHeightInches))")
                            .foregroundStyle(Studio.madder)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("height-set")
            }
            Text(helpText(.height))
                .font(.caption2)
                .foregroundStyle(Studio.inkSecondary)
        }
    }

    private var heightFeet: Binding<Int> {
        Binding(
            get: { HeightAdjust.parts(of: croquis.measurements.height ?? ProportionResolver.assumedHeightInches).feet },
            set: { newFeet in
                let inches = HeightAdjust.parts(of: croquis.measurements.height ?? ProportionResolver.assumedHeightInches).inches
                setHeight(HeightAdjust.total(feet: newFeet, inches: inches))
            }
        )
    }

    private var heightInches: Binding<Double> {
        Binding(
            get: { HeightAdjust.parts(of: croquis.measurements.height ?? ProportionResolver.assumedHeightInches).inches },
            set: { newInches in
                let feet = HeightAdjust.parts(of: croquis.measurements.height ?? ProportionResolver.assumedHeightInches).feet
                setHeight(HeightAdjust.total(feet: feet, inches: newInches))
            }
        )
    }

    private func setHeight(_ inches: Double?) {
        var measurements = croquis.measurements
        measurements.height = inches.map { HeightAdjust.normalized($0) }
        croquis.measurements = measurements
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
            return "\(field.help) Use + and − to set feet and inches."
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
