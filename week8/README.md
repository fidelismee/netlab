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
