#!/usr/bin/env python3
"""Opens a page in Safari through safaridriver and says what it shows.

    python3 spec/safari/look.py <url> [seconds]

Prints a line a second: the page's class, its h1 and how many list items it
has. A page process that crashes shows as a driver error or an empty page.
"""
import json, subprocess, sys, time, urllib.request

PORT = 4460
url = sys.argv[1]
seconds = int(sys.argv[2]) if len(sys.argv) > 2 else 8


def ask(method, path, body=None):
    data = None if body is None else json.dumps(body).encode()
    request = urllib.request.Request(
        f"http://127.0.0.1:{PORT}{path}", data=data, method=method,
        headers={"content-type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=60) as answer:
            return json.load(answer)["value"]
    except urllib.error.HTTPError as e:
        return {"refused": e.read().decode()[:300]}


driver = subprocess.Popen(["safaridriver", "-p", str(PORT)])
time.sleep(2)
try:
    session = ask("POST", "/session", {"capabilities": {"alwaysMatch": {"browserName": "Safari"}}})
    print("safari", json.dumps(session.get("capabilities", session))[:300], flush=True)
    path = "/session/" + session["sessionId"]
    print("opened", ask("POST", path + "/url", {"url": url}), flush=True)
    script = ("return [navigator.userAgent, document.documentElement.className,"
              "(document.querySelector('h1')||{}).textContent||null,"
              "document.querySelectorAll('li').length]")
    for n in range(seconds):
        time.sleep(1)
        print(n + 1, json.dumps(ask("POST", path + "/execute/sync", {"script": script, "args": []})), flush=True)
    ask("DELETE", path)
finally:
    driver.kill()
