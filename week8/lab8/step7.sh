#!/bin/bash
# Step 7: is a change safe for existing clients? Breaking changes are tried on copies in /tmp/new.
echo '$ diff old/example-wifi.yang example-wifi.yang'; diff old/example-wifi.yang example-wifi.yang
echo; echo '$ pyang --strict example-wifi.yang && echo CLEAN'; pyang --strict example-wifi.yang && echo CLEAN
echo; echo '$ pyang -P . --check-update-from old/example-wifi.yang example-wifi.yang && echo COMPATIBLE'
pyang -P . --check-update-from old/example-wifi.yang example-wifi.yang && echo COMPATIBLE; echo "(exit $?)"
try() {  # $1 = label, $2 = python that edits s
  mkdir -p /tmp/new; python3 -c "s=open('example-wifi.yang').read(); $2; open('/tmp/new/example-wifi.yang','w').write(s)"
  echo; echo "== breaking change: $1"
  diff example-wifi.yang /tmp/new/example-wifi.yang
  echo '$ pyang -P . --check-update-from old/example-wifi.yang /tmp/new/example-wifi.yang && echo COMPATIBLE'
  pyang -P . --check-update-from old/example-wifi.yang /tmp/new/example-wifi.yang && echo COMPATIBLE; echo "(exit $?)"
}
try "make passphrase mandatory" "s=s.replace('length \"8..63\";\n        }\n', 'length \"8..63\";\n        }\n        mandatory true;\n',1)"
try "remove hidden" "import re; s=re.sub(r'      leaf hidden \{.*?\n      \}\n', '', s, flags=re.S)"
try "narrow passphrase to 12..63" "s=s.replace('length \"8..63\"', 'length \"12..63\"')"
