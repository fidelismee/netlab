#!/bin/bash
# Step 6: configuration or state? -t config = a configuration datastore; no -t = all of a device's data.
M=/usr/local/share/yang/modules
IF="$M/ietf/ietf-interfaces.yang $M/ietf/ietf-ip.yang $M/iana/iana-if-type.yang"
run() { echo "\$ $1"; eval "$1"; echo "(exit $?)"; echo; }
run "yanglint -t config example-vlans.yang vlans-state.json"
run "yanglint example-vlans.yang vlans-state.json && echo VALID"
run "yanglint -p \$M \$IF interfaces.json"
run "yanglint -t config example-wifi.yang wifi-clients.json && echo VALID"
run "yanglint example-wifi.yang wifi-clients.json && echo VALID"
