#!/bin/bash
# Step 5: my own module, example-wifi, and data it must accept and reject.
echo '$ pyang --strict example-wifi.yang && echo CLEAN'; pyang --strict example-wifi.yang && echo CLEAN
echo; echo '$ pyang -f tree example-wifi.yang'; pyang -f tree example-wifi.yang
echo; echo '$ yanglint -t config example-wifi.yang wifi-good.json && echo VALID'
yanglint -t config example-wifi.yang wifi-good.json && echo VALID
for f in wifi-bad-1.json wifi-bad-2.json; do
  echo; echo "\$ yanglint -t config example-wifi.yang $f && echo VALID"
  yanglint -t config example-wifi.yang $f && echo VALID; echo "(exit $?)"
done
# Extra: security left out means the default, wpa3-personal, so the passphrase is still required.
python3 -c "import json; d=json.load(open('wifi-bad-1.json')); del d['example-wifi:wifi']['network'][1]['security']; json.dump(d, open('/tmp/default-security.json','w'))"
echo; echo '$ yanglint -t config example-wifi.yang /tmp/default-security.json   # wifi-bad-1 with security left out (default wpa3-personal)'
yanglint -t config example-wifi.yang /tmp/default-security.json && echo VALID; echo "(exit $?)"
