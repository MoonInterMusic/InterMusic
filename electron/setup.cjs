// Custom Windows installer. The released "InterMusic-Setup-x.y.z.exe" is the portable build of the app itself:
// started under that name it shows the setup UI (SetupWizard) and copies its own unpacked files to the install
// folder, creates shortcuts and registers an uninstaller with Windows. Nothing is downloaded.
const { app, ipcMain, dialog, shell } = require('electron');
const { execFile, spawn } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');

const APP_NAME = 'InterMusic';
// INTERMUSIC_SETUP_TEST=1: separate registry key and shortcut names, so testing never touches a real install.
const TEST = process.env.INTERMUSIC_SETUP_TEST === '1';
const ENTRY = TEST ? 'InterMusicTest' : 'InterMusic';
const LNK = TEST ? 'InterMusic (test)' : 'InterMusic';
const UNINSTALL_KEY = `HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\${ENTRY}`;
const PUBLISHER = 'MoonInterMusic';

const run = (cmd, args) => new Promise(resolve => {
  execFile(cmd, args, { windowsHide: true }, (err, stdout) => resolve({ ok: !err, out: String(stdout || '') }));
});
const ps = script => run('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', script]);
const psq = s => `'${String(s).replace(/'/g, "''")}'`;

const local = () => process.env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local');
const startMenuDir = () => path.join(process.env.APPDATA || path.join(os.homedir(), 'AppData', 'Roaming'), 'Microsoft', 'Windows', 'Start Menu', 'Programs');
const desktopDir = () => path.join(os.homedir(), 'Desktop');

// Same folder the previous NSIS installer used, so an update replaces it in place.
function defaultInstallDir() {
  return path.join(local(), 'Programs', 'intermusic');
}

// Where the setup exe unpacked the app it carries.
function sourceDir() {
  return path.dirname(process.execPath);
}

function listFiles(dir, base = dir, out = []) {
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, ent.name);
    if (ent.isDirectory()) listFiles(p, base, out);
    else out.push({ rel: path.relative(base, p), size: fs.statSync(p).size });
  }
  return out;
}

async function existingInstall() {
  const res = await run('reg.exe', ['query', UNINSTALL_KEY, '/v', 'DisplayVersion']);
  const m = res.ok && res.out.match(/DisplayVersion\s+REG_SZ\s+(.+)/);
  if (m) return m[1].trim();
  // Installed by the old NSIS installer?
  return fs.existsSync(path.join(defaultInstallDir(), `${APP_NAME}.exe`)) ? 'ancienne version' : null;
}

async function closeRunning(dir) {
  // Our own process is also called InterMusic.exe: only stop copies living in the install folder.
  await ps(`Get-Process -Name ${APP_NAME} -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith(${psq(dir)}, 'OrdinalIgnoreCase') } | Stop-Process -Force -ErrorAction SilentlyContinue`);
  await new Promise(r => setTimeout(r, 700));
}

async function makeShortcut(lnk, target) {
  await ps(`$s=(New-Object -COM WScript.Shell).CreateShortcut(${psq(lnk)});$s.TargetPath=${psq(target)};$s.WorkingDirectory=${psq(path.dirname(target))};$s.IconLocation=${psq(target + ',0')};$s.Save()`);
}

async function registerUninstall(dir, exe, sizeKb) {
  // Drop the old NSIS entry (same app, other key) so Windows lists InterMusic once.
  if (!TEST) await ps(`Get-ChildItem 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall' -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -ne '${APP_NAME}' -and (Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue).DisplayName -like '${APP_NAME}*' } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue`);
  const add = (name, type, data) => run('reg.exe', ['add', UNINSTALL_KEY, '/v', name, '/t', type, '/d', String(data), '/f']);
  await add('DisplayName', 'REG_SZ', TEST ? `${APP_NAME} (test)` : APP_NAME);
  await add('DisplayVersion', 'REG_SZ', app.getVersion());
  await add('Publisher', 'REG_SZ', PUBLISHER);
  await add('DisplayIcon', 'REG_SZ', `${exe},0`);
  await add('InstallLocation', 'REG_SZ', dir);
  await add('UninstallString', 'REG_SZ', `"${exe}" --uninstall`);
  await add('QuietUninstallString', 'REG_SZ', `"${exe}" --uninstall --quiet`);
  await add('EstimatedSize', 'REG_DWORD', Math.round(sizeKb));
  await add('NoModify', 'REG_DWORD', 1);
  await add('NoRepair', 'REG_DWORD', 1);
}

function registerSetupIpc(getWin) {
  let installedExe = null;

  ipcMain.handle('setup-info', async () => ({
    defaultDir: defaultInstallDir(),
    version: app.getVersion(),
    platform: process.platform,
    existing: await existingInstall(),
  }));

  ipcMain.handle('setup-pick-dir', async () => {
    const res = await dialog.showOpenDialog(getWin(), { properties: ['openDirectory', 'createDirectory'] });
    return res.canceled ? null : path.join(res.filePaths[0], path.basename(res.filePaths[0]).toLowerCase() === 'intermusic' ? '' : 'InterMusic');
  });

  ipcMain.handle('setup-install', async (_, { dir, desktopShortcut, startShortcut }) => {
    const send = (pct, status) => {
      const w = getWin();
      if (w && !w.isDestroyed()) w.webContents.send('setup-progress', { pct, status });
    };
    try {
      if (process.platform !== 'win32') throw new Error("L'installeur ne sert que sous Windows. Sous Linux, l'AppImage se lance directement.");
      const src = sourceDir();
      if (path.resolve(src).toLowerCase() === path.resolve(dir).toLowerCase()) throw new Error('Choisis un autre dossier que celui de l’installeur.');

      // Electron reads app.asar as a folder: copy it as the plain file it is.
      process.noAsar = true;
      send(3, 'Préparation…');
      await closeRunning(dir);
      const files = listFiles(src);
      const total = files.reduce((s, f) => s + f.size, 0) || 1;

      // Fresh copy: remove the previous version's program files (user data lives in AppData, untouched).
      // Only ever clear a folder that holds InterMusic: never wipe a folder the user typed by mistake.
      const hasApp = fs.existsSync(path.join(dir, `${APP_NAME}.exe`));
      if (fs.existsSync(dir) && !hasApp && fs.readdirSync(dir).length) {
        throw new Error('Ce dossier contient déjà d’autres fichiers. Choisis un dossier vide ou celui d’InterMusic.');
      }
      if (hasApp) {
        send(6, 'Remplacement de la version précédente…');
        for (const ent of fs.readdirSync(dir)) {
          fs.rmSync(path.join(dir, ent), { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
        }
      }
      fs.mkdirSync(dir, { recursive: true });

      let done = 0;
      let lastPct = -1;
      for (const f of files) {
        const to = path.join(dir, f.rel);
        await fs.promises.mkdir(path.dirname(to), { recursive: true });
        await fs.promises.copyFile(path.join(src, f.rel), to);
        done += f.size;
        const pct = 8 + Math.round((done / total) * 80);
        if (pct !== lastPct) { lastPct = pct; send(pct, 'Copie des fichiers…'); }
      }

      const exe = path.join(dir, `${APP_NAME}.exe`);
      send(90, 'Création des raccourcis…');
      const startLnk = path.join(startMenuDir(), `${LNK}.lnk`);
      const deskLnk = path.join(desktopDir(), `${LNK}.lnk`);
      if (startShortcut) await makeShortcut(startLnk, exe); else fs.rmSync(startLnk, { force: true });
      if (desktopShortcut) await makeShortcut(deskLnk, exe); else fs.rmSync(deskLnk, { force: true });

      send(96, 'Enregistrement auprès de Windows…');
      await registerUninstall(dir, exe, total / 1024);

      installedExe = exe;
      send(100, 'Installation terminée');
      return { ok: true, exePath: exe };
    } catch (err) {
      return { ok: false, error: err?.message || 'Erreur lors de l’installation.' };
    } finally {
      process.noAsar = false;
    }
  });

  ipcMain.handle('setup-launch', () => {
    if (!installedExe) return;
    spawn(installedExe, [], { detached: true, stdio: 'ignore' }).unref();
    app.quit();
  });
}

// "InterMusic.exe --uninstall" (from Windows' installed apps list): confirm, then a detached script waits for
// the app to exit and removes the program folder, shortcuts and registry entry. User data is kept.
async function runUninstall({ quiet = false } = {}) {
  const dir = path.dirname(process.execPath);
  if (!quiet) {
    const { response } = await dialog.showMessageBox({
      type: 'question',
      title: 'Désinstaller InterMusic',
      message: 'Désinstaller InterMusic ?',
      detail: 'L’application et ses raccourcis seront supprimés. Ta liste, tes playlists et tes réglages restent sur cet ordi, au cas où tu la réinstalles.',
      buttons: ['Désinstaller', 'Annuler'],
      defaultId: 0,
      cancelId: 1,
      noLink: true,
    });
    if (response !== 0) return app.exit(0);
  }
  const script = [
    `Start-Sleep -Seconds 2`,
    `Get-Process -Name ${APP_NAME} -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith(${psq(dir)}, 'OrdinalIgnoreCase') } | Stop-Process -Force -ErrorAction SilentlyContinue`,
    `Start-Sleep -Milliseconds 800`,
    `Remove-Item -LiteralPath ${psq(path.join(startMenuDir(), LNK + '.lnk'))} -Force -ErrorAction SilentlyContinue`,
    `Remove-Item -LiteralPath ${psq(path.join(desktopDir(), LNK + '.lnk'))} -Force -ErrorAction SilentlyContinue`,
    `Remove-Item -LiteralPath 'Registry::${UNINSTALL_KEY.replace('HKCU', 'HKEY_CURRENT_USER')}' -Recurse -Force -ErrorAction SilentlyContinue`,
    `Remove-Item -LiteralPath ${psq(dir)} -Recurse -Force -ErrorAction SilentlyContinue`,
  ].join('; ');
  spawn('powershell.exe', ['-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-Command', script], {
    detached: true, stdio: 'ignore', windowsHide: true,
  }).unref();
  app.exit(0);
}

module.exports = { registerSetupIpc, runUninstall };
