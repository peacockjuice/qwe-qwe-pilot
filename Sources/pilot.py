"""qwe-qwe pilot's private, one-command JSON bridge. Only allowlisted fields cross to the UI."""
import copy
import ctypes
import fcntl
import http.client
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import engine as e

PI = e.HOME / ".pi/agent"
MODELS = PI / "models.json"
SETTINGS = PI / "settings.json"
OM = e.OMLX / "model_settings.json"
PILOT = e.HOME / "Library/Application Support/qwe-qwe pilot"
STATE = PILOT / "preferences.json"
BACKUP = PILOT / "previous.json"
BB = e.HOME / ".bb/bin/bb"
PROVIDER = "omlx-local"
MODEL = PROVIDER + "/" + e.MODEL
ENGINES = ("splash", "omlx")
EFFORTS = ("off", "low", "high", "xhigh")
FIELDS = ("effort", "context", "response", "keep", "reserve")
K = 1024


class Problem(RuntimeError):
    pass


class RolledBack(Problem):
    """The previous engine and settings were verified after an error."""


def check(condition, message):
    if not condition:
        raise Problem(message)


def valid(p):
    check(isinstance(p, dict) and set(p) == set(FIELDS), "Invalid settings. Refresh and try again.")
    check(p["effort"] in EFFORTS, "Select a supported reasoning level.")
    for field in FIELDS[1:]:
        check(type(p[field]) is int and p[field] > 0, "Each limit must be a positive number.")
    check(p["context"] <= 1048576, "Qwen4 supports at most 1M tokens.")
    check(p["reserve"] >= p["response"] + 4*K, "Reserve at least 4K more than the response limit.")
    check(p["keep"] + p["reserve"] + 8*K <= p["context"],
          "Leave at least 8K for instructions and tools. Reduce the history or reserve.")
    return p


def read(path, fallback=None):
    if fallback is not None and not path.exists():
        return fallback
    check(not path.is_symlink() and path.is_file(), f"Check the location of {path.name}.")
    return json.loads(path.read_bytes())


def save(path, value):
    """Atomic replacement in the same directory. Keep credentials owner-only."""
    check(not path.is_symlink(), f"Refusing to replace an alias for {path.name}.")
    mode = stat.S_IMODE(path.stat().st_mode) if path.exists() else 0o600
    if path == MODELS or path.parent == PILOT:
        mode = 0o600
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=".pilot-")
    try:
        with os.fdopen(fd, "w") as f:
            os.fchmod(f.fileno(), mode)
            json.dump(value, f, indent=2, ensure_ascii=False)
            f.write("\n")
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, path)
    finally:
        Path(tmp).unlink(missing_ok=True)


def pi_model(data):
    provider = data["providers"][PROVIDER]
    check(provider["baseUrl"].rstrip("/") == "http://127.0.0.1:8000/v1",
          "The Pi model no longer points to the local server.")
    matches = [m for m in provider["models"] if m["id"] == e.MODEL]
    check(len(matches) == 1, "Could not identify the local Qwen4 model in Pi.")
    return matches[0]


def profile(files):
    m = pi_model(files[MODELS])
    s = files[SETTINGS]
    c = s.get("compaction", {})
    override = c.get("modelOverrides", {}).get(MODEL, {})
    return dict(context=m["contextWindow"], response=m["maxTokens"],
                effort=s.get("defaultThinkingLevel", "high"),
                keep=override.get("keepRecentTokens", c.get("keepRecentTokens", 20000)),
                reserve=override.get("reserveTokens", c.get("reserveTokens", 16384)))


def current():
    return {path: read(path) for path in (MODELS, SETTINGS, OM)}


def configured(files, p):
    valid(p)
    out = copy.deepcopy(files)
    pi_model(out[MODELS]).update(contextWindow=p["context"], maxTokens=p["response"])
    s = out[SETTINGS]
    check((s.get("defaultProvider"), s.get("defaultModel")) == (PROVIDER, e.MODEL),
          "Pi's default model has changed. Select the original local Qwen4 profile first.")
    s["defaultThinkingLevel"] = p["effort"]
    c = s.setdefault("compaction", {})
    c["enabled"] = True
    c.setdefault("modelOverrides", {}).setdefault(MODEL, {}).update(
        keepRecentTokens=p["keep"], reserveTokens=p["reserve"])
    out[OM]["models"][e.MODEL].update(max_context_window=p["context"], max_tokens=p["response"])
    return out


def limits(files):
    opt = files[OM]["models"][e.MODEL]
    return {key: opt.get(key) for key in ("max_tokens", "max_context_window")}


def update_live_omlx(values):
    check(e.owner() == "omlx", "oMLX is no longer running.")
    e.check_idle("omlx")
    conn = http.client.HTTPConnection("127.0.0.1", 8000, timeout=25)
    try:
        conn.request("PUT", "/admin/api/models/" + e.MODEL + "/settings", json.dumps(values),
                     {"Authorization": "Bearer " + e.key(), "Content-Type": "application/json"})
        reply = conn.getresponse()
        check(reply.status == 200, f"oMLX declined the settings (HTTP {reply.status}).")
        body = json.loads(reply.read())
        check(body.get("success") and all(body["settings"][k] == v for k, v in values.items()),
              "oMLX did not confirm the new limits.")
    finally:
        conn.close()


def bb(*args):
    env = {k: os.environ[k] for k in ("HOME", "USER", "TMPDIR", "LANG", "LOGNAME") if k in os.environ}
    env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
    r = subprocess.run([str(BB), "thread", *args, "--json"], env=env, cwd=e.HOME,
                       stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=10)
    check(r.returncode == 0, "bb did not respond.")
    return json.loads(r.stdout)


def chats():
    # Scope only to unarchived, visible sessions of the exact local model.
    targets = {}
    page = 0
    while True:
        batch = bb("list", "--limit", "200", "--offset", str(page))
        for item in batch:
            if item["providerId"] != "pi" or item.get("archivedAt") is not None:
                continue
            tid = item["id"]
            details = bb("show", tid)
            opts = details["executionOptions"]
            if opts.get("model") != MODEL:
                continue
            t = details["thread"]
            idle = (t["status"] == item["status"] == "idle" and not t.get("queuedMessageCount")
                    and item.get("queuedWork", "none") == "none" and not item.get("hasPendingInteraction")
                    and not any(item.get("activity", {}).values()))
            targets[tid] = (opts.get("reasoningLevel") or "default", idle)
        if len(batch) < 200:
            return targets
        page += len(batch)


def safe_chats():
    try:
        return chats()
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError, Problem):
        return None


def sync_bb(before, *, copy_effort=None):
    """Reload cached limits OR perform a user-confirmed, one-time reasoning copy."""
    copying = copy_effort is not None
    retry = ("Some levels were not copied. Review the chats in bb." if copying else
             "Limits saved. Use Reload Limits when bb is idle.")
    if before is None:
        return retry
    if not before:
        return ""
    level = "none" if copy_effort == "off" else copy_effort
    try:
        fresh = chats()
        missed = False
        for tid, (old, idle) in before.items():
            if tid not in fresh:
                continue
            if not idle or fresh.get(tid) != (old, True):
                missed = True
                continue
            if copying and old == level:
                continue
            now = bb("show", tid)
            t = now["thread"]
            opts = now["executionOptions"]
            if (t["status"] != "idle" or t.get("queuedMessageCount") or t.get("archivedAt")
                    or t.get("activeBackgroundAgentCount") or opts["model"] != MODEL
                    or (opts.get("reasoningLevel") or "default") != old):
                missed = True
                continue
            if copying:
                bb("update", tid, "--reasoning-level", level)
            else:
                # Pi caches models.json. Release an idle runtime without touching its level.
                bb("stop", tid)
        if copying:
            after = chats()
            missed |= any(tid in after and after[tid][0] != level for tid in before)
        return retry if missed else ""
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError, Problem):
        return retry


def pressure():
    val = ctypes.c_int()
    n = ctypes.c_size_t(ctypes.sizeof(val))
    if ctypes.CDLL(None).sysctlbyname(b"kern.memorystatus_vm_pressure_level",
                                       ctypes.byref(val), ctypes.byref(n), None, 0) == 0:
        return {1:"normal", 2:"warning", 4:"critical"}.get(val.value)


def inspect_bb():
    sessions = safe_chats()
    if sessions is None:
        return {"available":False, "levels":{}, "busy":False}
    return {"available":True, "levels":{tid:v[0] for tid,v in sessions.items()},
            "busy":any(not v[1] for v in sessions.values())}


def inspect():
    files = current()
    p = profile(files)
    saved = read(STATE, {})
    preferred = saved.get("preferred", "splash")
    previous = read(BACKUP, {})
    engine = e.status()
    live = engine if engine in ENGINES else None
    # A damaged version file must not leave the panel unusable: report it and
    # let the user apply a version, which repairs the file.
    try:
        selected, version_error = e.version(), None
    except RuntimeError as exc:
        selected, version_error = None, str(exc)
    running = e.running_version() if live else None
    result = dict(engine=engine, preferred=live or preferred, profile=p, previous=previous.get("profile"),
                  reloadPending=saved.get("reloadPending",False),
                  version=selected, runningVersion=running, versionError=version_error,
                  # A version this Mac has no files for must not be offered.
                  available=[v for v in e.VERSIONS if e.installed(v)],
                  previousVersion=previous.get("version"),
                  previousEngine=previous.get("engine"), phase="stopped", busy=False,
                  drift=(limits(files) != {"max_context_window":p["context"], "max_tokens":p["response"]}
                         or not files[SETTINGS].get("compaction", {}).get("enabled", True)))
    if live and running != selected:
        # What the server actually serves wins over what the file says.
        result["drift"] = True
    if not live:
        if engine == "standby":
            result.update(phase="standby")
        return result
    if engine == "splash":
        d = e.call("status")
        transport = d["transport"]
        loading = not d.get("ready") or transport.get("recovering") or d["weights"].get("restoring")
        tasks = d["active_requests"]
        active = bool(tasks or d["admission"]["waiting"] or d["frontend"]["active"] or d["frontend"]["waiting"])
        phase = "sleeping" if d["weights"].get("released") else "ready"
        if active:
            phase = "reading" if tasks and tasks[0].get("phase") == "prefill" else "generating"
        if loading:
            phase = "loading"
        if not d["metal"]["healthy"] or transport.get("stopped"):
            phase = "error"
        result.update(phase=phase, busy=bool(loading or active), actual=d["maximum_context_tokens"],
                      speed=d["metrics"].get("decode_tokens_per_second") if d["requests"]["completed"] else None,
                      memory=d["memory_actual"].get("current_bytes"), pressure=d.get("memory_pressure"))
        if tasks:
            task = tasks[0]
            result.update(prompt=task.get("prompt_tokens"), processed=task.get("prompt_processed"),
                          generated=task.get("generated_tokens"))
    else:
        d = e.call("api/status")
        loading = bool(d["models_loading"])
        active = bool(d["active_requests"] or d["waiting_requests"])
        actual = next((m.get("max_model_len") for m in e.call("v1/models")["data"] if m["id"]==e.MODEL), None)
        phase = "ready" if e.MODEL in d["loaded_models"] else "sleeping"
        result.update(phase="loading" if loading else "generating" if active else phase,
                      actual=actual, busy=loading or active, speed=d.get("avg_generation_tps") or None,
                      memory=d.get("model_memory_used"), pressure=pressure())
    if result.get("actual") != p["context"]:
        result["drift"] = True
    return result


def verify(engine, target, chosen=None):
    if engine == "off":
        check(not e.listening(), "The endpoint is still in use.")
        return
    e.verify(engine, chosen)
    m = next(x for x in e.call("v1/models")["data"] if x["id"] == e.MODEL)
    check(m.get("max_model_len") == target, "The server reported a different context limit.")


def launch(engine, chosen=None):
    check(not e.listening(), "Another server started on port 8000.")
    if engine == "splash":
        e.start_splash()
    elif engine == "omlx":
        e.start_omlx(chosen)


def guard_idle(engine):
    if engine in ENGINES:
        e.check_idle(engine)
        time.sleep(.35)
        check(e.owner() == engine, "Server changed during the operation.")
        e.check_idle(engine)


def commit(old, target, files, wanted, restart, refresh_live=False, version=None, old_version=None,
           repair=False, running=None):
    """Keep the old engine running for Pi-only changes and live oMLX updates."""
    changed = []
    stopping = False
    launching = False
    api_write = False
    version_written = False
    limits_changed = limits(files) != limits(wanted)
    try:
        guard_idle(old)
        if old != "off" and (restart or target != old):
            stopping = True
            e.stop(old)
        if version != old_version or repair:
            # Written while the engine is stopped, so a start that follows,
            # from the panel or from launchd, already serves this version.
            # Repairing a damaged file with the version already running needs
            # no stop: nothing about the live server changes.
            check(old == "off" or stopping or (repair and version == running),
                  "Stop the server before changing the model version.")
            e.save_version(version)
            version_written = version != old_version
            # The oMLX settings follow the selection even when the next engine
            # is Splash or nothing at all, so a start from the oMLX menu alone
            # cannot bring back the version the user just left.
            e.align_stopped(version)
        if target == "off" and (old != "off" or e.job() is not None or e.menu_pid()):
            e.shutdown()
        for path in (OM, MODELS, SETTINGS):
            if files[path] == wanted[path] and not (path == OM and refresh_live):
                continue
            check(read(path) == files[path], f"{path.name} changed elsewhere. Refresh first.")
            if path == OM and old == target == "omlx" and not restart:
                api_write = True
                update_live_omlx(limits(wanted))
            else:
                save(path, wanted[path])
                changed.append(path)
        if target != "off" and (target != old or restart):
            launching = True
            launch(target, version)
        if target != "off" and old == target == "omlx" and not restart and not limits_changed:
            if e.MODEL not in e.call("api/status")["loaded_models"]:
                e.call("v1/models/"+e.MODEL+"/load", True, 150)
        verify(target, limits(wanted)["max_context_window"], version if target != "off" else None)
        after = current()
        check(profile(after)==profile(wanted) and limits(after)==limits(wanted),
              "The saved limits did not match the selected settings.")
    except Exception as original:
        try:
            if launching:
                owner = e.owner()
                if owner == target:
                    guard_idle(owner)
                    e.stop(owner)
                elif owner == "off" and target == "splash":
                    e.remove_job()
            for path in reversed(changed):
                check(read(path) == wanted[path], "File changed externally.")
                save(path, files[path])
            if api_write and limits(current()) != limits(files):
                update_live_omlx(limits(files))
            if version_written:
                e.save_version(old_version)
                e.align_stopped(old_version)
            if stopping and e.owner() == "off":
                launch(old, old_version)
            verify(old, limits(files)["max_context_window"], old_version if old != "off" else None)
        except Exception:
            raise Problem("Recovery needs attention. Check the server and restore the previous settings.") from None
        reason = str(original) if isinstance(original, RuntimeError) else "The operation failed."
        raise RolledBack(reason + " Previous settings restored.") from None


def change(request):
    action = request["action"]
    check(action in ("apply","start","stop","restart","copyReasoning","reload"), "Unknown command.")
    with (e.BASE / "switch.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Problem("Another engine change is in progress.")
        state = inspect()
        check(not state["busy"], "Wait for the active request to finish.")
        old = state["engine"] if state["engine"] in ENGINES else "off"
        check(request["expectedEngine"] == state["engine"] and request["expected"] == state["profile"],
              "Settings changed elsewhere. Refresh before applying.")
        old_version = state["version"]
        check(request.get("expectedVersion", old_version) == old_version,
              "The model version changed elsewhere. Refresh before applying.")
        # With no readable selection, what the server runs is the version in
        # force; applying rewrites the file either way.
        repair = old_version is None
        effective_old = old_version or state.get("runningVersion") or "original"
        sessions = safe_chats()
        check(sessions is None or all(v[1] for v in sessions.values()),
              "A Qwen chat in bb is busy. Wait until it finishes.")
        if action == "copyReasoning":
            check(sessions and request.get("expectedLevels") == {tid:v[0] for tid,v in sessions.items()},
                  "The bb chats have changed. Refresh and review them first.")
            return {"warning":sync_bb(sessions,copy_effort=valid(state["profile"])["effort"])}
        if action == "reload":
            check(state.get("reloadPending") and sessions is not None, "Refresh bb status first.")
            warning = sync_bb(sessions)
            if not warning:
                save(STATE,dict(read(STATE,{}),reloadPending=False))
            return {"warning":warning}
        chosen = request["engine"]
        check(chosen in ENGINES, "Select a valid engine.")
        version = request.get("version", effective_old) if action in ("apply","start") else effective_old
        check(version in e.VERSIONS, "Select a supported model version.")
        check(version == effective_old or e.installed(version),
              "The files of that model version are missing.")
        target = {"stop":"off","start":chosen,"restart":old,
                  "apply":chosen if old!="off" else "off"}[action]
        if action == "restart":
            check(old != "off", "Start the server first.")
        if target in ENGINES:
            e.validate(target, version)
        files = current()
        check(profile(files)==state["profile"], "Settings changed. Refresh before applying.")
        wanted = configured(files,request["profile"]) if action in ("apply","start") else files
        # A different version means different weights: the engine always reloads,
        # Splash to Splash and oMLX to oMLX included. A live oMLX limits update
        # would otherwise leave the old weights in memory.
        version_change = version != effective_old or (old in ENGINES and state.get("runningVersion") != version)
        restart = (action == "restart" or (target in ENGINES and version_change) or
                   (old == target == "splash" and state.get("actual") != limits(wanted)["max_context_window"]))
        if state["phase"]=="standby":
            check(not e.job(), "Splash is starting. Wait for the service to be ready.")
        check(e.owner()==old, "The running engine changed. Refresh first.")
        PILOT.mkdir(mode=0o700, parents=True, exist_ok=True)
        changed = files!=wanted
        previous = None
        if changed or version != effective_old or (action in ("apply","start") and chosen!=state["preferred"]):
            previous = read(BACKUP, {})
            save(BACKUP, {"profile":state["profile"], "engine":state["preferred"], "version":effective_old})
        refresh_live = (old == target == "omlx" and not restart and
                        state.get("actual") != limits(wanted)["max_context_window"])
        try:
            commit(old,target,files,wanted,restart,refresh_live,version,effective_old,
                   repair=repair,running=state.get("runningVersion"))
        except RolledBack:
            # A failed change must not erase the user's last successful restore point.
            if previous is not None:
                save(BACKUP, previous)
            raise
        preferred = chosen if action in ("apply","start") else state["preferred"]
        limits_changed = (files[MODELS] != wanted[MODELS] or
                          files[SETTINGS].get("compaction") != wanted[SETTINGS].get("compaction"))
        retry = state.get("reloadPending",False) or limits_changed
        save(STATE, {"preferred":preferred, "reloadPending":retry})
        warning = ""
        if action in ("apply","start") and retry:
            warning = sync_bb(sessions)
            if not warning:
                save(STATE, {"preferred":preferred, "reloadPending":False})
        return {"warning":warning}


def main():
    try:
        cmd = sys.argv[1]
        if cmd == "snapshot":
            data = inspect()
        elif cmd == "bb":
            data = inspect_bb()
        elif cmd == "change":
            data = change(json.load(sys.stdin))
        else:
            raise Problem("Unknown command.")
        print(json.dumps({"ok": True,"data":data}, allow_nan=False))
    except Exception as exc:
        # Do not print file contents, request headers, subprocess output or tracebacks.
        if isinstance(exc, RuntimeError):
            msg = str(exc)
        elif isinstance(exc, (ValueError, KeyError, TypeError)):
            msg = "Could not read the local model settings. Check the Pi and oMLX files."
        elif isinstance(exc, (TimeoutError, ConnectionError, http.client.HTTPException)):
            msg = "The local server did not respond. Refresh after startup."
        else:
            msg = "Could not access the local server or its files. Check the engine logs."
        print(json.dumps({"ok":False,"error":msg}))


if __name__ == "__main__":
    main()
