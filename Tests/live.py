"""Opt-in acceptance run on the installed app with an idle Balance/Splash profile."""
import http.client
import json
import sys
import time
from pathlib import Path

sys.path.insert(0,str(Path.home()/'Applications/qwe-qwe pilot.app/Contents/Resources'))
import pilot as p

base = dict(effort="high",context=131072,response=16384,keep=16384,reserve=24576)
speed = dict(effort="high",context=65536,response=8192,keep=8192,reserve=16384)
quality = dict(effort="high",context=131072,response=24576,keep=16384,reserve=32768)


def note(*args):
    print(time.strftime("%H:%M:%S"),*args,flush=True)


def setting(engine,profile,action="apply"):
    current = p.inspect()
    assert not current["busy"] and p.inspect_bb()['available'] and not p.inspect_bb()['busy']
    note(action,engine,profile['effort'])
    result = p.change(dict(engine=engine,profile=profile,action=action,expected=current["profile"],
                           expectedEngine=current["engine"]))
    assert not result["warning"],result["warning"]
    after=p.inspect()
    note("confirmed",after['engine'],after['phase'],after.get('actual'),after["profile"])
    assert after["profile"]==profile
    assert after["engine"]==('off' if action=="stop" else engine)
    assert not after["drift"]
    return after


def answer():
    files=p.current()
    active=p.profile(files)
    model=p.pi_model(files[p.MODELS])
    kwargs=model["samplingParamsByThinkingLevel"][active["effort"]]["chat_template_kwargs"]
    conn=http.client.HTTPConnection('127.0.0.1',8000,timeout=85)
    try:
        body=dict(model=p.e.MODEL,messages=[dict(role="user",content="Return only the sum of 25 and 17 as two digits.")],
                  max_tokens=active["response"],chat_template_kwargs=kwargs)
        conn.request("POST","/v1/chat/completions",json.dumps(body),headers={
          "Content-Type":"application/json","Authorization":"Bearer "+p.e.key()})
        r=conn.getresponse()
        assert r.status==200, r.status
        d=json.loads(r.read())
        choice=d["choices"][0]
        correct = "42" in (choice["message"].get("content") or "")
        note("response",active["effort"],choice["finish_reason"],"correct",correct,"tokens",d["usage"].get('completion_tokens'))
        assert correct and choice["finish_reason"]=="stop"
    finally:
        conn.close()


if __name__=="__main__":
    assert sys.argv[1:]==['--run-on-idle-mac']
    start=p.inspect()
    assert start['engine']=='splash' and start['profile']==base and not start['busy']
    original=p.current()
    original_levels=p.inspect_bb()["levels"]
    try:
        setting("omlx",speed)
        answer()
        changed=setting("omlx",quality)
        assert changed['previous']==speed
        answer()
        setting(changed["previousEngine"],changed["previous"])
        setting("omlx",speed,"stop")
        setting("splash",base,"start")
        setting("splash",base,"restart")
        answer()
    finally:
        state=p.inspect()
        if state["engine"]!="splash" or state["profile"]!=base or state["drift"]:
            setting("splash",base,"apply" if state["engine"] in p.ENGINES else "start")
        note("Original config comparison",[(k.name,v==original[k]) for k,v in p.current().items()])
        assert original == p.current()
        assert original_levels == p.inspect_bb()["levels"]
        note("bb levels preserved")
