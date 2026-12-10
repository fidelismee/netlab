#!/bin/bash
# G3 gate.txt: sync.py on a bad intent stops at the model, with and without credentials.
# Run on the laptop from week8/, with the credentials exported in this shell (never in a file):
#     export LAB_USERNAME=... LAB_PASSWORD=...;  bash evidence/run_gate.sh > evidence/gate.txt
export MSYS_NO_PATHCONV=1
: "${LAB_USERNAME:?export LAB_USERNAME first}" "${LAB_PASSWORD:?export LAB_PASSWORD first}"
BAD=tests/bad-port-on-icmp.yaml
api_log() { docker logs api 2>&1 | grep -c '"' ; }
echo "### gate.txt — sync.py on $BAD: it must stop at the model, before any request"; date -u
echo; echo "API access-log lines before: $(api_log)"
echo; echo "\$ python3 sync.py $BAD --dry-run          # credentials in the environment"
docker exec -e LAB_USERNAME -e LAB_PASSWORD yanglab python3 sync.py $BAD --dry-run; echo "(exit $?)"
echo; echo "\$ env -u LAB_USERNAME -u LAB_PASSWORD python3 sync.py $BAD --dry-run"
docker exec -e LAB_USERNAME -e LAB_PASSWORD yanglab env -u LAB_USERNAME -u LAB_PASSWORD python3 sync.py $BAD --dry-run; echo "(exit $?)"
echo; echo "API access-log lines after:  $(api_log)   (unchanged: no request reached the API)"
echo; echo '$ curl -s http://api:8000/api/v1/lab/audit'; docker exec yanglab curl -s http://api:8000/api/v1/lab/audit
echo; echo "For contrast, the same command on the valid intent gets as far as the API:"
echo "\$ python3 sync.py intent.yaml --dry-run"
docker exec -e LAB_USERNAME -e LAB_PASSWORD yanglab python3 sync.py intent.yaml --dry-run; echo "(exit $?)"
echo; echo "API access-log lines now:    $(api_log)"
