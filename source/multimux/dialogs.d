/// Native OS Open/Save file dialogs and Reveal-in-File-Manager helpers.
module multimux.dialogs;

import std.path : baseName, dirName;
import std.process : Config, execute, spawnProcess;
import std.string : strip;

version (Windows)
{
    import core.sys.windows.windows;
    import core.sys.windows.commdlg;
    import core.sys.windows.shellapi : ShellExecuteW;
    import std.utf : toUTF16z, toUTF8;
    import core.stdc.wchar_ : wcslen;

    private string wbufToString(const(wchar)[] buf) @trusted
    {
        auto len = wcslen(buf.ptr);
        return toUTF8(buf[0 .. len]);
    }
}

/// Show native OS file picker for video containers. Returns empty string if cancelled.
string showOpenVideoDialog() @trusted
{
    version (Windows)
    {
        wchar[32768] fileBuf = 0;
        auto filter = toUTF16z(
            "Video Recordings (*.mkv;*.mp4;*.mov;*.ts;*.flv;*.webm;*.avi)\0"
            ~ "*.mkv;*.mp4;*.mov;*.ts;*.flv;*.webm;*.avi\0"
            ~ "All Files (*.*)\0*.*\0\0");
        auto title = toUTF16z("Open Multi-Track Video File");

        OPENFILENAMEW ofn;
        ofn.lStructSize = OPENFILENAMEW.sizeof;
        ofn.lpstrFilter = filter;
        ofn.lpstrFile = fileBuf.ptr;
        ofn.nMaxFile = cast(DWORD) fileBuf.length;
        ofn.lpstrTitle = title;
        ofn.Flags = OFN_PATHMUSTEXIST | OFN_FILEMUSTEXIST | OFN_NOCHANGEDIR;

        if (GetOpenFileNameW(&ofn))
            return wbufToString(fileBuf);
        return "";
    }
    else version (OSX)
    {
        try
        {
            auto res = execute([
                "osascript", "-e",
                `POSIX path of (choose file with prompt "Open Multi-Track Video File")`
            ]);
            if (res.status == 0)
                return res.output.strip();
        }
        catch (Exception) {}
        return "";
    }
    else
    {
        foreach (cmd; [
            ["zenity", "--file-selection", "--title=Open Multi-Track Video File",
             "--file-filter=Video files | *.mkv *.mp4 *.mov *.ts *.webm *.flv *.avi",
             "--file-filter=All files | *"],
            ["kdialog", "--getopenfilename", ".", "Video files (*.mkv *.mp4 *.mov *.ts *.webm *.flv *.avi)"]
        ])
        {
            try
            {
                auto res = execute(cmd);
                if (res.status == 0)
                    return res.output.strip();
            }
            catch (Exception) {}
        }
        return "";
    }
}

/// Show native OS save file picker for the mixed output video. Returns empty string if cancelled.
string showSaveVideoDialog(string defaultPath) @trusted
{
    version (Windows)
    {
        wchar[32768] fileBuf = 0;
        auto initialName = baseName(defaultPath);
        auto initialDir = dirName(defaultPath);
        if (initialName.length)
        {
            import std.utf : toUTF16;
            auto wname = toUTF16(initialName);
            const copyLen = wname.length < fileBuf.length - 1 ? wname.length : fileBuf.length - 1;
            fileBuf[0 .. copyLen] = wname[0 .. copyLen];
        }
        auto filter = toUTF16z(
            "Matroska Video (*.mkv)\0*.mkv\0"
            ~ "MPEG-4 Video (*.mp4)\0*.mp4\0"
            ~ "All Files (*.*)\0*.*\0\0");
        auto title = toUTF16z("Save Mixed Video As");
        auto defExt = toUTF16z("mkv");
        auto wDir = (initialDir.length && initialDir != ".") ? toUTF16z(initialDir) : null;

        OPENFILENAMEW ofn;
        ofn.lStructSize = OPENFILENAMEW.sizeof;
        ofn.lpstrFilter = filter;
        ofn.lpstrFile = fileBuf.ptr;
        ofn.nMaxFile = cast(DWORD) fileBuf.length;
        ofn.lpstrInitialDir = wDir;
        ofn.lpstrTitle = title;
        ofn.lpstrDefExt = defExt;
        ofn.Flags = OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;

        if (GetSaveFileNameW(&ofn))
            return wbufToString(fileBuf);
        return "";
    }
    else version (OSX)
    {
        try
        {
            auto res = execute([
                "osascript", "-e",
                `POSIX path of (choose file name with prompt "Save Mixed Video As" default name "` ~ baseName(defaultPath) ~ `")`
            ]);
            if (res.status == 0)
                return res.output.strip();
        }
        catch (Exception) {}
        return "";
    }
    else
    {
        foreach (cmd; [
            ["zenity", "--file-selection", "--save", "--confirm-overwrite",
             "--title=Save Mixed Video As", "--filename=" ~ defaultPath],
            ["kdialog", "--getsavefilename", defaultPath]
        ])
        {
            try
            {
                auto res = execute(cmd);
                if (res.status == 0)
                    return res.output.strip();
            }
            catch (Exception) {}
        }
        return "";
    }
}

/// Reveal `filePath` in the native OS file manager.
void revealInFileManager(string filePath) @trusted
{
    if (!filePath.length)
        return;
    version (Windows)
    {
        auto op = toUTF16z("open");
        auto exe = toUTF16z("explorer.exe");
        auto arg = toUTF16z(`/select,"` ~ filePath ~ `"`);
        ShellExecuteW(null, op, exe, arg, null, SW_SHOWNORMAL);
    }
    else version (OSX)
    {
        try
            spawnProcess(["open", "-R", filePath]);
        catch (Exception) {}
    }
    else
    {
        try
            spawnProcess(["xdg-open", dirName(filePath)]);
        catch (Exception) {}
    }
}
