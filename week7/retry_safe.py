#!/usr/bin/env python3
"""Week 7 lab, Step 4: add one ACL entry — and if the response gets lost, try again, SAFELY.

Run it in the client container, with your token in the environment:
    python3 retry_safe.py NNNN

retry_naive.py retried a plain POST: when the server had applied the change but the reply was
lost, every retry appended another copy. Here one Idempotency-Key is chosen for this run before
the first attempt and sent with every attempt, so the server applies the POST at most once and
replays its first answer (Idempotent-Replayed: true) to any retry.
"""
import os
import sys
import time
import uuid

import requests

API = os.environ.get("LAB_API_URL", "http://api:8000")
TOKEN = os.environ["LAB_API_TOKEN"]  # export LAB_API_TOKEN=... first; never write it in this file

if len(sys.argv) != 2 or not sys.argv[1].isdigit() or len(sys.argv[1]) != 4:
    sys.exit("usage: python3 retry_naive.py <last 4 digits of your student ID>")
NN = int(sys.argv[1][2:])

ENTRY = {
    "action": "deny",
    "src": f"10.{NN}.30.0/24",
    "dst": f"10.{NN}.20.0/24",
    "protocol": "tcp",
    "port": 22,
    "description": "guests may not SSH to servers",
}
# Chosen ONCE, before the first attempt: every retry of this run must carry the same key, or the
# server can't tell a retry from a new request. A new run gets a new key: it is a new change.
IDEMPOTENCY_KEY = f"retry-safe-{uuid.uuid4()}"
HEADERS = {"Authorization": f"Bearer {TOKEN}", "Idempotency-Key": IDEMPOTENCY_KEY}
print(f"Idempotency-Key: {IDEMPOTENCY_KEY}")

for attempt in range(1, 6):
    try:
        r = requests.post(f"{API}/api/v1/acl/entries", json=ENTRY, headers=HEADERS, timeout=5)
    except (requests.ConnectionError, requests.Timeout) as e:
        # Safe to resend only because the key makes this POST idempotent.
        print(f"attempt {attempt}: no response ({type(e).__name__}) — trying again with the same key")
        time.sleep(1)
        continue
    if r.status_code in (429, 503):
        wait = int(r.headers.get("Retry-After", "1"))
        print(f"attempt {attempt}: {r.status_code} — waiting {wait}s")
        time.sleep(wait)
        continue
    replayed = " (replayed: already applied)" if r.headers.get("Idempotent-Replayed") == "true" else ""
    print(f"attempt {attempt}: {r.status_code} {r.reason}{replayed}: {r.json()}")
    break
else:
    sys.exit("gave up after 5 attempts")
