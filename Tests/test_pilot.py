import contextlib
import copy
import json
import pathlib
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch, call

sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]/"Sources"))
import pilot as p

# The real reader, kept for the tests that patch inspect away.
INSPECT = p.inspect

K = 1024
SPEED = dict(context=64*K, response=8*K, keep=8*K, reserve=16*K, effort="high")
BALANCE = dict(context=128*K, response=16*K, keep=16*K, reserve=24*K, effort="high")
QUALITY = dict(context=128*K, response=24*K, keep=16*K, reserve=32*K, effort="high")

class SettingsTests(unittest.TestCase):
    def setUp(self):
        self.context = contextlib.ExitStack()
        self.addCleanup(self.context.close)
        root = pathlib.Path(self.context.enter_context(tempfile.TemporaryDirectory()))
        self.files = [root/n for n in ("models.json","settings.json","model_settings.json")]
        self.context.enter_context(patch.multiple(p,MODELS=self.files[0],SETTINGS=self.files[1],OM=self.files[2],
             PILOT=root,STATE=root/"preferences.json",BACKUP=root/"previous.json"))
        self.context.enter_context(patch.object(p.e,"BASE",root))
        self.mocks = {}
        for obj,names in [(p,"safe_chats inspect sync_bb launch verify guard_idle"),
                          (p.e,"owner validate stop job menu_pid listening shutdown check_idle running_version align_omlx align_stopped")]:
            for key in names.split():
                self.mocks[key]=self.context.enter_context(patch.object(obj,key))
        self.version="original"
        self.context.enter_context(patch.object(p.e,"version",side_effect=lambda:self.version))
        self.context.enter_context(patch.object(p.e,"save_version",side_effect=lambda v:setattr(self,"version",v)))
        self.context.enter_context(patch.object(p.e,"installed",return_value=True))
        p.e.running_version.side_effect=lambda:self.state.get("runningVersion")
        p.e.listening.return_value=False
        p.e.menu_pid.return_value=None
        p.e.job.return_value=None
        p.safe_chats.return_value={}
        p.sync_bb.return_value=""
        p.e.owner.return_value="splash"
        self.context.enter_context(patch.object(p.time,'sleep'))
        self.initial={
          p.MODELS:{"providers":{p.PROVIDER:{"baseUrl":"http://127.0.0.1:8000/v1","apiKey":"fake-private-value",
              "models":[{"id":p.e.MODEL,"maxTokens":16*K,"contextWindow":128*K},{"id":"other","contextWindow":1}]}}},
          p.SETTINGS:{"defaultProvider":p.PROVIDER,"defaultModel":p.e.MODEL,"defaultThinkingLevel":"high",
                      "compaction":{"enabled":True,"modelOverrides":{p.MODEL:{"reserveTokens":24*K,"keepRecentTokens":16*K},"other":{"keepRecentTokens":100}}}},
          p.OM:{"version":3,"models":{p.e.MODEL:{"max_tokens":16*K,"max_context_window":128*K,"mtp_enabled":True}}}}
        for path,value in self.initial.items(): p.save(path,value)
        self.state=dict(engine="splash",preferred="splash",busy=False,phase="ready",profile=BALANCE,actual=128*K,
                        version="original",runningVersion="original",available=list(p.e.VERSIONS),previousVersion=None)
        p.inspect.side_effect=lambda:dict(self.state,version=self.version)

    def change(self,profile=SPEED,engine="splash",action="apply",**extra):
        return p.change(dict(profile=profile,expected=BALANCE,engine=engine,action=action,
                             expectedEngine=self.state["engine"],**extra))

    def test_profile_round_trip(self):
        for x in (SPEED,BALANCE,QUALITY,dict(BALANCE, effort="off")):
            files=p.configured(self.initial,x)
            self.assertEqual(p.profile(files),x)
            self.assertEqual(p.limits(files),dict(max_tokens=x["response"],max_context_window=x["context"]))
            self.assertEqual(p.configured(files,BALANCE), self.initial)
        self.assertEqual(self.initial,p.current())

    def test_limits(self):
        for overrides in [dict(context=32000),dict(reserve=16*K),dict(effort="medium"),dict(context=2**21),dict(keep=-1),dict(response=True)]:
            with self.assertRaises(p.Problem):self.change(dict(BALANCE,**overrides))
        self.assertEqual(self.initial,p.current())
        p.e.stop.assert_not_called()

    def test_backup_and_restore(self):
        self.change()
        p.e.stop.assert_called_once_with("splash")
        p.launch.assert_called_once_with("splash","original")
        self.assertEqual(p.profile(p.current()),SPEED)
        back=p.read(p.BACKUP)
        self.assertEqual(back["profile"],BALANCE)
        self.assertNotIn("fake-private-value",p.BACKUP.read_text())
        self.assertEqual(p.BACKUP.stat().st_mode & 0o777,0o600)
        self.state.update(profile=SPEED,actual=64*K)
        p.change(dict(profile=back["profile"],expected=SPEED,engine=back["engine"],action="apply",expectedEngine="splash"))
        self.assertEqual(self.initial,p.current())

    def test_response_change_reloads_only_limits(self):
        self.change(QUALITY)
        p.e.stop.assert_not_called()
        p.launch.assert_not_called()
        self.assertEqual(p.profile(p.current()),QUALITY)
        p.sync_bb.assert_called_once_with({})

    def test_changing_pi_default_alone_leaves_bb_alone(self):
        p.safe_chats.return_value={"a":("low",True),"b":("high",True)}
        self.change(dict(BALANCE,effort="off"))
        self.assertEqual(p.profile(p.current())["effort"],"off")
        p.sync_bb.assert_not_called()
        p.e.stop.assert_not_called()

    def test_cannot_copy_levels_based_on_stale_or_implicit_permission(self):
        p.safe_chats.return_value={"a":("low",True)}
        with self.assertRaises(p.Problem): self.change(action="copyReasoning")
        with self.assertRaises(p.Problem): self.change(action="sync")
        req = dict(action="copyReasoning", expected=BALANCE, expectedEngine="splash")
        with self.assertRaises(p.Problem): p.change(dict(req,expectedLevels={"other":"low"}))
        p.sync_bb.assert_not_called()
        p.change(dict(req,expectedLevels={"a":"low"}))
        p.sync_bb.assert_called_once_with({"a":("low",True)},copy_effort="high")
        self.assertEqual(self.initial,p.current())

    def test_reload_failure_can_be_retried_without_changing_levels(self):
        p.safe_chats.return_value=None
        p.sync_bb.return_value="Retry"
        self.assertEqual(self.change()["warning"],"Retry")
        self.assertTrue(p.read(p.STATE)["reloadPending"])
        self.state.update(profile=SPEED,actual=64*K,reloadPending=True)
        p.safe_chats.return_value={"a":("xhigh",True)}
        p.sync_bb.return_value=""
        p.change(dict(action="reload",expected=SPEED,expectedEngine="splash"))
        p.sync_bb.assert_called_with({"a":("xhigh",True)})
        self.assertFalse(p.read(p.STATE)["reloadPending"])

    def test_no_cutoff(self):
        self.state["busy"]=True
        for action in ["stop","restart","apply","start","reload","copyReasoning"]:
            with self.assertRaises(p.Problem):self.change(action=action)
        self.state["busy"]=False
        p.safe_chats.return_value={"a":("low",False)}
        with self.assertRaises(p.Problem):self.change()
        p.safe_chats.return_value={}
        p.guard_idle.side_effect=p.Problem("busy")
        with self.assertRaises(p.Problem):self.change()
        self.assertEqual(self.initial,p.current())
        p.e.stop.assert_not_called()

    def test_recover_failed_launch(self):
        p.launch.side_effect=[RuntimeError("Failed"),None]
        p.e.owner.side_effect=["splash","off","off"]
        with self.assertRaisesRegex(p.Problem,"Previous settings restored"):
            self.change(SPEED,engine="omlx")
        self.assertEqual(p.current(),self.initial)
        self.assertEqual([a.args[0] for a in p.launch.call_args_list],["omlx","splash"])
        p.sync_bb.assert_not_called()

    def test_failed_change_retains_older_restore_point(self):
        previous = {"profile":QUALITY,"engine":"omlx"}
        p.save(p.BACKUP,previous)
        p.guard_idle.side_effect=p.Problem("busy")
        with self.assertRaises(p.RolledBack):
            self.change()
        self.assertEqual(p.read(p.BACKUP),previous)
        self.assertEqual(self.initial,p.current())

    def test_live_drift_is_repaired_without_file_edits_or_reload(self):
        self.state.update(engine="omlx",preferred="omlx",actual=64*K)
        p.e.owner.return_value="omlx"
        with patch.object(p,"update_live_omlx") as put, patch.object(p.e,"call",return_value={"loaded_models":[p.e.MODEL]}):
            self.change(BALANCE,engine="omlx")
            put.assert_called_once_with(p.limits(self.initial))
        self.assertEqual(self.initial,p.current())
        p.launch.assert_not_called()
        p.e.stop.assert_not_called()

    def test_server_off_stays_off(self):
        self.state.update(engine="off",phase="stopped")
        p.e.owner.return_value="off"
        self.change(SPEED,engine="omlx")
        p.launch.assert_not_called()
        self.assertEqual("omlx",p.read(p.STATE)["preferred"])

    def test_live_omlx(self):
        self.state.update(engine="omlx",preferred="omlx")
        p.e.owner.return_value="omlx"
        def put(v):
            x=p.read(p.OM)
            x["models"][p.e.MODEL].update(v)
            p.save(p.OM,x)
        with patch.object(p,"update_live_omlx",side_effect=put), patch.object(p.e,"call",return_value={"loaded_models":[p.e.MODEL]}):
            self.change(SPEED,engine="omlx")
        self.assertEqual(p.profile(p.current()),SPEED)
        p.launch.assert_not_called()
        p.e.stop.assert_not_called()

    def test_unrelated_pi_model_and_active_chats_excluded(self):
        def mockbb(*args):
            if args[0]=="list":
                return [dict(id=n,providerId=kind,status=st) for n,kind,st in
                    [("one","pi","active"),("two","pi","idle"),("three","codex","idle"),("four","claude-code","idle")]]
            self.assertIn(args[1],["one","two"])
            return dict(thread=dict(status="idle"),executionOptions=dict(model=p.MODEL if args[1]=="one" else "unrelated",reasoningLevel="high"))
        with patch.object(p,"bb",side_effect=mockbb):
            self.assertEqual(p.chats(),{"one":("high",False)})

    def test_foreign_or_stale_profile(self):
        self.state.update(profile=SPEED)
        with self.assertRaises(p.Problem):self.change()
        self.assertEqual(self.initial,p.current())
        p.e.stop.assert_not_called()

class VersionTests(SettingsTests):
    """C2-C9 and C13-C16: the selected version, what actually runs and the rollback."""

    def switch(self,version="uncensored",engine="splash",profile=BALANCE,**extra):
        return self.change(profile,engine=engine,version=version,**extra)

    def test_version_change_restarts_the_same_engine(self):
        for engine in ("splash","omlx"):
            with self.subTest(engine=engine):
                self.setUp()
                self.state.update(engine=engine,preferred=engine)
                p.e.owner.return_value=engine
                self.switch(engine=engine)
                self.assertEqual(self.version,"uncensored")
                p.e.stop.assert_called_once_with(engine)
                p.launch.assert_called_once_with(engine,"uncensored")
                # The limits are untouched, so only the version forced the reload.
                self.assertEqual(self.initial,p.current())

    def test_unchanged_version_keeps_the_old_behaviour(self):
        self.change(QUALITY)
        p.e.stop.assert_not_called()
        p.launch.assert_not_called()
        self.assertEqual(self.version,"original")
        self.assertEqual(p.profile(p.current()),QUALITY)

    def test_version_is_written_while_the_engine_is_stopped(self):
        order=[]
        p.e.stop.side_effect=lambda *a:order.append("stop")
        p.e.save_version.side_effect=lambda v:(order.append("version"),setattr(self,"version",v))
        p.launch.side_effect=lambda *a:order.append("launch")
        self.switch()
        self.assertEqual(order,["stop","version","launch"])

    def test_missing_files_block_the_switch(self):
        p.e.installed.return_value=False
        with self.assertRaisesRegex(p.Problem,"files of that model version are missing"):
            self.switch()
        self.assertEqual(self.version,"original")
        p.e.stop.assert_not_called()

    def test_stale_version_is_refused(self):
        self.version="uncensored"
        self.state.update(runningVersion="uncensored")
        with self.assertRaisesRegex(p.Problem,"version changed elsewhere"):
            self.switch("original",expectedVersion="original")
        self.assertEqual(self.version,"uncensored")

    def test_failed_start_restores_engine_version_and_limits(self):
        p.launch.side_effect=[RuntimeError("Failed"),None]
        # The failed start left the port free, as a crashed Splash does.
        p.e.owner.side_effect=["splash","off","off"]
        with self.assertRaisesRegex(p.Problem,"Previous settings restored"):
            self.switch(profile=SPEED)
        self.assertEqual(self.version,"original")
        self.assertEqual(p.current(),self.initial)
        self.assertEqual([a.args for a in p.launch.call_args_list],[("splash","uncensored"),("splash","original")])

    def test_failure_before_the_stop_leaves_everything_alone(self):
        p.guard_idle.side_effect=p.Problem("busy")
        with self.assertRaises(p.RolledBack):
            self.switch()
        self.assertEqual(self.version,"original")
        p.e.save_version.assert_not_called()
        self.assertEqual(p.current(),self.initial)

    def test_failed_verification_restores_the_version(self):
        p.verify.side_effect=[RuntimeError("wrong model version"),None]
        with self.assertRaises(p.RolledBack):
            self.switch()
        self.assertEqual(self.version,"original")
        self.assertEqual(p.verify.call_args.args[2],"original")

    def test_restore_point_keeps_the_version(self):
        self.switch()
        self.assertEqual(p.read(p.BACKUP)["version"],"original")
        self.state.update(runningVersion="uncensored")
        p.change(dict(profile=BALANCE,expected=BALANCE,engine="splash",action="apply",
                      expectedEngine="splash",version="original",expectedVersion="uncensored"))
        self.assertEqual(self.version,"original")

    def test_the_rollback_points_omlx_back_at_the_old_version(self):
        # C21: the settings follow the version the panel restored.
        p.launch.side_effect=[RuntimeError("Failed"),None]
        p.e.owner.side_effect=["splash","off","off"]
        with self.assertRaises(p.RolledBack):
            self.switch()
        self.assertEqual([a.args for a in p.e.align_stopped.call_args_list],[("uncensored",),("original",)])

    def test_a_restore_point_without_a_version_is_read_and_changes_nothing(self):
        p.save(p.BACKUP,{"profile":QUALITY,"engine":"omlx"})
        state=p.inspect()
        self.assertIsNone(state["previousVersion"])
        self.change(QUALITY)
        self.assertEqual(self.version,"original")

    def test_a_busy_chat_blocks_the_switch(self):
        p.safe_chats.return_value={"a":("low",False)}
        with self.assertRaises(p.Problem):
            self.switch()
        self.assertEqual(self.version,"original")
        p.e.stop.assert_not_called()
        self.state["busy"]=True
        p.safe_chats.return_value={}
        with self.assertRaises(p.Problem):
            self.switch()
        p.e.stop.assert_not_called()

    def test_a_running_other_version_is_reloaded_even_without_an_edit(self):
        self.state.update(engine="omlx",preferred="omlx",runningVersion="uncensored")
        p.e.owner.return_value="omlx"
        with patch.object(p,"update_live_omlx") as live:
            self.change(BALANCE,engine="omlx",version="original")
        live.assert_not_called()
        p.e.stop.assert_called_once_with("omlx")
        p.launch.assert_called_once_with("omlx","original")



    def test_a_damaged_version_file_is_reported_not_raised(self):
        # C16: a file the panel cannot read must not leave the panel unusable.
        with patch.object(p.e,"version",side_effect=RuntimeError("Could not read the selected model version.")), \
             patch.object(p.e,"status",return_value="off"):
            state=INSPECT()
        self.assertIsNone(state["version"])
        self.assertRegex(state["versionError"],"model version")
        self.assertEqual(state["available"],list(p.e.VERSIONS))

    def test_applying_repairs_a_damaged_version_file(self):
        # The running version is the one in force, so writing it back needs no stop.
        self.version=None
        self.state.update(versionError="Could not read the selected model version.",runningVersion="uncensored")
        self.switch("uncensored",expectedVersion=None)
        self.assertEqual(self.version,"uncensored")
        p.e.stop.assert_not_called()
        p.launch.assert_not_called()

class EngineVersionTests(unittest.TestCase):
    """C2, C7, C13, C15, C16 in engine.py: the version file and the oMLX settings."""

    def setUp(self):
        self.context=contextlib.ExitStack()
        self.addCleanup(self.context.close)
        root=pathlib.Path(self.context.enter_context(tempfile.TemporaryDirectory()))
        self.omlx=root/"omlx"
        self.omlx.mkdir()
        self.context.enter_context(patch.multiple(p.e,BASE=root,OMLX=self.omlx,VERSION_FILE=root/"version.json"))
        self.settings=self.omlx/"settings.json"
        self.secret="fake-private-value"
        self.settings.write_text(json.dumps({"server":{"port":8000},"auth":{"api_key":self.secret},
            "model":{"model_dirs":[str(self.omlx/"models")],"model_dir":str(self.omlx/"models")},
            "cache":{"enabled":True,"ssd_cache_dir":None}},indent=2))
        self.settings.chmod(0o600)
        self.context.enter_context(patch.object(p.e,"listening",return_value=False))
        self.context.enter_context(patch.object(p.e,"menu_pid",return_value=None))

    def dirs(self):
        return json.loads(self.settings.read_text())["model"]["model_dirs"]

    def write_dirs(self, folders):
        data = json.loads(self.settings.read_text())
        data["model"]["model_dirs"] = folders
        self.settings.write_text(json.dumps(data, indent=2))

    def test_no_file_means_the_original(self):
        self.assertEqual(p.e.version(),"original")

    def test_round_trip_and_permissions(self):
        p.e.save_version("uncensored")
        self.assertEqual(p.e.version(),"uncensored")
        self.assertEqual(p.e.VERSION_FILE.stat().st_mode & 0o777,0o600)
        p.e.save_version("original")
        self.assertEqual(p.e.version(),"original")
        with self.assertRaises(RuntimeError): p.e.save_version("other")

    def test_a_damaged_file_explains_itself(self):
        for text in ("{not json","{}",'{"version":"other"}','[]'):
            p.e.VERSION_FILE.write_text(text)
            with self.assertRaisesRegex(RuntimeError,"model version"): p.e.version()

    def test_only_the_folders_change_and_the_key_is_kept(self):
        before=json.loads(self.settings.read_text())
        self.assertTrue(p.e.align_omlx("uncensored"))
        after=json.loads(self.settings.read_text())
        self.assertEqual(after["model"]["model_dirs"],[str(self.omlx/"models-uncensored")])
        self.assertEqual(after["model"]["model_dir"],str(self.omlx/"models-uncensored"))
        self.assertEqual(after["cache"]["ssd_cache_dir"],str(self.omlx/"cache-uncensored"))
        self.assertEqual(after["auth"]["api_key"],self.secret)
        changed={k for k in after if after[k]!=before.get(k)}
        self.assertEqual(changed,{"model","cache"})
        self.assertEqual(self.settings.stat().st_mode & 0o777,0o600)

    def test_one_backup_is_kept_with_the_same_mode(self):
        backup=self.settings.with_name("settings.json.pilot-backup")
        original=self.settings.read_bytes()
        p.e.align_omlx("uncensored")
        self.assertEqual(backup.read_bytes(),original)
        self.assertEqual(backup.stat().st_mode & 0o777,0o600)
        p.e.align_omlx("original")
        # Only the latest copy is kept, and it is the file as it was.
        self.assertEqual(json.loads(backup.read_text())["model"]["model_dirs"],[str(self.omlx/"models-uncensored")])
        self.assertEqual(len(list(self.omlx.glob("settings.json*"))),2)

    def test_an_aligned_file_is_not_rewritten(self):
        self.assertTrue(p.e.align_omlx("uncensored"))
        stamp=self.settings.stat().st_mtime_ns
        self.assertFalse(p.e.align_omlx("uncensored"))
        self.assertEqual(self.settings.stat().st_mtime_ns,stamp)

    def test_a_running_omlx_is_never_written_under(self):
        with patch.object(p.e,"listening",return_value=True):
            with self.assertRaisesRegex(RuntimeError,"Stop oMLX"): p.e.align_omlx("uncensored")
        self.assertFalse(self.settings.with_name("settings.json.pilot-backup").exists())

    def test_the_menu_app_may_stay_open(self):
        # C19: 'omlx stop' leaves the menu app running. It holds no settings
        # of its own while the server is stopped, so it must not block a switch.
        with patch.object(p.e,"menu_pid",return_value=321):
            self.assertTrue(p.e.align_omlx("uncensored"))
        self.assertEqual(json.loads(self.settings.read_text())["model"]["model_dir"],
                         str(self.omlx/"models-uncensored"))

    def test_an_aligned_file_asks_for_no_stop(self):
        # Restarting the same version writes nothing, so a live server and an
        # open menu are both fine.
        p.e.align_omlx("uncensored")
        with patch.object(p.e,"listening",return_value=True), patch.object(p.e,"menu_pid",return_value=321):
            self.assertFalse(p.e.align_omlx("uncensored"))

    def test_the_original_leaves_the_users_cache_setting_alone(self):
        # C7: the original version is not ours to configure.
        before=self.settings.read_bytes()
        self.assertFalse(p.e.align_omlx("original"))
        self.assertEqual(self.settings.read_bytes(),before)
        self.assertFalse(self.settings.with_name("settings.json.pilot-backup").exists())

    def test_a_switch_and_back_restores_the_cache_setting_exactly(self):
        for value in (None,str(self.omlx/"my-own-cache")):
            with self.subTest(cache=value):
                data=json.loads(self.settings.read_text())
                data["cache"]["ssd_cache_dir"]=value
                self.settings.write_text(json.dumps(data,indent=2))
                before=json.loads(self.settings.read_text())
                self.assertTrue(p.e.align_omlx("uncensored"))
                self.assertEqual(json.loads(self.settings.read_text())["cache"]["ssd_cache_dir"],
                                 str(self.omlx/"cache-uncensored"))
                self.assertTrue(p.e.align_omlx("original"))
                self.assertEqual(json.loads(self.settings.read_text()),before)

    def test_a_failed_start_brings_back_the_version_omlx_was_serving(self):
        # C8: recovery restores what was running, not what the user selected.
        p.e.save_version("original")
        done=[]
        with contextlib.ExitStack() as stack:
            for name in ("validate","check_idle","stop","remove_job","wait_for","job"):
                stack.enter_context(patch.object(p.e,name,return_value=None))
            stack.enter_context(patch.object(p.e,"owner",return_value="omlx"))
            stack.enter_context(patch.object(p.e,"running_version",return_value="uncensored"))
            stack.enter_context(patch.object(p.e,"start_splash",side_effect=RuntimeError("Splash did not start.")))
            stack.enter_context(patch.object(p.e,"start_omlx",side_effect=lambda v=None:done.append(("start",v))))
            stack.enter_context(patch.object(p.e,"verify",side_effect=lambda k,v=None:done.append(("verify",k,v))))
            stack.enter_context(patch.object(p.e.time,"sleep"))
            with self.assertRaisesRegex(RuntimeError,"oMLX was restored"):
                p.e.switch("splash")
        self.assertEqual(done,[("start","uncensored"),("verify","omlx","uncensored")])

    def test_other_folders_and_their_order_survive(self):
        # C20: only our own entry moves; the rest of the list is the user's.
        self.write_dirs(["/Volumes/Fast/models", str(self.omlx/"models"), "/Users/me/shared-models"])
        self.assertTrue(p.e.align_omlx("uncensored"))
        self.assertEqual(self.dirs(),
                         ["/Volumes/Fast/models", str(self.omlx/"models-uncensored"), "/Users/me/shared-models"])
        self.assertTrue(p.e.align_omlx("original"))
        self.assertEqual(self.dirs(),
                         ["/Volumes/Fast/models", str(self.omlx/"models"), "/Users/me/shared-models"])

    def test_both_of_our_folders_collapse_into_one(self):
        self.write_dirs([str(self.omlx/"models"), "/Volumes/Fast/models", str(self.omlx/"models-uncensored")])
        self.assertTrue(p.e.align_omlx("uncensored"))
        self.assertEqual(self.dirs(), [str(self.omlx/"models-uncensored"), "/Volumes/Fast/models"])

    def test_without_our_folder_it_is_added_first(self):
        self.write_dirs(["/Volumes/Fast/models"])
        self.assertTrue(p.e.align_omlx("uncensored"))
        self.assertEqual(self.dirs(), [str(self.omlx/"models-uncensored"), "/Volumes/Fast/models"])

    def test_a_foreign_default_folder_is_left_alone(self):
        data = json.loads(self.settings.read_text())
        data["model"]["model_dir"] = "/Volumes/Fast/models"
        self.settings.write_text(json.dumps(data, indent=2))
        self.assertTrue(p.e.align_omlx("uncensored"))
        after = json.loads(self.settings.read_text())["model"]
        self.assertEqual(after["model_dir"], "/Volumes/Fast/models")
        self.assertEqual(after["model_dirs"], [str(self.omlx/"models-uncensored")])

    def test_an_empty_default_folder_is_filled_in(self):
        data = json.loads(self.settings.read_text())
        data["model"]["model_dir"] = ""
        self.settings.write_text(json.dumps(data, indent=2))
        p.e.align_omlx("uncensored")
        self.assertEqual(json.loads(self.settings.read_text())["model"]["model_dir"],
                         str(self.omlx/"models-uncensored"))

    def test_there_and_back_gives_the_same_bytes(self):
        # The file is written the way oMLX writes it: json.dumps(indent=2).
        before = self.settings.read_bytes()
        self.assertTrue(p.e.align_omlx("uncensored"))
        self.assertNotEqual(self.settings.read_bytes(), before)
        self.assertTrue(p.e.align_omlx("original"))
        self.assertEqual(self.settings.read_bytes(), before)

    def test_a_switch_to_splash_still_points_omlx_at_the_version(self):
        # C21: the settings must not keep the version the user just left.
        p.e.save_version("uncensored")
        with contextlib.ExitStack() as stack:
            for name in ("validate", "check_idle", "stop", "remove_job", "wait_for", "start_splash", "verify"):
                stack.enter_context(patch.object(p.e, name, return_value=None))
            stack.enter_context(patch.object(p.e, "owner", return_value="off"))
            stack.enter_context(patch.object(p.e, "job", return_value=None))
            stack.enter_context(patch.object(p.e, "running_version", return_value=None))
            p.e.switch("splash")
        self.assertEqual(self.dirs(), [str(self.omlx/"models-uncensored")])

    def test_stopping_everything_still_points_omlx_at_the_version(self):
        p.e.save_version("uncensored")
        with contextlib.ExitStack() as stack:
            for name in ("check_idle", "stop", "shutdown", "wait_for"):
                stack.enter_context(patch.object(p.e, name, return_value=None))
            stack.enter_context(patch.object(p.e, "owner", return_value="omlx"))
            stack.enter_context(patch.object(p.e, "job", return_value=None))
            stack.enter_context(patch.object(p.e, "running_version", return_value="uncensored"))
            stack.enter_context(patch.object(p.e.time, "sleep"))
            p.e.switch("off")
        self.assertEqual(self.dirs(), [str(self.omlx/"models-uncensored")])

    def test_nothing_is_written_while_a_server_listens(self):
        p.e.save_version("uncensored")
        with patch.object(p.e, "listening", return_value=True):
            self.assertFalse(p.e.align_stopped("uncensored"))
        self.assertEqual(self.dirs(), [str(self.omlx/"models")])

    def test_the_command_reports_unknown_for_a_foreign_folder(self):
        # C3: a running server whose folder we cannot name.
        for state, live, want in (("splash", None, "splash unknown"), ("omlx", None, "omlx unknown"),
                                  ("omlx", "uncensored", "omlx uncensored"), ("off", None, "off original"),
                                  ("standby", None, "standby original")):
            with self.subTest(state=state, live=live):
                with patch.object(p.e, "status", return_value=state), \
                     patch.object(p.e, "running_version", return_value=live):
                    self.assertEqual(p.e.status_line(), want)

    def test_an_interrupted_switch_is_repaired_on_the_next_start(self):
        # The version file was written, then the panel died before the start.
        p.e.save_version("uncensored")
        self.assertEqual(json.loads(self.settings.read_text())["model"]["model_dirs"],[str(self.omlx/"models")])
        with patch.object(p.e,"run") as run, patch.object(p.e,"wait_for"), patch.object(p.e,"owner",return_value="omlx"), \
             patch.object(p.e,"call",return_value={"loaded_models":[p.e.MODEL],"models_loading":0}):
            run.return_value.returncode=0
            p.e.start_omlx()
        self.assertEqual(json.loads(self.settings.read_text())["model"]["model_dirs"],[str(self.omlx/"models-uncensored")])

    def test_the_command_line_start_follows_the_selected_version(self):
        p.e.save_version("uncensored")
        with patch.object(p.e,"align_omlx") as align, patch.object(p.e,"run") as run, patch.object(p.e,"wait_for"), \
             patch.object(p.e,"owner",return_value="omlx"), patch.object(p.e,"call",return_value={"loaded_models":[p.e.MODEL],"models_loading":0}):
            run.return_value.returncode=0
            p.e.start_omlx()
        align.assert_called_once_with("uncensored")

    def test_the_running_version_comes_from_the_server(self):
        folder=str(p.e.models_root("uncensored")/p.e.MODEL)
        with patch.object(p.e,"owner",return_value="omlx"), \
             patch.object(p.e,"call",return_value={"models":[{"id":p.e.MODEL,"model_path":folder}]}):
            self.assertEqual(p.e.running_version(),"uncensored")
        with patch.object(p.e,"owner",return_value="omlx"), \
             patch.object(p.e,"call",return_value={"models":[{"id":p.e.MODEL,"model_path":"/elsewhere/Qwen"}]}):
            self.assertIsNone(p.e.running_version())
        with patch.object(p.e,"owner",return_value="off"):
            self.assertIsNone(p.e.running_version())


class SplashProcessTests(unittest.TestCase):
    """C18: the version a live Splash serves, read from its real arguments."""

    def setUp(self):
        self.context=contextlib.ExitStack()
        self.addCleanup(self.context.close)
        root=pathlib.Path(self.context.enter_context(tempfile.TemporaryDirectory())).resolve()
        # 'Application Support' holds a space, and so does a Splash work folder.
        base=root/"Qwen Switch"
        self.context.enter_context(patch.multiple(p.e,BASE=base,OMLX=root/"omlx",VERSION_FILE=base/"version.json"))
        shard="model-00001-of-00007.safetensors"
        self.model=p.e.target("uncensored")
        self.model.mkdir(parents=True)
        (self.model/shard).write_bytes(b"")
        # The launcher hands the server a prepared folder of links, not the model folder.
        self.resolved=base/"store/.resolved/7f3a 2b10"
        (self.resolved/"target").mkdir(parents=True)
        (self.resolved/"target"/shard).symlink_to(self.model/shard)

    def spawn(self,*args):
        child=subprocess.Popen([sys.executable,"-c","import time; time.sleep(60)",*args],
                               stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        self.addCleanup(child.wait)
        self.addCleanup(child.kill)
        return child.pid

    def test_every_argument_comes_back_whole(self):
        pid=self.spawn("--model-dir",str(self.model),"--host","127.0.0.1")
        self.assertEqual(p.e.proc_args(pid)[-4:],["--model-dir",str(self.model),"--host","127.0.0.1"])

    def test_a_finished_process_has_no_arguments(self):
        child=subprocess.Popen([sys.executable,"-c",""])
        child.wait()
        self.assertIsNone(p.e.proc_args(child.pid))

    def test_the_version_is_read_through_the_folder_of_links(self):
        pid=self.spawn("serve","--model-dir",str(self.resolved),"--port","8000")
        with patch.object(p.e,"owner",return_value="splash"), patch.object(p.e,"job",return_value=pid):
            self.assertEqual(p.e.running_version(),"uncensored")

    def test_the_model_folder_is_recognised_as_well(self):
        pid=self.spawn("serve","--model-dir",str(self.model),"--offline")
        with patch.object(p.e,"owner",return_value="splash"), patch.object(p.e,"job",return_value=pid):
            self.assertEqual(p.e.running_version(),"uncensored")

    def test_an_unknown_folder_is_not_guessed(self):
        pid=self.spawn("serve","--model-dir","/elsewhere/Qwen Switch/models/"+p.e.MODEL)
        with patch.object(p.e,"owner",return_value="splash"), patch.object(p.e,"job",return_value=pid):
            self.assertIsNone(p.e.running_version())


class BBTests(unittest.TestCase):
    def setUp(self):
        self.targets={"one":("none",True),"two":("low",True),"three":("high",True),"four":("xhigh",True)}
        self.context=contextlib.ExitStack()
        self.addCleanup(self.context.close)
        self.context.enter_context(patch.object(p,"chats",side_effect=lambda:dict(self.targets)))
        self.calls=self.context.enter_context(patch.object(p,"bb",side_effect=self.fake_bb))

    def fake_bb(self,command,tid,*args):
        level,idle=self.targets[tid]
        if command=="show":
            return dict(thread=dict(status="idle" if idle else "active"),
                        executionOptions=dict(model=p.MODEL,reasoningLevel=level))
        self.assertTrue(idle)
        if command=="update":
            self.assertEqual(args[0],"--reasoning-level")
            self.targets[tid]=(args[1],True)
        else:
            self.assertEqual(command,"stop")

    def test_limits_do_not_normalize_chat_levels(self):
        before=dict(self.targets)
        self.assertEqual(p.sync_bb(before),"")
        self.assertEqual(before,self.targets)
        self.assertEqual(self.calls.call_args_list,[op for tid in before for op in (call("show",tid),call("stop",tid))])

    def test_busy_or_manually_edited_chat_is_skipped(self):
        before=dict(self.targets)
        self.targets["one"]=("high",True)
        self.targets["two"]=("low",False)
        self.assertTrue(p.sync_bb(before))
        self.assertEqual([x.args for x in self.calls.call_args_list if x.args[0]=="stop"],
                         [("stop","three"),("stop","four")])

    def test_explicit_copy_is_one_time_and_off_maps_to_none(self):
        self.assertEqual(p.sync_bb(dict(self.targets),copy_effort="off"),"")
        self.assertEqual(set(self.targets.values()),{("none",True)})
        self.assertFalse(any(x.args[0]=="stop" for x in self.calls.call_args_list))
        self.targets["two"]=("low",True)
        self.assertEqual(p.sync_bb(dict(self.targets)),"")
        self.assertEqual(self.targets["two"],("low",True))

if __name__=="__main__":
    unittest.main()
