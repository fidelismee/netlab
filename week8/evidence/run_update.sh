#!/bin/bash
# G4 update.txt: revision 2 is backward compatible; a breaking change (in scratch/) is flagged.
# Run in yanglab, from /lab:  bash evidence/run_update.sh > evidence/update.txt 2>&1
M=/usr/local/share/yang/modules
echo "### update.txt — revision 2 of wic2005-intent against revision 1 (old/)"
echo; echo '$ diff old/wic2005-intent.yang wic2005-intent.yang'; diff old/wic2005-intent.yang wic2005-intent.yang
echo; echo '$ pyang --strict -p $M/ietf wic2005-intent.yang && echo CLEAN'; pyang --strict -p $M/ietf wic2005-intent.yang && echo CLEAN
echo; echo '$ pyang -P $M/ietf --check-update-from old/wic2005-intent.yang wic2005-intent.yang && echo COMPATIBLE'
pyang -P $M/ietf --check-update-from old/wic2005-intent.yang wic2005-intent.yang && echo COMPATIBLE; echo "(exit $?)"
echo; echo '$ python3 validate.py intent.yaml          # my revision-1 intent is still valid under revision 2'
python3 validate.py intent.yaml; echo "(exit $?)"

echo; echo "### A breaking change, in a scratch copy only: remove the protocol value icmp"
mkdir -p scratch && cp wic2005-intent.yang scratch/
python3 - <<'PY'
import re
p = "scratch/wic2005-intent.yang"
s = open(p).read()
s = re.sub(r"            enum icmp \{\n.*?\n            \}\n", "", s, count=1, flags=re.S)
open(p, "w").write(s)
PY
echo '$ diff wic2005-intent.yang scratch/wic2005-intent.yang'; diff wic2005-intent.yang scratch/wic2005-intent.yang
echo; echo '$ pyang -P $M/ietf --check-update-from old/wic2005-intent.yang scratch/wic2005-intent.yang && echo COMPATIBLE'
pyang -P $M/ietf --check-update-from old/wic2005-intent.yang scratch/wic2005-intent.yang && echo COMPATIBLE; echo "(exit $?)"
echo; echo "Why it breaks: my own intent's first entry, netmgmt-ping-all, is protocol icmp. Valid under"
echo "revision 1, it would be rejected under this scratch revision — existing data stops being valid."
