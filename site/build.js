const fs = require('fs')
const path = require('path')
const Asciidoctor = require('asciidoctor')

const asciidoctor = Asciidoctor()

// Paths
const rootDir = path.join(__dirname, '..')
const appVersion = fs.readFileSync(path.join(rootDir, 'VERSION'), 'utf8').trim()
const docsDir = path.join(rootDir, 'docs')
const changelogDetailsDir = path.join(rootDir, 'changelog-details')
const distDir = path.join(__dirname, 'dist')
const distDocsDir = path.join(distDir, 'docs')
const distChangelogDir = path.join(distDir, 'changelog-details')
const logoSourceDir = path.join(rootDir, 'resources', 'logo')
const distLogoDir = path.join(distDir, 'assets', 'logo')
const siteLogoFile = 'multimux-logo-dark.png'
const repoUrl = 'https://github.com/Desktop-Tooling/multimux'

// Create directories
fs.mkdirSync(distDir, { recursive: true })
fs.mkdirSync(distDocsDir, { recursive: true })
fs.mkdirSync(distChangelogDir, { recursive: true })
fs.mkdirSync(distLogoDir, { recursive: true })

function copyLogoAssets() {
  for (const file of fs.readdirSync(logoSourceDir)) {
    fs.copyFileSync(path.join(logoSourceDir, file), path.join(distLogoDir, file))
  }
  fs.copyFileSync(path.join(rootDir, 'resources', 'icon.png'), path.join(distDir, 'favicon.png'))
  console.log('Copied logo assets to site/dist/assets/logo')
}

copyLogoAssets()

// Layout Template Wrapper
function wrapHtml(title, content, relativePathToRoot = '.', activePage = '') {
  const pages = [
    { label: 'Home', href: `${relativePathToRoot}/index.html`, id: 'home' },
    { label: 'Tutorial', href: `${relativePathToRoot}/docs/tutorial.html`, id: 'tutorial' },
    { label: 'How-To Guides', href: `${relativePathToRoot}/docs/how-to.html`, id: 'how-to' },
    {
      label: 'Explanation',
      href: `${relativePathToRoot}/docs/explanation.html`,
      id: 'explanation'
    },
    { label: 'Reference', href: `${relativePathToRoot}/docs/reference.html`, id: 'reference' },
    { label: 'Changelog', href: `${relativePathToRoot}/changelog.html`, id: 'changelog' }
  ]

  const navLinks = pages
    .map((p) => {
      const isActive = activePage === p.id
      return `
      <a href="${p.href}" class="flex items-center gap-3 px-4 py-2.5 rounded font-mono text-xs font-bold transition-all ${
        isActive
          ? 'bg-zinc-800 text-emerald-400 border border-zinc-700 shadow-inner'
          : 'text-zinc-400 hover:bg-zinc-900/50 hover:text-zinc-200'
      }">
        <div class="w-1.5 h-1.5 rounded-full ${isActive ? 'bg-emerald-400 shadow-[0_0_8px_#34d399]' : 'bg-zinc-600'}"></div>
        <span>${p.label}</span>
      </a>
    `
    })
    .join('')

  return `
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>${title} // multimux</title>
  <link rel="icon" type="image/png" href="${relativePathToRoot}/favicon.png">
  <link rel="preconnect" href="https://fonts.googleapis.com">
  <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
  <link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;600;700&family=JetBrains+Mono:wght@400;700&display=swap" rel="stylesheet">
  <script src="https://cdn.tailwindcss.com"></script>
  <style>
    :root {
      --concrete-base: #e4e4db;
      --concrete-shadow: #b2b2a8;
      --concrete-highlight: #fcfcf9;
    }
    body {
      background-color: var(--concrete-base);
      background-image:
        radial-gradient(circle at 50% 50%, rgba(255, 255, 255, 0.15), rgba(0, 0, 0, 0.05)),
        repeating-linear-gradient(45deg, rgba(0, 0, 0, 0.01) 0px, rgba(0, 0, 0, 0.01) 2px, transparent 2px, transparent 4px);
      font-family: 'Inter', sans-serif;
    }
    .font-mono { font-family: 'JetBrains Mono', monospace; }
    .concrete-plate {
      background-color: var(--concrete-base);
      box-shadow:
        1px 1px 0px var(--concrete-highlight) inset,
        -1px -1px 0px var(--concrete-shadow) inset,
        0 10px 25px rgba(0, 0, 0, 0.05);
      border: 1px solid var(--concrete-shadow);
      border-radius: 4px;
    }
    .adoc-content h1 {
      font-family: 'JetBrains Mono', monospace;
      font-weight: 700;
      font-size: 1.5rem;
      border-bottom: 2px solid var(--concrete-shadow);
      padding-bottom: 0.5rem;
      margin-bottom: 1.5rem;
      color: #1a1a1a;
      letter-spacing: -0.025em;
      text-transform: uppercase;
    }
    .adoc-content h2 {
      font-family: 'JetBrains Mono', monospace;
      font-weight: 700;
      font-size: 1.1rem;
      margin-top: 2rem;
      margin-bottom: 1rem;
      color: #27272a;
      text-transform: uppercase;
      letter-spacing: -0.01em;
      border-bottom: 1px solid rgba(0,0,0,0.08);
      padding-bottom: 0.25rem;
    }
    .adoc-content h3 {
      font-family: 'JetBrains Mono', monospace;
      font-weight: 700;
      font-size: 0.95rem;
      margin-top: 1.5rem;
      margin-bottom: 0.75rem;
      color: #3f3f46;
    }
    .adoc-content p {
      margin-bottom: 1.25rem;
      font-size: 0.9rem;
      line-height: 1.6;
      color: #27272a;
    }
    .adoc-content ul, .adoc-content ol {
      padding-left: 1.25rem;
      margin-bottom: 1.25rem;
      font-size: 0.9rem;
      line-height: 1.6;
      color: #27272a;
    }
    .adoc-content ul { list-style-type: disc; }
    .adoc-content ol { list-style-type: decimal; }
    .adoc-content li { margin-bottom: 0.5rem; }
    .adoc-content pre {
      background-color: #18181b;
      color: #a7f3d0;
      padding: 1.25rem;
      border-radius: 4px;
      overflow-x: auto;
      font-family: 'JetBrains Mono', monospace;
      font-size: 0.8rem;
      line-height: 1.5;
      margin-bottom: 1.5rem;
      box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.3);
      border: 1px solid #09090b;
    }
    .adoc-content code {
      font-family: 'JetBrains Mono', monospace;
      font-size: 0.8rem;
      background-color: rgba(0,0,0,0.06);
      padding: 0.2rem 0.4rem;
      border-radius: 2px;
      color: #1a1a1a;
      font-weight: 600;
    }
    .adoc-content pre code {
      background-color: transparent;
      padding: 0;
      color: inherit;
      font-weight: inherit;
    }
  </style>
</head>
<body class="flex min-h-screen">

  <aside class="w-64 bg-zinc-950 text-zinc-200 border-r border-zinc-900 flex flex-col shrink-0">
    <div class="h-16 flex items-center justify-between px-5 bg-zinc-900 border-b border-zinc-950">
      <div class="flex items-center gap-3">
        <div class="w-2.5 h-2.5 rounded-full bg-emerald-400 shadow-[0_0_8px_#34d399]"></div>
        <span class="font-mono text-xs font-bold tracking-[0.2em] uppercase text-zinc-100">multimux</span>
      </div>
      <span class="text-[8px] font-mono text-zinc-500 font-bold uppercase">v${appVersion}</span>
    </div>

    <nav class="flex-1 p-4 flex flex-col gap-1.5 overflow-y-auto">
      <div class="text-[8px] font-mono text-zinc-600 font-bold uppercase tracking-widest px-4 mb-2">// Navigation</div>
      ${navLinks}
    </nav>

    <div class="p-4 border-t border-zinc-900 bg-zinc-900/50 flex flex-col gap-1 font-mono text-[8px] text-zinc-500">
      <span>DESIGN: TACTILE CONCRETE</span>
      <span>STACK: D + TGC + DUI + DEW</span>
      <a href="${repoUrl}" class="text-zinc-400 hover:text-zinc-200 mt-2 flex items-center gap-1.5">
        <svg class="w-3.5 h-3.5" fill="currentColor" viewBox="0 0 24 24"><path fill-rule="evenodd" d="M12 2C6.477 2 2 6.477 2 12c0 4.42 2.865 8.17 6.839 9.49.5.092.682-.217.682-.482 0-.237-.008-.866-.013-1.7-2.782.603-3.369-1.34-3.369-1.34-.454-1.156-1.11-1.464-1.11-1.464-.908-.62.069-.608.069-.608 1.003.07 1.531 1.03 1.531 1.03.892 1.529 2.341 1.087 2.91.831.092-.646.35-1.086.636-1.336-2.22-.253-4.555-1.11-4.555-4.943 0-1.091.39-1.984 1.029-2.683-.103-.253-.446-1.27.098-2.647 0 0 .84-.269 2.75 1.025A9.564 9.564 0 0112 6.844c.85.004 1.705.115 2.504.337 1.909-1.294 2.747-1.025 2.747-1.025.546 1.377.203 2.394.1 2.647.64.699 1.028 1.592 1.028 2.683 0 3.842-2.339 4.687-4.566 4.935.359.309.678.919.678 1.852 0 1.336-.012 2.415-.012 2.743 0 .267.18.579.688.481C19.137 20.167 22 16.418 22 12c0-5.523-4.477-10-10-10z" clip-rule="evenodd" /></svg>
        GitHub Repository
      </a>
    </div>
  </aside>

  <main class="flex-1 p-8 overflow-y-auto max-w-5xl">
    <article class="concrete-plate p-8 md:p-12 adoc-content">
      ${content}
    </article>
  </main>

</body>
</html>
  `
}

function compileAdoc(sourcePath, destPath, title, relativePath, activePage) {
  try {
    const raw = fs.readFileSync(sourcePath, 'utf8')
    const bodyHtml = asciidoctor.convert(raw, { attributes: { showtitle: true } })
    const fullHtml = wrapHtml(title, bodyHtml, relativePath, activePage)
    fs.writeFileSync(destPath, fullHtml)
    console.log(`Compiled: ${sourcePath} -> ${destPath}`)
  } catch (err) {
    console.error(`Error compiling ${sourcePath}:`, err)
    process.exitCode = 1
  }
}

function buildCustomHomepage() {
  const landingPageHtml = `
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>multimux - Multichannel audio mixdown tool for video files powered by ffmpeg</title>
  <link rel="icon" type="image/png" href="./favicon.png">
  <link rel="preconnect" href="https://fonts.googleapis.com">
  <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
  <link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;600;700&family=JetBrains+Mono:wght@400;700&display=swap" rel="stylesheet">
  <script src="https://cdn.tailwindcss.com"></script>
  <style>
    :root {
      --concrete-base: #e4e4db;
      --concrete-shadow: #b2b2a8;
      --concrete-highlight: #fcfcf9;
      --led-green: #2ed573;
    }
    body {
      background-color: var(--concrete-base);
      background-image:
        radial-gradient(circle at 50% 50%, rgba(255, 255, 255, 0.15), rgba(0, 0, 0, 0.05)),
        repeating-linear-gradient(45deg, rgba(0, 0, 0, 0.01) 0px, rgba(0, 0, 0, 0.01) 2px, transparent 2px, transparent 4px);
      font-family: 'Inter', sans-serif;
    }
    .font-mono { font-family: 'JetBrains Mono', monospace; }
    .concrete-plate {
      background-color: var(--concrete-base);
      box-shadow:
        1px 1px 0px var(--concrete-highlight) inset,
        -1px -1px 0px var(--concrete-shadow) inset,
        0 15px 35px rgba(0, 0, 0, 0.08);
      border: 1px solid var(--concrete-shadow);
      border-radius: 6px;
    }
    .recessed-well {
      background: #111215;
      box-shadow:
        inset 0 4px 8px rgba(0, 0, 0, 0.5),
        inset 0 1px 3px rgba(0, 0, 0, 0.7),
        0 1px 0px rgba(255, 255, 255, 0.12);
      border-radius: 4px;
    }
    .tactile-button {
      background: linear-gradient(to bottom, #f5f5ee, #dcdcd3);
      border: 1px solid #a3a398;
      border-radius: 4px;
      box-shadow:
        0 4px 0px #a3a398,
        0 6px 15px rgba(0, 0, 0, 0.1),
        inset 0 1px 0px var(--concrete-highlight);
      transition: all 0.08s ease;
    }
    .tactile-button:active {
      transform: translateY(3px);
      box-shadow:
        0 1px 0px #a3a398,
        0 2px 4px rgba(0, 0, 0, 0.1),
        inset 0 1px 0px var(--concrete-highlight);
    }
    .led-green {
      background-color: var(--led-green);
      box-shadow:
        0 0 12px var(--led-green),
        0 0 4px var(--led-green),
        inset 0 1px 1px rgba(255, 255, 255, 0.7);
    }
  </style>
</head>
<body class="min-h-screen flex flex-col">

  <header class="h-16 flex items-center justify-between px-6 bg-zinc-950 border-b border-zinc-900 text-zinc-300">
    <div class="flex items-center gap-4">
      <div class="flex items-center gap-2 bg-zinc-900 px-3 py-1.5 rounded border border-zinc-800">
        <div class="w-2.5 h-2.5 rounded-full led-green"></div>
        <span class="text-[9px] text-zinc-400 font-mono font-bold tracking-widest uppercase">CORE ONLINE</span>
      </div>
      <h1 class="text-xs font-bold font-mono tracking-[0.25em] uppercase">multimux</h1>
    </div>
    <div class="flex items-center gap-6">
      <a href="docs/tutorial.html" class="text-xs font-mono text-zinc-400 hover:text-zinc-200">DOCUMENTATION</a>
      <a href="${repoUrl}" class="text-xs font-mono text-zinc-400 hover:text-zinc-200">GITHUB</a>
    </div>
  </header>

  <main class="flex-1 flex flex-col items-center justify-center p-6 max-w-4xl mx-auto w-full text-center">

    <div class="concrete-plate p-10 max-w-3xl w-full mb-12 flex flex-col items-center">
      <img src="./assets/logo/${siteLogoFile}" alt="multimux logo" class="w-20 h-20 mb-6 drop-shadow-md" width="80" height="80">

      <h2 class="text-xl font-bold font-mono text-zinc-800 tracking-wider uppercase mb-1">multimux</h2>
      <p class="text-[10px] font-mono text-zinc-500 uppercase tracking-widest mb-6">Multichannel audio mixdown tool for video files powered by ffmpeg</p>

      <div class="recessed-well p-6 text-left mb-6 border border-zinc-800 max-w-xl w-full">
        <div class="flex items-center gap-2 mb-3">
          <div class="w-2 h-2 rounded-full bg-amber-500 shadow-[0_0_8px_#f59e0b]"></div>
          <span class="text-[9px] font-mono text-amber-500 font-bold uppercase tracking-widest">// COGNITIVE OVERVIEW / WHAT IS THIS FOR?</span>
        </div>
        <p class="text-xs text-zinc-300 leading-relaxed mb-3">
          If you use screen recording software to record your <strong>desktop audio separately from your mic audio</strong> (e.g. to stream on Twitch/YT and upload to YouTube later, where you have to strip the music to avoid copyright issues), they are saved as separate audio streams.
        </p>
        <p class="text-xs text-zinc-300 leading-relaxed mb-4">
          Because of this, standard media players and websites will only play one track at a time. <strong>multimux</strong> is the instant solution: it mixes those separate audio tracks into a single master track, while preserving the video stream bit-for-bit with instant, lossless, container-level passthrough.
        </p>
        <div class="pt-3 border-t border-zinc-800 text-[10px] font-mono text-zinc-400">
          <span class="text-amber-500/80 font-bold">REQUIREMENT CHECK:</span> If you record a composite (combined) audio stream in addition to your separate audio streams, you won't need this tool. Otherwise, it is a lifesaver!
        </div>
      </div>

      <div class="text-left max-w-xl w-full mb-8 border-l-2 border-zinc-400 pl-4 py-0.5">
        <div class="text-[9px] font-mono text-zinc-500 font-bold uppercase tracking-widest mb-1">// TECHNICAL ARCHITECTURE</div>
        <p class="text-xs text-zinc-600 leading-relaxed">
          Native D desktop application built with <code>tgc</code> (thread-local GC), <code>dew</code> (Vello GPU 2D renderer), <code>dui</code>, and <code>app-essentials</code>, packaged with Ibex and published via WinGet.
        </p>
      </div>

      <div class="flex flex-wrap gap-4 w-full justify-center">
        <a href="${repoUrl}/releases/latest" class="tactile-button px-8 py-3 text-xs font-mono font-bold tracking-widest uppercase text-zinc-800 flex items-center gap-2">
          <svg class="w-4 h-4 text-emerald-600" fill="none" viewBox="0 0 24 24" stroke="currentColor"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M4 16v1a3 3 0 003 3h10a3 3 0 003-3v-1m-4-4l-4 4m0 0l-4-4m4 4V4" /></svg>
          Get v${appVersion} Build
        </a>
        <a href="docs/tutorial.html" class="tactile-button px-8 py-3 text-xs font-mono font-bold tracking-widest uppercase text-zinc-700">
          Read the Docs
        </a>
      </div>
    </div>

    <div class="grid grid-cols-1 md:grid-cols-3 gap-6 w-full text-left mb-12">
      <div class="concrete-plate p-6">
        <div class="font-mono text-[10px] text-zinc-400 font-bold uppercase mb-2">// 01 / THREAD-LOCAL GC</div>
        <h4 class="text-sm font-bold font-mono text-zinc-800 uppercase mb-2">D + tgc + Region Bridge</h4>
        <p class="text-xs text-zinc-600 leading-relaxed">
          Isolates worker threads with thread-local heaps and a shared <code>tgc.region.Region</code> so the 60 FPS GPU UI never pauses during heavy FFmpeg mixes.
        </p>
      </div>

      <div class="concrete-plate p-6">
        <div class="font-mono text-[10px] text-zinc-400 font-bold uppercase mb-2">// 02 / SCHEDULING</div>
        <h4 class="text-sm font-bold font-mono text-zinc-800 uppercase mb-2">Below-Normal Priority</h4>
        <p class="text-xs text-zinc-600 leading-relaxed">
          Lowers background FFmpeg subprocess scheduling to Below Normal on Windows, keeping your games and desktop responsive under conversion load.
        </p>
      </div>

      <div class="concrete-plate p-6">
        <div class="font-mono text-[10px] text-zinc-400 font-bold uppercase mb-2">// 03 / LOSSLESS</div>
        <h4 class="text-sm font-bold font-mono text-zinc-800 uppercase mb-2">Video Passthrough</h4>
        <p class="text-xs text-zinc-600 leading-relaxed">
          Moves video packets bit-for-bit directly from the input container without transcoding (<code>-c:v copy</code>), preserving 100% original quality.
        </p>
      </div>
    </div>

  </main>

  <footer class="h-16 border-t border-[#b2b2a8] bg-[#dcdcd3] flex items-center justify-between px-6 text-zinc-500 font-mono text-[10px]">
    <span>multimux // Copyright &copy; 2026 Desktop-Tooling</span>
    <span>RELEASE: v${appVersion}</span>
  </footer>

</body>
</html>
  `
  fs.writeFileSync(path.join(distDir, 'index.html'), landingPageHtml)
  console.log('Created Custom Skeuomorphic Landing Page at site/dist/index.html')
}

console.log('--- Compiling multimux Documentation Site ---')
buildCustomHomepage()

compileAdoc(
  path.join(docsDir, 'tutorial.adoc'),
  path.join(distDocsDir, 'tutorial.html'),
  'Tutorial: Getting Started',
  '..',
  'tutorial'
)
compileAdoc(
  path.join(docsDir, 'how-to.adoc'),
  path.join(distDocsDir, 'how-to.html'),
  'How-To: Thread Scheduling',
  '..',
  'how-to'
)
compileAdoc(
  path.join(docsDir, 'explanation.adoc'),
  path.join(distDocsDir, 'explanation.html'),
  'Explanation: Native D Architecture',
  '..',
  'explanation'
)
compileAdoc(
  path.join(docsDir, 'reference.adoc'),
  path.join(distDocsDir, 'reference.html'),
  'Reference: CLI, Schemas & Installer',
  '..',
  'reference'
)

compileAdoc(
  path.join(rootDir, 'CHANGELOG.adoc'),
  path.join(distDir, 'changelog.html'),
  'Changelog Timeline',
  '.',
  'changelog'
)

const detailsFiles = fs.readdirSync(changelogDetailsDir)
for (const file of detailsFiles) {
  if (file.endsWith('.adoc')) {
    const src = path.join(changelogDetailsDir, file)
    const dest = path.join(distChangelogDir, file.replace('.adoc', '.html'))
    compileAdoc(src, dest, `Changelog - ${file.replace('.adoc', '')}`, '..', 'changelog')
  }
}

console.log('--- Static Web Site Build Complete! ---')
