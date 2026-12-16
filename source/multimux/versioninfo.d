/// Embedded version metadata read from `VERSION` at compile time.
module multimux.versioninfo;

import std.string : strip;

enum string APP_NAME = "multimux";
enum string APP_TAGLINE = "Multichannel audio mixdown tool for video files powered by ffmpeg";
enum string APP_VERSION = strip(import("VERSION"));
enum string APP_REPO_URL = "https://github.com/Desktop-Tooling/multimux";
enum string APP_WINGET_ID = "DesktopTooling.multimux";

string appVersionLine() @safe pure nothrow
{
    return APP_NAME ~ " " ~ APP_VERSION;
}

unittest
{
    assert(APP_VERSION.length > 0);
    assert(appVersionLine() == "multimux " ~ APP_VERSION);
}
