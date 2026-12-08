/// Declarative `dui` + `dew` UI for multimux with Tactile Concrete layered overlays.
module multimux.ui;

import std.algorithm : min, max;
import std.conv : to;
import std.format : format;
import std.string : toUpper;

import app_essentials;
import dew;
import dew.layout;
import dui;
import dui.theme;
import dui.theme_paint;
import dui.updates_diagnostics;

import multimux.model;
import multimux.theme;
import multimux.versioninfo;

/// Recorded laid-out node IDs so the custom layered concrete painter and fader
/// drag handler can reference exact logical coordinates each frame.
struct LayoutHooks
{
    NodeId dropzoneBox;
    NodeId[] channelCards;
    NodeId[] faderTracks;
    NodeId[] ledBadges;
    NodeId progressWell;
    NodeId logWell;
    NodeId outputPathWell;

    void reset() @safe nothrow
    {
        dropzoneBox = NodeId.init;
        channelCards.length = 0;
        faderTracks.length = 0;
        ledBadges.length = 0;
        progressWell = NodeId.init;
        logWell = NodeId.init;
        outputPathWell = NodeId.init;
    }
}

/// Complete reactive UI session for multimux.
struct MultimuxSession
{
    // Loaded media
    bool hasFile;
    MediaInfo media;

    // Output configuration
    string outputPath;
    State!size_t codecIndex = State!size_t(0);   // 0 = AAC, 1 = OPUS
    State!size_t bitrateIndex = State!size_t(1); // 0 = 128k, 1 = 192k, 2 = 256k, 3 = 320k

    // Processing / progress modal state
    bool isProcessing;
    bool showProgressModal;
    bool mixSucceeded;
    float progressPercent = 0.0f;
    string[] logs;
    string errorMessage;
    string statusMessage;

    // Interactive fader drag & double-click tracking
    int activeFaderIdx = -1;
    int lastClickedFaderIdx = -1;
    long lastClickMs = 0;
    float[16] cachedTrackY = 0;
    float[16] cachedTrackH = 190;

    // Visual state
    bool dragHovering;
    bool ffmpegAvailable = true;
    string ffmpegPath;
    string ffprobePath;

    // Reactive invalidation tick
    State!int tick = State!int(0);
    State!bool updAutoCheck = State!bool(true);
    State!bool updVerboseLogs = State!bool(false);
    State!string updFeedback = State!string("");
    State!float updScrollY = State!float(0);
    bool showSettings;
    AppEssentials essentials;

    // Recorded widget node IDs for layered shading pass
    LayoutHooks hooks;

    // Host callbacks (wired by host.d; stubbed cleanly in headless unit tests)
    void delegate() @safe onOpenFileDialog;
    void delegate() @safe onSaveFileDialog;
    void delegate() @safe onStartMix;
    void delegate() @safe onCancelMix;
    void delegate() @safe onRevealOutput;
    long delegate() @safe nowMillis;

    void bump() @safe
    {
        tick = tick.value + 1;
    }

    AudioCodec selectedCodec() const @safe pure nothrow @nogc
    {
        return codecIndex.value == 1 ? AudioCodec.opus : AudioCodec.aac;
    }

    string selectedBitrate() const @safe pure nothrow @nogc
    {
        const i = bitrateIndex.value < BITRATE_OPTIONS.length ? bitrateIndex.value : 1;
        return BITRATE_OPTIONS[i];
    }

    size_t enabledTrackCount() const @safe pure nothrow @nogc
    {
        size_t count = 0;
        foreach (ref tr; media.audioTracks)
            if (tr.enabled)
                count++;
        return count;
    }

    void loadMedia(MediaInfo info) @safe
    {
        media = info;
        hasFile = true;
        outputPath = defaultOutputPathFor(info.filePath);
        errorMessage = "";
        statusMessage = "";
        showProgressModal = false;
        mixSucceeded = false;
        progressPercent = 0.0f;
        logs.length = 0;
        activeFaderIdx = -1;
        bump();
    }

    void ejectFile() @safe
    {
        hasFile = false;
        media = MediaInfo.init;
        outputPath = "";
        errorMessage = "";
        statusMessage = "";
        showProgressModal = false;
        mixSucceeded = false;
        progressPercent = 0.0f;
        logs.length = 0;
        activeFaderIdx = -1;
        bump();
    }

    void setTrackVolume(size_t idx, float gain) @safe
    {
        if (idx >= media.audioTracks.length)
            return;
        media.audioTracks[idx].volume = clampAndSnapGain(gain);
        bump();
    }

    void toggleTrack(size_t idx) @safe
    {
        if (idx >= media.audioTracks.length)
            return;
        media.audioTracks[idx].enabled = !media.audioTracks[idx].enabled;
        bump();
    }

    MuxRequest buildMuxRequest() const @safe
    {
        MuxRequest req;
        req.filePath = media.filePath;
        req.outputPath = outputPath;
        req.audioCodec = codecToFfmpegName(selectedCodec());
        req.audioBitrate = selectedBitrate();
        req.durationSeconds = media.durationSeconds;
        foreach (ref tr; media.audioTracks)
        {
            if (tr.enabled)
                req.selectedStreams ~= SelectedTrack(tr.relativeIndex, cast(double) tr.volume);
        }
        return req;
    }

    void appendLog(string line) @safe
    {
        if (!line.length)
            return;
        if (logs.length >= 400)
            logs = logs[100 .. $];
        logs ~= line;
        if (essentials !is null)
            essentials.logger.info(line);
        bump();
    }

    void ensureEssentials() @trusted
    {
        if (essentials !is null)
            return;
        BuildInfo info;
        info.appId = APP_NAME;
        info.appName = "multimux";
        info.appVersion = APP_VERSION;
        info.toolkit = "D + dui / dew / tgc";
        info.repoSlug = "Desktop-Tooling/multimux";
        info.wingetId = APP_WINGET_ID;
        info.issuesUrl = APP_REPO_URL ~ "/issues";
        essentials = new AppEssentials(info, false);
        auto selfPtr = &this;
        essentials.daemonStatusProvider = () @trusted {
            return format("ffmpeg=%s, hasFile=%s, processing=%s",
                selfPtr.ffmpegAvailable ? "ready" : "missing",
                selfPtr.hasFile ? "yes" : "no",
                selfPtr.isProcessing ? "yes" : "no");
        };
    }

    void updateFaderFromPointerY(size_t idx, float py) @safe
    {
        if (idx >= media.audioTracks.length || idx >= cachedTrackY.length)
            return;
        const float slotPadY = 12.0f;
        const float top = cachedTrackY[idx] + slotPadY;
        const float h = cachedTrackH[idx] > slotPadY * 2 ? cachedTrackH[idx] - slotPadY * 2 : 120.0f;
        const float frac = 1.0f - (py - top) / h;
        setTrackVolume(idx, frac * 2.0f);
    }
}

void bindSessionStates(ref DuiApp app, ref MultimuxSession s) @trusted
{
    app.bind(s.tick);
    app.bind(s.codecIndex);
    app.bind(s.bitrateIndex);
    app.bind(s.updAutoCheck);
    app.bind(s.updVerboseLogs);
    app.bind(s.updFeedback);
    app.bind(s.updScrollY);
    s.ensureEssentials();
}

private string truncateMiddle(string text, size_t maxChars) @safe
{
    if (text.length <= maxChars || maxChars < 8)
        return text;
    const head = (maxChars - 3) / 2;
    const tail = maxChars - 3 - head;
    return text[0 .. head] ~ "..." ~ text[$ - tail .. $];
}

private string truncateEnd(string text, size_t maxChars) @safe
{
    if (text.length <= maxChars || maxChars < 4)
        return text;
    return text[0 .. maxChars - 3] ~ "...";
}

private ClickHandler makeToggleHandler(MultimuxSession* s, size_t idx) @trusted
{
    return () @trusted { s.toggleTrack(idx); };
}

private ClickHandler makeNudgeHandler(MultimuxSession* s, size_t idx, float delta) @trusted
{
    return () @trusted {
        if (idx < s.media.audioTracks.length)
            s.setTrackVolume(idx, s.media.audioTracks[idx].volume + delta);
    };
}

private ClickHandler makeResetHandler(MultimuxSession* s, size_t idx) @trusted
{
    return () @trusted { s.setTrackVolume(idx, 1.0f); };
}

private ClickHandler makeIndexHandler(State!size_t* st, size_t idx) @trusted
{
    return () @trusted { *st = idx; };
}

private PointerHandler makeFaderPointerHandler(MultimuxSession* s, size_t idx) @trusted
{
    return (PointerEvent ev) @trusted {
        if (ev.phase == PointerPhase.Down)
        {
            const now = s.nowMillis !is null ? s.nowMillis() : 0;
            if (s.lastClickedFaderIdx == cast(int) idx && now > 0 && (now - s.lastClickMs) <= 350)
            {
                s.setTrackVolume(idx, 1.0f);
                s.lastClickedFaderIdx = -1;
                s.activeFaderIdx = -1;
                return;
            }
            s.lastClickedFaderIdx = cast(int) idx;
            s.lastClickMs = now;
            s.activeFaderIdx = cast(int) idx;
            s.updateFaderFromPointerY(idx, ev.y);
        }
        else if (ev.phase == PointerPhase.Move && ev.pressed)
        {
            s.updateFaderFromPointerY(idx, ev.y);
        }
        else if (ev.phase == PointerPhase.Up || ev.phase == PointerPhase.Cancel)
        {
            s.activeFaderIdx = -1;
        }
    };
}

/// Build the complete declarative `dui` + `dew` widget tree for `multimux`.
Widget buildRoot(ref MultimuxSession s) @trusted
{
    s.hooks.reset();
    s.ensureEssentials();

    auto sPtr = &s;
    auto header = HStack(
        Spacer(),
        StyledButton(
            s.showSettings ? "Back" : "Settings",
            s.showSettings ? ButtonVariant.accent : ButtonVariant.bordered,
            () @trusted {
                sPtr.showSettings = !sPtr.showSettings;
                sPtr.bump();
            }
        ).height(26)
    ).padding(10).width(Length.percent(100)).height(48).alignItems(AlignItems.Center);

    Widget bodyContent;
    if (s.showSettings)
        bodyContent = buildSettingsView(s);
    else if (s.isProcessing || s.showProgressModal)
        bodyContent = buildProgressView(s);
    else if (!s.hasFile)
        bodyContent = buildLandingView(s);
    else
        bodyContent = buildConsoleView(s);

    auto footer = buildFooterBar(s);

    return hintSurface(
        VStack(header, bodyContent, footer)
            .width(Length.percent(100))
            .height(Length.percent(100))
            .alignItems(AlignItems.Stretch),
        SurfaceRole.window);
}

private Widget buildSettingsView(ref MultimuxSession s) @trusted
{
    s.ensureEssentials();
    auto snap = s.essentials.snapshot();
    if (snap.autoCheckEnabled != s.updAutoCheck.value)
        s.essentials.setAutoCheck(s.updAutoCheck.value);
    if (snap.verboseLogging != s.updVerboseLogs.value)
        s.essentials.setVerboseLogging(s.updVerboseLogs.value);

    UpdatesDiagnosticsModel m;
    m.appName = snap.appName;
    m.currentVersion = snap.currentVersion;
    m.buildId = snap.buildId;
    m.installChannel = snap.installChannel;
    m.updatePolicy = snap.updatePolicy;
    m.updateStatus = snap.updateStatus;
    m.statusMessage = snap.statusMessage;
    m.latestVersion = snap.latestVersion;
    m.managedCommand = snap.managedCommand;
    m.releaseNotesUrl = snap.releaseNotesUrl;
    m.canApply = snap.canApply;
    m.busy = snap.busy;
    m.osVersion = snap.osVersion;
    m.toolkit = snap.toolkit;
    m.daemonStatus = snap.daemonStatus;
    m.configDir = snap.configDir;
    m.dataDir = snap.dataDir;
    m.executablePath = snap.executablePath;
    m.logFilePath = snap.logFilePath;
    m.logsDir = snap.logsDir;
    m.feedbackMessage = s.updFeedback.value;

    auto sPtr = &s;
    UpdatesDiagnosticsActions acts;
    acts.onCheckForUpdates = () @trusted {
        sPtr.essentials.checkForUpdates();
        sPtr.bump();
    };
    acts.onInstallUpdate = () @trusted {
        sPtr.essentials.installUpdate();
        sPtr.bump();
    };
    acts.onOpenReleaseNotes = () @trusted {
        import std.process : browse;
        auto cur = sPtr.essentials.snapshot();
        if (cur.releaseNotesUrl.length)
            browse(cur.releaseNotesUrl);
    };
    acts.onCopyDebugInfo = () @trusted {
        const ok = sPtr.essentials.copyDebugInfo();
        sPtr.updFeedback = ok ? "Copied redacted debug information." : "Clipboard copy unavailable.";
    };
    acts.onExportDebugDump = () @trusted {
        auto p = sPtr.essentials.exportDebugDumpFile();
        sPtr.updFeedback = "Exported debug dump to " ~ p;
    };
    acts.onOpenLogFile = () @trusted { sPtr.essentials.openLogFile(); };
    acts.onOpenLogsFolder = () @trusted { sPtr.essentials.openLogsFolder(); };
    acts.onSendFeedback = () @trusted {
        import std.process : browse;
        browse(APP_REPO_URL ~ "/issues");
    };

    auto section = UpdatesDiagnosticsSection(m, acts, s.updAutoCheck, s.updVerboseLogs);
    return ScrollPanel(s.updScrollY, 520, Container(section).padding(16).width(Length.percent(100)))
        .width(Length.percent(100))
        .flexGrow(1);
}

private Widget buildFooterBar(ref MultimuxSession s) @trusted
{
    string leftText = s.ffmpegAvailable
        ? "FFmpeg ready  |  Video passthrough (-c:v copy)"
        : "FFmpeg not found on PATH — install FFmpeg or set FFMPEG_PATH";
    string rightText = s.statusMessage.length ? s.statusMessage : APP_REPO_URL;

    return hintSurface(
        HStack(
            Label(leftText, LabelStyle.caption).height(16),
            Spacer(),
            Label(rightText, LabelStyle.caption).height(16)
        ).padding(6).width(Length.percent(100)).height(28).alignItems(AlignItems.Center),
        SurfaceRole.muted);
}

private Widget buildLandingView(ref MultimuxSession s) @trusted
{
    auto sPtr = &s;
    Widget[] dropKids = [
        Label("DROP VIDEO FILE HERE", LabelStyle.title1).width(Length.percent(100)).height(28),
        Label("Drag a multi-track recording (.mkv, .mp4, .mov, .ts) onto this window to inspect and mix its audio channels.", LabelStyle.secondary).width(Length.percent(100)).height(20),
        Label("Video packets copy bit-for-bit with zero re-encoding. Only selected audio tracks are mixed.", LabelStyle.tertiary).width(Length.percent(100)).height(18),
    ];

    float boxH = 248;

    if (!s.ffmpegAvailable)
    {
        dropKids ~= Alert(
            "FFmpeg / FFprobe Not Found",
            "Install FFmpeg (winget install Gyan.FFmpeg) or set FFMPEG_PATH / FFPROBE_PATH.",
            AlertVariant.warning).height(64);
        boxH += 78;
    }

    if (s.errorMessage.length)
    {
        dropKids ~= Alert("Metadata Read Error", truncateEnd(s.errorMessage, 96), AlertVariant.destructive).height(64);
        boxH += 78;
    }

    dropKids ~= HStack(
        StyledButton("Open Video File...", ButtonVariant.accent, () @trusted {
            if (sPtr.onOpenFileDialog !is null)
                sPtr.onOpenFileDialog();
        }).width(210).height(38),
        Spacer()
    ).width(Length.percent(100)).height(40).alignItems(AlignItems.Center);

    auto dropBox = hintSurface(
        VStack(dropKids)
            .spacing(16)
            .padding(36)
            .width(680)
            .height(boxH)
            .alignItems(AlignItems.Stretch)
            .justifyContent(JustifyContent.Center),
        SurfaceRole.card, true);
    s.hooks.dropzoneBox = dropBox.id;

    return VStack(dropBox)
        .padding(24)
        .width(Length.percent(100))
        .flexGrow(1)
        .alignItems(AlignItems.Center)
        .justifyContent(JustifyContent.Center);
}

private Widget buildKeyValueRow(string key, string val, LabelStyle valStyle = LabelStyle.body) @safe
{
    return HStack(
        Label(key, LabelStyle.tertiary).height(18),
        Spacer(),
        Label(val, valStyle).height(18)
    ).width(Length.percent(100)).height(20).alignItems(AlignItems.Center);
}

private Widget buildConsoleView(ref MultimuxSession s) @trusted
{
    auto leftCol = buildInspectorColumn(s);
    auto rightCol = buildMixerColumn(s);

    return HStack(leftCol, rightCol)
        .spacing(16)
        .padding(16)
        .width(Length.percent(100))
        .flexGrow(1)
        .alignItems(AlignItems.Stretch);
}

private Widget buildInspectorColumn(ref MultimuxSession s) @trusted
{
    auto sPtr = &s;

    // 1. File Inspector card (explicit height so cards never overlap)
    Widget[] infoRows = [
        Label("FILE INSPECTOR", LabelStyle.caption).height(15),
        Separator(false),
        Label(truncateMiddle(s.media.fileName, 28), LabelStyle.headline).height(20),
        buildKeyValueRow("FORMAT", s.media.containerFormat),
        buildKeyValueRow("SIZE", formatByteSize(s.media.sizeBytes)),
        buildKeyValueRow("DURATION", formatDuration(s.media.durationSeconds), LabelStyle.headline),
    ];

    if (s.media.video.present)
    {
        infoRows ~= buildKeyValueRow("VIDEO", s.media.video.codec.toUpper() ~ " (copy)");
        infoRows ~= buildKeyValueRow("RESOLUTION", format("%dx%d", s.media.video.width, s.media.video.height));
    }

    infoRows ~= buildKeyValueRow("TRACKS", format("%d audio", s.media.audioTracks.length));
    infoRows ~= Spacer();
    infoRows ~= HStack(
        StyledButton("Open File", ButtonVariant.bordered, () @trusted {
            if (sPtr.onOpenFileDialog !is null)
                sPtr.onOpenFileDialog();
        }).width(154).height(30),
        StyledButton("Eject", ButtonVariant.destructive, () @trusted {
            sPtr.ejectFile();
        }).width(90).height(30)
    ).spacing(8).width(Length.percent(100)).height(30).alignItems(AlignItems.Center);

    auto inspectorCard = hintSurface(
        VStack(infoRows)
            .spacing(6)
            .padding(14)
            .width(Length.percent(100))
            .height(294)
            .alignItems(AlignItems.Stretch),
        SurfaceRole.card, true);

    // 2. Output Mux Specs card
    auto codecPtr = &s.codecIndex;
    auto bitratePtr = &s.bitrateIndex;

    auto pathWell = Container().width(168).height(28);
    s.hooks.outputPathWell = pathWell.id;

    auto codecRow = HStack(
        StyledButton("AAC", s.codecIndex.value == 0 ? ButtonVariant.accent : ButtonVariant.bordered,
            makeIndexHandler(codecPtr, 0)).width(122).height(28),
        StyledButton("OPUS", s.codecIndex.value == 1 ? ButtonVariant.accent : ButtonVariant.bordered,
            makeIndexHandler(codecPtr, 1)).width(122).height(28)
    ).spacing(8).width(Length.percent(100)).height(28).alignItems(AlignItems.Center);

    Widget[] brButtons;
    foreach (i, label; BITRATE_OPTIONS)
    {
        brButtons ~= StyledButton(
            label,
            s.bitrateIndex.value == i ? ButtonVariant.accent : ButtonVariant.bordered,
            makeIndexHandler(bitratePtr, i)
        ).width(58).height(28);
    }
    auto bitrateRow = HStack(brButtons)
        .spacing(6)
        .width(Length.percent(100))
        .height(28)
        .alignItems(AlignItems.Center);

    auto outputCard = hintSurface(
        VStack(
            Label("OUTPUT MUX SPECS", LabelStyle.caption).height(15),
            Separator(false),
            Label("Target Output File", LabelStyle.tertiary).height(16),
            HStack(
                pathWell,
                StyledButton("Browse", ButtonVariant.bordered, () @trusted {
                    if (sPtr.onSaveFileDialog !is null)
                        sPtr.onSaveFileDialog();
                }).width(78).height(28)
            ).spacing(6).width(Length.percent(100)).height(28).alignItems(AlignItems.Center),
            Label("Audio Codec", LabelStyle.tertiary).height(16),
            codecRow,
            Label("Audio Bitrate", LabelStyle.tertiary).height(16),
            bitrateRow
        )
            .spacing(8)
            .padding(14)
            .width(Length.percent(100))
            .height(254)
            .alignItems(AlignItems.Stretch),
        SurfaceRole.card, true);

    return VStack(inspectorCard, outputCard)
        .spacing(12)
        .width(284)
        .height(Length.percent(100))
        .alignItems(AlignItems.Stretch);
}

private Widget buildMixerColumn(ref MultimuxSession s) @trusted
{
    auto sPtr = &s;

    auto topStrip = HStack(
        Label("AUDIO MIXING CONSOLE", LabelStyle.caption).height(16),
        Spacer(),
        Label("Drag faders or double-click to reset to 0.0 dB", LabelStyle.tertiary).height(16)
    ).width(Length.percent(100)).height(20).alignItems(AlignItems.Center);

    Widget[] stripWidgets;
    foreach (idx, ref tr; s.media.audioTracks)
    {
        auto ledAnchor = Container().width(16).height(16);
        s.hooks.ledBadges ~= ledAnchor.id;

        auto chHeader = HStack(
            ledAnchor,
            Label(format("CH %d", tr.relativeIndex + 1), LabelStyle.headline).height(18)
        ).spacing(6).width(Length.percent(100)).height(20).alignItems(AlignItems.Center);

        auto titleLbl = Label(truncateEnd(tr.title, 15), LabelStyle.secondary).width(Length.percent(100)).height(17);
        auto metaLbl  = Label(format("%s / %dch", tr.codec.toUpper(), tr.channels), LabelStyle.caption).width(Length.percent(100)).height(15);

        auto muteBtn = StyledButton(
            tr.enabled ? "ACTIVE" : "MUTED",
            tr.enabled ? ButtonVariant.accent : ButtonVariant.bordered,
            makeToggleHandler(sPtr, idx)
        ).width(Length.percent(100)).height(26);

        // Interactive vertical fader area (painted by paintVerticalFader in layered pass)
        auto faderArea = Container()
            .width(Length.percent(100))
            .height(188)
            .draggable(true)
            .onPointer(makeFaderPointerHandler(sPtr, idx));
        s.hooks.faderTracks ~= faderArea.id;

        auto dbReadout = Label(
            tr.enabled ? formatGainDb(tr.volume) : "MUTED",
            LabelStyle.headline
        ).width(Length.percent(100)).height(18);

        auto fineRow = HStack(
            IconButton("-", makeNudgeHandler(sPtr, idx, -0.05f), ButtonVariant.bordered),
            StyledButton("0dB", ButtonVariant.bordered, makeResetHandler(sPtr, idx)).width(50).height(28),
            IconButton("+", makeNudgeHandler(sPtr, idx, 0.05f), ButtonVariant.bordered)
        ).spacing(6).width(Length.percent(100)).height(28).alignItems(AlignItems.Center);

        auto strip = hintSurface(
            VStack(chHeader, titleLbl, metaLbl, muteBtn, faderArea, dbReadout, fineRow)
                .spacing(6)
                .padding(10)
                .width(142)
                .height(376)
                .alignItems(AlignItems.Stretch),
            SurfaceRole.muted, true);
        s.hooks.channelCards ~= strip.id;
        stripWidgets ~= strip;
    }

    Widget channelsArea;
    if (stripWidgets.length)
    {
        channelsArea = HStack(stripWidgets)
            .spacing(12)
            .padding(6)
            .width(Length.percent(100))
            .flexGrow(1)
            .flexWrap(FlexWrap.Wrap)
            .alignItems(AlignItems.Start);
    }
    else
    {
        channelsArea = VStack(
            Label("No audio tracks detected in this file.", LabelStyle.secondary).height(20),
            Label("Clicking Mix will remux video-only output.", LabelStyle.tertiary).height(18)
        ).spacing(6).padding(24).flexGrow(1).alignItems(AlignItems.Center).justifyContent(JustifyContent.Center);
    }

    Widget[] bottomRows;
    if (s.errorMessage.length)
        bottomRows ~= Alert("Mux Error", truncateEnd(s.errorMessage, 96), AlertVariant.destructive).height(54);

    const enabledCount = s.enabledTrackCount();
    string summary = enabledCount == 0
        ? "All muted: remux video only (-an)"
        : format("Mix %d of %d tracks -> Track 1 (%s %s) + lossless video copy",
            enabledCount, s.media.audioTracks.length,
            codecLabel(s.selectedCodec()), s.selectedBitrate());

    bottomRows ~= HStack(
        Label(summary, LabelStyle.secondary).height(20),
        Spacer(),
        StyledButton("Mix & Mux Master", ButtonVariant.accent, () @trusted {
            if (sPtr.onStartMix !is null)
                sPtr.onStartMix();
        }, s.isProcessing).width(172).height(34)
    ).spacing(10).width(Length.percent(100)).height(36).alignItems(AlignItems.Center);

    // IMPORTANT: Do NOT put width(percent(100)) on a flexGrow(1) HStack child,
    // or dew allocates full viewport width instead of remaining space.
    return hintSurface(
        VStack(
            topStrip,
            Separator(false),
            channelsArea,
            Separator(false),
            VStack(bottomRows).spacing(8).width(Length.percent(100)).height(s.errorMessage.length ? 98 : 38).alignItems(AlignItems.Stretch)
        )
            .spacing(10)
            .padding(14)
            .flexGrow(1)
            .height(Length.percent(100))
            .alignItems(AlignItems.Stretch),
        SurfaceRole.card, true);
}

private Widget buildProgressView(ref MultimuxSession s) @trusted
{
    auto sPtr = &s;
    string heading = s.mixSucceeded
        ? "MIX COMPLETED"
        : (s.isProcessing ? "MIXING AUDIO TRACKS..." : "MIX FAILED");

    auto statusRow = HStack(
        Label(heading, LabelStyle.title2).height(24),
        Spacer(),
        Label(format("%.1f%%", s.progressPercent), LabelStyle.title2).height(24)
    ).width(Length.percent(100)).height(26).alignItems(AlignItems.Center);

    auto barAnchor = Container().width(Length.percent(100)).height(26);
    s.hooks.progressWell = barAnchor.id;

    auto metaRow = HStack(
        Label("INPUT: " ~ truncateMiddle(s.media.fileName, 40), LabelStyle.caption).height(16),
        Spacer(),
        Label("DURATION: " ~ formatDuration(s.media.durationSeconds), LabelStyle.caption).height(16)
    ).width(Length.percent(100)).height(18);

    auto logAnchor = Container().width(Length.percent(100)).flexGrow(1);
    s.hooks.logWell = logAnchor.id;

    Widget[] btnRow;
    if (s.mixSucceeded)
    {
        btnRow ~= StyledButton("Open File Location", ButtonVariant.accent, () @trusted {
            if (sPtr.onRevealOutput !is null)
                sPtr.onRevealOutput();
        }).width(172).height(34);
        btnRow ~= StyledButton("Back to Console", ButtonVariant.bordered, () @trusted {
            sPtr.showProgressModal = false;
            sPtr.mixSucceeded = false;
            sPtr.bump();
        }).width(148).height(34);
        btnRow ~= StyledButton("Mix Another File", ButtonVariant.bordered, () @trusted {
            sPtr.showProgressModal = false;
            sPtr.ejectFile();
        }).width(148).height(34);
    }
    else if (s.isProcessing)
    {
        btnRow ~= StyledButton("Cancel Mix", ButtonVariant.destructive, () @trusted {
            if (sPtr.onCancelMix !is null)
                sPtr.onCancelMix();
        }).width(140).height(34);
    }
    else
    {
        btnRow ~= StyledButton("Back to Console", ButtonVariant.bordered, () @trusted {
            sPtr.showProgressModal = false;
            sPtr.bump();
        }).width(160).height(34);
    }

    Widget[] modalKids = [statusRow, barAnchor, metaRow];
    if (!s.isProcessing && !s.mixSucceeded && s.errorMessage.length)
        modalKids ~= Alert("Mix Error", truncateEnd(s.errorMessage, 100), AlertVariant.destructive).height(56);
    modalKids ~= logAnchor;
    modalKids ~= HStack(Spacer(), HStack(btnRow).spacing(10).height(34))
        .width(Length.percent(100)).height(36).alignItems(AlignItems.Center);

    auto modalCard = hintSurface(
        VStack(modalKids)
            .spacing(10)
            .padding(18)
            .width(780)
            .height(490)
            .alignItems(AlignItems.Stretch),
        SurfaceRole.card, true);

    return VStack(modalCard)
        .padding(24)
        .width(Length.percent(100))
        .flexGrow(1)
        .alignItems(AlignItems.Center)
        .justifyContent(JustifyContent.Center);
}

/// Custom frame pass that runs `dui` layout + themed paint, then layers tactile
/// concrete slabs, recessed wells, metallic faders, glowing LEDs, and CRT console
/// rendering into `app.dew.list` before HiDPI scaling and GPU presentation.
void renderMultimuxFrame(ref DuiApp app, ref MultimuxSession s) @trusted
{
    if (app.needsRebuild)
        app.rebuild();

    if (app.dew.scaleSource !is null)
        app.dew.contentScale = app.dew.scaleSource.contentScale();

    layoutTree(app.dew.ui.store, app.dew.root, app.dew.width, app.dew.height);
    app.dew.list.clear();

    auto interaction = PaintInteractionState(app.dew.focused, app.hoveredNode, app.pressedNode);
    paintThemedTree(app.dew.ui.store, app.dew.root, app.dew.list, app.theme.current, app.paintHints, interaction);

    // Paint tactile layered overlays using exact laid-out rectangles
    paintTactileOverlays(app.dew.ui.store, app.dew.list, s);

    app.dew.list.applyContentScale(app.dew.contentScale);
    if (app.dew.backend !is null)
        app.dew.backend.present(app.dew.list, cast(uint) app.dew.physicalWidth, cast(uint) app.dew.physicalHeight);
}

private void paintTactileOverlays(ref NodeStore store, ref DisplayList list, ref MultimuxSession s) @trusted
{
    const float w = store[NodeId(0)].w;

    // Header dark zinc rail + analog power LED
    list.fillRect(0, 0, w, 48, ColorRgba.rgb(26, 27, 30));
    list.fillRect(0, 47, w, 1.5f, ColorRgba.rgb(12, 13, 15));
    paintAnalogLed(list, 24, 24, 4.5f, s.ffmpegAvailable,
        ColorRgba.rgb(46, 213, 115), ColorRgba.rgb(220, 60, 60));
    list.textRun(40, 29, 14, true, "MULTIMUX", ColorRgba.rgb(242, 242, 236));
    list.textRun(134, 28, 11, false, "//  " ~ APP_TAGLINE, ColorRgba.rgb(154, 154, 146));
    auto rightBadge = "v" ~ APP_VERSION ~ "  |  D + tgc + dew/dui";
    if (w > 460)
        list.textRun(w - 315, 28, 11, false, rightBadge, ColorRgba.rgb(138, 138, 132));

    // Landing recessed dropzone accent rim
    if (!s.hasFile && !s.isProcessing && !s.showProgressModal && s.hooks.dropzoneBox.valid)
    {
        ref Node dz = store[s.hooks.dropzoneBox];
        auto accent = s.dragHovering
            ? ColorRgba.rgb(34, 197, 94)
            : ColorRgba.rgba(148, 148, 138, 165);
        list.strokeRect(dz.x + 8, dz.y + 8, dz.w - 16, dz.h - 16, accent, s.dragHovering ? 2.5f : 1.5f);
    }

    // Recessed dark output path readout well
    if (s.hasFile && !s.isProcessing && !s.showProgressModal && s.hooks.outputPathWell.valid)
    {
        ref Node ow = store[s.hooks.outputPathWell];
        paintRecessedWell(list, ow.x, ow.y, ow.w, ow.h, 3, ColorRgba.rgb(20, 22, 26));
        list.clipPush(ow.x + 4, ow.y + 2, ow.w - 8, ow.h - 4);
        list.textRun(ow.x + 7, ow.y + 18, 10.5f, false,
            truncateMiddle(s.outputPath, 24), ColorRgba.rgb(110, 231, 183));
        list.clipPop();
    }

    // Channel strip LEDs + vertical metallic faders
    foreach (idx, ledId; s.hooks.ledBadges)
    {
        if (!ledId.valid || idx >= s.media.audioTracks.length)
            continue;
        ref Node ln = store[ledId];
        paintAnalogLed(list, ln.x + ln.w * 0.5f, ln.y + ln.h * 0.5f, 4.5f,
            s.media.audioTracks[idx].enabled);
    }

    foreach (idx, faderId; s.hooks.faderTracks)
    {
        if (!faderId.valid || idx >= s.media.audioTracks.length)
            continue;
        ref Node fn = store[faderId];
        if (idx < s.cachedTrackY.length)
        {
            s.cachedTrackY[idx] = fn.y;
            s.cachedTrackH[idx] = fn.h;
        }
        paintVerticalFader(
            list, fn.x, fn.y, fn.w, fn.h,
            s.media.audioTracks[idx].volume,
            s.media.audioTracks[idx].enabled,
            s.activeFaderIdx == cast(int) idx);
    }

    // Progress bar recessed well + glowing fill
    if ((s.isProcessing || s.showProgressModal) && s.hooks.progressWell.valid)
    {
        ref Node pn = store[s.hooks.progressWell];
        paintRecessedWell(list, pn.x, pn.y, pn.w, pn.h, 4, ColorRgba.rgb(15, 16, 20));
        const float pct = min(100.0f, max(0.0f, s.progressPercent)) / 100.0f;
        const float innerW = (pn.w - 6) * pct;
        if (innerW > 1.0f)
        {
            auto barColor = s.mixSucceeded
                ? ColorRgba.rgb(46, 213, 115)
                : (s.isProcessing ? ColorRgba.rgb(245, 158, 11) : ColorRgba.rgb(220, 38, 38));
            list.fillRoundedRect(pn.x + 3, pn.y + 3, innerW, pn.h - 6, 2, barColor);
            list.fillRect(pn.x + 3 + innerW - 2, pn.y + 3, 2, pn.h - 6, ColorRgba.rgba(255, 255, 255, 210));
        }
    }

    // CRT log terminal well
    if ((s.isProcessing || s.showProgressModal) && s.hooks.logWell.valid)
    {
        ref Node ln = store[s.hooks.logWell];
        paintRecessedWell(list, ln.x, ln.y, ln.w, ln.h, 4, ColorRgba.rgb(10, 14, 12));
        list.clipPush(ln.x + 8, ln.y + 8, ln.w - 16, ln.h - 16);

        const float lineH = 15.0f;
        const size_t maxVisible = ln.h > 24 ? cast(size_t)((ln.h - 16) / lineH) : 10;
        const size_t startIdx = s.logs.length > maxVisible ? s.logs.length - maxVisible : 0;
        float ly = ln.y + 20.0f;
        foreach (line; s.logs[startIdx .. $])
        {
            list.textRun(ln.x + 12, ly, 10.5f, false, line, ColorRgba.rgb(86, 232, 148));
            ly += lineH;
        }
        list.clipPop();
    }
}

unittest
{
    MultimuxSession s;
    DuiApp app;
    app.theme.current = concreteStudioTokens();
    bindSessionStates(app, s);
    app.init((ref UiBuilder ui) { return buildRoot(s); }, new SoftwareBackend(1040, 680));
    app.theme.current = concreteStudioTokens();
    app.dew.resize(1040, 680);

    // 1. Landing state renders cleanly
    renderMultimuxFrame(app, s);
    assert(app.dew.list.cmds.length > 0);
    assert(s.hooks.dropzoneBox.valid);

    // 2. Load a multi-track recording and render console
    MediaInfo m;
    m.filePath = "clip.mkv";
    m.fileName = "clip.mkv";
    m.containerFormat = "MKV";
    m.durationSeconds = 90.0;
    m.sizeBytes = 104_857_600;
    m.video = VideoStreamInfo(true, 0, "h264", 1920, 1080, "60/1");
    m.audioTracks = [
        AudioTrackState(1, 0, true, 1.0f, "Desktop", "aac", 2, ""),
        AudioTrackState(2, 1, true, 1.5f, "Microphone", "aac", 1, ""),
    ];
    s.loadMedia(m);
    renderMultimuxFrame(app, s);
    assert(s.hooks.faderTracks.length == 2);
    assert(s.hooks.ledBadges.length == 2);
    assert(s.hooks.outputPathWell.valid);

    // 3. Toggle track & build MuxRequest
    s.toggleTrack(0);
    assert(s.enabledTrackCount() == 1);
    auto req = s.buildMuxRequest();
    assert(req.selectedStreams.length == 1);
    assert(req.selectedStreams[0].relativeIndex == 1);
}
