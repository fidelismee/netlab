# Week 8 — YANG: giving my intent a schema

My suffix is **1945**, so NN = 45 and my block is **10.45.0.0/16**.

All commands ran in the `yanglab` container (`python:3.12`, with `/lab` = this folder), driven with
`docker exec` so that every output could be saved under `lab8/`. On Windows (Git Bash) I set
`MSYS_NO_PATHCONV=1` so that `/lab` and `/usr/local/...` weren't rewritten into Windows paths.
`M=/usr/local/share/yang/modules` in every script.

## Lab notes

### Step 0 — A container with YANG tools

`pyang 2.7.1` and `yanglint 3.12.2`, as expected ([`lab8/step1.txt`](lab8/step1.txt)).
`$M/ietf` holds the real IETF modules: `ietf-interfaces`, `ietf-ip`, `ietf-routing`,
`ietf-access-control-list`, `ietf-netconf`, `ietf-restconf`, …

### Step 1 — Read a real model ([`lab8/step1.txt`](lab8/step1.txt))

- **The list's key** is `name`: `interface* [name]`. You address one interface by its name:
  `/interfaces/interface[name='eth1']`, or in RESTCONF
  `/restconf/data/ietf-interfaces:interfaces/interface=eth1`.
- **Settable (`rw`, configuration):** `name`, `description`, `type`, `enabled`,
  `link-up-down-trap-enable`.
  **Read-only (`ro`, state):** `oper-status`, `admin-status`, `if-index`, `phys-address`, `speed`,
  `last-change`, and the whole `statistics` container (`in-octets`, `out-errors`, …).
- **`type` is an `identityref`.** Its values are identities defined in another module,
  `iana-if-type.yang`. `identity ethernetCsmacd` is at line 163, with `base iana-interface-type`.
  That one (line 139) has `base if:interface-type`, the base declared in `ietf-interfaces`.
  `iana-if-type` defines 292 identities derived from `iana-interface-type`.
- **The second half, `x--ro interfaces-state`,** is the pre-NMDA state tree. `x` means deprecated.
  It mirrors the `ro` nodes of `interfaces`. Since NMDA, the same `interfaces` tree is read from the
  `<operational>` datastore instead, but the old tree stays for old clients.

### Step 2 — Augment, and finding my way ([`lab8/step2.txt`](lab8/step2.txt))

`ietf-ip` has no top-level container of its own. It is two augments, `augment
"/if:interfaces/if:interface"` (line 148) and one into the deprecated `interfaces-state` (line 560).
The combined tree marks every node it adds with `ip:`. `ipv4!` is a presence container: if it
exists, IPv4 is on. `(ip:subnet)` is a choice between `prefix-length` and `netmask`, and `netmask`
also depends on the feature `{ipv4-non-contiguous-netmasks}?`.

For my address **10.45.1.1/24 on eth1**:

- **Path to its prefix length:**
  `/interfaces/interface[name='eth1']/ipv4/address[ip='10.45.1.1']/prefix-length`
  (`address` is a list keyed by `ip`, so the address is part of the path).
- **RESTCONF URL for the same leaf:**
  `/restconf/data/ietf-interfaces:interfaces/interface=eth1/ietf-ip:ipv4/address=10.45.1.1/prefix-length`.
  The module name appears at the top (`ietf-interfaces:`), and again where the tree crosses into
  the augmenting module (`ietf-ip:ipv4`). Below that, nodes inherit `ietf-ip`, so `address` and
  `prefix-length` need no prefix.

### Step 3 — Check data against a real model ([`lab8/step3.txt`](lab8/step3.txt))

`interfaces.json` now uses 10.45.1.1/24 on eth1 and 10.45.255.1/32 on lo0, and it is `VALID` with
`-t config` against `ietf-interfaces`, `ietf-ip` and `iana-if-type`. I made each break on a copy in
`/tmp`, so the real file was never left broken.

| Break | First message (the cause) | Path reported | Second message (a consequence) |
| --- | --- | --- | --- |
| prefix length 33 | `Unsatisfied range - value "33" is out of the allowed range.` | `…/interface[name='eth1']/ietf-ip:ipv4/address[ip='10.45.1.1']/prefix-length` | `Mandatory choice "subnet" data do not exist.` (the bad leaf was dropped, so neither case is left) |
| type `iana-if-type:ethernet` | `Invalid identityref … identity not found in module "iana-if-type".` | `…/interface[name='eth1']/type` | `Mandatory node "type" instance does not exist.` |
| address 10.45.1.300 | `Failed to convert IPv4 address "10.45.1.300".` | `…/interface[name='eth1']/ietf-ip:ipv4/address/ip` | `List instance is missing its key "ip".` |
| lo0 without a name | `List instance is missing its key "name".` | `/ietf-interfaces:interfaces/interface` | — |

The path in the last row stops at `interface`, because without its key the entry can't be named.

### Step 4 — The lecture's module, for real ([`lab8/step4.txt`](lab8/step4.txt))

`pyang --strict example-vlans.yang` is `CLEAN`, and `vlans-good.json` passes. Each bad file is
rejected by one statement in `example-vlans.yang`:

| File | yanglint's message | Statement that rejected it |
| --- | --- | --- |
| `vlans-bad-name.json` | `"Guest WiFi" does not conform to "[a-z][a-z0-9-]*"` | line 34, `pattern '[a-z][a-z0-9-]*';` on `name` (capitals and a space) |
| `vlans-bad-port.json` | `Invalid leafref value "30" - no target instance "/vl:vlans/vl:vlan/vl:id"` | line 72, the `leafref` `path "/vl:vlans/vl:vlan/vl:id";` on `access-vlan`: VLAN 30 doesn't exist |
| `vlans-bad-range.json` | `value "5000" is out of the allowed range` | line 16, `range "1..4094";` in `typedef vlan-id` |
| `vlans-bad-voice.json` | `A voice VLAN needs a qos-priority.` | line 25, `must "not(purpose = 'voice') or qos-priority"` — the message is its `error-message` |

### Step 5 — My own module, `example-wifi` ([`example-wifi.yang`](example-wifi.yang), [`lab8/step5.txt`](lab8/step5.txt))

`pyang --strict` is `CLEAN`, and its tree matches the one in the handout line for line. How each
rule from the specification is written:

| Rule | YANG |
| --- | --- |
| list of networks keyed by ssid | `container wifi { list network { key "ssid"; … } }` |
| ssid: 1 to 32 characters | `type string { length "1..32"; }` |
| vlan: required, must exist | `type leafref { path "/vl:vlans/vl:vlan/vl:id"; }` + `mandatory true;` (with `import example-vlans { prefix vl; }`) |
| security: three values, default wpa3-personal | `enumeration` + `default "wpa3-personal";` |
| passphrase: 8 to 63, required unless open | `length "8..63"` on the leaf + a `must "security = 'open' or passphrase"` on the **list entry**. It can't be `mandatory true`, because it is only conditionally required |
| bands: one or more of 2.4, 5, 6 | `leaf-list` of `enumeration` with `enum "2.4"; enum "5"; enum "6";` + `min-elements 1;` |
| hidden: default false | `type boolean; default "false";` |
| clients: reported, not set | `config false;` → `+--ro clients?` |

`wifi-good.json` is `VALID`. My two bad files use my own VLANs 45 and 145. Both are rejected:

- `wifi-bad-1.json` (Teras-Staff, `wpa2-personal`, no passphrase) → `A secured network needs a
  passphrase.` at `/example-wifi:wifi/network[ssid='Teras-Staff']`: my `must`.
- `wifi-bad-2.json` (Teras-Cameras on VLAN 245, which isn't defined) → `Invalid leafref value "245"
  - no target instance "/vl:vlans/vl:vlan/vl:id"`: the leafref.
- I also checked one more case: wifi-bad-1 with `security` left out entirely is still rejected.
  libyang evaluates the `must` with the default `wpa3-personal` in place, so the default counts as
  "secured".

### Step 6 — Configuration or state? ([`lab8/step6.txt`](lab8/step6.txt))

| Command | Result | Why |
| --- | --- | --- |
| `yanglint -t config example-vlans.yang vlans-state.json` | rejected: `Unexpected data state node "member-count"` and `"oper-status"` | `-t config` = a configuration datastore (`<running>`/`<candidate>`), where `config false` nodes can't exist |
| `yanglint example-vlans.yang vlans-state.json` | `VALID` | no `-t` = all of a device's data, like `<operational>`: config **and** state |
| `yanglint -p $M $IF interfaces.json` | rejected, 8 messages: `Mandatory node "admin-status"`, `"oper-status"`, `"if-index"`, `statistics/"discontinuity-time"` missing, for both eth1 and lo0 | As full device data, the model's mandatory **state** leaves must be there, and only a device can report them |
| `yanglint -t config example-wifi.yang wifi-clients.json` | rejected: `Unexpected data state node "clients"` | my `clients` is `config false` |
| `yanglint example-wifi.yang wifi-clients.json` | `VALID` | — |

`wifi-good.json` (what I write) belongs in **`<running>`** (or `<candidate>`, then committed). A
device's answer, with `"clients": 12` filled in by the device, comes from **`<operational>`**: the
configuration in use plus the state the device measures.

### Step 7 — Models change ([`lab8/step7.txt`](lab8/step7.txt))

`old/example-wifi.yang` is revision 2026-12-10. The new `example-wifi.yang` adds revision
**2026-12-11** at the top, and an optional `leaf max-clients { type uint16; }`. `pyang -P .
--check-update-from old/example-wifi.yang example-wifi.yang` says **COMPATIBLE**: adding an
optional node breaks nobody.

I tried the three breaking changes on a copy in `/tmp/new`, one at a time, so the real module was
never broken:

| Breaking change | pyang's verdict |
| --- | --- |
| `passphrase` made `mandatory true` | **caught**: `error: the mandatory 'true' is illegally added` |
| `hidden` removed | **caught**: `error: the leaf 'hidden', defined at old/example-wifi.yang:90 is illegally removed` |
| `passphrase` narrowed to `length "12..63"` | **missed**: `COMPATIBLE` (exit 0) |

By the lecture's table (Part 6, following RFC 7950 §11) **all three** are breaking. Narrowing a
length, range or pattern makes values that used to be valid invalid: a 10-character passphrase
that a client sent yesterday is rejected today. So pyang should have caught all three. The reason it didn't is in pyang's
own code: in `pyang/plugins/check_update.py` (2.7.1), `chk_string()` is empty, with the comment
`# FIXME: see types.py; we can't check the length`. Numeric `range`s *are* compared
(`chk_range()`), so narrowing a `uint16` range would have been caught; string `length`s and
`pattern`s are not.

### Lab wrap-up

**Why is an interface's type an `identityref`, not an `enumeration`? What can IANA do without
changing `ietf-interfaces`?** An enumeration is closed: its values are fixed in the module that
defines it, so every new interface type would need a new revision of `ietf-interfaces`. An
identityref accepts any identity derived from a base (`if:interface-type`), in any module. IANA
keeps its own module, `iana-if-type`, with 292 types derived from that base, and can add new types
(a new `identity … { base iana-interface-type; }`) on its own schedule. A vendor can do the same in
its own module. `ietf-interfaces` (RFC 8343) never changes.

**Why is IPv4 added by a separate module's `augment`, rather than written into
`ietf-interfaces`?** Separation and independence. Not every interface or device does IP. IPv4 and
IPv6 are maintained separately, in their own RFC (8344) and revisions. Other protocols (VLAN
sub-interfaces, MPLS, vendor features) extend the same `interface` list the same way, without the
base model knowing about them. A device advertises only the modules it implements, and a client
that doesn't know `ietf-ip` still understands the interface.

**`interfaces.json` is valid as configuration and invalid as a device's full data. What's missing,
and who supplies it?** The mandatory state leaves: `admin-status`, `oper-status`, `if-index`, and
`statistics/discontinuity-time`, for both eth1 and lo0 (Step 6). They are `config false`, so I
can't write them. The **device** supplies them, measured at run time, and a client reads them from
`<operational>`.

**Which mistakes does `pyang --strict` find, and which only `yanglint`? Why can't pyang find the
second kind?** pyang checks the **module**: YANG syntax, undefined prefixes or types, broken
`leafref` paths and XPath in the schema, missing descriptions or namespaces under `--strict`, and
compatibility between revisions. yanglint checks **data** against the module: a prefix length of
33, an unknown identity, `10.45.1.300`, a missing key, a voice VLAN without qos-priority, a
`leafref` to a VLAN that doesn't exist. pyang never sees an instance document, and those mistakes
exist only in data. The module is fine; the data breaks it.

**Which breaking change did `--check-update-from` miss? What would have caught it?** Narrowing
`passphrase` from `length "8..63"` to `"12..63"`. What would catch it:

- Reading the diff against RFC 7950 §11's rules in review: a `length`, `range` or `pattern` may only
  grow.
- A regression test that keeps old valid data (a 10-character passphrase) and validates it with
  yanglint against every new revision. It would be rejected.
- A stricter comparison tool.

---

## Assignment — Give my intent a schema

| File | What it is |
| --- | --- |
| [`intent.yaml`](intent.yaml) | My Week 7 intent, with its header now saying the rules live in the model |
| [`wic2005-intent.yang`](wic2005-intent.yang) | G1/G4: the model, revision 2 (2026-12-11) |
| [`old/wic2005-intent.yang`](old/wic2005-intent.yang) | G4: revision 1 (2026-12-10), the G1 model |
| [`validate.py`](validate.py) | G2: course starter; I wrote `to_json()` |
| [`sync.py`](sync.py) | G2: Week 7's `sync.py`, gated on `validate()`, with its Python checks removed |
| [`tests/`](tests/) | G3: `good.yaml` and 21 `bad-*.yaml`, each breaking one rule |
| [`evidence/`](evidence/) | `tests.txt`, `gate.txt`, `update.txt`, plus `g5.txt` and `shared-model.txt` for my answers. The `run_*.sh` scripts produced them |
| [`scratch/`](scratch/) | G4's breaking copy, and the G5 shared-model experiment. Not my submitted module |

### G1 — The model

```
module: wic2005-intent
  +--rw intent
     +--rw student-id-last4    string
     +--rw vlan* [id]
     |  +--rw id      uint16
     |  +--rw name    string
     +--rw acl
        +--rw entry* [description]
           +--rw description    string
           +--rw action         enumeration
           +--rw src            my-prefix
           +--rw dst            my-prefix
           +--rw protocol?      enumeration
           +--rw port?          inet:port-number
           +--rw log?           boolean          (revision 2)
```

`pyang --strict -p $M/ietf wic2005-intent.yang` is `CLEAN`. Each rule, and the YANG that enforces it:

| Rule | How the model enforces it | Test |
| --- | --- | --- |
| VLAN ids 2 to 4094 | `uint16 { range "2..4094"; }` | `bad-vlan-1`, `bad-vlan-4095` |
| each VLAN listed once | `list vlan { key "id"; }`: a repeated key is a `Duplicate instance` | `bad-vlan-duplicate` |
| at least 6 VLANs | `min-elements 6;` | `bad-five-vlans` |
| names: 1–32 letters, digits, `-`, `_` | `pattern '[A-Za-z0-9_-]{1,32}'` (YANG patterns are anchored) + `mandatory true` | `bad-vlan-name-space`, `bad-vlan-name-33` |
| at least 4 ACL entries | `min-elements 4;` | `bad-three-acl` (keeps a permit, a deny and a port, so only the count is wrong) |
| every entry has a description, unique | `list entry { key "description"; }`: a key is always required, and must be unique | `bad-no-description`, `bad-duplicate-description` |
| ACL order kept | `ordered-by user;` | — |
| addresses only from 10.45.0.0/16, always with a length | `typedef my-prefix`: `inet:ipv4-prefix` (requires `/len`) plus a `pattern` fixing `10.45.` and a length of 16–32 | `bad-src-outside-block`, `bad-dst-outside-block`, `bad-prefix-too-wide` (/8), `bad-no-prefix-length` |
| at least one permit, one deny, one port | three `must` on `container acl`: `count(entry[action = 'permit']) >= 1`, `… 'deny' …`, `count(entry[port]) >= 1` | `bad-no-permit`, `bad-no-deny`, `bad-no-port` |
| a port only on tcp or udp | `when "../protocol = 'tcp' or ../protocol = 'udp'"` on `port` | `bad-port-on-icmp`, `bad-port-on-any` |
| ports 1 to 65535 | `inet:port-number { range "1..65535"; }` (the type alone allows 0) | `bad-port-0`, `bad-port-65536` |
| protocol tcp/udp/icmp/any, default any | `enumeration` + `default "any";` | `bad-protocol-gre` |

Where a raw pattern would be unreadable, I gave the rule its own `error-message`, such as `An
address must be a prefix in my block, 10.45.0.0/16 …` or `The ACL needs at least one deny entry.`

I tested each rule as I wrote it, as the lecture's `must` tip says. That caught two mistakes in my
**tests** (one test never actually set the port; a 3-entry ACL also had no deny). It also showed
that a port with `protocol` left out is rejected, because libyang evaluates the `when` with the
default `any` in place.

### G2 — The gate

`to_json()` only renames and nests:

- `student_id_last4` becomes `student-id-last4`.
- `vlans` becomes `vlan`.
- `acl` becomes `acl/entry`.

Each value is copied as it is, and a missing key stays missing, so `mandatory` and `min-elements`
see it. VLAN 4095 reaches yanglint as 4095. `--emit-json` writes the JSON before yanglint runs, so
it is written for invalid intents too.

`sync.py` calls `validate()` before anything else in `main()`. On `INVALID` it prints yanglint's
messages and exits 1, before it creates a client, reads credentials or logs in.
`check_intent()` and its `ipaddress`/`re` checks are gone. The only intent code left is
`acl_entry()`, which fills in API defaults so entries can be compared. It doesn't check anything.

### G3 — Proving it

- [`evidence/tests.txt`](evidence/tests.txt): `sh run_tests.sh` gives **22 tests, `All tests
  behaved as expected.`** `good.yaml` is accepted, and all 21 `bad-*.yaml` are rejected, each by
  the rule it's named after.
- [`evidence/gate.txt`](evidence/gate.txt): `sync.py tests/bad-port-on-icmp.yaml --dry-run` stops
  with `INVALID … stopping before any request`, exit 1. With `env -u LAB_USERNAME -u LAB_PASSWORD`
  it stops in exactly the same way, not with "Set LAB_USERNAME…".
  - The API's access log has **0 lines before and 0 after**, and the audit shows 0 writes.
  - For contrast, the valid intent then reaches the API: 3 requests, a plan of 12 changes,
    0 writes.

### G4 — Changing the model ([`evidence/update.txt`](evidence/update.txt))

Revision 2 (2026-12-11) adds `leaf log { type boolean; }` to ACL entries. It is optional, with no
default. `pyang -P $M/ietf --check-update-from old/wic2005-intent.yang wic2005-intent.yang` →
**COMPATIBLE**. My revision-1 `intent.yaml` and all 22 tests behave the same under revision 2.

The breaking change, in `scratch/wic2005-intent.yang` only: I removed `enum icmp` from `protocol`.
pyang flags it twice:

- `the enum 'icmp', defined at old/wic2005-intent.yang:135 is illegally removed`
- `the value for enum 'any', has changed from 3 to 2`

The second is a consequence of the first: enums without an explicit `value` are numbered by
position.

### G5 — My answers

**Which rules could I not express in YANG, or only awkwardly? Where should they live, and why?**
([`evidence/g5.txt`](evidence/g5.txt))

- **A prefix with host bits set.** `10.45.40.5/24` is `VALID` under my model: `inet:ipv4-prefix`
  and my pattern check the text, not the arithmetic. The lab API rejects it with `422 "src must be
  a network in CIDR form"`, because Python's `ip_network(strict=True)` checks that the host bits
  are zero. In YANG this would need an enormous pattern per prefix length, since XPath 1.0 has no
  bitwise operators.
- **"Inside my block"** I *could* express, but only as text: a regex on dotted decimals. It works
  for a /16 on an octet boundary, but it isn't "subnet of", and it would be a mess for a /20 or
  for IPv6.
- **Rules about meaning:** an entry shadowed by an earlier one (never matched), two entries that
  are identical apart from their description, or an address range that matches no VLAN. These
  need comparisons across entries and address arithmetic. XPath can count and compare strings, but
  it can't reason about overlapping prefixes.
- **Where they should live:** in the server or device that owns the data, which must check every
  write anyway (the API's 422 shows it does). A separate "semantic lint" step after the schema
  check could catch them earlier; that step is code, because it needs address arithmetic. The
  schema stays the contract: the structure, types and ranges that everyone can check with the
  same public file.

**My address rule is about my own block. How would one shared model express "the owner's
block"?** The block becomes data, not a constant. The model already has `student-id-last4`, and
XPath 1.0 can derive NN from it:

`must "starts-with(., concat('10.', number(substring(/si:intent/si:student-id-last4, 3)), '.')) and
number(substring-after(., '/')) >= 16"`

`number()` turns `"07"` into 7, as the lab's rule requires. I tested this in
[`scratch/shared/shared-intent.yang`](scratch/shared/shared-intent.yang)
([`evidence/shared-model.txt`](evidence/shared-model.txt)):

- owner 1945 accepts `10.45.20.0/24` and rejects `10.7.20.0/24`;
- owner 4207 does the opposite;
- both reject `10.45.0.0/8`.

That only checks that the data is consistent with whatever id it claims. Proving the id really is
the owner's is authorisation, so it belongs on the server. The API knows who logged in, and could
fill in or check the block from that; in NETCONF/RESTCONF terms, that is NACM-style access
control.

**In Week 7's API, which data would be `config false`?**

1. The **devices** inventory (`/api/v1/devices`): `model`, `os_version`, `mgmt_ip`. It is
   discovered, not set, and the API only allows GET.
2. The **ACL entry `id`**, assigned by the server on POST and marked `readOnly` in its OpenAPI.
3. The **audit log** (`/api/v1/lab/audit`): what was actually changed, and when.

Others include `X-Total-Count`, token expiry and the rate-limit bucket.

**If the API validated against my model, what would its 422 tell a client that it can't now?**
Today, `PUT /vlans/4095` gives `422 {"error": "id must be a VLAN number from 1 to 4094"}`. That is
one English sentence, and it doesn't even agree with my rule (VLAN 1 is not mine to set).

Validated against a model, the error would carry:

- the exact **path** of the offending node (`/wic2005-intent:intent/vlan/id`);
- **which** constraint failed: the range, a `must` and its `error-message`, a `when`, or a missing
  key;
- every problem at once, rather than only the first.

In RESTCONF form, that is `error-type`, `error-tag` (`invalid-value`, `data-missing`),
`error-path` and `error-message`.

Above all, client and server would share one published contract. The client can run the same
check before it sends anything (as `sync.py` now does), and gets the same answer.

**Which change in G4 would break `sync.py` or someone else's client, and why didn't mine?** The
scratch change, removing `icmp`, would break both:

- My own intent's first entry (`netmgmt-ping-all`) is `icmp`. Under that revision `validate()`
  would reject it, and `sync.py` would refuse to run an intent that worked yesterday.
- Any client that stored enums by number would see `any` silently become 2.

Revision 2 doesn't break mine, because it only adds an optional leaf with no default: every
revision-1 document means the same under revision 2. Still, adding isn't free for everyone
([`evidence/g5.txt`](evidence/g5.txt)):

- A strict client still on revision 1 rejects data that uses the new field: `Node "log" not found
  as a child of "entry"`. That is why devices advertise which revisions they implement.
- My `sync.py` accepts `log: true` and then **silently ignores** it, because `acl_entry()` copies
  only the fields the API has. If the API later supported logging, sync would never apply it, and
  wouldn't notice the drift.

**A measured round-trip time for each entry: configuration or state?** State. Nobody sets it; the
network measures it. In YANG it is a node marked `config false`, for example
`leaf rtt { type uint32; units "milliseconds"; config false; }`. In the tree it shows as `+--ro`,
like `clients` in Step 6. It must never be in `intent.yaml` or in `-t config` data. I would read
it from the NMDA **`<operational>`** datastore: the configuration in use, plus state.

---

## AI use

I used Claude to understand the lab and troubleshoot the lab.
