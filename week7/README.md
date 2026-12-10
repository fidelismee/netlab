# Week 7 — REST APIs: making the lab API match my intent

My suffix is **1945**, so NN = 45 and my block is **10.45.0.0/16**. The lab API was started with
`--id 1945` and reports **245 devices** (200 + 45), with management addresses in `10.45.200.0/22`.

| File | What it is |
| --- | --- |
| `labapi.py`, `retry_naive.py` | Course-supplied API server and the unsafe retry example (unchanged) |
| `retry_safe.py` | Step 4: `retry_naive.py` made safe with one Idempotency-Key per run |
| `inventory.py` | Step 5/6: `get_page()` and `get_all()` written: retries, backoff, re-login, paging |
| `lab7/` | Lab evidence: `status.txt`, `audit-step3.txt`, `audit-step4.txt`, `inventory.txt`, `expiry.txt`, `openapi.txt`, … and the scripts that produced them |
| `intent.yaml` | Assignment E1: my desired VLANs and ACL |
| `sync.py` | Assignment E2: plan → apply → verify |
| `evidence/` | Assignment E3: `dry-run.txt`, `apply.txt`, `second-run.txt`, `expiry.txt` (+ `apply-gave-up.txt`, see below), produced by `evidence/run_evidence.sh` |
| `../tests/test_week7_sync.py` | Unit tests for validation and planning (`python3 -m unittest tests.test_week7_sync`) |

Everything ran in two `python:3.12` containers on the `apilab` Docker network, exactly as in Step 0.
On Windows (Git Bash) I set `MSYS_NO_PATHCONV=1` so `-w /lab` wasn't rewritten into a Windows path,
and I ran the client as a long-lived container (`sleep infinity`) driven with `docker exec`, instead
of an interactive `-it` shell, so every command's output could be saved to a file.

---

## Lab wrap-up

### What does `docker network inspect apilab` show, and how is it built from Week 6's building blocks?

[`lab7/network-inspect.txt`](lab7/network-inspect.txt) shows a network with driver **bridge**,
subnet `172.20.0.0/16`, gateway `172.20.0.1`, and two endpoints: `api` at `172.20.0.2/16` and
`client` at `172.20.0.3/16`, each with its own MAC (`02:42:ac:14:00:02`, `…:03`).

That is Week 6 done for me: each container is a **network namespace** with its own `eth0`; that
`eth0` is one end of a **veth pair** whose other end is plugged into a **Linux bridge** (`br-<id>`)
that Docker created for `apilab`; the bridge holds the gateway address `172.20.0.1`. The extra piece
is Docker's embedded DNS (127.0.0.11 inside each container), which is why `curl http://api:8000`
works by name.

### For each status code in Step 2, what should a client do next — and which should it never retry?

From [`lab7/status.txt`](lab7/status.txt):

| Code | How I got it | What the client should do next | Retry as is? |
| --- | --- | --- | --- |
| 404 | `GET /vlans/77` | The thing isn't there: fix the id/URL, or treat "absent" as the answer (a DELETE that finds 404 has nothing left to do) | **Never** |
| 405 | `POST /vlans/10` | Wrong method: use one from the `Allow` header (`GET, PUT, PATCH, DELETE`) | **Never** |
| 400 | `POST /vlans` with `name: guest` unquoted | The body isn't JSON: fix the client's serialisation | **Never** |
| 422 | `PUT /vlans/5000` | Valid JSON, invalid values: fix the data (VLAN 1–4094) | **Never** |
| 409 | `POST /vlans` with VLAN 10 again | Conflicts with current state: read the state and decide — here, use `PUT` to replace | **Never** blindly |
| 403 | `PUT /vlans/30` with the viewer token | You're known but not allowed: needs different credentials/role | **Never** |
| 429 | 10 GETs in a row: `200 200 200 200 200 429 429 429 429 429` | Wait `Retry-After`, then send the same request again | Yes, after waiting |
| 401 | no / expired token | Log in again, then resend | Yes, after re-login |
| 503 | chaos `errors_503` | Back off with jitter and resend — *if the request is safe to repeat* | Yes, if idempotent |

The 4xx codes above 401/429 all say "your request is wrong": sending it again gets the same answer.

### Why did `retry_naive.py` create duplicates, and how exactly does the fix prevent them? Why must the key be chosen once, before the first attempt?

The API with `lose_responses: 0.5` **applies** the POST and only then drops the connection. From the
client's side that looks identical to "the request never arrived", so `retry_naive.py` POSTed
again, and POST on a collection *appends*. In [`lab7/naive.txt`](lab7/naive.txt), 3 runs produced
**8** audit entries (ACL entries 4–11), one run needing 4 attempts.

`retry_safe.py` creates one key, `retry-safe-<uuid4>`, at start-up, and sends the same key and the
same body with every attempt. The server stores the first result under the key; any later request
with that key and body is not applied again — it gets the stored `201` back with
`Idempotent-Replayed: true`. In [`lab7/audit-step4.txt`](lab7/audit-step4.txt), 4 runs (three of
which lost their first reply) produced exactly **4** writes.

The key must exist before the first attempt because the first attempt is the one that may succeed
silently. If the key were made inside the retry loop, attempt 2 would carry a new key the server has
never seen, and it would be applied as a brand-new request — the naive bug again.

### How many requests did `inventory.py` send, and why more than the number of pages?

With `errors_503: 0.2` ([`lab7/inventory.txt`](lab7/inventory.txt)): **25 pages** (245 devices,
`limit=10`) in **33 requests** = 1 login + 25 successful GETs + 4 GETs answered 503 + 3 GETs
answered 429. Every failure is a request that had to be sent again.

With `--token-ttl 5 --rate 2` ([`lab7/expiry.txt`](lab7/expiry.txt)): **42 requests** = 3 logins +
25 successful GETs + 2 GETs answered 401 (token expired → re-login) + 12 GETs answered 429.
`get_page()` logged in again twice and carried on; the count still matched `X-Total-Count: 245`.

### What did I find in the OpenAPI document that I'd never have guessed?

From [`lab7/openapi.txt`](lab7/openapi.txt): `limit` goes up to **50** (default 20);
`/api/v1/acl/entries/{id}` allows only **GET and DELETE** — no PUT or PATCH, so an ACL entry can't
be edited, only removed and re-added; reusing an `Idempotency-Key` with a **different body is
rejected with 422**; and `/api/v1/devices` takes a **`site` filter** (`kl-hq`, `pj-dc`, `penang`,
`johor`). `GET /api/v1/devices?site=penang&limit=50` returned `X-Total-Count: 61`,
`sw-penang-001 10.45.202.1 …`, and a `next` URL that carries the `site` filter forward in the cursor.
The thing I wouldn't have guessed is that ACL entries are effectively immutable — that shaped my
whole `sync.py` design below.

---

## Assignment: `sync.py`

### My intent

Each VLAN N is the subnet `10.45.N.0/24`, so the ACL reads as traffic between VLANs:

| VLAN | Name | | # | ACL entry (first match wins) |
| --- | --- | --- | --- | --- |
| 10 | staff | | 1 | permit icmp 10.45.60.0/24 → 10.45.0.0/16 (netmgmt-ping-all) |
| 20 | servers | | 2 | permit tcp 10.45.60.0/24 → 10.45.20.0/24 :22 (netmgmt-ssh-servers) |
| 30 | guest-wifi | | 3 | permit tcp 10.45.10.0/24 → 10.45.20.0/24 :443 (staff-https-servers) |
| 40 | voice | | 4 | permit udp 10.45.40.0/24 → 10.45.20.0/24 :5060 (voice-sip-to-pbx) |
| 50 | cctv | | 5 | deny any 10.45.50.0/24 → 10.45.10.0/24 (cctv-isolated-from-staff) |
| 60 | netmgmt | | 6 | deny any 10.45.30.0/24 → 10.45.0.0/16 (guests-internet-only) |

`sync.py` checks the intent before touching the API (`check_intent()` returns a list of problems):
ids 2–4094 and unique, valid names, strict CIDRs inside `10.45.0.0/16`, ports only on tcp/udp, no
identical entries, ≥ 6 VLANs, ≥ 4 entries with a permit, a deny and a port.

### Results (E3)

| Evidence | Fresh API? | Result |
| --- | --- | --- |
| [`dry-run.txt`](evidence/dry-run.txt) | yes | Plan of 12 changes printed; 3 requests, **0 writes**; audit `"writes": 0` |
| [`apply.txt`](evidence/apply.txt) | yes, chaos 0.3 lost / 0.2 503 | 31 requests, 26 writes sent (retries included) → audit shows **exactly 12 writes**, `MATCH`; VLANs and ACL listed afterwards are exactly the intent, ids 1–6, no duplicates |
| [`second-run.txt`](evidence/second-run.txt) | same API, chaos still on | `Plan: 0 changes`, **0 writes sent**; audit 12 before and 12 after |
| [`expiry.txt`](evidence/expiry.txt) | yes, `--token-ttl 3 --rate 2` | two `401 token expired — logging in again`, many 429 waits, 12 audited writes, `MATCH`; a second run plans nothing |
| [`apply-gave-up.txt`](evidence/apply-gave-up.txt) | yes, chaos | My first attempt, kept on purpose: see "Safe to retry" below |

### How does `sync.py` decide what to change?

It reads the current VLANs and ACL entries first (following any `next` links), then `make_plan()`
compares them with the intent. `make_plan()` is a pure function — no network — which is what the
unit tests exercise.

- **VLAN 30 (created).** A fresh API has VLANs `{1: default, 10: users, 20: servers, 99: old-guest}`.
  30 is in the intent but not on the API, so the plan says `+ create VLAN 30 guest-wifi  PUT
  /api/v1/vlans/30`. In `apply.txt` the first PUT got a 503, the retry got `201`, and the audit has
  one line, `created VLAN 30 guest-wifi`.
- **VLAN 10 (renamed)** exists, but its name differs (`users` ≠ `staff`), so the plan says
  `~ rename VLAN 10 users → staff` — also a PUT. Its first reply was lost; the retried PUT found the
  name already `staff`, and the audit still has exactly one `set VLAN 10 staff`.
  **VLAN 20** already matches, so it isn't in the plan at all.
- **VLAN 99 (deleted)** is on the API but not in the intent, so `- delete VLAN 99 old-guest` →
  `DELETE /api/v1/vlans/99`. VLAN 1 is never planned for deletion.
- **ACL entry `voice-sip-to-pbx`.** ACL entries have no name or key of their own, and their *order*
  matters, but the API can only append. So the planner walks the API's entries in id order, keeping
  an entry only if it is exactly (action, src, dst, protocol, port, description) the *next* entry
  the intent wants; everything else is deleted, and the intent's remaining entries are appended in
  order. On the fresh API there were no entries, so `voice-sip-to-pbx` was planned as
  `+ add ACL entry at position 4` and became entry 4. On the second run, the API's six entries match
  the intent one-for-one in order, so all six are kept and nothing is planned. A duplicate or stray
  entry would be deleted; an entry in the wrong place is deleted and re-appended (tested in
  `test_duplicates_and_strays_are_deleted_and_order_restored`).

After applying, `sync.py` reads the state back and runs `make_plan()` again: an empty plan prints
`MATCH`, anything else prints `MISMATCH` with what's left and exits 1.

### For each kind of request, why is it safe to retry — or why isn't it retried?

All retries go through one function, `Client.request()`. It resends after **401** (log in again)
and **429** (wait `Retry-After`), because the server rejected both *before* doing anything. After a
**503 or no response**, it resends only when the request is safe to repeat, with backoff
1, 2, 4, 8, 8 … s plus jitter, for up to 10 attempts; otherwise it raises `Unsafe`.

| Request | Why repeating it is safe |
| --- | --- |
| `GET` (state, check) | Read-only: changes nothing |
| `POST /auth/token` | Issues a token; changes nothing on the network |
| `PUT /vlans/{id}` (create/rename) | Idempotent: sets the whole VLAN to one value; the second identical PUT changes nothing (the audit records nothing for it) |
| `DELETE /vlans/{id}`, `DELETE /acl/entries/{id}` | Idempotent in effect: the second finds `404`, and the goal — "absent" — is reached. ACL ids are never reused by the API, so a repeated DELETE can't hit a different entry |
| `POST /acl/entries` | **Not** idempotent by itself — it's the naive bug. Only sent with an `Idempotency-Key`, which turns repeats into replays |

What `sync.py` does **not** retry: any other 4xx (400, 403, 404 on anything except DELETE, 405,
409, 422) — it stops with the server's message, because resending the same thing can't succeed.
It never uses `POST /vlans` (which would 409 on a retry after a lost reply), and it never sends a
POST without a key.

[`apply-gave-up.txt`](evidence/apply-gave-up.txt) is my first E3 run, kept as evidence. With 30%
lost and 20% 503, any attempt fails 44% of the time. A PUT that has *already been applied* still
goes through the chaos when retried, so one PUT failed 6 times in a row and my original 6-try
limit gave up. It gave up **safely** — the audit shows one write, no duplicates, and the next run
would just plan what was left — but a sync that gives up ~15% of the time under chaos isn't
good enough. I raised the budget to 10 tries with backoff capped at 8 s (per-request give-up
≈ 0.03%). In the final `apply.txt`, VLAN 50 needed 7 attempts, which the old limit would have
failed.

### VLANs have PUT; ACL entries only POST. How did that change my design, and how do I choose each key?

VLANs have a natural key (the id), and PUT says "make VLAN 30 be guest-wifi", so creates and renames
are both one idempotent PUT and need no key. ACL entries have only a server-chosen id, and POST
says "append another", so: (1) I match entries by content and position, not id; (2) "changing" an
entry means delete + re-add; (3) each POST needs an Idempotency-Key.

The key is `sync-<run id>-<position>-<sha256 of the entry>[:12]`. The run id is a random
`uuid4` taken once per run. The key is built once per planned entry, **before** its first attempt,
and reused for every retry of that entry. Retries also send byte-identical JSON (`sort_keys=True`,
serialised once), because the server fingerprints the raw body. `apply.txt` shows entries 5
and 6 replayed after lost replies, with one audit line each.

- **A new key for every attempt** = no key: a retry after a lost reply would be applied again, giving
  duplicates exactly like `retry_naive.py`.
- **The same key for every run** (e.g. a hash of the entry alone): the server would replay the
  *old* result forever. If someone deleted that entry and I ran sync again to put it back, the POST
  would return the stored `201 …id 4` and add nothing — sync would believe it succeeded, and the
  check would report `MISMATCH`. A key identifies *one intended change*, not the entry's content.
  Within a run, the position and fingerprint keep keys distinct, so two entries can't collide.
  (Reusing a key with a different body would get a 422.)

### What if two people run `sync.py` with different intents at the same moment?

Both read the same state and plan against it, then write. Nothing stops their writes interleaving.
VLAN PUTs are last-writer-wins, so the result is a mix of the two intents. For the ACL it's worse:
each run's plan deletes entries the other just appended and appends its own, so the list can end
up with entries from both in an order neither intended, and each run's final check can report
`MISMATCH` (or each "fixes" the other's work on every run — flapping). Each run's plan was correct
for a state that no longer exists: a lost update.

To make this safe, the API would need concurrency control: an **ETag / version** on each resource
and on the collection, with **`If-Match`** on writes (`412 Precondition Failed` if someone changed it
since I read it, so I re-read and re-plan). Or an explicit **lock/lease** or change-window, or a
**transactional bulk replace** (e.g. `PUT /acl` with the whole ordered list and `If-Match`, applied
atomically). The last would also remove the gap where an entry is briefly missing during
delete-and-re-add.

### Where are my credentials, and how did I make sure none are in the repository?

- `sync.py` and `inventory.py` read `LAB_USERNAME` / `LAB_PASSWORD` from the environment; `sync.py`
  also reads `LAB_API_URL`. Tokens live only in the `Client` object's memory, and are never printed or
  written to a file.
- The evidence script `evidence/run_evidence.sh` refuses to run unless they're exported in my
  laptop shell, and passes them into the client container with `docker exec -e LAB_USERNAME -e
  LAB_PASSWORD` (names only, no values). The `lab7/*.sh` helper scripts use `$LAB_USERNAME` /
  `$LAB_PASSWORD` (and `$VIEWER_…`) the same way; in Step 1 the token was in a shell variable.
- Before committing I searched every file for token patterns (`lab_` + 32 hex), and for the lab
  passwords. While I worked, my first lab helper scripts had the lab's demo password written in a
  `curl -d` body. I rewrote those local commits before pushing, so no pushed commit contains it.
  The only remaining place is `labapi.py`, the course-supplied server, which defines the demo accounts.
- Recorded outputs show `$TOKEN` / `$LAB_PASSWORD` literally, not their values. `devices.json`
  (my device list, in `lab7/`) holds no secrets; `__pycache__/` is git-ignored.

---

## AI use

I used Claude to understand the lab and troubleshoot the lab.
