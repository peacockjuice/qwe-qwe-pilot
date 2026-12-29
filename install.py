"""Install or upgrade qwe-qwe pilot. Keep the engine service, symlinks and data paths of Qwen Switch."""
import datetime
import fcntl
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess as sp
import tempfile

os.umask(0o077)
root = Path(__file__).resolve().parent
apps = Path.home() / 'Applications'
new = apps / 'qwe-qwe pilot.app'
base = Path.home() / 'Library/Application Support/Qwen Switch'
engine = base / 'qwen-switch'
built = root/'build/qwe-qwe pilot.app'
store = base.parent / 'qwe-qwe pilot'
if not base.is_dir():
    raise SystemExit(f'Nothing was installed: set up the engines and the model first, because the folder {base} is missing.')
if not built.is_dir():
    raise SystemExit(f'Nothing was installed: run ./build.sh first, because {built} is missing.')
# On a first install neither the command nor the app is there yet.
assert not engine.is_symlink() and (engine.is_file() or not engine.exists())
sp.run(['/usr/bin/codesign','--verify','--deep','--strict',built],check=True)
expected = 'local.qwe-qwe-pilot.panel'
assert not new.is_symlink()
assert not new.exists() or plistlib.loads((new/'Contents/Info.plist').read_bytes())['CFBundleIdentifier']==expected
with (base/'switch.lock').open('a') as lock:
    fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
    apps.mkdir(exist_ok=True)
    # Splash writes its log there.
    (base/'logs').mkdir(exist_ok=True)
    backup = store/'Backups'/datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
    backup.mkdir(parents=True,mode=0o700)
    for file in [engine,Path.home()/'.pi/agent/models.json',Path.home()/'.pi/agent/settings.json',
                 Path.home()/'.omlx/model_settings.json',Path.home()/'.omlx/settings.json',
                 base/'version.json',base/'local.qwen-switch.splash.plist',
                 base/'logs/splash.log',base/'logs/splash.previous.log',store/'preferences.json',store/'previous.json']:
        if file.is_file():
            # Pi and oMLX both keep a settings.json: one must not overwrite the other.
            name = 'omlx-'+file.name if file.parent==Path.home()/'.omlx' and file.name=='settings.json' else file.name
            shutil.copy2(file,backup/name)
            (backup/name).chmod(0o700 if file==engine else 0o600)
    print('Private backup:',backup,flush=True)
    with tempfile.TemporaryDirectory(dir=apps) as stage:
        staged=Path(stage)/new.name
        sp.run(['/usr/bin/ditto',built,staged],check=True)
        sp.run(['/usr/bin/codesign','--verify','--deep','--strict',staged],check=True)
        # Terminate only the old panel, leaving the inference process alone.
        quit_app = """
import AppKit
let apps=NSRunningApplication.runningApplications(withBundleIdentifier: CommandLine.arguments[1])
let target=URL(fileURLWithPath:CommandLine.arguments[2]).standardizedFileURL.path
for app in apps where app.bundleURL?.standardizedFileURL.path == target {
    guard app.terminate() else {exit(2)}
    let until=Date().addingTimeInterval(10)
    while !app.isTerminated && Date() < until {RunLoop.current.run(until:Date().addingTimeInterval(0.1))}
    if !app.isTerminated {exit(3)}
}
"""
        script = Path(stage)/"close.swift"
        script.write_text(quit_app)
        sp.run(['/usr/bin/swift','-sdk','/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk',script,expected,new],
               check=True,env=dict(os.environ,CLANG_MODULE_CACHE_PATH=str(root/'build/ModuleCache')))
        archived=backup/(new.name+'.backup')
        temp_engine=Path(stage)/'qwen-switch'
        shutil.copyfile(staged/'Contents/Resources/engine.py',temp_engine)
        temp_engine.chmod(0o700)
        if new.exists():
            new.rename(archived)
        try:
            os.replace(temp_engine,engine)
            staged.rename(new)
            sp.run(['/usr/bin/codesign','--verify','--deep','--strict',new],check=True)
        except Exception:
            if new.exists():
                new.rename(staged)
            if (backup/'qwen-switch').exists():
                shutil.copy2(backup/'qwen-switch',engine)
            else:
                engine.unlink(missing_ok=True)
            if archived.exists():
                archived.rename(new)
            raise
    print('Installed:',new)
