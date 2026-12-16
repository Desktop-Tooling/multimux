/// Native FFmpeg / FFprobe discovery, metadata probing, filter graph building,
/// and priority-scheduled subprocess execution.
module multimux.ffmpeg;

import std.algorithm : min, max;
import std.conv : to;
import std.file : exists;
import std.format : format;
import std.json;
import std.path : baseName, buildPath, dirName;
import std.process;
import std.string : indexOf, join, split, strip;

import multimux.model;

version (Windows)
{
    import core.sys.windows.windows : SetPriorityClass, BELOW_NORMAL_PRIORITY_CLASS;
}

/// Resolve an executable (`ffmpeg` or `ffprobe`) via explicit env var, PATH,
/// or common Windows installation locations.
string resolveToolBinary(string toolName, string envOverride) @trusted
{
    auto envVal = environment.get(envOverride, "").strip();
    if (envVal.length && exists(envVal))
        return envVal;

    version (Windows)
        immutable exeName = toolName ~ ".exe";
    else
        immutable exeName = toolName;

    // 1. Check sibling directory next to multimux binary
    try
    {
        import std.file : thisExePath;
        auto localBin = buildPath(dirName(thisExePath()), exeName);
        if (exists(localBin))
            return localBin;
    }
    catch (Exception) {}

    // 2. Search PATH entries
    auto pathEnv = environment.get("PATH", "");
    version (Windows)
        enum sep = ';';
    else
        enum sep = ':';
    foreach (dir; pathEnv.split(sep))
    {
        auto trimmed = dir.strip();
        if (!trimmed.length)
            continue;
        auto candidate = buildPath(trimmed, exeName);
        if (exists(candidate))
            return candidate;
    }

    // 3. Common well-known Windows install directories (WinGet/Scoop/Choco/apps)
    version (Windows)
    {
        auto userProfile = environment.get("USERPROFILE", "");
        auto localAppData = environment.get("LOCALAPPDATA", "");
        string[] fallbacks = [
            `C:\ffmpeg\bin\` ~ exeName,
            `C:\Program Files\ffmpeg\bin\` ~ exeName,
            `C:\ProgramData\chocolatey\bin\` ~ exeName,
            `C:\Program Files\Shutter Encoder\app\Library\` ~ exeName,
            `C:\Program Files\Krita (x64)\bin\` ~ exeName,
        ];
        if (userProfile.length)
            fallbacks ~= buildPath(userProfile, "scoop", "shims", exeName);
        if (localAppData.length)
            fallbacks ~= buildPath(localAppData, "Microsoft", "WinGet", "Links", exeName);

        foreach (fb; fallbacks)
        {
            if (exists(fb))
                return fb;
        }
    }
    else
    {
        immutable string[] unixFallbacks = [
            "/usr/bin/" ~ exeName,
            "/usr/local/bin/" ~ exeName,
            "/opt/homebrew/bin/" ~ exeName,
        ];
        foreach (fb; unixFallbacks)
        {
            if (exists(fb))
                return fb;
        }
    }

    return "";
}

string resolveFfmpeg() @safe
{
    return resolveToolBinary("ffmpeg", "FFMPEG_PATH");
}

string resolveFfprobe() @safe
{
    return resolveToolBinary("ffprobe", "FFPROBE_PATH");
}

/// Build the FFmpeg argument list (pure, deterministic, unit-tested).
string[] buildFfmpegArgs(string ffmpegExe, const ref MuxRequest req) @safe
{
    string[] args = [ffmpegExe, "-y", "-i", req.filePath];

    if (req.selectedStreams.length == 0)
    {
        // Strip all audio, keep video lossless
        args ~= ["-map", "0:v", "-c:v", "copy", "-an", req.outputPath];
        return args;
    }

    if (req.selectedStreams.length == 1)
    {
        auto s = req.selectedStreams[0];
        if (s.volume == 1.0 && (req.audioCodec == "copy" || req.audioCodec == "passthrough"))
        {
            args ~= [
                "-map", "0:v",
                "-map", "0:a:" ~ to!string(s.relativeIndex),
                "-c:v", "copy",
                "-c:a", "copy",
                req.outputPath,
            ];
        }
        else
        {
            auto volStr = format("%.2f", s.volume);
            auto filter = "[0:a:" ~ to!string(s.relativeIndex) ~ "]volume=" ~ volStr ~ "[a]";
            args ~= [
                "-filter_complex", filter,
                "-map", "0:v",
                "-map", "[a]",
                "-c:v", "copy",
                "-c:a", req.audioCodec == "copy" ? "aac" : req.audioCodec,
                "-b:a", req.audioBitrate,
                req.outputPath,
            ];
        }
        return args;
    }

    // Multiple audio streams summed via amix
    string filterComplex;
    string[] labels;
    foreach (i, s; req.selectedStreams)
    {
        auto label = "a" ~ to!string(i);
        auto volStr = format("%.2f", s.volume);
        filterComplex ~= "[0:a:" ~ to!string(s.relativeIndex) ~ "]volume=" ~ volStr ~ "[" ~ label ~ "]; ";
        labels ~= "[" ~ label ~ "]";
    }
    filterComplex ~= join(labels, "")
        ~ "amix=inputs=" ~ to!string(req.selectedStreams.length)
        ~ ":duration=longest:dropout_transition=0:normalize=0[a]";

    args ~= [
        "-filter_complex", filterComplex,
        "-map", "0:v",
        "-map", "[a]",
        "-c:v", "copy",
        "-c:a", req.audioCodec == "copy" ? "aac" : req.audioCodec,
        "-b:a", req.audioBitrate,
        req.outputPath,
    ];
    return args;
}

/// Parse an FFmpeg `time=HH:MM:SS.xx` fragment from a stderr line.
/// Returns negative value if no valid timestamp is present.
double parseFfmpegTimeSeconds(const(char)[] line) @safe
{
    auto idx = line.indexOf("time=");
    if (idx < 0)
        return -1.0;
    auto rest = line[idx + 5 .. $];
    if (rest.length < 8)
        return -1.0;
    if (rest[0] == '-' || rest[0] == 'N')
        return -1.0;

    // Slice up to whitespace
    size_t end = rest.length;
    foreach (i, ch; rest)
    {
        if (ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n')
        {
            end = i;
            break;
        }
    }
    auto token = rest[0 .. end];
    auto parts = token.split(":");
    if (parts.length != 3)
        return -1.0;
    try
    {
        const h = to!double(parts[0]);
        const m = to!double(parts[1]);
        const s = to!double(parts[2]);
        if (h < 0 || m < 0 || s < 0)
            return -1.0;
        return h * 3600.0 + m * 60.0 + s;
    }
    catch (Exception)
    {
        return -1.0;
    }
}

/// Parse raw ffprobe JSON output into structured `MediaInfo`.
MediaInfo parseFfprobeJson(string filePath, string rawJson) @trusted
{
    auto root = parseJSON(rawJson);
    MediaInfo info;
    info.filePath = filePath;
    info.fileName = baseName(filePath);
    info.containerFormat = containerLabelFromPath(filePath);

    if ("format" in root && root["format"].type == JSONType.object)
    {
        auto fmt = root["format"];
        if ("duration" in fmt && fmt["duration"].type == JSONType.string)
        {
            try
                info.durationSeconds = to!double(fmt["duration"].str);
            catch (Exception) {}
        }
        if ("size" in fmt && fmt["size"].type == JSONType.string)
        {
            try
                info.sizeBytes = to!long(fmt["size"].str);
            catch (Exception) {}
        }
    }

    if ("streams" in root && root["streams"].type == JSONType.array)
    {
        int audioRel = 0;
        foreach (st; root["streams"].array)
        {
            if (st.type != JSONType.object || "codec_type" !in st)
                continue;
            auto ctype = st["codec_type"].str;
            auto cname = ("codec_name" in st && st["codec_name"].type == JSONType.string)
                ? st["codec_name"].str
                : "unknown";
            int idx = ("index" in st && st["index"].type == JSONType.integer)
                ? cast(int) st["index"].integer
                : 0;

            if (ctype == "video" && !info.video.present)
            {
                info.video.present = true;
                info.video.index = idx;
                info.video.codec = cname;
                if ("width" in st && st["width"].type == JSONType.integer)
                    info.video.width = cast(int) st["width"].integer;
                if ("height" in st && st["height"].type == JSONType.integer)
                    info.video.height = cast(int) st["height"].integer;
                if ("avg_frame_rate" in st && st["avg_frame_rate"].type == JSONType.string)
                    info.video.frameRate = st["avg_frame_rate"].str;
            }
            else if (ctype == "audio")
            {
                AudioTrackState tr;
                tr.streamIndex = idx;
                tr.relativeIndex = audioRel++;
                tr.enabled = true;
                tr.volume = 1.0f;
                tr.codec = cname;
                tr.channels = ("channels" in st && st["channels"].type == JSONType.integer)
                    ? cast(int) st["channels"].integer
                    : 2;
                if ("tags" in st && st["tags"].type == JSONType.object)
                {
                    auto tags = st["tags"];
                    if ("title" in tags && tags["title"].type == JSONType.string)
                        tr.title = tags["title"].str;
                    if ("language" in tags && tags["language"].type == JSONType.string)
                        tr.language = tags["language"].str;
                }
                if (!tr.title.length)
                    tr.title = "Audio Track " ~ to!string(tr.relativeIndex + 1);
                info.audioTracks ~= tr;
            }
        }
    }
    return info;
}

/// Probe a media file using `ffprobe` (silently with `Config.suppressConsole`).
/// Returns raw JSON on success or throws a clear diagnostic `Exception`.
string probeFileRawJson(string filePath) @trusted
{
    if (!exists(filePath))
        throw new Exception("File not found: " ~ filePath);

    auto ffprobeExe = resolveFfprobe();
    if (!ffprobeExe.length)
    {
        throw new Exception(
            "ffprobe was not found on PATH. Install FFmpeg (e.g. `winget install Gyan.FFmpeg`) or set FFPROBE_PATH.");
    }

    auto args = [
        ffprobeExe,
        "-v", "error",
        "-show_entries",
        "stream=index,codec_name,codec_type,channels,channel_layout,bit_rate,width,height,avg_frame_rate:stream_tags=title,language:format=duration,size,bit_rate",
        "-of", "json",
        filePath,
    ];

    auto res = execute(args, null, Config.suppressConsole);
    if (res.status != 0)
    {
        auto detail = res.output.strip();
        if (!detail.length)
            detail = "exit code " ~ to!string(res.status);
        throw new Exception("ffprobe failed: " ~ detail);
    }
    return res.output.strip();
}

/// Probe a media file and parse it directly into `MediaInfo`.
MediaInfo probeMediaFile(string filePath) @safe
{
    auto raw = probeFileRawJson(filePath);
    return parseFfprobeJson(filePath, raw);
}

alias ProgressCallback = void delegate(float percent) @safe;
alias LogCallback = void delegate(string line) @safe;

/// Run FFmpeg silently with `BELOW_NORMAL_PRIORITY_CLASS` (Windows), streaming
/// progress and stderr log lines back via callbacks.
/// Returns `0` on success, non-zero exit code on failure.
int runMuxProcess(
    const ref MuxRequest req,
    ProgressCallback onProgress,
    LogCallback onLog,
    out string errorMessage,
    bool delegate() @safe shouldCancel = null
) @trusted
{
    errorMessage = "";
    auto ffmpegExe = resolveFfmpeg();
    if (!ffmpegExe.length)
    {
        errorMessage = "ffmpeg was not found on PATH. Install FFmpeg (e.g. `winget install Gyan.FFmpeg`) or set FFMPEG_PATH.";
        return 1;
    }

    auto args = buildFfmpegArgs(ffmpegExe, req);
    if (onLog !is null)
        onLog("[multimux] " ~ join(args, " "));

    ProcessPipes pipes;
    try
    {
        pipes = pipeProcess(args, Redirect.stdout | Redirect.stderr, null, Config.suppressConsole);
    }
    catch (Exception e)
    {
        errorMessage = "Failed to spawn ffmpeg: " ~ e.msg;
        return 1;
    }

    version (Windows)
    {
        try
            SetPriorityClass(pipes.pid.osHandle, BELOW_NORMAL_PRIORITY_CLASS);
        catch (Exception) {}
    }

    string lastNonEmpty;
    bool cancelled = false;

    // FFmpeg writes progress updates using '\r' as well as '\n'; read chunks and split on both.
    char[1024] buf;
    string pending;
    while (!pipes.stderr.eof)
    {
        if (shouldCancel !is null && shouldCancel())
        {
            cancelled = true;
            try
                kill(pipes.pid);
            catch (Exception) {}
            break;
        }

        auto chunk = pipes.stderr.rawRead(buf);
        if (!chunk.length)
            break;

        pending ~= chunk;
        size_t start = 0;
        foreach (i, ch; pending)
        {
            if (ch == '\r' || ch == '\n')
            {
                auto line = pending[start .. i].strip();
                if (line.length)
                {
                    lastNonEmpty = line.idup;
                    if (onLog !is null)
                        onLog(lastNonEmpty);
                    const secs = parseFfmpegTimeSeconds(line);
                    if (secs >= 0.0 && req.durationSeconds > 0.0 && onProgress !is null)
                    {
                        const pct = min(99.9, max(0.0, (secs / req.durationSeconds) * 100.0));
                        onProgress(cast(float) pct);
                    }
                }
                start = i + 1;
            }
        }
        pending = pending[start .. $];
    }

    auto remaining = pending.strip();
    if (remaining.length)
    {
        lastNonEmpty = remaining.idup;
        if (onLog !is null)
            onLog(lastNonEmpty);
    }

    auto exitCode = wait(pipes.pid);
    if (cancelled)
    {
        errorMessage = "Mix cancelled by user.";
        return 130;
    }
    if (exitCode == 0)
    {
        if (onProgress !is null)
            onProgress(100.0f);
        return 0;
    }
    errorMessage = lastNonEmpty.length
        ? format("ffmpeg exited with code %d: %s", exitCode, lastNonEmpty)
        : format("ffmpeg exited with code %d.", exitCode);
    return exitCode;
}

/// Escape text safely for JSON line output in CLI mode.
string escapeJsonString(string s) @safe
{
    import std.array : replace;
    return s.replace("\\", "\\\\")
            .replace("\"", "\\\"")
            .replace("\n", "\\n")
            .replace("\r", "\\r")
            .replace("\t", "\\t");
}

unittest
{
    // Filter graph with 2 tracks
    MuxRequest req;
    req.filePath = "in.mkv";
    req.outputPath = "out.mkv";
    req.audioCodec = "aac";
    req.audioBitrate = "192k";
    req.selectedStreams = [SelectedTrack(0, 1.0), SelectedTrack(2, 1.5)];

    auto args = buildFfmpegArgs("ffmpeg", req);
    assert(args[0] == "ffmpeg");
    assert(args[3] == "in.mkv");
    assert(args[5] == "[0:a:0]volume=1.00[a0]; [0:a:2]volume=1.50[a1]; [a0][a1]amix=inputs=2:duration=longest:dropout_transition=0:normalize=0[a]");

    // Silent video (0 tracks)
    req.selectedStreams = [];
    auto silentArgs = buildFfmpegArgs("ffmpeg", req);
    assert(silentArgs[$ - 2] == "-an");

    // Timecode parser
    const t = parseFfmpegTimeSeconds("frame=  120 fps=0.0 q=-1.0 size=   1024kB time=00:01:23.45 bitrate=1234.5kbits/s");
    assert(t > 83.44 && t < 83.46);
    assert(parseFfmpegTimeSeconds("time=N/A") < 0.0);

    // Probe JSON parser
    immutable sampleJson = `{
        "streams": [
            {"index": 0, "codec_type": "video", "codec_name": "h264", "width": 1920, "height": 1080, "avg_frame_rate": "60/1"},
            {"index": 1, "codec_type": "audio", "codec_name": "aac", "channels": 2, "tags": {"title": "Desktop"}},
            {"index": 2, "codec_type": "audio", "codec_name": "aac", "channels": 1, "tags": {"title": "Mic"}}
        ],
        "format": {"duration": "120.5", "size": "52428800"}
    }`;
    auto info = parseFfprobeJson("clip.mkv", sampleJson);
    assert(info.video.present && info.video.width == 1920 && info.video.height == 1080);
    assert(info.audioTracks.length == 2);
    assert(info.audioTracks[0].title == "Desktop" && info.audioTracks[0].relativeIndex == 0);
    assert(info.audioTracks[1].title == "Mic" && info.audioTracks[1].relativeIndex == 1);
    assert(info.durationSeconds > 120.4 && info.durationSeconds < 120.6);
}
