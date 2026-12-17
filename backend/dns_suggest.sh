#!/usr/bin/env bash
# check-dns.sh — probe domestic DNS suggestions and print an updated Go block.
#
# For each IP it:
#   1. verifies the address is registered to Iran (RIPEstat RIR country,
#      falling back to the RIPE whois "country:" field) — non-IR IPs are dropped
#   2. sends real DNS queries and drops servers that don't answer properly
#   3. labels survivors (known service name, else RIPE whois org name)
#
# Run from a network INSIDE Iran: many of these resolvers only answer
# Iranian source IPs, so testing from abroad gives false "dead" results.
#
#   chmod +x check-dns.sh
#   ./check-dns.sh > dns_suggestions.go     # report -> stderr, Go -> stdout
#
# Works with macOS's stock bash 3.2 and needs only dig, whois and curl.
set -u

TEST_DOMAINS="digikala.com aparat.com google.com"
TIMEOUT=2   # seconds per DNS try
TRIES=2

IPS="
217.218.127.127 217.218.155.155 37.156.145.21 46.224.1.42
78.157.42.100 78.157.42.101 80.191.40.41 81.91.144.116
91.99.101.12 91.245.229.1 92.119.56.162 178.22.122.100
185.51.200.2 185.51.200.10 185.51.200.50 185.55.225.25
185.55.226.26 185.97.117.187 185.113.59.253 185.161.112.33
185.161.112.34 185.186.242.161 185.187.84.15 185.231.182.126
194.36.174.161 194.225.62.80 194.225.73.141 213.176.123.5
2.188.21.130 2.188.21.131 2.188.21.132 2.189.44.44
194.225.152.10 185.53.143.3 81.163.3.1 81.163.3.2
89.144.144.144 5.145.112.38 5.145.112.39 31.24.234.37
2.185.239.133 2.185.239.134 2.185.239.136 2.185.239.137
2.185.239.138 2.185.239.139 85.185.85.6 217.219.132.88
80.191.209.105
"

# Known operators. Anything not listed here is labelled from RIPE whois.
known_label() {
  case "$1" in
    217.218.127.127|217.218.155.155) echo "ITC (DCI) DNS" ;;
    78.157.42.100|78.157.42.101)     echo "Electro DNS" ;;
    178.22.122.100|185.51.200.2)     echo "Shecan DNS" ;;
    185.55.225.25|185.55.226.26)     echo "Begzar DNS" ;;
    194.225.152.10)                  echo "IPM (IRANET) DNS" ;;
    194.225.62.80)                   echo "Tehran University of Medical Sciences DNS" ;;
    213.176.123.5)                   echo "IROST DNS" ;;
    185.53.143.3)                    echo "Mobinhost DNS" ;;
    81.163.3.1|81.163.3.2)           echo "Rasana Pishtaz DNS" ;;
    89.144.144.144)                  echo "Andishe Sabz Khazar DNS" ;;
    5.145.112.38|5.145.112.39)       echo "E-Money Net Developers 24 DNS" ;;
    31.24.234.37)                    echo "Tehran Municipality ICT DNS" ;;
    185.161.112.33|185.161.112.34)   echo "Parvaz System DNS" ;;
    2.185.239.13[3-9]|85.185.85.6|217.219.132.88|80.191.209.105)
                                     echo "TCI DNS" ;;
    *) echo "" ;;
  esac
}

trim() { sed 's/^[[:space:]]*//;s/[[:space:]]*$//'; }

# whois output is cached in $WHOIS for the current IP.
WHOIS=""
load_whois() { WHOIS=$(whois -h whois.ripe.net "$1" 2>/dev/null); }

whois_field() {  # first value of a whois attribute
  printf '%s\n' "$WHOIS" | awk -F':' -v k="$1" \
    'tolower($1)==k { sub(/^[^:]*:[[:space:]]*/, ""); print; exit }' | trim
}

# Registry country of an IP: RIPEstat first, whois "country:" as fallback.
ip_country() {
  local cc
  cc=$(curl -s --max-time 8 \
        "https://stat.ripe.net/data/rir-stats-country/data.json?resource=$1" \
      | sed -n 's/.*"location"[[:space:]]*:[[:space:]]*"\([A-Za-z][A-Za-z]\)".*/\1/p' \
      | head -1)
  [ -z "$cc" ] && cc=$(whois_field country)
  printf '%s' "$cc" | tr '[:lower:]' '[:upper:]'
}

whois_label() {
  local org key
  for key in org-name descr netname; do
    org=$(whois_field "$key")
    [ -n "$org" ] && break
  done
  printf '%s' "${org:-Iranian ISP}" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

# Prints "ok <avg_ms>" or "fail <reason>".
probe() {
  local ip=$1 d out status ms total=0 n=0
  for d in $TEST_DOMAINS; do
    out=$(dig @"$ip" "$d" A +time=$TIMEOUT +tries=$TRIES 2>&1)
    status=$(printf '%s\n' "$out" | sed -n 's/.*status: \([A-Z]*\).*/\1/p' | head -1)
    if [ "$status" != "NOERROR" ] || ! printf '%s\n' "$out" | grep -q 'ANSWER: [1-9]'; then
      echo "fail ${status:-timeout} on $d"
      return
    fi
    ms=$(printf '%s\n' "$out" | sed -n 's/^;; Query time: \([0-9]*\) msec.*/\1/p')
    total=$((total + ${ms:-0})); n=$((n + 1))
  done
  echo "ok $((total / n))"
}

seen=" "
go_lines=""
alive=0; dead=0; foreign=0

for ip in $IPS; do
  case "$seen" in *" $ip "*) echo "DUP      $ip (skipped)" >&2; continue ;; esac
  seen="$seen$ip "

  load_whois "$ip"
  cc=$(ip_country "$ip")
  if [ "$cc" != "IR" ]; then
    printf 'NOT-IR   %-16s country=%s\n' "$ip" "${cc:-unknown}" >&2
    foreign=$((foreign + 1))
    continue
  fi

  res=$(probe "$ip")
  if [ "${res%% *}" = "ok" ]; then
    ms=${res#ok }
    label=$(known_label "$ip")
    [ -z "$label" ] && label=$(whois_label)
    printf 'OK       %-16s %4s ms  %s\n' "$ip" "$ms" "$label" >&2
    go_lines="$go_lines$(printf '\t{IP: "%s", Description: "%s"},' "$ip" "$label")
"
    alive=$((alive + 1))
  else
    printf 'DEAD     %-16s %s\n' "$ip" "${res#fail }" >&2
    dead=$((dead + 1))
  fi
done

echo "--- $alive working, $dead dead, $foreign not in Iranian ranges ---" >&2

echo "var domesticDNSSuggestions = []Suggestion{"
printf '%s' "$go_lines"
echo "}"