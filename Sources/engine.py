#!/usr/bin/python3 -I
"""One Qwen endpoint for two mutually exclusive local engines."""
import ctypes, fcntl, http.client, json, os, plistlib, re, signal, socket, subprocess as sp, sys, tempfile, time
from pathlib import Path

os.umask(0o077)
HOME = Path.home()
BASE = HOME / "Library/Application Support/Qwen Switch"
OMLX = HOME / ".omlx"
MODEL = "Qwen4-35B-A3B-oQ4e-mtp"
# Both versions keep the model's own folder name: oMLX ties its per-model
# settings and its cache to that name, so only the parent differs.
VERSIONS = ("original", "uncensored")
SUBDIR = {"original": "models", "uncensored": "models-uncensored"}
CACHE = {"original": "cache", "uncensored": "cache-uncensored"}
VERSION_FILE = BASE / "version.json"
TARGET = BASE / "models" / MODEL
DRAFT = BASE / "models/Qwen4-35B-A3B-Dflash2"
DIST = BASE / "splash-1.8.2-arm64-macos26"
PYTHON = DIST / "python/bin/python3"
LAUNCHER = DIST / "install/launcher.py"
CLI = OMLX / "bin/omlx"
CONTROL = HOME / "Library/Application Support/oMLX/control.sock"
MENU = "/Applications/oMLX.app/Contents/MacOS/oMLX"
LABEL = "local.qwen-switch.splash"
DOMAIN = "gui/" + str(os.getuid())
JOB = DOMAIN + "/" + LABEL
PLIST = BASE / (LABEL + ".plist")
LOG = BASE / "logs/splash.log"
HOST, PORT = "127.0.0.1", 8000

def require(ok, message):
    if not ok:
        raise RuntimeError(message)

def version():
    """The selected model version. One file holds it: engine.py, the launchd
    job and the panel all read it here. No file means the original."""
    if not VERSION_FILE.exists():
        return "original"
    require(not VERSION_FILE.is_symlink(), "Check the location of version.json.")
    try:
        chosen = json.loads(VERSION_FILE.read_bytes())["version"]
    except (ValueError, KeyError, TypeError):
        raise RuntimeError("Could not read the selected model version. Open qwe-qwe pilot and apply a version.")
    require(chosen in VERSIONS, "Unknown model version in version.json. Open qwe-qwe pilot and apply a version.")
    return chosen

def saved_cache():
    """The user's own oMLX cache folder, kept while the uncensored version
    borrows the setting. Missing or damaged means the oMLX default."""
    try:
        value = json.loads(VERSION_FILE.read_bytes()).get("omlxCache")
    except (OSError, ValueError, AttributeError):
        return None
    return value if isinstance(value, str) or value is None else None

def save_version(chosen, cache=False):
    """Atomic replacement in the same directory, owner-only. cache=False keeps
    the remembered oMLX cache folder as it is."""
    require(chosen in VERSIONS, "Select a supported model version.")
    require(not VERSION_FILE.is_symlink(), "Refusing to replace an alias for version.json.")
    record = {"version": chosen, "omlxCache": saved_cache() if cache is False else cache}
    fd, tmp = tempfile.mkstemp(dir=VERSION_FILE.parent, prefix=".version-")
    try:
        with os.fdopen(fd, "w") as f:
            os.fchmod(f.fileno(), 0o600)
            json.dump(record, f)
            f.write("\n")
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, VERSION_FILE)
    finally:
        Path(tmp).unlink(missing_ok=True)

def target(chosen):
    return BASE / SUBDIR[chosen] / MODEL

def models_root(chosen):
    return OMLX / SUBDIR[chosen]

def installed(chosen):
    """Whether this version's files are in place for both engines."""
    return (models_root(chosen) / MODEL / "config.json").is_file() and (target(chosen) / "config.json").is_file()

def proc_args(pid):
    """One process's argument vector, each argument whole. 'ps' joins them with
    spaces, and the model paths contain spaces ('Application Support'), so the
    kernel's own NUL-separated copy is the only safe source. None if it cannot
    be read."""
    size = ctypes.c_size_t(1 << 18)
    buf = ctypes.create_string_buffer(size.value)
    name = (ctypes.c_int * 3)(1, 49, int(pid))          # CTL_KERN, KERN_PROCARGS2, pid
    if ctypes.CDLL(None, use_errno=True).sysctl(name, 3, buf, ctypes.byref(size), None, 0):
        return None
    raw = buf.raw[:size.value]
    if len(raw) < 4:
        return None
    count = int.from_bytes(raw[:4], sys.byteorder)
    parts = raw[4:].split(b"\0")
    # After the executable path come empty slots, then argc arguments.
    rest = parts[1:]
    while rest and not rest[0]:
        rest.pop(0)
    if len(rest) < count:
        return None
    return [a.decode("utf-8", "replace") for a in rest[:count]]

def key():
    cfg = json.loads((OMLX / "settings.json").read_bytes())
    require((cfg["server"]["host"], cfg["server"]["port"]) == (HOST, PORT),
            "Check the local oMLX host and port.")
    k = cfg["auth"]["api_key"]
    require(bool(k), "Check the API key in oMLX.")
    return k

def call(path, post=False, timeout=3):
    c = http.client.HTTPConnection(HOST, PORT, timeout=timeout)
    try:
        c.request("POST" if post else "GET", "/" + path,
                  headers={"Authorization": "Bearer " + key()})
        r = c.getresponse()
        require(r.status == 200, "API error " + str(r.status) + " on /" + path)
        return json.loads(r.read())
    finally:
        c.close()

def run(*args, timeout=10):
    return sp.run(args, stdout=sp.PIPE, stderr=sp.DEVNULL, text=True, timeout=timeout)

def job():
    p = run("/bin/launchctl", "print", JOB)
    if p.returncode:
        return None
    require(str(PLIST) in p.stdout, "Another job owns the Splash service label.")
    m = re.search(r"^\s*pid = (\d+)", p.stdout, re.M)
    return int(m[1]) if m else 0

def listening():
    with socket.socket() as s:
        s.settimeout(1)
        return s.connect_ex((HOST,PORT)) == 0

def owner():
    if not listening():
        return "off"
    result = run("/usr/sbin/lsof","-nP","-iTCP:8000","-sTCP:LISTEN","-Fp")
    pids = re.findall(r"^p(\d+)$", result.stdout, re.M)
    require(len(pids) == 1, "Could not confirm which server owns port 8000.")
    pid = int(pids[0])
    service = job()
    for i in range(6):
        if pid < 2:
            break
        if pid == service:
            return "splash"
        info = run("/bin/ps","-p",str(pid),"-o","ppid=,comm=").stdout.strip().split(None,1)
        if len(info)!=2:
            break
        if i == 0 and info[1] == "omlx-server":
            return "omlx"
        pid=int(info[0])
    raise RuntimeError("Another process is using port 8000. It was left running.")

def check_idle(engine):
    if engine == "omlx":
        data = call("api/status")
        idle = data["active_requests"] == data["waiting_requests"] == data["models_loading"] == 0
    else:
        data = call("status")
        idle = not (data["active_requests"] or data.get("transport",{}).get("recovering")
                    or data.get("admission",{}).get("waiting") or data.get("frontend",{}).get("active")
                    or data.get("frontend",{}).get("waiting") or data.get("weights",{}).get("restoring"))
    require(idle, "The server is busy. Wait for the current request to finish.")

def wait_for(test, seconds, error):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if test():
            return
        time.sleep(.5)
    raise RuntimeError(error)

def validate(engine, chosen=None):
    chosen = chosen or version()
    key()
    require(chosen in VERSIONS, "Select a supported model version.")
    require(CLI.is_file() and (models_root(chosen)/MODEL/"config.json").is_file(),
            "oMLX or the selected Qwen4 model is missing.")
    opts=json.loads((OMLX/"model_settings.json").read_bytes())["models"][MODEL]
    require(opts.get("mtp_enabled") and not opts.get("dflash_enabled"), "Check MTP in the oMLX model settings.")
    if engine == "splash":
        root = target(chosen)
        files = [PYTHON, LAUNCHER, DRAFT/"model.safetensors", DRAFT/"config.json",
                 root/"tokenizer-compat/tokenizer.json", root/"config.json"]
        files += [root/f"model-{n:05}-of-00007.safetensors" for n in range(1,8)]
        require(all(f.is_file() and f.stat().st_size > 0 for f in files), "Splash, DFlash 2 or Qwen4 files are missing.")

def context_limit():
    # Read the same per-model context as oMLX on every launch.
    model = json.loads((OMLX/"model_settings.json").read_bytes())["models"][MODEL]
    limit = model.get("max_context_window")
    require(type(limit) is int and 0 < limit <= 1048576, "Invalid Qwen4 context limit.")
    return limit

def serve():
    # Private launchd entry point. No credentials in argv, plist or logs.
    # The version file decides which model folder this start serves, so a
    # start outside the panel follows the same selection.
    chosen = version()
    validate("splash", chosen)
    env = {k:os.environ[k] for k in ("HOME","LANG","USER","LOGNAME","TMPDIR","PATH") if k in os.environ}
    env.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1", SPLASH_API_KEY=key(),
               SPLASH_DATA_DIR=str(BASE/"store"), HOME=str(HOME))
    args = [PYTHON,"-I","-B",LAUNCHER,"serve","--model","mlx-community/"+MODEL,
            "--model-dir",target(chosen),"--draft-model",DRAFT,"--offline","--no-webui",
            "--served-model-name",MODEL,"--announce-served-name","--max-context",str(context_limit()),
            "--host",HOST,"--port",str(PORT)]
    os.execve(PYTHON,[str(a) for a in args],env)

def remove_job():
    if job() is not None:
        r = run("/bin/launchctl","bootout",JOB,timeout=60)
        require(not r.returncode or job() is None,"Could not stop Splash.")
        wait_for(lambda: job() is None,45,"Splash is still stopping.")

def stop(engine):
    if engine == "omlx":
        r=run(CLI,"stop",timeout=80)
        require(not r.returncode,"oMLX did not stop.")
    elif engine == "splash":
        remove_job()
    wait_for(lambda:not listening(),50,"Port 8000 is still in use.")

def menu_pid():
    procs = run("/bin/ps", "-U", str(os.getuid()), "-o", "pid=,comm=")
    require(procs.returncode == 0, "Could not check the oMLX process.")
    for line in procs.stdout.splitlines():
        fields = line.split(None, 1)
        if len(fields) == 2 and fields[1] == MENU:
            return int(fields[0])
    return None

def menu_stopped():
    if not menu_pid():
        return True
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.settimeout(3)
        s.connect(str(CONTROL))
        s.sendall(b'{"command":"status"}\n')
        state = json.loads(s.makefile("rb").readline(65536))
    return state.get("ok") and state.get("state") == "stopped" and not state.get("pid")

def shutdown():
    # The menu app stays alive after 'omlx stop'. Quit it only once idle.
    remove_job()
    pid = menu_pid()
    if pid:
        wait_for(menu_stopped, 15, "Wait for oMLX to finish stopping.")
        if menu_pid() == pid:
            require(not listening(), "The server started again.")
            # Normal macOS Quit only hides oMLX. Signal the verified, stopped
            # menu process, never a running server or an unrelated listener.
            try:
                os.kill(pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            wait_for(lambda: not menu_pid(), 15, "The oMLX menu app is still running.")
    require(not listening() and job() is None, "The server is still running.")

def status():
    current = owner()
    if current == "off" and (job() is not None or menu_pid()):
        return "standby"
    return current

def status_line():
    """What the status command prints. A running server with a folder we do
    not know is "unknown": the saved selection is no evidence of what it
    loaded, so it is not printed in its place."""
    state, live = status(), running_version()
    return state + " " + (live or ("unknown" if state in ("splash", "omlx") else version()))

def start_splash():
    remove_job()
    if LOG.exists():
        LOG.replace(LOG.with_suffix(".previous.log"))
    PLIST.write_bytes(plistlib.dumps(dict(Label=LABEL, RunAtLoad=True, KeepAlive=False,
        ProgramArguments=["/usr/bin/python3","-I",str(BASE/"qwen-switch"),"_serve"],
        WorkingDirectory=str(BASE), StandardOutPath=str(LOG), StandardErrorPath=str(LOG),
        ProcessType="Interactive", ExitTimeOut=30, Umask=0o077)))
    require(run("/bin/launchctl","bootstrap",DOMAIN,PLIST).returncode==0,
            "Could not start the Splash service.")
    def ready():
        require(job(), "Splash exited during startup. Check the log.")
        if not listening():
            return False
        require(owner()=="splash", "Another service is using port 8000.")
        try:
            call("ready")
        except (RuntimeError, OSError, ValueError, http.client.HTTPException):
            return False
        return True
    wait_for(ready,240,"Splash took too long to start.")

def omlx_settings_path():
    return OMLX / "settings.json"

def borrowed_cache():
    """The cache folder this panel sets for the uncensored version. Separate
    caches: both versions answer to the same model name, so one cache would
    hand a request the other version's KV blocks."""
    return str(OMLX / CACHE["uncensored"])

def omlx_cache(chosen, current=None):
    """The cache folder this version should run with. The original keeps the
    user's own setting, down to no setting at all, so its settings.json goes
    back to exactly what it was."""
    if chosen == "uncensored":
        return borrowed_cache()
    # Only a value this panel wrote is ours to take back.
    return saved_cache() if current == borrowed_cache() else current

def ours(folder):
    """Whether an entry in the oMLX model folders is one of our two."""
    return folder in [str(models_root(v)) for v in VERSIONS]

def planned_dirs(chosen, current):
    """The model folders for this version. Only our own entry moves: the
    other folders are the user's, and so is the order they are read in."""
    # A single path instead of a list is still the user's folder.
    entries = current if isinstance(current, list) else ([current] if isinstance(current, str) and current else [])
    out, placed = [], False
    for entry in entries:
        if isinstance(entry, str) and ours(entry):
            if not placed:                       # one entry of ours is enough
                out.append(str(models_root(chosen)))
                placed = True
            continue
        out.append(entry)
    if not placed:
        out.insert(0, str(models_root(chosen)))
    return out

def planned_dir(chosen, current):
    """The default folder: ours to set only while it is ours or unset."""
    if isinstance(current, str) and current and not ours(current):
        return current
    return str(models_root(chosen))

def align_omlx(chosen):
    """Point the stopped oMLX at this version's folder and cache. Only those
    fields change; the API key is read, rewritten as it was and never logged."""
    path = omlx_settings_path()
    require(not path.is_symlink() and path.is_file(), "Check the location of the oMLX settings.")
    raw = path.read_bytes()
    data = json.loads(raw)
    model, store = data.setdefault("model", {}), data.setdefault("cache", {})
    cache = omlx_cache(chosen, store.get("ssd_cache_dir"))
    dirs, folder = planned_dirs(chosen, model.get("model_dirs")), planned_dir(chosen, model.get("model_dir"))
    if (model.get("model_dirs"), model.get("model_dir"), store.get("ssd_cache_dir")) == (dirs, folder, cache):
        return False
    # Nothing is written under a live server. The menu app may stay open: it
    # holds no settings of its own while the server is stopped.
    require(not listening(), "Stop oMLX before changing the model version.")
    if chosen == "uncensored" and store.get("ssd_cache_dir") != cache:
        save_version(version() if VERSION_FILE.exists() else "original", store.get("ssd_cache_dir"))
    backup = path.with_name("settings.json.pilot-backup")
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=".pilot-")
    try:
        with os.fdopen(fd, "wb") as f:
            os.fchmod(f.fileno(), 0o600)
            f.write(raw)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, backup)
    finally:
        Path(tmp).unlink(missing_ok=True)
    model["model_dirs"], model["model_dir"], store["ssd_cache_dir"] = dirs, folder, cache
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=".pilot-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            os.fchmod(f.fileno(), 0o600)
            json.dump(data, f, indent=2)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, path)
    finally:
        Path(tmp).unlink(missing_ok=True)
    return True

def align_stopped(chosen):
    """Keep the oMLX settings on the selected version even when the next start
    is Splash or nothing at all. Writes only while port 8000 is free."""
    return not listening() and align_omlx(chosen)

def running_version():
    """The version the live server actually serves, read from the server
    itself. A saved setting is not evidence. None when nothing is running or
    the folder belongs to neither version."""
    kind = owner()
    if kind == "omlx":
        for model in call("admin/api/models").get("models", []):
            if model.get("id") == MODEL and model.get("model_path"):
                return folder_version(Path(model["model_path"]))
        return None
    if kind == "splash":
        pid = job()
        if not pid:
            return None
        for word in proc_args(pid) or []:
            if not word.startswith("/"):
                continue
            # The launcher hands the server a prepared folder of links, so
            # follow one link back to the folder this start was given.
            shard = Path(word) / "target" / "model-00001-of-00007.safetensors"
            if shard.is_symlink():
                return folder_version(Path(os.path.realpath(shard)).parent)
            found = folder_version(Path(word))
            if found:
                return found
        return None
    return None

def folder_version(path):
    for chosen in VERSIONS:
        for root in (models_root(chosen) / MODEL, target(chosen)):
            if path == root or root in path.parents or path == root.parent:
                return chosen
    return None

def start_omlx(chosen=None):
    align_omlx(chosen or version())
    r=run(CLI,"start","--timeout","90",timeout=100)
    require(not r.returncode,"Could not start oMLX.")
    wait_for(listening,45,"oMLX did not respond.")
    require(owner()=="omlx", "A different server started.")
    data=call("api/status")
    if MODEL not in data["loaded_models"]:
        if data["models_loading"]:
            wait_for(lambda:not call("api/status")["models_loading"],120,"oMLX is still loading the model.")
        if MODEL not in call("api/status")["loaded_models"]:
            call("v1/models/"+MODEL+"/load",True,150)
    require(MODEL in call("api/status")["loaded_models"],"oMLX could not load Qwen4.")

def verify(kind, chosen=None):
    require(owner()==kind, "The server is not ready.")
    require(any(m["id"]==MODEL for m in call("v1/models")["data"]), "The server did not report the Qwen4 model.")
    if chosen:
        require(running_version()==chosen, "The server is serving another model version.")

def switch(dest):
    # The lock is held for the whole switch and released with the file.
    with (BASE/"switch.lock").open("a") as lock:
        try:
            fcntl.flock(lock,fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise RuntimeError("Another switch is already in progress.")
        chosen = version()
        if dest != "off":
            validate(dest, chosen)
        old=owner()
        # What the old engine actually serves, read before it stops: a recovery
        # has to bring back that version, not the newly selected one.
        was = running_version() if old != "off" else None
        # The same engine already serving the selected version needs no restart;
        # serving the other one does, whoever started it.
        if dest == old and dest != "off" and was == chosen:
            verify(dest, chosen)
            return
        if old != "off":
            check_idle(old)
            time.sleep(.35)
            require(owner() == old, "The active engine changed. Refresh and retry.")
            check_idle(old)
            stop(old)
        if dest == "off":
            shutdown()
            # The selection also decides what a later start outside the panel
            # serves, so the oMLX settings follow it even with nothing running.
            align_stopped(chosen)
            return
        if old == "off" and job() is not None:
            remove_job()
        try:
            align_stopped(chosen)
            if dest=="splash":
                start_splash()
            else:
                start_omlx(chosen)
            verify(dest, chosen)
        except Exception as original:
            if dest=="splash":
                remove_job()
                wait_for(lambda:not listening(),40,"Port 8000 is busy. Check oMLX.")
                if old=="omlx":
                    start_omlx(was or chosen)
                    verify("omlx", was)
                    raise RuntimeError(str(original)+" oMLX was restored.") from original
            raise

if __name__=="__main__":
    action=sys.argv[1] if len(sys.argv)==2 else "status"
    try:
        if action=="_serve":
            serve()
        if action=="status":
            print(status_line())
        else:
            require(action in ("omlx","splash","off"),"qwen-switch [status|omlx|splash|off]")
            switch(action)
            print(action + " " + version())
    except Exception as exc:
        print(str(exc) if isinstance(exc,RuntimeError) else "Switch failed ("+type(exc).__name__+"). Check the server.",file=sys.stderr)
        sys.exit(1)
