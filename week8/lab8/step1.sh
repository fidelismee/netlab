#!/bin/bash
# Step 1: read a real model, ietf-interfaces (RFC 8343).
M=/usr/local/share/yang/modules
echo '$ pyang --version; yanglint --version'; pyang --version; yanglint --version
echo; echo '$ pyang -f tree $M/ietf/ietf-interfaces.yang'
pyang -f tree $M/ietf/ietf-interfaces.yang
echo; echo '$ grep -n "identity ethernetCsmacd" $M/iana/iana-if-type.yang'
grep -n -A4 "identity ethernetCsmacd" $M/iana/iana-if-type.yang
echo; echo '$ grep -n "identity iana-interface-type" -A3 $M/iana/iana-if-type.yang'
grep -n "identity iana-interface-type" -A3 $M/iana/iana-if-type.yang
echo; echo "identities derived from iana-interface-type: $(grep -c 'base iana-interface-type' $M/iana/iana-if-type.yang)"
