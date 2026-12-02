import AppKit
import SwiftUI

struct SettingsView: View {
    @Bindable var model: PlayerModel
    @Bindable var settings: Settings
    @Bindable var volume: SystemVolume
    @Bindable var login: LoginItemManager
    @Bindable var runtime: RuntimeStatus
    @Bindable var analyzer: AudioAnalyzer

    var onRestartConnection: () -> Void
    var onRetryAudioTap: () -> Void
    var onQuit: () -> Void

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    var body: some View {
        ZStack(alignment: .top) {
            ArtworkBackdrop(image: model.track?.backdrop, darkening: 0.74, blurRadius: 70, saturation: 1.3)
            Color.black.opacity(0.25)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    nowPlayingCard
                    appearanceSection
                    behaviorSection
                    diagnosticsSection
                    footer
                }
                .padding(.horizontal, 26)
                .padding(.top, 40)
                .padding(.bottom, 26)
            }
            .scrollIndicators(.hidden)
        }
        .background(Color(red: 0.055, green: 0.06, blue: 0.075))
        .ignoresSafeArea()
        .frame(minWidth: 580, idealWidth: 580, maxWidth: 580, minHeight: 700)
        .preferredColorScheme(.dark)
        .onAppear {
            login.refresh()
            volume.refresh()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                .resizable()
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.35), radius: 12, y: 5)

            VStack(alignment: .leading, spacing: 3) {
                Text("Mini Player")
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.4)
                Text("Плеер для строки меню macOS")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondary)
            }

            Spacer()

            Text("v\(version)")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.tertiary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.black.opacity(0.24)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5))
        }
    }

    // MARK: - Now playing

    private var nowPlayingCard: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(runtime.adapterAvailable ? Color.green.opacity(0.9) : Color.red.opacity(0.85))
                    .frame(width: 7, height: 7)
                    .shadow(color: (runtime.adapterAvailable ? Color.green : Color.red).opacity(0.7), radius: 4)
            }
            .frame(width: 12, height: 12)

            if let track = model.track {
                ArtworkView(image: track.artwork, side: 38, cornerRadius: 8, shadow: false)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text([track.artist, track.appName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if model.isPlaying {
                    Image(systemName: "waveform")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                        .symbolEffect(.pulse, options: .repeating)
                } else {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.45))
                }
                Button("Показать") {
                    PlayerWindowController.shared.showTile()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.09)))
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(runtime.adapterAvailable ? "Ожидание аудио" : "Нет подключения")
                        .font(.system(size: 13, weight: .semibold))
                    Text(runtime.adapterAvailable
                         ? "Включите музыку в Яндекс Музыке, Spotify или браузере"
                         : "MediaRemote недоступен. Попробуйте перезапустить подключение.")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(2)
                }
                Spacer()
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.white.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.75)
        )
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        SettingsSection(title: "Внешний вид") {
            VStack(alignment: .leading, spacing: 9) {
                Text("Размер плеера")
                    .font(.system(size: 12.5, weight: .semibold))
                sizePicker
                Text("Применяется к плитке и плавающему мини-плееру.")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
            }

            SettingsDivider()

            VStack(alignment: .leading, spacing: 9) {
                Text("Стиль стекла")
                    .font(.system(size: 12.5, weight: .semibold))
                glassPicker
                Text("Светлое, обычное или тёмное. Тумблер ниже добавляет цвет текущей обложки.")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
                SettingsToggleRow(
                    title: "Подкрашивать обложкой",
                    subtitle: "Стекло окрашивается в цвета текущей обложки",
                    isOn: $settings.tintWithArtwork
                )

                SettingsDivider()

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Прозрачность плееров")
                            .font(.system(size: 12.5, weight: .semibold))
                        Spacer()
                        Text("\(Int(round(settings.playerOpacity * 100)))%")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.secondary)
                    }
                    Slider(value: $settings.playerOpacity, in: 0.45...1.0)
                        .tint(Color(red: 0.95, green: 0.72, blue: 0.5))
                        .controlSize(.small)
                    Text("Насколько фон плитки и мини-плеера пропускает рабочий стол. Текст и кнопки остаются читаемыми.")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.tertiary)
                        .fixedSize(horizontal: false, vertical: true)

                    SettingsToggleRow(
                        title: "Тень вокруг плеера",
                        subtitle: "Мягкое затемнение под карточкой и мини-плеером",
                        isOn: $settings.playerShadow
                    )
                }
            }

            SettingsDivider()

            SettingsToggleRow(
                title: "Обложка в строке меню",
                subtitle: "Миниатюра рядом с анимированным эквалайзером",
                isOn: $settings.showArtworkMenuBar
            )
            SettingsToggleRow(
                title: "Обложка в плитке",
                subtitle: "Большая обложка в раскрытом окне",
                isOn: $settings.showArtworkTile
            )
            SettingsToggleRow(
                title: "Обложка в плавающем плеере",
                subtitle: "Круглая обложка слева от текста",
                isOn: $settings.showArtworkPill
            )
        }
    }

    private var glassPicker: some View {
        HStack(spacing: 3) {
            ForEach(GlassStyle.allCases) { style in
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        settings.glassStyle = style
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: style.icon)
                            .font(.system(size: 10, weight: .semibold))
                        Text(style.title)
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(settings.glassStyle == style ? Color.white : Theme.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(settings.glassStyle == style ? Color.white.opacity(0.14) : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black.opacity(0.26))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
        )
    }

    private var lyricsPicker: some View {
        HStack(spacing: 3) {
            ForEach(LyricsMode.allCases) { mode in
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        settings.lyricsMode = mode
                    }
                } label: {
                    Text(mode.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(settings.lyricsMode == mode ? Color.white : Theme.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(settings.lyricsMode == mode ? Color.white.opacity(0.14) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black.opacity(0.26))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
        )
    }

    private var sizePicker: some View {
        HStack(spacing: 3) {
            ForEach(PlayerSize.allCases) { size in
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        settings.size = size
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: icon(for: size))
                            .font(.system(size: 10, weight: .semibold))
                        Text(size.title)
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(settings.size == size ? Color.white : Theme.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(settings.size == size ? Color.white.opacity(0.14) : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black.opacity(0.26))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
        )
    }

    private func icon(for size: PlayerSize) -> String {
        switch size {
        case .small: return "rectangle.compress.vertical"
        case .medium: return "rectangle"
        case .large: return "rectangle.expand.vertical"
        }
    }

    // MARK: - Behavior

    private var behaviorSection: some View {
        SettingsSection(title: "Поведение") {
            SettingsToggleRow(
                title: "Запускать при входе",
                subtitle: login.requiresApproval ? "Требуется подтверждение в Системных настройках" : "Автозапуск вместе с macOS",
                isOn: Binding(
                    get: { login.isEnabled },
                    set: { enabled in
                        _ = login.setEnabled(enabled)
                    }
                )
            )
            if let error = login.lastError {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.orange.opacity(0.9))
                    Text(error)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Открыть") {
                        login.openSystemSettings()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.orange.opacity(0.95))
                }
            }

            SettingsDivider()

            SettingsToggleRow(
                title: "Скрывать в строке меню на паузе",
                subtitle: "Иконка исчезнет через 15 секунд; если трек продолжится, останется",
                isOn: $settings.hideWhenPaused
            )

            if settings.hideWhenPaused {
                SettingsToggleRow(
                    title: "Скрывать и мини-плеер",
                    subtitle: "Через те же 15 секунд закрывать плавающий мини-плеер",
                    isOn: $settings.hideMiniPlayerOnPause
                )
            }

            SettingsDivider()

            SettingsToggleRow(
                title: "Эквалайзер под ритм",
                subtitle: "Полосы двигаются по реальному спектру системного звука",
                isOn: $settings.audioReactiveEQ
            )

            if settings.audioReactiveEQ {
                audioAnalyzerStatus
            }

            SettingsDivider()

            VStack(alignment: .leading, spacing: 9) {
                Text("Текст песни")
                    .font(.system(size: 12.5, weight: .semibold))
                lyricsPicker
                Text(settings.lyricsMode.detail)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if settings.lyricsEnabled {
                SettingsToggleRow(
                    title: "Текст без синхронизации",
                    subtitle: "Если нет LRC — строки распределяются по длительности",
                    isOn: $settings.useUnsyncedLyrics
                )

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Смещение текста")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("Подстройка, если строки отстают или спешат")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.tertiary)
                    }
                    Spacer()
                    offsetStepper
                }

                Button {
                    model.resyncLyricsNow()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Подстроить текст сейчас")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(Color.white.opacity(0.9))
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.white.opacity(0.07))
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(StaticButtonStyle())
                .help("Мгновенно пересчитать строку по текущей позиции и смещению")
            }
        }
    }

    private var audioAnalyzerStatus: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(audioStatusColor)
                .frame(width: 6, height: 6)
                .padding(.top, 3)
            VStack(alignment: .leading, spacing: 3) {
                Text(audioStatusText)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if analyzer.status == .denied || analyzer.status == .failed {
                    Text("Без доступа остаётся обычная анимация. Разрешите «Запись системного аудио» в Privacy и нажмите «Повторить».")
                        .font(.system(size: 9.5, weight: .regular))
                        .foregroundStyle(Theme.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            if analyzer.status == .denied || analyzer.status == .failed {
                HStack(spacing: 8) {
                    Button("Открыть доступ") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.orange.opacity(0.95))
                    Button("Повторить") {
                        onRetryAudioTap()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                }
            }
        }
    }

    private var audioStatusColor: Color {
        switch analyzer.status {
        case .running: return .green
        case .starting: return .orange
        case .off: return .white.opacity(0.35)
        case .denied, .failed: return .red
        }
    }

    private var audioStatusText: String {
        switch analyzer.status {
        case .running:
            return "Работает: полосы реагируют на музыку"
        case .starting:
            return "Запуск анализатора…"
        case .off:
            return "Ожидание воспроизведения"
        case .denied:
            return analyzer.errorMessage ?? "Нет доступа к системному аудио"
        case .failed:
            return analyzer.errorMessage ?? "Не удалось запустить анализатор"
        }
    }

    private var offsetStepper: some View {
        HStack(spacing: 2) {
            offsetButton(systemName: "minus") {
                adjustOffset(-0.1)
            }

            Button {
                settings.lyricsOffset = 0
            } label: {
                Text(String(format: "%+.1f с", settings.lyricsOffset))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .frame(width: 58, height: 30)
                    .contentShape(Rectangle())
                    .foregroundStyle(Theme.secondary)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.white.opacity(0.03))
                    )
            }
            .buttonStyle(StaticButtonStyle())
            .help("Нажмите, чтобы сбросить смещение в 0")

            offsetButton(systemName: "plus") {
                adjustOffset(0.1)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.black.opacity(0.24))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
        )
    }

    private func offsetButton(systemName: String, action: @escaping () -> Void) -> some View {
        SettingsOffsetButton(systemName: systemName, action: action)
    }

    private func adjustOffset(_ delta: Double) {
        let next = ((settings.lyricsOffset + delta) * 10).rounded() / 10
        settings.lyricsOffset = min(10, max(-10, next))
    }

    // MARK: - Diagnostics

    private var diagnosticsSection: some View {
        SettingsSection(title: "Система") {
            HStack(spacing: 8) {
                Circle()
                    .fill(runtime.adapterAvailable ? Color.green.opacity(0.9) : Color.red.opacity(0.85))
                    .frame(width: 6, height: 6)
                Text(runtime.statusText)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                Spacer()
                Button("Перезапустить") {
                    onRestartConnection()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            }

            SettingsDivider()

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Источник")
                    Spacer()
                    Text(model.track?.appName ?? "—")
                }
                HStack {
                    Text("Текст песни")
                    Spacer()
                    Text(lyricsStatus)
                }
                if model.lyricsAreEstimated {
                    HStack {
                        Text("Синхронизация")
                        Spacer()
                        Text("по длительности")
                    }
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.secondary)

            Text("Читает системный «Сейчас играет» через MediaRemote. Текст загружается с LRCLIB и NetEase. Остальные данные остаются на Mac.")
                .font(.system(size: 10, weight: .regular))
                .foregroundStyle(Theme.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var lyricsStatus: String {
        if model.lyricsInstrumental { return "Инструментал" }
        if !model.lyricLines.isEmpty {
            let suffix = model.lyricsAreEstimated ? " · без таймингов" : ""
            return (model.lyricsSource ?? "загружен") + suffix
        }
        if model.isLyricsLoading { return "Загрузка…" }
        return model.track == nil ? "—" : "Не найдено"
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 10) {
            Text("Версия \(version) · macOS 14+")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.tertiary)
            Spacer()
            Button {
                onQuit()
            } label: {
                Text("Выйти из приложения")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 2)
    }
}

struct SettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 9.5, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(Theme.tertiary)
                .padding(.leading, 4)

            VStack(alignment: .leading, spacing: 12) {
                content
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.white.opacity(0.042))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.75)
            )
        }
    }
}

struct SettingsToggleRow: View {
    let title: String
    var subtitle: String?
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Color(red: 0.91, green: 0.63, blue: 0.42))
        }
    }
}

struct SettingsDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.07))
            .frame(height: 0.5)
    }
}


private struct SettingsOffsetButton: View {
    let systemName: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(hovering ? Color.white : Theme.secondary)
                .frame(width: 34, height: 30)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.white.opacity(hovering ? 0.12 : 0.02))
                )
        }
        .buttonStyle(StaticButtonStyle())
        .onHover { hovering = $0 }
        .accessibilityLabel(systemName == "plus" ? "Увеличить смещение на 0,1 секунды" : "Уменьшить смещение на 0,1 секунды")
    }
}
