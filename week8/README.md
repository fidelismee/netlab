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
