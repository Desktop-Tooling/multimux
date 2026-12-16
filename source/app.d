/**
 * multimux — Native D multichannel audio mixdown desktop app (tgc + dui + dew).
 *
 * Launches the GPU mixing console by default, or supports scriptable CLI
 * subcommands (`probe`, `mux`, `--version`, `--headless`).
 */
module app;

import tgc.gcobj;
import std.conv : to;
import std.getopt;
import std.json;
import std.stdio;
import std.string : strip;

import multimux;

version (Windows)
{
    import core.sys.windows.windows : AttachConsole, ATTACH_PARENT_PROCESS,
        GetStdHandle, GetFileType, STD_INPUT_HANDLE, STD_OUTPUT_HANDLE,
        STD_ERROR_HANDLE, FILE_TYPE_UNKNOWN;
    import core.stdc.stdio : freopen, stdout, stderr, stdin;

    private void attachParentConsoleIfPresent() @trusted nothrow
    {
        if (AttachConsole(ATTACH_PARENT_PROCESS))
        {
            if (GetFileType(GetStdHandle(STD_OUTPUT_HANDLE)) == FILE_TYPE_UNKNOWN)
                freopen("CONOUT$", "w", stdout);
            if (GetFileType(GetStdHandle(STD_ERROR_HANDLE)) == FILE_TYPE_UNKNOWN)
                freopen("CONOUT$", "w", stderr);
            if (GetFileType(GetStdHandle(STD_INPUT_HANDLE)) == FILE_TYPE_UNKNOWN)
                freopen("CONIN$", "r", stdin);
        }
    }
}

int main(string[] args)
{
    // Subcommand mode: `multimux probe <file>` or `multimux mux [json]`
    if (args.length >= 2 && (args[1] == "probe" || args[1] == "mux"))
    {
        version (Windows)
            attachParentConsoleIfPresent();

        if (args[1] == "probe")
        {
            if (args.length < 3)
            {
                writeln(`{"type":"error","message":"Usage: multimux probe <file_path>"}`);
                return 1;
            }
            try
            {
                writeln(probeFileRawJson(args[2]));
                return 0;
            }
            catch (Exception e)
            {
                writefln(`{"type":"error","message":"%s"}`, escapeJsonString(e.msg));
                return 1;
            }
        }
        else
        {
            string jsonInput;
            if (args.length >= 3)
                jsonInput = args[2];
            else
            {
                char[] buf;
                while (std.stdio.stdin.readln(buf))
                    jsonInput ~= buf;
            }
            return runCliMux(jsonInput.strip());
        }
    }

    bool showVersion;
    bool headlessSmoke;
    string initialFile;

    auto helpInfo = getopt(args,
        config.passThrough,
        "version", "Print version and exit", &showVersion,
        "headless", "Run one headless SoftwareBackend frame (CI / smoke)", &headlessSmoke,
        "file", "Open a video file on launch", &initialFile);

    if (helpInfo.helpWanted || showVersion || headlessSmoke)
    {
        version (Windows)
            attachParentConsoleIfPresent();
    }

    if (helpInfo.helpWanted)
    {
        defaultGetoptPrinter(
            appVersionLine() ~ " — " ~ APP_TAGLINE ~ "\n\n"
            ~ "Usage:\n"
            ~ "  multimux [video_file]        Launch desktop mixing console\n"
            ~ "  multimux probe <file>        Inspect streams as JSON\n"
            ~ "  multimux mux [json]          Mix streams from JSON spec\n",
            helpInfo.options);
        return 0;
    }

    if (showVersion)
    {
        writeln(appVersionLine());
        return 0;
    }

    if (!initialFile.length && args.length >= 2)
        initialFile = args[1];

    if (headlessSmoke)
    {
        runHeadlessSmoke(initialFile);
        return 0;
    }

    runWindowedApp(initialFile);
    return 0;
}

private int runCliMux(string jsonInput)
{
    // Strip optional UTF-8 BOM from piped Windows shells
    if (jsonInput.length >= 3 && jsonInput[0] == '\xEF' && jsonInput[1] == '\xBB' && jsonInput[2] == '\xBF')
        jsonInput = jsonInput[3 .. $];
    if (!jsonInput.length)
    {
        writeln(`{"type":"error","message":"Empty JSON payload."}`);
        return 1;
    }

    MuxRequest req;
    try
    {
        auto parsed = parseJSON(jsonInput);
        req.filePath = parsed["filePath"].str;
        req.outputPath = parsed["outputPath"].str;
        req.audioCodec = ("audioCodec" in parsed) ? parsed["audioCodec"].str : "aac";
        req.audioBitrate = ("audioBitrate" in parsed) ? parsed["audioBitrate"].str : "192k";
        req.durationSeconds = ("duration" in parsed) ? parsed["duration"].get!double : 0.0;
        if ("selectedStreams" in parsed && parsed["selectedStreams"].type == JSONType.array)
        {
            foreach (st; parsed["selectedStreams"].array)
            {
                req.selectedStreams ~= SelectedTrack(
                    cast(int) st["relativeIndex"].integer,
                    st["volume"].get!double
                );
            }
        }
    }
    catch (Exception e)
    {
        writefln(`{"type":"error","message":"Invalid JSON options: %s"}`, escapeJsonString(e.msg));
        return 1;
    }

    string err;
    const code = runMuxProcess(
        req,
        (float pct) @trusted {
            writefln(`{"type":"progress","percent":%.2f}`, pct);
            std.stdio.stdout.flush();
        },
        (string line) @trusted {
            writefln(`{"type":"log","message":"%s"}`, escapeJsonString(line));
            std.stdio.stdout.flush();
        },
        err
    );
    if (code == 0)
    {
        writeln(`{"type":"done"}`);
        return 0;
    }
    writefln(`{"type":"error","message":"%s"}`, escapeJsonString(err));
    return code;
}
