#!/bin/bash
# G5 experiments. Run on the laptop from week8/, credentials exported in this shell (never in a file):
#     bash evidence/run_g5.sh > evidence/g5.txt 2>&1
export MSYS_NO_PATHCONV=1
: "${LAB_USERNAME:?export LAB_USERNAME first}" "${LAB_PASSWORD:?export LAB_PASSWORD first}"
X() { docker exec -e LAB_USERNAME -e LAB_PASSWORD yanglab bash -c "$1"; }
echo "### 1. A prefix with host bits set: 10.45.40.5/24"
X 'sed "s#src: 10.45.40.0/24#src: 10.45.40.5/24#" intent.yaml > /tmp/hostbits.yaml; grep -n "10.45.40.5" /tmp/hostbits.yaml'
echo; echo '$ python3 validate.py /tmp/hostbits.yaml            # my model'
X 'python3 validate.py /tmp/hostbits.yaml; echo "(exit $?)"'
echo; echo '$ POST /api/v1/acl/entries with src 10.45.40.5/24   # the lab API'
X 'A=http://api:8000/api/v1; T=$(curl -s -X POST $A/auth/token -H "Content-Type: application/json" -d "{\"username\": \"$LAB_USERNAME\", \"password\": \"$LAB_PASSWORD\"}" | python3 -c "import json,sys; print(json.load(sys.stdin)[\"token\"])"); curl -si -X POST $A/acl/entries -H "Authorization: Bearer $T" -H "Content-Type: application/json" -d "{\"action\": \"permit\", \"src\": \"10.45.40.5/24\", \"dst\": \"10.45.20.0/24\", \"protocol\": \"udp\", \"port\": 5060, \"description\": \"voice-sip-to-pbx\"}" | grep -E "^HTTP|error"'
echo; echo '$ PUT /api/v1/vlans/4095   # the API'"'"'s 422, for comparison with the model'"'"'s message'
X 'A=http://api:8000/api/v1; T=$(curl -s -X POST $A/auth/token -H "Content-Type: application/json" -d "{\"username\": \"$LAB_USERNAME\", \"password\": \"$LAB_PASSWORD\"}" | python3 -c "import json,sys; print(json.load(sys.stdin)[\"token\"])"); curl -si -X PUT $A/vlans/4095 -H "Authorization: Bearer $T" -H "Content-Type: application/json" -d "{\"name\": \"staff\"}" | grep -E "^HTTP|error"'
echo '$ python3 validate.py tests/bad-vlan-4095.yaml'; X 'python3 validate.py tests/bad-vlan-4095.yaml'

echo; echo "### 2. Revision 2's log flag, used in an intent"
X 'sed "s#port: 22, description: netmgmt-ssh-servers}#port: 22, log: true, description: netmgmt-ssh-servers}#" intent.yaml > /tmp/log.yaml; grep -n "log: true" /tmp/log.yaml'
echo '$ python3 validate.py /tmp/log.yaml'; X 'python3 validate.py /tmp/log.yaml; echo "(exit $?)"'
echo '$ python3 validate.py /tmp/log.yaml --emit-json /tmp/log.json; yanglint -t config old/wic2005-intent.yang /tmp/log.json   # revision 1'
X 'python3 validate.py /tmp/log.yaml --emit-json /tmp/log.json >/dev/null; yanglint -t config old/wic2005-intent.yang /tmp/log.json; echo "(exit $?)"'
echo '$ python3 sync.py /tmp/log.yaml --dry-run | grep -E "VALID|Plan|ssh"'
X 'python3 sync.py /tmp/log.yaml --dry-run | grep -E "VALID|Plan|ssh"'
