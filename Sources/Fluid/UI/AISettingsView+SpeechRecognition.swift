//
//  AISettingsView+SpeechRecognition.swift
//  fluid
//
//  Speech recognition settings in the Datasheet Mono window.
//

import SwiftUI

extension VoiceEngineSettingsView {
    var speechRecognitionCard: some View {
        let selectedModel = self.settings.selectedSpeechModel
        let activeModel = selectedModel.isInstalled ? selectedModel : nil
        let otherModels = self.viewModel.filteredSpeechModels.filter { model in
            guard let activeModel else { return true }
            return model != activeModel
        }

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                DatasheetContentHeader(
                    placard: "03 / Configure",
                    title: "Voice Engine",
                    lede: "Click a row to preview. Press Activate to load the model."
                ) {
                    HStack(spacing: 12) {
                        DatasheetPicker(
                            title: "Filter",
                            value: self.viewModel.providerFilter.rawValue,
                            minimumWidth: 142
                        ) {
                            ForEach(SpeechProviderFilter.allCases) { option in
                                Button(option.rawValue) {
                                    self.viewModel.providerFilter = option
                                }
                            }
                        }

                        DatasheetPicker(
                            title: "Sort",
                            value: self.viewModel.modelSortOption.rawValue,
                            minimumWidth: 142
                        ) {
                            ForEach(ModelSortOption.allCases) { option in
                                Button(option.rawValue) {
                                    self.viewModel.modelSortOption = option
                                }
                            }
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                self.modelStatsPanel

                self.sectionHeading(
                    "Active Model",
                    trailing: self.viewModel.asr.isAsrReady
                        ? "Loaded · will stay warm"
                        : (self.viewModel.asr.isDownloadingModel || self.viewModel.asr.isLoadingModel
                            ? self.viewModel.asr.modelPreparationStatusText : "No model loaded")
                )
                self.modelTableHeader
                if let activeModel {
                    self.speechModelCard(for: activeModel)
                } else {
                    HStack(spacing: 10) {
                        DatasheetStatusSquare(kind: .outline)
                        Text("No active model yet. Download and activate one below.")
                            .font(.system(size: 13))
                            .foregroundStyle(self.palette.text2)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 56)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(self.palette.ruleSoft).frame(height: 1)
                    }
                }

                self.sectionHeading(
                    activeModel == nil ? "Available Models" : "Other Models",
                    trailing: "\(otherModels.count) models"
                )
                self.modelTableHeader
                ForEach(otherModels) { model in
                    self.speechModelCard(for: model)
                }

                self.fillerWordsSection
            }
            .frame(maxWidth: 880, alignment: .leading)
            .padding(26)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .opacity(self.viewModel.asr.isRunning ? 0.65 : 1)
        .allowsHitTesting(!self.viewModel.asr.isRunning)
    }

    var modelStatsPanel: some View {
        let model = self.viewModel.previewSpeechModel
        let speed = Int(model.speedPercent * 100)
        let accuracy = Int(model.accuracyPercent * 100)

        return VStack(spacing: 0) {
            HStack {
                self.monoLabel("Preview · \(model.brandName)")
                Spacer()
                if let badge = model.badgeText {
                    Text(badge.uppercased())
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .tracking(0.5)
                        .foregroundStyle(self.palette.invForeground)
                        .padding(.horizontal, 8)
                        .frame(height: 20)
                        .background(self.palette.invBackground)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 32)
            .overlay(alignment: .bottom) {
                Rectangle().fill(self.palette.ruleSoft).frame(height: 1)
            }

            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(model.humanReadableName)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(self.palette.text)

                    self.monoLabel(model.displayName.uppercased())

                    Text(model.cardDescription)
                        .font(.system(size: 14))
                        .lineSpacing(2)
                        .foregroundStyle(self.palette.text2)
                        .fixedSize(horizontal: false, vertical: true)

                    if model == .cohereTranscribeSixBit || model == .tsttCohereNano, let supportedLanguageCodes = model.supportedLanguageCodes {
                        Text(supportedLanguageCodes)
                            .font(.system(size: 12, design: .monospaced))
                            .lineSpacing(2)
                            .foregroundStyle(self.palette.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let warning = model.memoryWarning {
                        Text(warning)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(self.palette.accent)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                self.previewAction(for: model)
                    .frame(width: 140, alignment: .trailing)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 18)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    self.specCell("Download Size", value: model.downloadSize)
                    self.specDivider
                    self.specCell("Languages", value: model.languageSupport)
                    if model.hasPerformanceRatings {
                        self.specDivider
                        self.meterCell("Speed", value: speed)
                        self.specDivider
                        self.meterCell("Accuracy", value: accuracy)
                    }
                    self.specDivider
                    self.specCell("Runs On", value: model.requiresAppleSilicon ? "Apple Silicon" : "macOS")
                }
                .frame(minWidth: 700)
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        self.specCell("Download Size", value: model.downloadSize)
                        self.specDivider
                        self.specCell("Languages", value: model.languageSupport)
                        self.specDivider
                        self.specCell("Runs On", value: model.requiresAppleSilicon ? "Apple Silicon" : "macOS")
                    }
                    if model.hasPerformanceRatings {
                        Rectangle().fill(self.palette.ruleSoft).frame(height: 1)
                        HStack(spacing: 0) {
                            self.meterCell("Speed", value: speed)
                            self.specDivider
                            self.meterCell("Accuracy", value: accuracy)
                        }
                    }
                }
            }
            .overlay(alignment: .top) {
                Rectangle().fill(self.palette.ruleSoft).frame(height: 1)
            }

            if model.supportsCustomVocabulary {
                HStack(alignment: .center, spacing: 14) {
                    self.monoLabel("Custom Words")
                    Text("Custom Words supported on Parakeet. Teach names, product terms, and uncommon words for better accuracy.")
                        .font(.system(size: 13))
                        .lineSpacing(2)
                        .foregroundStyle(self.palette.text2)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button {
                        NotificationCenter.default.post(name: .openCustomDictionaryFromVoiceEngine, object: nil)
                    } label: {
                        HStack(spacing: 6) {
                            Text("Open Custom Dictionary")
                            Image(systemName: "arrow.right")
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(self.palette.text)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .overlay(alignment: .top) {
                    Rectangle().fill(self.palette.ruleSoft).frame(height: 1)
                }
            }
        }
        .background(self.palette.surface)
        .overlay {
            Rectangle().strokeBorder(self.palette.edge, lineWidth: 1)
        }
    }

    private var modelTableHeader: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                self.monoLabel("Model").frame(maxWidth: .infinity, alignment: .leading)
                self.monoLabel("Size").frame(width: 72, alignment: .leading)
                self.monoLabel("Languages").frame(width: 112, alignment: .leading)
                self.monoLabel("Speed").frame(width: 42, alignment: .trailing)
                self.monoLabel("Acc").frame(width: 42, alignment: .trailing)
                self.monoLabel("State").frame(width: 280, alignment: .trailing)
            }
            .frame(minWidth: 720)
            HStack {
                self.monoLabel("Model / Specifications")
                Spacer(minLength: 0)
                self.monoLabel("State").frame(width: 280, alignment: .trailing)
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 34)
        .overlay(alignment: .top) {
            Rectangle().fill(self.palette.rule).frame(height: 1)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(self.palette.ruleSoft).frame(height: 1)
        }
    }

    private func speechModelCard(for model: SettingsStore.SpeechModel) -> some View {
        let isSelected = self.viewModel.previewSpeechModel == model
        let isConfiguredActive = self.viewModel.isActiveSpeechModel(model)
        let isActive = isConfiguredActive && model.isInstalled && self.viewModel.asr.isAsrReady
        let rowText = isSelected ? self.palette.invForeground : self.palette.text
        let metaText = isSelected ? self.palette.invForeground2 : self.palette.text2
        let actionPalette = isSelected ? (self.colorScheme == .light ? DatasheetTheme.Palette.dark : .light) : self.palette

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                DatasheetStatusSquare(kind: self.statusKind(isActive: isActive, model: model))

                VStack(alignment: .leading, spacing: 3) {
                    Text(model.humanReadableName)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(rowText)
                        .lineLimit(1)

                    self.monoLabel(self.speechModelSubtitle(for: model), color: metaText)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                self.monoLabel(model.downloadSize, color: metaText)
                    .frame(width: 72, alignment: .leading)
                    .lineLimit(1)
                self.monoLabel(model.languageSupport, color: metaText)
                    .frame(width: 112, alignment: .leading)
                    .lineLimit(1)
                self.monoLabel(model.hasPerformanceRatings ? "\(Int(model.speedPercent * 100))" : "—", color: metaText)
                    .frame(width: 42, alignment: .trailing)
                self.monoLabel(model.hasPerformanceRatings ? "\(Int(model.accuracyPercent * 100))" : "—", color: metaText)
                    .frame(width: 42, alignment: .trailing)
                self.modelAction(for: model, isActive: isActive, isConfiguredActive: isConfiguredActive, palette: actionPalette)
                    .frame(width: 280, alignment: .trailing)
            }
            .frame(minWidth: 720)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    DatasheetStatusSquare(kind: self.statusKind(isActive: isActive, model: model))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.humanReadableName)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(rowText)
                            .fixedSize(horizontal: false, vertical: true)
                        self.monoLabel(self.speechModelSubtitle(for: model), color: metaText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    self.modelAction(for: model, isActive: isActive, isConfiguredActive: isConfiguredActive, palette: actionPalette)
                        .frame(width: 280, alignment: .trailing)
                }
                Text("Size: \(model.downloadSize) · Languages: \(model.languageSupport)" + (model.hasPerformanceRatings
                    ? " · Speed: \(Int(model.speedPercent * 100)) · Accuracy: \(Int(model.accuracyPercent * 100))"
                    : ""))
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(metaText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 10)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .background(isSelected ? self.palette.invBackground : self.palette.surface)
        .overlay(alignment: .bottom) {
            Rectangle().fill(self.palette.ruleSoft).frame(height: 1)
        }
        .onTapGesture {
            self.viewModel.previewSpeechModel = model
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(model.humanReadableName), \(self.speechModelSubtitle(for: model))")
    }

    @ViewBuilder
    private func modelAction(
        for model: SettingsStore.SpeechModel,
        isActive: Bool,
        isConfiguredActive: Bool,
        palette: DatasheetTheme.Palette
    ) -> some View {
        if self.viewModel.downloadingModel == model {
            self.progressAction(for: model, preparation: false, palette: palette)
        } else if (self.viewModel.asr.isDownloadingModel || self.viewModel.asr.isLoadingModel || self.viewModel.asr.isCancellingModelPreparation),
                  isConfiguredActive,
                  !self.viewModel.asr.isAsrReady
        {
            self.progressAction(for: model, preparation: true, palette: palette)
        } else if model.isInstalled {
            HStack(spacing: 8) {
                if isActive {
                    self.speechModelLanguagePicker(for: model, palette: palette)
                        .disabled(self.viewModel.areSpeechModelActionsBlocked)
                    HStack(spacing: 5) {
                        DatasheetStatusSquare(kind: .ink)
                            .environment(\.datasheetPalette, palette)
                        self.monoLabel("Active", color: palette.text)
                    }
                    .fixedSize()
                } else {
                    self.actionButton("Activate", palette: palette) {
                        self.viewModel.activateSpeechModel(model)
                    }
                    .disabled(self.viewModel.areSpeechModelActionsBlocked)
                }

                if !model.usesAppleLogo, model.provider != .tstt, self.viewModel.previewSpeechModel == model {
                    Button {
                        self.viewModel.deleteSpeechModel(model)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.text2)
                    }
                    .buttonStyle(.plain)
                    .help("Delete this downloaded model")
                    .disabled(self.viewModel.areSpeechModelActionsBlocked)
                }
            }
        } else if model.provider == .tstt {
            self.actionButton("Set Up TSTT", palette: palette) {
                self.viewModel.openTSTTSetup()
            }
        } else {
            HStack(spacing: 8) {
                if model.requiresExternalArtifacts,
                   model.externalCoreMLSpec?.sourceURL != nil
                {
                    Button {
                        self.viewModel.openExternalModelSource(for: model)
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.text2)
                    }
                    .buttonStyle(.plain)
                    .help("Open model source")
                    .disabled(self.viewModel.areSpeechModelActionsBlocked)
                } else if !self.viewModel.previewSpeechModel.isInstalled {
                    self.monoLabel("Not downloaded", color: palette.text2)
                        .lineLimit(1)
                }

                self.actionButton("Download", palette: palette) {
                    self.viewModel.previewSpeechModel = model
                    self.viewModel.downloadSpeechModel(model)
                }
                .disabled(self.viewModel.areSpeechModelActionsBlocked)
            }
        }
    }

    @ViewBuilder
    private func previewAction(for model: SettingsStore.SpeechModel) -> some View {
        let isConfiguredActive = self.viewModel.isActiveSpeechModel(model)
        let isActive = isConfiguredActive && model.isInstalled && self.viewModel.asr.isAsrReady

        if self.viewModel.downloadingModel == model {
            self.progressAction(for: model, preparation: false)
                .frame(minWidth: 140, alignment: .trailing)
        } else if isConfiguredActive, !self.viewModel.asr.isAsrReady,
                  self.viewModel.asr.isDownloadingModel || self.viewModel.asr.isLoadingModel || self.viewModel.asr.isCancellingModelPreparation
        {
            self.progressAction(for: model, preparation: true)
                .frame(minWidth: 140, alignment: .trailing)
        } else if model.isInstalled {
            if isActive {
                HStack(spacing: 6) {
                    DatasheetStatusSquare(kind: .orange)
                    self.monoLabel("Active Now")
                }
            } else {
                DatasheetBracketed(rest: true) {
                    self.actionButton("Activate") {
                        self.viewModel.activateSpeechModel(model)
                    }
                    .disabled(self.viewModel.areSpeechModelActionsBlocked)
                }
            }
        } else if model.provider == .tstt {
            DatasheetBracketed(rest: true) {
                self.actionButton("Set Up TSTT") {
                    self.viewModel.openTSTTSetup()
                }
            }
        } else {
            DatasheetBracketed(rest: true) {
                self.actionButton("Download") {
                    self.viewModel.downloadSpeechModel(model)
                }
                .disabled(self.viewModel.areSpeechModelActionsBlocked)
            }
        }
    }

    @ViewBuilder
    private func progressAction(for model: SettingsStore.SpeechModel, preparation: Bool, palette actionPalette: DatasheetTheme.Palette? = nil) -> some View {
        let palette = actionPalette ?? self.palette
        let cancelling = preparation
            ? self.viewModel.asr.isCancellingModelPreparation
            : self.viewModel.isCancellingModelDownload
        let progress = self.viewModel.asr.downloadProgress
        VStack(alignment: .trailing, spacing: 5) {
            if cancelling {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini).tint(palette.accent)
                    self.monoLabel("Cancelling…", color: palette.text)
                }
            } else if self.viewModel.asr.modelPreparationPhase == .downloading, let progress {
                HStack(spacing: 8) {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(palette.ruleSoft)
                            Rectangle().fill(palette.accent)
                                .frame(width: proxy.size.width * max(0, min(1, progress)))
                        }
                    }
                    .frame(width: 64, height: 4)
                    self.monoLabel("\(Int(progress * 100))%", color: palette.text)
                }
            } else {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini).tint(palette.accent)
                    self.monoLabel(self.viewModel.asr.modelPreparationStatusText, color: palette.text)
                        .lineLimit(1)
                }
            }

            Button(cancelling ? "Cancelling…" : "Cancel") {
                if preparation {
                    self.viewModel.cancelActiveModelPreparation()
                } else {
                    self.viewModel.cancelSpeechModelDownload()
                }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(palette.text)
            .buttonStyle(.plain)
            .disabled(cancelling)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Model download progress for \(model.humanReadableName)")
    }

    private var fillerWordsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            self.sectionHeading("Remove Filler Words")

            DatasheetRow(
                label: "Remove Filler Words",
                help: "Automatically remove filler sounds like 'um', 'uh', 'er' from transcriptions",
                showsBottomRule: false
            ) {
                Toggle("Remove Filler Words", isOn: self.$viewModel.removeFillerWordsEnabled)
                    .labelsHidden()
                    .toggleStyle(DatasheetToggleStyle())
                    .onChange(of: self.viewModel.removeFillerWordsEnabled) { _, newValue in
                        self.settings.removeFillerWordsEnabled = newValue
                    }
            }

            if self.viewModel.removeFillerWordsEnabled {
                FillerWordsEditor()
                    .padding(.top, 6)
            }
        }
        .padding(.top, 14)
    }

    private func sectionHeading(_ title: String, trailing: String? = nil) -> some View {
        HStack(spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .tracking(0.6)
                .foregroundStyle(self.palette.text)

            Rectangle().fill(self.palette.rule).frame(height: 1)

            if let trailing {
                Text(trailing.uppercased())
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .tracking(0.5)
                    .foregroundStyle(self.palette.text2)
                    .fixedSize()
            }
        }
        .padding(.top, 30)
        .padding(.bottom, 8)
    }

    private func specCell(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            self.monoLabel(label)
            Text(value)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(self.palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .padding(.horizontal, 12)
    }

    private func meterCell(_ label: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            self.monoLabel(label)
            HStack(spacing: 8) {
                DatasheetMeter(value: value / 10, count: 10, segmentWidth: 6, segmentHeight: 8)
                Text("\(value)%")
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(self.palette.text)
                    .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .padding(.horizontal, 12)
    }

    private var specDivider: some View {
        Rectangle().fill(self.palette.ruleSoft).frame(width: 1)
    }

    private func actionButton(_ title: String, palette actionPalette: DatasheetTheme.Palette? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle((actionPalette ?? self.palette).text)
                .padding(.horizontal, 10)
                .frame(minWidth: 66, minHeight: 28)
                .overlay {
                    Rectangle().strokeBorder((actionPalette ?? self.palette).edge, lineWidth: 1)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
    }

    private func monoLabel(_ text: String, color: Color? = nil) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .tracking(0.45)
            .foregroundStyle(color ?? self.palette.text2)
            .lineLimit(1)
    }

    private func statusKind(isActive: Bool, model: SettingsStore.SpeechModel) -> DatasheetStatusSquareKind {
        if self.viewModel.downloadingModel == model || self.viewModel.isActiveSpeechModel(model) && !self.viewModel.asr.isAsrReady {
            return .orange
        }
        return isActive ? .ink : .outline
    }

    @ViewBuilder
    private func speechModelLanguagePicker(for model: SettingsStore.SpeechModel, palette: DatasheetTheme.Palette) -> some View {
        if model == .cohereTranscribeSixBit {
            DatasheetSpeechModelLanguageField(
                value: self.settings.selectedCohereLanguage.displayName,
                selection: Binding(
                    get: { self.settings.selectedCohereLanguage },
                    set: { language in
                        guard language != self.settings.selectedCohereLanguage else { return }
                        self.settings.selectedCohereLanguage = language
                    }
                ),
                choices: SettingsStore.CohereLanguage.allCases,
                itemTitle: { $0.displayName }
            )
            .environment(\.datasheetPalette, palette)
        } else if model == .nemotronOffline || model == .nemotronStreaming || model == .nemotronStreaming320 {
            DatasheetSpeechModelLanguageField(
                value: self.settings.selectedNemotronLanguage.compactDisplayName,
                selection: self.$settings.selectedNemotronLanguage,
                choices: SettingsStore.NemotronLanguage.allCases,
                itemTitle: { $0.displayName }
            )
            .environment(\.datasheetPalette, palette)
        }
    }

    private func speechModelSubtitle(for model: SettingsStore.SpeechModel) -> String {
        switch model {
        case .nemotronStreaming, .nemotronStreaming320:
            return "Nemotron Speech 3.5 · Streaming capable"
        default:
            return "\(model.brandName) · \(model.displayName)"
        }
    }
}

/// A separately drawn value retains contrast above AppKit's transparent native menu hit surface.
struct DatasheetSpeechModelLanguageField<Language: Identifiable & Equatable>: View {
    let value: String
    @Binding var selection: Language
    let choices: [Language]
    let itemTitle: (Language) -> String

    var body: some View {
        DatasheetPicker(title: "Model language", value: self.value, minimumWidth: 180) {
            ForEach(self.choices) { language in
                Button {
                    self.selection = language
                } label: {
                    HStack {
                        Text(self.itemTitle(language))
                        if language == self.selection {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        }
    }
}

extension Notification.Name {
    static let openCustomDictionaryFromVoiceEngine = Notification.Name("OpenCustomDictionaryFromVoiceEngine")
}
