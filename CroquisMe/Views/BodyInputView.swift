import SwiftUI

/// Measurements for one croquis. The figure is built from what is typed here.
struct BodyInputView: View {
    @Bindable var croquis: Croquis
    @Environment(\.dismiss) private var dismiss
    @AppStorage(UnitPreference.key) private var unitRaw = LengthUnit.inches.rawValue
    @State private var texts: [BodyMeasurements.Field: String] = [:]
    @State private var feetDraft = ""
    @State private var inchesDraft = ""
    @State private var showExtras = false

    private var unit: LengthUnit { LengthUnit(rawValue: unitRaw) ?? .inches }

    /// Side by side only when the form keeps about 380pt beside the 320pt preview. Labels wrap instead of truncating.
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
            .studioReadableTitle("Measurements")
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
                .studioFullText(alignment: .center)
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
                ForEach(LengthUnit.allCases) { Text($0.displayName).studioFullText(alignment: .center).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            if unit == .inches {
                heightEditor
            }
            ForEach(BodyMeasurements.Field.allCases.filter { field in
                field.isCore && (field != .height || unit != .inches)
            }) { field in fieldRow(field) }
            DisclosureGroup(isExpanded: $showExtras) {
                ForEach(BodyMeasurements.Field.allCases.filter { !$0.isCore }) { field in fieldRow(field) }
            } label: {
                Text("More measurements (optional)").studioFullText()
            }
        } header: {
            Text("Measurements").studioFullText()
        } footer: {
            Text("Leave a field empty to use the average figure for that proportion.").studioFullText()
        }
    }

    /// Inches-mode height is two fields, labeled ft and in. Feet is a whole number.
    /// Inches run from 0 to 11.5 in half-inch steps. A new croquis leaves both blank.
    private var heightEditor: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Height")
                    .foregroundStyle(Studio.ink)
                    .studioFullText()
                    .frame(maxWidth: .infinity, alignment: .leading)
                TextField("", text: feetDraftBinding)
                    .keyboardType(.numberPad)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 52)
                    .accessibilityIdentifier("height-feet")
                    .accessibilityLabel("Feet")
                Text("ft")
                    .foregroundStyle(Studio.inkSecondary)
                    .fixedSize()
                    .accessibilityIdentifier("height-feet-label")
                TextField("", text: inchesDraftBinding)
                    .keyboardType(.decimalPad)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 64)
                    .accessibilityIdentifier("height-inches")
                    .accessibilityLabel("Inches")
                Text("in")
                    .foregroundStyle(Studio.inkSecondary)
                    .fixedSize()
                    .accessibilityIdentifier("height-inches-label")
            }
            Text(helpText(.height))
                .font(.caption2)
                .foregroundStyle(Studio.inkSecondary)
                .studioFullText()
            if let warning = heightWarning {
                Text(warning).font(.caption2).foregroundStyle(Studio.madder).studioFullText()
            }
        }
    }

    private var feetDraftBinding: Binding<String> {
        Binding(get: { feetDraft }, set: { feetDraft = $0; commitHeightDrafts() })
    }

    private var inchesDraftBinding: Binding<String> {
        Binding(get: { inchesDraft }, set: { inchesDraft = $0; commitHeightDrafts() })
    }

    private var heightWarning: String? {
        let feetText = feetDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let inchesText = inchesDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if feetText.isEmpty || inchesText.isEmpty { return nil }
        if draftLooksUnfinished(feetDraft) || draftLooksUnfinished(inchesDraft) { return nil }
        if HeightAdjust.wholeFeet(from: feetText) == nil { return "Feet is a whole number." }
        guard let feet = HeightAdjust.wholeFeet(from: feetText),
              let inches = HeightAdjust.halfInches(from: inchesText) else {
            return "Inches go from 0 to 11.5, by half inches."
        }
        let total = Double(feet) * 12 + inches
        return BodyMeasurements.Field.height.plausibleInches.contains(total) ? nil : "That looks unusual; check the unit."
    }

    private func draftLooksUnfinished(_ text: String) -> Bool {
        if let last = text.last, last == "." || last == "," || last == "/" || last == " " { return true }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.contains(" ") && !trimmed.contains("/")
    }

    /// Writes total inches as soon as both fields are a plausible height. Clears height when both are empty.
    private func commitHeightDrafts() {
        let feetText = feetDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let inchesText = inchesDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if feetText.isEmpty && inchesText.isEmpty {
            if croquis.measurements.height != nil { setHeight(nil) }
            return
        }
        guard let feet = HeightAdjust.wholeFeet(from: feetText),
              let inches = HeightAdjust.halfInches(from: inchesText) else { return }
        let raw = Double(feet) * 12 + inches
        guard BodyMeasurements.Field.height.plausibleInches.contains(raw) else { return }
        let next = HeightAdjust.normalized(raw)
        if let current = croquis.measurements.height, abs(current - next) < 0.001 { return }
        setHeight(next)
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
                    .foregroundStyle(Studio.ink)
                    .studioFullText()
                    .frame(maxWidth: .infinity, alignment: .leading)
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
                        .fixedSize()
                }
            }
            Text(helpText(field)).font(.caption2).foregroundStyle(Studio.inkSecondary).studioFullText()
            if let warning = warning(for: field) { Text(warning).font(.caption2).foregroundStyle(Studio.madder).studioFullText() }
        }
    }

    private func helpText(_ field: BodyMeasurements.Field) -> String {
        if field == .height, unit == .inches {
            return "\(field.help) Type feet, then inches from 0 to 11.5 in half-inch steps. Clear both fields to leave height unset."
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

    private func commitAll() {
        if unit == .inches { commitHeightDrafts() }
        for field in BodyMeasurements.Field.allCases where field != .height || unit != .inches {
            commit(field)
        }
    }

    private func loadTexts() {
        var result: [BodyMeasurements.Field: String] = [:]
        for field in BodyMeasurements.Field.allCases {
            if field == .height, unit == .inches {
                if let inches = croquis.measurements.height {
                    let parts = HeightAdjust.parts(of: inches)
                    feetDraft = String(parts.feet)
                    inchesDraft = HeightAdjust.formatInchesPart(parts.inches)
                } else {
                    feetDraft = ""
                    inchesDraft = ""
                }
                continue
            }
            if let inches = croquis.measurements[field] {
                result[field] = unit.number(fromInches: inches)
            }
        }
        texts = result
    }

    // MARK: Sources

    private var sourcesSection: some View {
        Section {
            let resolved = croquis.resolved
            DisclosureGroup {
                ForEach(ProportionKey.allCases) { key in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(key.label)
                            .foregroundStyle(Studio.ink)
                            .studioFullText()
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(resolved.sources[key]?.label ?? "")
                            .foregroundStyle(Studio.inkSecondary)
                            .font(.caption)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: true, vertical: true)
                    }
                }
            } label: {
                Text("Show details").studioFullText()
            }
            Text("Figure is \(String(format: "%.1f", resolved.proportions.headsTall)) heads tall in true-to-body mode.")
                .font(.caption).foregroundStyle(Studio.inkSecondary).studioFullText()
        } header: {
            Text("Where each proportion comes from").studioFullText()
        }
    }
}
