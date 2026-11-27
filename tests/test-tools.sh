#!/bin/bash
# Functional smoke test for every huntkit tool.
# Usage: docker run --rm -v "$PWD/tests:/tests" --entrypoint bash esoj/huntkit /tests/test-tools.sh
# Local target: python http.server on :8000. subfinder/gau/dig/whois need internet.
T=http://127.0.0.1:8000
W=/tmp/wl.txt
mkdir -p /tmp/www/admin && cd /tmp/www && echo '<html><head><title>hk</title></head><body>hi <a href="/admin/">a</a></body></html>' > index.html && echo ok > admin/index.html && echo secret > backup.zip
printf 'admin\nbackup.zip\nnope\nindex.html\n' > $W
python3 -m http.server 8000 >/dev/null 2>&1 &
sleep 2
cd /tmp

PASS=(); FAIL=()
run() { # name, grep-pattern, command...
  local name=$1 pat=$2; shift 2
  local out; out=$(timeout 300 bash -c "$*" 2>&1)
  if echo "$out" | grep -qiE -- "$pat"; then PASS+=("$name"); echo "[PASS] $name"
  else FAIL+=("$name"); echo "[FAIL] $name"; echo "$out" | tail -15 | sed 's/^/    /'; fi
}

run httpx     'hk|200'           "echo $T | httpx -silent -title -status-code -no-color"
run ffuf      'backup.zip'       "ffuf -u $T/FUZZ -w $W -mc 200,301 -s"
run gobuster  'backup.zip'       "gobuster dir -u $T -w $W -q --no-color"
run dirb      'backup.zip'       "dirb $T $W -S"
run dirsearch 'backup.zip'       "dirsearch -u $T -w $W -q --no-color"
run nuclei    'tech|http|INF.*Templates loaded|No results' "nuclei -u $T -tags tech -silent -nc -duc || nuclei -u $T -tags tech -nc 2>&1"
run dalfox    'Finish|No vuln|scan'  "dalfox url '$T/?q=test' --silence --no-color --skip-bav --skip-mining-all; echo rc=\$?; dalfox version"
run unfurl    '^example.com$'    "echo 'https://example.com/a?b=c' | unfurl domains"
run naabu     '127.0.0.1:8000'   "naabu -host 127.0.0.1 -p 8000 -s c -silent"
run nmap      '8000/tcp open'    "nmap -Pn -p 8000 127.0.0.1"
run nmap-nse  'http-title'       "nmap -Pn -p 8000 --script http-title 127.0.0.1"
run whatweb   'Title\[hk\]|hk'   "whatweb --color=never $T"
run wafw00f   'No WAF|behind'    "wafw00f $T"
run sqlmap    'not injectable|do not appear|all tested parameters' "sqlmap -u '$T/?id=1' --batch --level 1 --risk 1 --technique=B --flush-session"
run hydra     'valid password|completed'  "hydra -l a -p b -s 8000 127.0.0.1 http-get /"
run wpscan    'does not seem to be running WordPress|Scan Aborted|WordPress' "wpscan --url $T --no-banner --disable-tls-checks"
run chromium  '^CHROMIUM_OK$'    "cd /tmp && chromium --headless --disable-gpu --screenshot=/tmp/c.png $T; [ \"\$(head -c 4 /tmp/c.png | tail -c 3)\" = PNG ] && echo CHROMIUM_OK"
run aquatone  '\.png'            "echo $T | aquatone -out /tmp/aq -silent; ls /tmp/aq/screenshots/"
run eyeballer 'old_looking|login|homepage|custom404|parked|Pred' "python3 -c \"from PIL import Image; Image.new('RGB',(800,600),'white').save('/tmp/shot.png')\" && cd /opt/eyeballer && ./eyeballer.py --weights bishop-fox-pretrained-v3.h5 predict /tmp/shot.png"
run katana    '/admin/'          "katana -u $T -silent -nc -d 2"
run katana-headless '/admin/'    "katana -u $T -silent -nc -d 2 -headless -no-sandbox -system-chrome-path /usr/local/bin/chromium"
run gf        'Usage|list|^$|patterns' "gf -list; echo rc=\$?"
run qsreplace 'q=FUZZ'           "echo 'https://example.com/?q=1' | qsreplace FUZZ"
run eyeballer-url '\"url\": \"http://127.0.0.1:8000\"' "cd /opt/eyeballer && ./eyeballer.py --weights bishop-fox-pretrained-v3.h5 predict-url $T 2>/dev/null"
run playwright 'Version'         "playwright --version"
run py-db     '^DB_OK$'          "python3 -c 'import mysql.connector, psycopg; print(\"DB_OK\")'"
run ssh       'OpenSSH'          "ssh -V"
run custom-wl 'common_wp_pass'   "ls \$WORDLISTS/custom"
# passive / internet-dependent
run subfinder 'hackerone\.com'    "subfinder -d hackerone.com -silent -timeout 20 -max-time 2 | head -5"
run gau       'http'             "gau --providers otx,wayback --threads 2 --timeout 30 example.com | head -5"
run dig       'ANSWER SECTION|status: NOERROR' "dig example.com"
run whois     'Domain Name|domain' "whois example.com | head -20"
run jq        '^2$'              "echo '{\"a\":2}' | jq .a"
run git       'git version'      "git --version"
run wget      'ok'               "wget -qO- $T/admin/"
run pip       'pip '             "pip --version"
run wordlists 'common.txt'       "ls \$WORDLISTS/seclists/Discovery/Web-Content/ | grep -x common.txt; test -e \$WORDLISTS/dirb/common.txt && test -e \$WORDLISTS/nmap.lst && test -d \$ADDONS/nmap && echo common.txt"

echo; echo "PASS (${#PASS[@]}): ${PASS[*]}"; echo "FAIL (${#FAIL[@]}): ${FAIL[*]}"
[ ${#FAIL[@]} -eq 0 ]
