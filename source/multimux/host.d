/// Headless (CI/smoke) and GPU windowed (GLFW + Vello) hosts with tgc-safe
/// background worker threading for non-blocking FFmpeg/FFprobe execution.
module multimux.host;

import core.sync.mutex : Mutex;
import core.thread : Thread;
import std.datetime.systime : Clock;
import std.stdio : stderr, writeln;
import std.string : fromStringz;

import dew;
import dui;
import tgc.region : Region;

import multimux.dialogs;
import multimux.ffmpeg;
import multimux.model;
import multimux.theme;
import multimux.ui;
import multimux.versioninfo;

/// Thread-safe event queue bridging background FFmpeg/FFprobe worker threads
/// to the 60fps UI loop. Uses a `tgc.region.Region` so cross-thread payloads
/// are never prematurely collected by a sibling thread's private GC heap.
final class WorkerBridge
{
    private Mutex mtx;
    private Region sharedRegion;

    // Pending events consumed by UI thread
    private bool hasProbeSuccess;
    private MediaInfo probedMedia;
    private string pendingError;
    private string[] pendingLogs;
    private float latestProgress = -1.0f;
    private bool mixFinished;
    private bool mixOk;
    private string mixError;

    // Cancel flag checked by FFmpeg worker
    private bool cancelRequested;
    private bool workerBusy;

    this() @trusted
    {
        mtx = new Mutex();
        sharedRegion = Region.create();
        sharedRegion.attach();
    }

    void attachCurrentThread() @trusted
    {
        sharedRegion.attach();
    }

    bool busy() @trusted
    {
        synchronized (mtx)
            return workerBusy;
    }

    void requestCancel() @trusted
    {
        synchronized (mtx)
            cancelRequested = true;
    }

    bool isCancelRequested() @trusted
    {
        synchronized (mtx)
            return cancelRequested;
    }

    void startProbeAsync(string filePath) @trusted
    {
        synchronized (mtx)
        {
            if (workerBusy)
                return;
            workerBusy = true;
            cancelRequested = false;
        }
        auto pathCopy = filePath.idup;
        auto t = new Thread(() @trusted {
            sharedRegion.attach();
            scope (exit)
            {
                synchronized (mtx)
                    workerBusy = false;
            }
            try
            {
                auto sc = sharedRegion.enter();
                auto info = probeMediaFile(pathCopy);
                synchronized (mtx)
                {
                    probedMedia = info;
                    hasProbeSuccess = true;
                }
            }
            catch (Exception e)
            {
                auto sc = sharedRegion.enter();
                auto msg = e.msg.idup;
                synchronized (mtx)
                {
                    pendingError = msg;
                }
            }
        });
        t.isDaemon = true;
        t.start();
    }

    void startMuxAsync(MuxRequest req) @trusted
    {
        synchronized (mtx)
        {
            if (workerBusy)
                return;
            workerBusy = true;
            cancelRequested = false;
            mixFinished = false;
            mixOk = false;
            mixError = "";
            latestProgress = 0.0f;
        }

        auto t = new Thread(() @trusted {
            sharedRegion.attach();
            scope (exit)
            {
                synchronized (mtx)
                    workerBusy = false;
            }
            string err;
            const code = runMuxProcess(
                req,
                (float pct) @trusted {
                    synchronized (mtx)
                        latestProgress = pct;
                },
                (string line) @trusted {
                    auto sc = sharedRegion.enter();
                    auto lineCopy = line.idup;
                    synchronized (mtx)
                    {
                        if (pendingLogs.length < 256)
                            pendingLogs ~= lineCopy;
                    }
                },
                err,
                () @trusted { return isCancelRequested(); }
            );
            auto sc = sharedRegion.enter();
            auto errCopy = err.idup;
            synchronized (mtx)
            {
                mixOk = (code == 0);
                mixError = errCopy;
                mixFinished = true;
            }
        });
        t.isDaemon = true;
        t.start();
    }

    /// Drain queued worker updates into `session` on the UI thread. Returns true if anything changed.
    bool drainInto(ref MultimuxSession s) @trusted
    {
        bool changed = false;
        synchronized (mtx)
        {
            if (hasProbeSuccess)
            {
                hasProbeSuccess = false;
                s.loadMedia(probedMedia);
                changed = true;
            }
            if (pendingError.length)
            {
                s.errorMessage = pendingError;
                pendingError = "";
                changed = true;
            }
            if (pendingLogs.length)
            {
                foreach (l; pendingLogs)
                    s.appendLog(l);
                pendingLogs.length = 0;
                changed = true;
            }
            if (latestProgress >= 0.0f)
            {
                s.progressPercent = latestProgress;
                latestProgress = -1.0f;
                changed = true;
            }
            if (mixFinished)
            {
                mixFinished = false;
                s.isProcessing = false;
                if (mixOk)
                {
                    s.progressPercent = 100.0f;
                    s.mixSucceeded = true;
                    s.statusMessage = "Saved: " ~ s.outputPath;
                }
                else
                {
                    s.mixSucceeded = false;
                    s.errorMessage = mixError.length ? mixError : "Mix failed.";
                }
                changed = true;
            }
        }
        return changed;
    }
}

void initSessionDefaults(ref MultimuxSession s) @trusted
{
    s.ffmpegPath = resolveFfmpeg();
    s.ffprobePath = resolveFfprobe();
    s.ffmpegAvailable = s.ffmpegPath.length > 0 && s.ffprobePath.length > 0;
    s.nowMillis = () @trusted { return Clock.currStdTime() / 10_000; };
}

/// Run one headless frame using `SoftwareBackend` (used by CI smoke tests and `--headless`).
void runHeadlessSmoke(string initialFile = "") @trusted
{
    writeln(appVersionLine());
    MultimuxSession s;
    initSessionDefaults(s);

    if (initialFile.length)
    {
        try
            s.loadMedia(probeMediaFile(initialFile));
        catch (Exception e)
            s.errorMessage = e.msg;
    }

    DuiApp app;
    app.theme.current = concreteStudioTokens();
    bindSessionStates(app, s);
    app.init((ref UiBuilder ui) { return buildRoot(s); }, new SoftwareBackend(1024, 680));
    app.theme.current = concreteStudioTokens();
    app.dew.resize(1024, 680);
    renderMultimuxFrame(app, s);
    writeln("headless OK; ffmpeg=", s.ffmpegAvailable ? "found" : "missing",
        " cmds=", app.dew.list.cmds.length);
}

version (MultimuxWindowed)
{
    import glfw3.api;

    version (Windows)
    {
        import core.sys.windows.windows;
        extern (C) HWND glfwGetWin32Window(GLFWwindow* window);
    }
    else version (linux)
    {
        extern (C) void* glfwGetX11Display();
        extern (C) ulong glfwGetX11Window(GLFWwindow* window);
    }

    private __gshared char[4096] gDroppedBuf;
    private __gshared size_t gDroppedLen;
    private __gshared bool gHasDroppedFile;

    private extern (C) void onGlfwFileDrop(GLFWwindow* window, int count, const(char)** paths) nothrow @nogc
    {
        import core.stdc.string : strlen, memcpy;

        if (count <= 0 || paths is null || paths[0] is null)
            return;
        auto len = strlen(paths[0]);
        if (len == 0)
            return;
        if (len >= gDroppedBuf.length)
            len = gDroppedBuf.length - 1;
        memcpy(gDroppedBuf.ptr, paths[0], len);
        gDroppedBuf[len] = '\0';
        gDroppedLen = len;
        gHasDroppedFile = true;
    }

    private bool attachVelloBackend(VelloRenderBackend gpu, GLFWwindow* window, uint w, uint h) @trusted
    {
        version (Windows)
        {
            HWND hwnd = glfwGetWin32Window(window);
            HINSTANCE hinstance = GetModuleHandleA(null);
            gpu.attach(cast(void*) hwnd, cast(void*) hinstance, w, h);
            return gpu.attached;
        }
        else version (linux)
        {
            auto xDisp = glfwGetX11Display();
            auto xWin = glfwGetX11Window(window);
            if (xDisp !is null && xWin != 0)
            {
                gpu.attachX11(xDisp, xWin, 0, w, h);
                return gpu.attached;
            }
            return false;
        }
        else
            return false;
    }

    void runWindowedApp(string initialFile = "") @trusted
    {
        if (!glfwInit())
        {
            stderr.writeln("glfwInit failed");
            return;
        }
        scope (exit)
            glfwTerminate();

        glfwWindowHint(GLFW_CLIENT_API, GLFW_NO_API);
        enum int winW = 1040;
        enum int winH = 680;
        auto window = glfwCreateWindow(winW, winH, "multimux", null, null);
        if (window is null)
        {
            stderr.writeln("glfwCreateWindow failed");
            return;
        }
        scope (exit)
            glfwDestroyWindow(window);

        glfwSetDropCallback(window, &onGlfwFileDrop);

        auto gpu = new VelloRenderBackend();
        if (!attachVelloBackend(gpu, window, winW, winH))
        {
            stderr.writeln("Vello GPU surface attach failed on this platform.");
            return;
        }
        scope (exit)
            gpu.shutdown();

        auto worker = new WorkerBridge();
        MultimuxSession session;
        initSessionDefaults(session);

        auto sPtr = &session;
        session.onOpenFileDialog = () @trusted {
            auto picked = showOpenVideoDialog();
            if (picked.length)
            {
                sPtr.errorMessage = "";
                sPtr.statusMessage = "Analyzing " ~ picked ~ "...";
                worker.startProbeAsync(picked);
            }
        };
        session.onSaveFileDialog = () @trusted {
            auto picked = showSaveVideoDialog(sPtr.outputPath);
            if (picked.length)
            {
                sPtr.outputPath = picked;
                sPtr.bump();
            }
        };
        session.onStartMix = () @trusted {
            if (!sPtr.hasFile || worker.busy())
                return;
            if (!sPtr.outputPath.length)
            {
                sPtr.errorMessage = "Please choose an output path.";
                sPtr.bump();
                return;
            }
            sPtr.errorMessage = "";
            sPtr.mixSucceeded = false;
            sPtr.showProgressModal = true;
            sPtr.isProcessing = true;
            sPtr.progressPercent = 0.0f;
            sPtr.logs = [
                "[multimux] Starting audio mixdown...",
                "[multimux] Input: " ~ sPtr.media.filePath,
                "[multimux] Output: " ~ sPtr.outputPath,
            ];
            sPtr.bump();
            worker.startMuxAsync(sPtr.buildMuxRequest());
        };
        session.onCancelMix = () @trusted {
            worker.requestCancel();
        };
        session.onRevealOutput = () @trusted {
            revealInFileManager(sPtr.outputPath);
        };

        if (initialFile.length)
            worker.startProbeAsync(initialFile);

        DuiApp app;
        app.theme.current = concreteStudioTokens();
        bindSessionStates(app, session);
        session.essentials.onBeforeApplyUpdate = () @trusted {
            worker.requestCancel();
        };
        session.essentials.onRequestQuit = () @trusted {
            glfwSetWindowShouldClose(window, 1);
        };
        app.init((ref UiBuilder ui) { return buildRoot(session); }, gpu);
        app.theme.current = concreteStudioTokens();

        extern (C) void scaleThunk(void* win, float* sx, float* sy) nothrow @nogc
        {
            glfwGetWindowContentScale(cast(GLFWwindow*) win, sx, sy);
        }

        {
            int fbW, fbH;
            glfwGetFramebufferSize(window, &fbW, &fbH);
            auto scale = contentScaleFromGlfw(cast(void*) window, cast(GlfwContentScaleFn) &scaleThunk);
            app.dew.syncFromFramebuffer(fbW, fbH, scale);
        }
        renderMultimuxFrame(app, session);

        bool mouseWasDown;
        double lastMx = -1, lastMy = -1;
        while (!glfwWindowShouldClose(window))
        {
            glfwWaitEventsTimeout(0.016);

            // Handle dropped files from OS drag-and-drop
            if (gHasDroppedFile)
            {
                gHasDroppedFile = false;
                auto dropped = gDroppedBuf[0 .. gDroppedLen].idup;
                gDroppedLen = 0;
                if (dropped.length && !session.isProcessing)
                {
                    session.errorMessage = "";
                    session.statusMessage = "Analyzing " ~ dropped ~ "...";
                    worker.startProbeAsync(dropped);
                    app.requestRebuild();
                }
            }

            // Drain background worker progress/logs/results
            if (worker.drainInto(session))
                app.requestRebuild();

            int fbW, fbH;
            glfwGetFramebufferSize(window, &fbW, &fbH);
            if (fbW <= 0 || fbH <= 0)
                continue;
            float sx, sy;
            glfwGetWindowContentScale(window, &sx, &sy);
            app.dew.syncFromFramebuffer(fbW, fbH, ScaleFactor(sx, sy));

            double mx, my;
            glfwGetCursorPos(window, &mx, &my);
            const down = glfwGetMouseButton(window, GLFW_MOUSE_BUTTON_LEFT) == GLFW_PRESS;

            if (down != mouseWasDown)
            {
                PointerEvent ev;
                ev.x = cast(float) mx;
                ev.y = cast(float) my;
                ev.kind = PointerKind.Mouse;
                ev.phase = down ? PointerPhase.Down : PointerPhase.Up;
                ev.button = PointerButton.Left;
                ev.pressed = down;
                ev.primary = true;
                if (!down)
                    session.activeFaderIdx = -1;
                app.pointer(ev);
                app.requestRebuild();
            }
            else if (down && (mx != lastMx || my != lastMy))
            {
                if (session.activeFaderIdx >= 0)
                {
                    session.updateFaderFromPointerY(cast(size_t) session.activeFaderIdx, cast(float) my);
                    app.requestRebuild();
                }
                else
                {
                    PointerEvent ev;
                    ev.x = cast(float) mx;
                    ev.y = cast(float) my;
                    ev.kind = PointerKind.Mouse;
                    ev.phase = PointerPhase.Move;
                    ev.button = PointerButton.Left;
                    ev.pressed = true;
                    ev.primary = true;
                    app.pointer(ev);
                }
            }
            else if (!down && (mx != lastMx || my != lastMy))
            {
                PointerEvent ev;
                ev.x = cast(float) mx;
                ev.y = cast(float) my;
                ev.kind = PointerKind.Mouse;
                ev.phase = PointerPhase.Move;
                ev.button = PointerButton.Left;
                ev.pressed = false;
                ev.primary = true;
                app.pointer(ev);
            }
            mouseWasDown = down;
            lastMx = mx;
            lastMy = my;

            renderMultimuxFrame(app, session);
        }
    }
}
else
{
    void runWindowedApp(string initialFile = "") @trusted
    {
        stderr.writeln("Built without GPU windowing (use `-c windowed`). Running headless check.");
        runHeadlessSmoke(initialFile);
    }
}
