"""Run install.py on a temporary project with a temporary home. The real home folder stays untouched."""
import fcntl
import os
import pathlib
import plistlib
import pwd
import shutil
import stat
import subprocess
import tempfile
import unittest
from unittest.mock import patch

ROOT = pathlib.Path(__file__).resolve().parents[1]
# From the user database: the HOME variable does not change it.
REAL_HOME = pathlib.Path(pwd.getpwuid(os.getuid()).pw_dir)
APP = "qwe-qwe pilot.app"
ID = "local.qwe-qwe-pilot.panel"

# Runs install.py, but the last step fails: the signature check of the installed app.
# It prints what is in place at that moment, so a test can tell a late failure from an early one.
FAIL_LATE = """
import pathlib, runpy, subprocess, sys
run = subprocess.run
def fail_late(args, **options):
    app = pathlib.Path(args[-1])
    if args[0] == "/usr/bin/codesign" and app.parent == pathlib.Path.home()/"Applications":
        command = pathlib.Path.home()/"Library/Application Support/Qwen Switch/qwen-switch"
        print("in place:", (app/"Contents/Resources/engine.py").read_text(), command.read_text(), flush=True)
        raise subprocess.CalledProcessError(1, args)
    return run(args, **options)
subprocess.run = fail_late
runpy.run_path(sys.argv[1], run_name="__main__")
"""

def bundle(path, engine, identifier=ID):
    """The smallest app that codesign accepts. The text of engine.py tells two copies apart."""
    for folder in ("MacOS","Resources"):
        (path/"Contents"/folder).mkdir(parents=True)
    (path/"Contents/Info.plist").write_bytes(plistlib.dumps(dict(
        CFBundleIdentifier=identifier,CFBundleExecutable="stub",CFBundlePackageType="APPL")))
    (path/"Contents/MacOS/stub").write_text("#!/bin/sh\n")
    (path/"Contents/MacOS/stub").chmod(0o755)
    (path/"Contents/Resources/engine.py").write_text(engine)
    subprocess.run(["/usr/bin/codesign","--force","--sign","-",path],check=True,stderr=subprocess.DEVNULL)

def tree(folder):
    """Every path below the folder with its mode and content."""
    return {str(p.relative_to(folder)):(p.lstat().st_mode, os.readlink(p) if p.is_symlink() else
                                        p.read_bytes() if p.is_file() else None) for p in folder.rglob("*")}

def mode(path):
    return stat.S_IMODE(path.stat().st_mode)

class InstallTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # One project for all tests: Swift fills its module cache once, in about 20 seconds.
        temporary = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temporary.cleanup)
        cls.project = pathlib.Path(temporary.name)/"project"
        bundle(cls.project/"build"/APP,"new")
        shutil.copy(ROOT/"install.py",cls.project)

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.home = pathlib.Path(temporary.name)
        self.apps = self.home/"Applications"
        self.app = self.apps/APP
        self.base = self.home/"Library/Application Support/Qwen Switch"
        self.command = self.base/"qwen-switch"
        self.backups = self.base.parent/"qwe-qwe pilot/Backups"
        self.base.mkdir(parents=True)

    def add_command(self):
        self.command.write_text("old")
        self.command.chmod(0o700)

    def add_app(self,**options):
        self.apps.mkdir()
        bundle(self.app,"old",**options)

    def install(self,project=None,late=False):
        env = dict(os.environ,HOME=str(self.home))
        if os.path.realpath(env["HOME"]) == os.path.realpath(REAL_HOME):
            raise RuntimeError("Refusing to run the installer in the real home folder.")
        script = [str((project or self.project)/"install.py")]
        return subprocess.run(["/usr/bin/python3","-I","-B"]+(["-c",FAIL_LATE] if late else [])+script,
                              env=env,cwd=self.home,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)

    def assert_installed(self,result):
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual((self.app/"Contents/Resources/engine.py").read_text(),"new")
        subprocess.run(["/usr/bin/codesign","--verify","--deep","--strict",self.app],check=True)
        self.assertEqual((self.command.read_text(),mode(self.command)),("new",0o700))
        # No staging folder is left next to the app.
        self.assertEqual(list(self.apps.iterdir()),[self.app])

    def assert_failed_late(self,result):
        self.assertNotEqual(result.returncode,0)
        self.assertIn("in place: new new",result.stdout,result.stderr)

    def assert_refused(self,result,sentence=None):
        """Nothing changed, and with a sentence the reason is that one line, not a traceback."""
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(tree(self.home),self.before)
        if sentence:
            self.assertRegex(result.stderr,r"\ANothing was installed: [^\n]*"+sentence+r"[^\n]*\.\n\Z")

    def test_first_install_creates_the_missing_parts(self):
        self.assert_installed(self.install())
        self.assertTrue((self.base/"logs").is_dir())
        backup, = self.backups.iterdir()
        self.assertEqual(list(backup.iterdir()),[])

    def test_first_install_over_an_existing_command(self):
        self.add_command()
        self.assert_installed(self.install())
        backup, = self.backups.iterdir()
        self.assertEqual([(p.name,p.read_text()) for p in backup.iterdir()],[("qwen-switch","old")])

    def test_upgrade_keeps_a_private_backup(self):
        self.add_command()
        self.add_app()
        for name in (".pi/agent/settings.json",".omlx/settings.json"):
            (self.home/name).parent.mkdir(parents=True)
            (self.home/name).write_text(name)
            (self.home/name).chmod(0o644)
        old = tree(self.app)
        self.assert_installed(self.install())
        backup, = self.backups.iterdir()
        self.assertEqual({p.name for p in backup.iterdir()},
                         {APP+".backup","qwen-switch","settings.json","omlx-settings.json"})
        self.assertEqual(tree(backup/(APP+".backup")),old)
        self.assertEqual(((backup/"qwen-switch").read_text(),mode(backup/"qwen-switch")),("old",0o700))
        self.assertEqual((backup/"settings.json").read_text(),".pi/agent/settings.json")
        self.assertEqual((backup/"omlx-settings.json").read_text(),".omlx/settings.json")
        self.assertEqual({mode(backup/n) for n in ("settings.json","omlx-settings.json")},{0o600})
        self.assertEqual({mode(p) for p in (backup,self.backups,self.backups.parent)},{0o700})

    def test_late_failure_brings_back_the_previous_copy(self):
        self.add_command()
        self.add_app()
        before = tree(self.apps)
        self.assert_failed_late(self.install(late=True))
        self.assertEqual(tree(self.apps),before)
        self.assertEqual((self.command.read_text(),mode(self.command)),("old",0o700))

    def test_late_failure_of_a_first_install_leaves_no_app_and_no_command(self):
        self.assert_failed_late(self.install(late=True))
        self.assertEqual(list(self.apps.iterdir()),[])
        self.assertFalse(self.command.exists())

    def test_late_failure_of_a_first_install_brings_back_an_existing_command(self):
        self.add_command()
        self.assert_failed_late(self.install(late=True))
        self.assertEqual(list(self.apps.iterdir()),[])
        self.assertEqual((self.command.read_text(),mode(self.command)),("old",0o700))

    def test_missing_engine_folder_stops_before_any_change(self):
        self.base.rmdir()
        self.before = tree(self.home)
        self.assert_refused(self.install(),"Qwen Switch is missing")

    def test_missing_build_stops_before_any_change(self):
        project = self.home/"project"
        project.mkdir()
        shutil.copy(ROOT/"install.py",project)
        self.before = tree(self.home)
        self.assert_refused(self.install(project),"build.sh")

    def test_links_and_foreign_apps_are_refused(self):
        def linked_command():
            self.command.symlink_to(self.home/"elsewhere")
        def linked_app():
            self.apps.mkdir()
            self.app.symlink_to(self.home/"elsewhere")
        def foreign_app():
            self.add_app(identifier="local.something-else")
        for prepare in (linked_command,linked_app,foreign_app):
            with self.subTest(prepare.__name__):
                self.setUp()
                prepare()
                self.before = tree(self.home)
                self.assert_refused(self.install())

    def test_a_running_switch_blocks_the_installer(self):
        with (self.base/"switch.lock").open("a") as lock:
            fcntl.flock(lock,fcntl.LOCK_EX)
            self.before = tree(self.home)
            self.assert_refused(self.install())

    def test_the_real_home_is_refused(self):
        self.home = REAL_HOME
        # If the guard were missing, this would still start nothing.
        with patch.object(subprocess,"run") as run:
            with self.assertRaisesRegex(RuntimeError,"real home"):
                self.install()
        run.assert_not_called()

if __name__=="__main__":
    unittest.main()
