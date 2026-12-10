#!/bin/bash
# Step 2: ietf-ip augments ietf-interfaces.
M=/usr/local/share/yang/modules
echo '$ pyang -f tree $M/ietf/ietf-ip.yang | head'; pyang -f tree $M/ietf/ietf-ip.yang | head
echo; echo '$ pyang -f tree --tree-path /interfaces/interface/ipv4/address $M/ietf/ietf-interfaces.yang $M/ietf/ietf-ip.yang'
pyang -f tree --tree-path /interfaces/interface/ipv4/address $M/ietf/ietf-interfaces.yang $M/ietf/ietf-ip.yang
echo; echo '$ grep -n "augment" $M/ietf/ietf-ip.yang'; grep -n "augment" $M/ietf/ietf-ip.yang
