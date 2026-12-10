#!/bin/bash
# Step 4: the lecture's module, checked by the real tools.
echo '$ pyang --strict example-vlans.yang && echo CLEAN'; pyang --strict example-vlans.yang && echo CLEAN
echo; echo '$ pyang -f tree example-vlans.yang'; pyang -f tree example-vlans.yang
echo; echo '$ for f in vlans-good.json vlans-bad-*.json; do echo "== $f"; yanglint -t config example-vlans.yang $f; done'
for f in vlans-good.json vlans-bad-*.json; do echo "== $f"; yanglint -t config example-vlans.yang $f; echo "(exit $?)"; done
