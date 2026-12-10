#!/bin/bash
# Step 3: check data against real models; then break it one change at a time (on copies in /tmp).
M=/usr/local/share/yang/modules
IF="$M/ietf/ietf-interfaces.yang $M/ietf/ietf-ip.yang $M/iana/iana-if-type.yang"
check() { echo "\$ yanglint -t config -p \$M \$IF $1 && echo VALID"; yanglint -t config -p $M $IF "$1" && echo VALID; echo "(exit $?)"; echo; }
check interfaces.json
break_it() {  # $1 = label, $2 = python expression that changes d
  echo "== break: $1"
  python3 -c "import json; d=json.load(open('interfaces.json')); i=d['ietf-interfaces:interfaces']['interface']; $2; json.dump(d, open('/tmp/broken.json','w'), indent=2)"
  check /tmp/broken.json
}
break_it "prefix length 33"                 "i[0]['ietf-ip:ipv4']['address'][0]['prefix-length']=33"
break_it "type iana-if-type:ethernet"       "i[0]['type']='iana-if-type:ethernet'"
break_it "address 10.45.1.300"              "i[0]['ietf-ip:ipv4']['address'][0]['ip']='10.45.1.300'"
break_it "remove lo0's name"                "del i[1]['name']"
