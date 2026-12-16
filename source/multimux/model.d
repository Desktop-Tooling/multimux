/// Core data models and audio gain / formatting utilities for multimux.
module multimux.model;

import std.conv : to;
import std.format : format;
import std.math : fabs, log10, isNaN, isInfinity;
import std.path : baseName, dirName, extension, stripExtension, buildPath;
import std.string : toLower, toUpper;

enum AudioCodec : ubyte
{
    aac,
    opus,
}

string codecToFfmpegName(AudioCodec c) @safe pure nothrow @nogc
{
    final switch (c)
    {
    case AudioCodec.aac:
        return "aac";
    case AudioCodec.opus:
        return "libopus";
    }
}

string codecLabel(AudioCodec c) @safe pure nothrow @nogc
{
    final switch (c)
    {
    case AudioCodec.aac:
        return "AAC";
    case AudioCodec.opus:
        return "OPUS";
    }
}

immutable string[] BITRATE_OPTIONS = ["128k", "192k", "256k", "320k"];

struct VideoStreamInfo
{
    bool present;
    int index;
    string codec;
    int width;
    int height;
    string frameRate;
}

struct AudioTrackState
{
    int streamIndex;
    int relativeIndex;
    bool enabled = true;
    /// Linear gain multiplier in `[0.0, 2.0]` (`1.0` = `0.0 dB`).
    float volume = 1.0f;
    string title;
    string codec;
    int channels = 2;
    string language;
}

struct MediaInfo
{
    string filePath;
    string fileName;
    string containerFormat;
    double durationSeconds = 0.0;
    long sizeBytes = 0;
    VideoStreamInfo video;
    AudioTrackState[] audioTracks;
}

struct SelectedTrack
{
    int relativeIndex;
    double volume;
}

struct MuxRequest
{
    string filePath;
    string outputPath;
    string audioCodec = "aac";
    string audioBitrate = "192k";
    double durationSeconds = 0.0;
    SelectedTrack[] selectedStreams;
}

/// Clamp gain to `[0.0, 2.0]` and snap near unity (`1.0`) for easy 0 dB alignment.
float clampAndSnapGain(float raw, bool snap = true) @safe pure nothrow @nogc
{
    float v = raw;
    if (v < 0.0f)
        v = 0.0f;
    if (v > 2.0f)
        v = 2.0f;
    if (snap && fabs(v - 1.0f) <= 0.05f)
        v = 1.0f;
    // Round to 2 decimal places
    const int hundredths = cast(int)(v * 100.0f + 0.5f);
    return cast(float) hundredths / 100.0f;
}

/// Convert linear gain multiplier `[0.0, 2.0]` to human-readable dB label.
string formatGainDb(float volume) @safe
{
    if (volume <= 0.0001f)
        return "MUTE";
    const double db = 20.0 * log10(cast(double) volume);
    if (isNaN(db) || isInfinity(db))
        return "MUTE";
    if (fabs(db) < 0.05)
        return "0.0 dB";
    return format("%+.1f dB", db);
}

/// Format seconds as `HH:MM:SS`.
string formatDuration(double secs) @safe
{
    if (isNaN(secs) || secs <= 0.0)
        return "00:00:00";
    const long total = cast(long) secs;
    const long h = total / 3600;
    const long m = (total % 3600) / 60;
    const long s = total % 60;
    return format("%02d:%02d:%02d", h, m, s);
}

/// Format byte size into MB / GB string.
string formatByteSize(long bytes) @safe
{
    if (bytes <= 0)
        return "Unknown";
    const double gb = cast(double) bytes / (1024.0 * 1024.0 * 1024.0);
    if (gb >= 1.0)
        return format("%.2f GB", gb);
    const double mb = cast(double) bytes / (1024.0 * 1024.0);
    if (mb >= 1.0)
        return format("%.1f MB", mb);
    const double kb = cast(double) bytes / 1024.0;
    return format("%.0f KB", kb);
}

/// Generate default output path next to the input file (`mixed_<name><ext>`).
string defaultOutputPathFor(string inputPath) @safe
{
    if (!inputPath.length)
        return "";
    auto dir = dirName(inputPath);
    auto name = baseName(inputPath);
    auto ext = extension(name);
    auto stem = stripExtension(name);
    if (!ext.length)
        ext = ".mkv";
    auto outName = "mixed_" ~ stem ~ ext;
    if (!dir.length || dir == ".")
        return outName;
    return buildPath(dir, outName);
}

/// Uppercase extension without leading dot (`MKV`, `MP4`, etc.).
string containerLabelFromPath(string filePath) @safe
{
    auto ext = extension(filePath);
    if (ext.length > 1 && ext[0] == '.')
        return ext[1 .. $].toUpper();
    return "MKV";
}

/// Check if a dropped file path looks like a supported media container.
bool isLikelyMediaFile(string path) @safe
{
    auto ext = extension(path).toLower();
    switch (ext)
    {
    case ".mkv", ".mp4", ".mov", ".ts", ".m2ts", ".flv", ".webm", ".avi", ".m4v", ".mxf":
        return true;
    default:
        return false;
    }
}

unittest
{
    assert(clampAndSnapGain(-0.5f) == 0.0f);
    assert(clampAndSnapGain(2.7f) == 2.0f);
    assert(clampAndSnapGain(0.97f) == 1.0f);
    assert(clampAndSnapGain(1.03f) == 1.0f);
    assert(clampAndSnapGain(1.50f) == 1.50f);

    assert(formatGainDb(0.0f) == "MUTE");
    assert(formatGainDb(1.0f) == "0.0 dB");
    assert(formatGainDb(2.0f) == "+6.0 dB");

    assert(formatDuration(0) == "00:00:00");
    assert(formatDuration(3661) == "01:01:01");

    assert(formatByteSize(500 * 1024 * 1024) == "500.0 MB");
    assert(formatByteSize(2L * 1024 * 1024 * 1024) == "2.00 GB");

    assert(containerLabelFromPath("recording.mkv") == "MKV");
    assert(isLikelyMediaFile("clip.MKV"));
    assert(!isLikelyMediaFile("readme.txt"));
}
