#!/usr/bin/env python3
"""Week 7 assignment: make the lab API hold exactly what intent.yaml says.

    python3 sync.py intent.yaml --dry-run    # print the plan; change nothing
    python3 sync.py intent.yaml              # plan, apply, then check the result

Reads LAB_API_URL (default http://api:8000), LAB_USERNAME and LAB_PASSWORD from the environment;
no token or password is ever written in this file.

How it works: read the API's current VLANs and ACL, compare them with the intent, and print a
plan of creates, changes and deletes. Then apply the plan with requests that are safe to retry
(PUT and DELETE for VLANs, DELETE for ACL entries, and POST only with an Idempotency-Key chosen
before the first attempt), read the state back and say whether it matches. If the API already
matches, the plan is empty and not a single write is sent.
"""
import argparse
import hashlib
import ipaddress
import json
import os
import random
import re
import sys
import time
import uuid

import requests
import yaml

API = os.environ.get("LAB_API_URL", "http://api:8000").rstrip("/")
NAME_RE = re.compile(r"^[A-Za-z0-9_-]{1,32}$")
PROTOCOLS = ("any", "tcp", "udp", "icmp")
ACL_FIELDS = ("action", "src", "dst", "protocol", "port", "description")
# 503s or lost responses in a row before giving up on one request. Under the assignment's chaos
# (30% lost, 20% 503) an attempt fails 44% of the time: 6 tries gave up on ~0.7% of requests
# (evidence/apply-gave-up.txt); 10 tries, ~0.03%.
MAX_FAILURES = 10
MAX_BACKOFF = 8  # seconds: 1, 2, 4, 8, 8, 8...


# ---------- intent: load and validate ----------

def load_intent(path):
    with open(path, encoding="utf-8") as f:
        return yaml.safe_load(f) or {}


def acl_entry(raw):
    """One ACL entry in the API's own shape, defaults filled in, so entries compare field by field."""
    return {"action": raw.get("action"), "src": raw.get("src"), "dst": raw.get("dst"),
            "protocol": raw.get("protocol", "any"), "port": raw.get("port"),
            "description": raw.get("description", "")}


def check_intent(intent):
    """Return a list of readable problems with the intent; an empty list means it's usable."""
    problems = []
    last4 = str(intent.get("student_id_last4", ""))
    if not re.fullmatch(r"\d{4}", last4):
        return ["student_id_last4 must be the last 4 digits of your student ID, in quotes"]
    block = ipaddress.ip_network(f"10.{int(last4[2:])}.0.0/16")

    vlans = intent.get("vlans") or []
    seen = set()
    for v in vlans:
        vid, name = v.get("id"), v.get("name")
        if not isinstance(vid, int) or not 2 <= vid <= 4094:
            problems.append(f"VLAN {vid!r}: id must be 2 to 4094 (VLAN 1 belongs to the API)")
        elif vid in seen:
            problems.append(f"VLAN {vid}: listed twice")
        seen.add(vid)
        if not isinstance(name, str) or not NAME_RE.match(name):
            problems.append(f"VLAN {vid!r}: name {name!r} must be 1 to 32 letters, digits, '-' or '_'")
    if len(vlans) < 6:
        problems.append(f"at least 6 VLANs are required, found {len(vlans)}")

    acl = [acl_entry(e) for e in intent.get("acl") or []]
    for n, e in enumerate(acl, 1):
        where = f"ACL entry {n} ({e['description'] or 'no description'})"
        if e["action"] not in ("permit", "deny"):
            problems.append(f"{where}: action must be permit or deny")
        for f in ("src", "dst"):
            try:
                net = ipaddress.ip_network(e[f], strict=True)
            except (ValueError, TypeError):
                problems.append(f"{where}: {f} {e[f]!r} must be a network in CIDR form, such as 10.45.10.0/24")
                continue
            if not net.subnet_of(block):
                problems.append(f"{where}: {f} {net} is outside your block {block}")
        if e["protocol"] not in PROTOCOLS:
            problems.append(f"{where}: protocol must be one of {', '.join(PROTOCOLS)}")
        if e["port"] is not None and (e["protocol"] not in ("tcp", "udp") or not isinstance(e["port"], int)
                                      or not 1 <= e["port"] <= 65535):
            problems.append(f"{where}: port is only for tcp or udp, and must be 1 to 65535")
        if not isinstance(e["description"], str):
            problems.append(f"{where}: description must be a string")
        if e in acl[:n - 1]:
            problems.append(f"{where}: identical to an earlier entry")
    if len(acl) < 4:
        problems.append(f"at least 4 ACL entries are required, found {len(acl)}")
    if acl and not {"permit", "deny"} <= {e["action"] for e in acl}:
        problems.append("the ACL needs at least one permit and one deny")
    if acl and all(e["port"] is None for e in acl):
        problems.append("at least one ACL entry needs a port")
    return problems


# ---------- plan: pure, so it can be tested without an API ----------

def make_plan(current_vlans, current_acl, intent):
    """Compare the API's state with the intent. Return the plan as a dict of lists.

    current_vlans: {id: name} as read from the API.  current_acl: the API's entries, in id order.
    VLANs are keyed by id: a missing id is created, a different name is replaced, an id that isn't
    in the intent is deleted (except VLAN 1). Both creates and renames are PUTs, which are idempotent.

    ACL entries have no key but their content, and their ORDER matters (first match wins), but the
    API can only append. So walk the API's entries in order, keeping each one that is the next entry
    the intent wants; every other entry is deleted, and the intent's remaining entries are appended.
    The result is exactly the intent, in order, and an API that already matches keeps everything.
    """
    want_vlans = {v["id"]: v["name"] for v in intent["vlans"]}
    vlan_put = [{"id": vid, "name": name, "old": current_vlans.get(vid)}
                for vid, name in sorted(want_vlans.items()) if current_vlans.get(vid) != name]
    vlan_delete = [{"id": vid, "name": name} for vid, name in sorted(current_vlans.items())
                   if vid != 1 and vid not in want_vlans]

    want_acl = [acl_entry(e) for e in intent["acl"]]
    keep, acl_delete = 0, []
    for entry in current_acl:
        if keep < len(want_acl) and acl_entry(entry) == want_acl[keep]:
            keep += 1
        else:
            acl_delete.append(entry)
    acl_create = [{"position": n, "entry": e} for n, e in enumerate(want_acl[keep:], keep + 1)]
    return {"vlan_put": vlan_put, "vlan_delete": vlan_delete, "acl_delete": acl_delete, "acl_create": acl_create}


def plan_size(plan):
    return sum(len(v) for v in plan.values())


def describe(e):
    port = "" if e.get("port") is None else f"/{e['port']}"
    return f"{e['action']} {e['src']} → {e['dst']} {e['protocol']}{port} ({e['description']})"


def print_plan(plan):
    n = plan_size(plan)
    print(f"Plan: {n} change{'' if n == 1 else 's'}" + (" — the API already matches the intent." if not n else ""))
    for v in plan["vlan_put"]:
        what = f"+ create VLAN {v['id']} {v['name']}" if v["old"] is None             else f"~ rename VLAN {v['id']} {v['old']} → {v['name']}"
        print(f"  {what:<40} PUT /api/v1/vlans/{v['id']}")
    for v in plan["vlan_delete"]:
        print(f"  {'- delete VLAN ' + str(v['id']) + ' ' + v['name']:<40} DELETE /api/v1/vlans/{v['id']}")
    for e in plan["acl_delete"]:
        print(f"  - delete ACL entry {e['id']}: {describe(e)}")
    for c in plan["acl_create"]:
        print(f"  + add ACL entry at position {c['position']}: {describe(c['entry'])}")


def idempotency_key(run_id, position, entry):
    """One key per ACL entry per run, chosen before its first attempt and reused for every retry.

    The run id makes a later run's POST a new request (it is a new change, if it's needed at all);
    the position and a fingerprint of the entry make the key differ for every entry in this run.
    """
    fp = hashlib.sha256(json.dumps(entry, sort_keys=True).encode()).hexdigest()[:12]
    return f"sync-{run_id}-{position}-{fp}"


# ---------- the API client ----------

class Unsafe(Exception):
    """A request failed in a way that we must not retry."""


class Client:
    """A logged-in session that copes with what the lab API does: 401, 429, 503 and lost replies."""

    def __init__(self):
        self.token = None
        self.requests = 0  # every HTTP request sent, logins and retries included
        self.writes = 0    # every PUT, POST or DELETE sent to a resource, retries included

    def login(self):
        try:
            user, password = os.environ["LAB_USERNAME"], os.environ["LAB_PASSWORD"]
        except KeyError:
            sys.exit("Set LAB_USERNAME and LAB_PASSWORD in the environment first.")
        for attempt in range(1, MAX_FAILURES + 1):
            self.requests += 1
            try:
                r = requests.post(f"{API}/api/v1/auth/token", json={"username": user, "password": password}, timeout=5)
            except (requests.ConnectionError, requests.Timeout) as e:
                # Logging in changes nothing on the network, so it is always safe to try again.
                print(f"    login: no response ({type(e).__name__}) — trying again")
                time.sleep(attempt)
                continue
            if r.status_code == 401:
                sys.exit("Login refused: check LAB_USERNAME and LAB_PASSWORD.")
            r.raise_for_status()
            self.token = r.json()["token"]
            print(f"    logged in as {user}")
            return
        sys.exit("Could not reach the API to log in.")

    def request(self, method, path, body=None, headers=None, retry_lost=True):
        """Send one request until it gets a final answer, and return the response.

        - 401: the token expired — log in again and resend (the server checked the token before
          doing anything, so nothing was applied);
        - 429: wait Retry-After and resend (rejected before anything was applied);
        - 503 or no response at all: back off (1, 2, 4, 8, 8... s plus jitter) and resend — but only
          if retry_lost says this request is safe to send twice; otherwise raise Unsafe;
        - DELETE answered 404 after an attempt got lost: the lost attempt did it, so it's done.
        Anything else is returned to the caller, who decides whether it's a success.
        """
        if self.token is None:
            self.login()
        url = path if path.startswith("http") else f"{API}{path}"
        # Serialise once: every retry sends byte-for-byte the same body, so an Idempotency-Key
        # replay matches the server's fingerprint of the first attempt.
        data = None if body is None else json.dumps(body, sort_keys=True)
        failures, lost_before = 0, False
        while True:
            h = {"Authorization": f"Bearer {self.token}", **(headers or {})}
            if data is not None:
                h["Content-Type"] = "application/json"
            self.requests += 1
            if method != "GET":
                self.writes += 1
            try:
                r = requests.request(method, url, data=data, headers=h, timeout=5)
            except (requests.ConnectionError, requests.Timeout) as e:
                r, why = None, f"no response ({type(e).__name__})"
            if r is not None and r.status_code == 401:
                print(f"    {method} {path}: 401 token expired — logging in again")
                self.login()
                continue
            if r is not None and r.status_code == 429:
                wait = float(r.headers.get("Retry-After", "1"))
                print(f"    {method} {path}: 429 rate limited — waiting {wait:g}s")
                time.sleep(wait)
                continue
            if r is None or r.status_code == 503:
                if r is not None:
                    why = "503 Service Unavailable"
                if not retry_lost:
                    raise Unsafe(f"{method} {path}: {why}, and it isn't safe to send again")
                failures += 1
                lost_before = lost_before or r is None
                if failures >= MAX_FAILURES:
                    raise Unsafe(f"{method} {path}: {why}, {failures} times in a row — giving up")
                wait = min(2 ** (failures - 1), MAX_BACKOFF) + random.uniform(0, 0.5)
                print(f"    {method} {path}: {why} — retrying in {wait:.1f}s")
                time.sleep(wait)
                continue
            if method == "DELETE" and r.status_code == 404 and lost_before:
                print(f"    {method} {path}: 404 — the earlier, lost attempt already deleted it")
            return r

    def get_all(self, path):
        """GET a collection, following "next" links to the end; return all its items."""
        items, url = [], path
        while url:
            r = self.request("GET", url)
            r.raise_for_status()
            body = r.json()
            items.extend(body["items"])
            url = body.get("next")
        return items

    def read_state(self):
        vlans = {v["id"]: v["name"] for v in self.get_all("/api/v1/vlans")}
        acl = sorted(self.get_all("/api/v1/acl/entries"), key=lambda e: e["id"])
        return vlans, acl


# ---------- apply ----------

def expect(r, ok, what):
    if r.status_code not in ok:
        raise Unsafe(f"{what}: {r.status_code} {r.reason}: {r.text.strip()}")


def apply_plan(client, plan, run_id):
    """Apply the plan. Every request here is safe to send more than once, so every one is retried."""
    for v in plan["vlan_put"]:
        # PUT replaces the whole VLAN: sending it twice leaves the same state as sending it once.
        r = client.request("PUT", f"/api/v1/vlans/{v['id']}", {"id": v["id"], "name": v["name"]})
        expect(r, (200, 201), f"PUT VLAN {v['id']}")
        print(f"  ok  {'created' if v['old'] is None else 'renamed'} VLAN {v['id']} {v['name']}")
    for v in plan["vlan_delete"]:
        # DELETE: a second one finds nothing to delete (404) and the VLAN is gone either way.
        r = client.request("DELETE", f"/api/v1/vlans/{v['id']}")
        expect(r, (204, 404), f"DELETE VLAN {v['id']}")
        print(f"  ok  deleted VLAN {v['id']} {v['name']}")
    for e in plan["acl_delete"]:
        # Entry ids are never reused by the API, so deleting the same id twice can't hit another entry.
        r = client.request("DELETE", f"/api/v1/acl/entries/{e['id']}")
        expect(r, (204, 404), f"DELETE ACL entry {e['id']}")
        print(f"  ok  deleted ACL entry {e['id']}")
    for c in plan["acl_create"]:
        # POST appends, so it is NOT idempotent by itself. The key, chosen here once before the
        # first attempt and sent with every retry, makes the server apply it at most once.
        key = idempotency_key(run_id, c["position"], c["entry"])
        r = client.request("POST", "/api/v1/acl/entries", c["entry"], headers={"Idempotency-Key": key})
        expect(r, (201,), f"POST ACL entry {c['position']}")
        replay = " (Idempotent-Replayed: a lost attempt had already added it)" \
            if r.headers.get("Idempotent-Replayed") == "true" else ""
        print(f"  ok  added ACL entry {r.json()['id']} at position {c['position']}{replay}")


def main():
    ap = argparse.ArgumentParser(description="Make the lab API match an intent file.")
    ap.add_argument("intent", help="the intent file, e.g. intent.yaml")
    ap.add_argument("--dry-run", action="store_true", help="print the plan and change nothing")
    args = ap.parse_args()

    intent = load_intent(args.intent)
    problems = check_intent(intent)
    if problems:
        print(f"{args.intent} has {len(problems)} problem(s); nothing was sent:")
        for p in problems:
            print(f"  - {p}")
        sys.exit(2)
    print(f"Intent {args.intent}: {len(intent['vlans'])} VLANs, {len(intent['acl'])} ACL entries, API {API}")

    client = Client()
    print("Reading the current state...")
    vlans, acl = client.read_state()
    print(f"  the API has {len(vlans)} VLANs and {len(acl)} ACL entries")
    plan = make_plan(vlans, acl, intent)
    print_plan(plan)

    if args.dry_run:
        print(f"Dry run: nothing changed. {client.requests} requests, {client.writes} writes.")
        return
    if plan_size(plan):
        run_id = uuid.uuid4().hex[:12]
        print(f"Applying (run {run_id})...")
        try:
            apply_plan(client, plan, run_id)
        except Unsafe as e:
            print(f"STOPPED: {e}")
            print("Run sync.py again: it reads the state afresh and plans only what is still needed.")
            sys.exit(1)

    print("Checking: reading the state back...")
    vlans, acl = client.read_state()
    left = make_plan(vlans, acl, intent)
    print(f"{client.requests} requests sent, {client.writes} of them writes (retries included).")
    if plan_size(left):
        print("MISMATCH: the API does not match the intent. Still to do:")
        print_plan(left)
        sys.exit(1)
    print(f"MATCH: the API holds exactly the intent — {len(vlans) - 1} VLANs (plus VLAN 1) "
          f"and {len(acl)} ACL entries, in order.")


if __name__ == "__main__":
    main()
