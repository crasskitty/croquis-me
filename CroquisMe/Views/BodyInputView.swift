import PhotosUI
import SwiftUI

/// Photo, measurements, or both. Measurements override what the photo estimated; the photo fills the gaps.
struct BodyInputView: View {
    @Bindable var croquis: Croquis
    @Environment(\.dismiss) private var dismiss
    @AppStorage(UnitPreference.key) private var unitRaw = LengthUnit.inches.rawValue
    @State private var photoItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var detecting = false
    @State private var photoError: String?
    @State private var texts: [BodyMeasurements.Field: String] = [:]
    @State private var showExtras = false

    private var unit: LengthUnit { LengthUnit(rawValue: unitRaw) ?? .inches }

    var body: some View {
        NavigationStack {
            HStack(alignment: .top, spacing: 0) {
                Form {
                    photoSection
                    measurementSection
                    sourcesSection
                }
                FrontBackPreview(croquis: croquis)
                    .padding()
                    .frame(width: 320)
                    .background(Studio.linen)
            }
            .navigationTitle("Photo and measurements")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { commitAll(); dismiss() } }
            }
            .onAppear(perform: loadTexts)
            .onChange(of: unitRaw) { _, _ in loadTexts() }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: ImportedPhoto.self)?.data, let image = UIImage(data: data) {
                        await process(image)
                    }
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in Task { await process(image) } }.ignoresSafeArea()
            }
        }
    }

    // MARK: Photo

    private var photoSection: some View {
        Section {
            if let data = croquis.photoJPEG, let image = UIImage(data: data) {
                HStack(alignment: .top, spacing: 16) {
                    ZStack {
                        Image(uiImage: image).resizable().scaledToFit()
                        if let landmarks = croquis.landmarks { LandmarkOverlay(landmarks: landmarks) }
                    }
                    .frame(height: 260)
                    VStack(alignment: .leading, spacing: 8) {
                        if let estimate = croquis.photoEstimate {
                            Text("Found your shoulders, hips, knees and ankles.").font(.subheadline)
                            ForEach(estimate.notes, id: \.self) { Text($0).font(.caption).foregroundStyle(Studio.inkSecondary) }
                        } else if croquis.landmarks != nil {
                            Text("The photo was read, but not enough of your body was found.").font(.subheadline)
                        }
                        Button("Remove photo", role: .destructive) {
                            croquis.photoJPEG = nil
                            croquis.landmarks = nil
                        }
                    }
                }
            }
            // Own rows on purpose. A Form row runs every button inside it, so sharing
            // an HStack made "Choose photo" also present the camera on top of the library.
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label("Choose photo", systemImage: "photo.on.rectangle")
            }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take photo", systemImage: "camera") { showCamera = true }
            }
            if detecting { ProgressView() }
            if let photoError { Text(photoError).font(.caption).foregroundStyle(Studio.madder) }
        } header: {
            Text("Photo")
        } footer: {
            Text("Stand facing the camera, whole body in frame from head to feet, arms a little away from your sides, in fitted clothes or underwear. The photo is read on this iPad with Apple Vision and never leaves it unless you turn on AI rendering and choose to send it.")
        }
    }

    @MainActor
    private func process(_ image: UIImage) async {
        detecting = true
        photoError = nil
        defer { detecting = false }
        guard let jpeg = ImageTools.uprightJPEG(from: image), let upright = UIImage(data: jpeg)?.cgImage else {
            photoError = "That photo could not be opened."
            return
        }
        do {
            let landmarks = try await Task.detached(priority: .userInitiated) { try PoseDetector.detect(in: upright) }.value
            croquis.photoJPEG = jpeg
            croquis.landmarks = landmarks
            if PhotoEstimate(landmarks: landmarks) == nil { photoError = "Your full body was not found. Try a photo with your head and feet in frame." }
        } catch {
            photoError = error.localizedDescription
        }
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
            Text("Anything you type wins over the photo. Leave a field empty to use the photo's estimate, shown in grey.")
        }
    }

    private func fieldRow(_ field: BodyMeasurements.Field) -> some View {
        let estimate = photoEstimate(for: field)
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(field.label)
                Spacer()
                TextField(estimate.map { unit.format(inches: $0) } ?? unit.shortLabel, text: binding(for: field))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 140)
                    .onSubmit { commit(field) }
                Text(unit.shortLabel).foregroundStyle(Studio.inkSecondary).frame(width: 26, alignment: .leading)
            }
            Text(field.help).font(.caption2).foregroundStyle(Studio.inkSecondary)
            if let warning = warning(for: field) { Text(warning).font(.caption2).foregroundStyle(Studio.madder) }
        }
    }

    private func binding(for field: BodyMeasurements.Field) -> Binding<String> {
        Binding(get: { texts[field] ?? "" }, set: { texts[field] = $0; commit(field) })
    }

    private func photoEstimate(for field: BodyMeasurements.Field) -> Double? {
        guard let estimate = croquis.photoEstimate else { return nil }
        return estimate.estimatedMeasurements(heightInches: croquis.measurements.height ?? ProportionResolver.assumedHeightInches)[field]
    }

    private func warning(for field: BodyMeasurements.Field) -> String? {
        guard let text = texts[field], !text.isEmpty else { return nil }
        guard let inches = unit.parse(text) else { return "Not a number" }
        return field.plausibleInches.contains(inches) ? nil : "That looks unusual; check the unit."
    }

    private func commit(_ field: BodyMeasurements.Field) {
        let text = texts[field] ?? ""
        var m = croquis.measurements
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            m[field] = nil
        } else if let inches = unit.parse(text), field.plausibleInches.contains(inches) {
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
                result[field] = unit.format(inches: inches).replacingOccurrences(of: " \(unit.shortLabel)", with: "")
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

/// Dots on the detected joints, so it is clear what Vision found.
struct LandmarkOverlay: View {
    var landmarks: PhotoLandmarks

    var body: some View {
        GeometryReader { geo in
            let fitted = ImageTools.aspectFit(CGSize(width: landmarks.imageWidth, height: landmarks.imageHeight), in: CGRect(origin: .zero, size: geo.size))
            ForEach(Array(landmarks.joints.keys.sorted()), id: \.self) { key in
                if let point = landmarks.joints[key] {
                    Circle().fill(Studio.madder).frame(width: 7, height: 7)
                        .position(x: fitted.minX + point.x * fitted.width, y: fitted.minY + point.y * fitted.height)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
