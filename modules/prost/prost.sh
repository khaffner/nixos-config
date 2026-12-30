#!/usr/bin/env bash
# The prost command. Nix prepends the PROST_* variables (see cli.nix) and api.sh.

usage() {
  cat <<USAGE
Usage: prost <command>

  overview               Table of every device's latest report
  html [FILE]            Write an HTML overview of all devices (default $PROST_STATE_DIR/overview.html)
  report                 Run the osquery queries now and write this device's report
  device-id              This device's Syncthing device ID
  discover-device        List device IDs and addresses in the LAN discovery cache
  add-device [NAME] ID   Pair with another Prost device (run on both devices the first time)
  remove-device NAME|ID  Unpair a device
  status                 Syncthing status: folder state, which devices are online, sync progress
  syncthing ARGS...      Run 'syncthing cli' against the Prost Syncthing instance

Reports live in $PROST_REPORTS_DIR. Pairings live in $PROST_SYNCTHING_DIR.
USAGE
}

read_battery_attribute() {
  local path=$1 value
  if [ ! -e "$path" ]; then
    return 0
  fi
  if [ ! -r "$path" ]; then
    echo "prost: cannot read battery attribute $path" >&2
    return 1
  fi
  if ! IFS= read -r value < "$path"; then
    echo "prost: failed to read battery attribute $path" >&2
    return 1
  fi
  printf '%s' "$value"
}

battery_sysfs_json() {
  local dir=/sys/class/power_supply/BAT0 present capacity state cycle_count energy_full energy_full_design
  if [ ! -d "$dir" ]; then
    printf '[]'
    return
  fi

  present=$(read_battery_attribute "$dir/present")
  if [ "$present" = 0 ]; then
    printf '[]'
    return
  fi

  capacity=$(read_battery_attribute "$dir/capacity")
  state=$(read_battery_attribute "$dir/status")
  cycle_count=$(read_battery_attribute "$dir/cycle_count")
  energy_full=$(read_battery_attribute "$dir/energy_full")
  energy_full_design=$(read_battery_attribute "$dir/energy_full_design")

  jq -n \
    --arg capacity "$capacity" \
    --arg state "$state" \
    --arg cycle_count "$cycle_count" \
    --arg energy_full "$energy_full" \
    --arg energy_full_design "$energy_full_design" \
    'def value_or_null: if . == "" then null else . end;
    [{
      percent_remaining: ($capacity | value_or_null),
      state: ($state | value_or_null),
      cycle_count: ($cycle_count | value_or_null),
      health: (
        ($energy_full | try tonumber catch null) as $full
        | ($energy_full_design | try tonumber catch null) as $design
        | if $full == null or $design == null or $design <= 0
          then null
          else ((100 * $full / $design | round) | tostring)
          end
      )
    }]'
}

cmd_report() {
  local status device_id system_activated_at external_ipv4
  api_setup
  status=$(api system/status --retry 30 --retry-delay 1 --retry-all-errors)
  device_id=$(jq -er '.myID | select(type == "string" and length > 0)' <<<"$status")
  external_ipv4=$(jq -r '
    def valid_ipv4:
      split(".") as $octets
      | ($octets | length) == 4
        and all($octets[]; (try tonumber catch -1) as $octet | $octet >= 0 and $octet <= 255);
    [
      .connectionServiceStatus // {}
      | to_entries[]?
      | .value.wanAddresses[]?
      | try capture("^[^:]+://(?<address>[0-9.]+):[0-9]+$").address catch empty
      | select(valid_ipv4 and . != "0.0.0.0")
    ]
    | unique
    | first // empty
  ' <<<"$status")
  if [ -z "$external_ipv4" ]; then
    echo "prost: Syncthing has not resolved an external IPv4 address" >&2
  fi
  system_activated_at=$(date -u -d "@$(stat -c %Y /nix/var/nix/profiles/system)" +%Y-%m-%dT%H:%M:%SZ)

  mkdir -p "$PROST_REPORTS_DIR"
  tmp=$(mktemp -p "$PROST_REPORTS_DIR" ".$PROST_NAME.json.XXXXXX")
  trap 'rm -f "$tmp"' EXIT

  report=$(jq -n \
    --arg name "$PROST_NAME" \
    --arg hostname "$(uname -n)" \
    --arg deviceId "$device_id" \
    --arg systemActivatedAt "$system_activated_at" \
    --arg externalIpv4 "$external_ipv4" \
    --arg generatedAt "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '{name: $name, hostname: $hostname, deviceId: $deviceId, systemActivatedAt: $systemActivatedAt, externalIpv4: (if $externalIpv4 == "" then null else $externalIpv4 end), generatedAt: $generatedAt, queries: {}}')

  while IFS= read -r key; do
    sql=$(jq -r --arg k "$key" '.[$k]' "$PROST_QUERIES_FILE")
    if ! result=$(osqueryi --json "$sql" 2>/dev/null) || ! jq -e . >/dev/null 2>&1 <<<"$result"; then
      echo "prost: query '$key' failed" >&2
      result=null
    fi
    report=$(jq --arg k "$key" --argjson r "$result" '.queries[$k] = $r' <<<"$report")
  done < <(jq -r 'keys[]' "$PROST_QUERIES_FILE")

  if [ "$PROST_BATTERY_SYSFS" = 1 ]; then
    battery=$(battery_sysfs_json)
    report=$(jq --argjson r "$battery" '.queries.battery = $r' <<<"$report")
  fi

  jq . <<<"$report" > "$tmp"
  chmod 0644 "$tmp"
  mv "$tmp" "$PROST_REPORTS_DIR/$PROST_NAME.json"
  trap - EXIT
}

cmd_overview() {
  shopt -s nullglob
  files=("$PROST_REPORTS_DIR"/*.json)
  if [ ${#files[@]} -eq 0 ]; then
    echo "No reports in $PROST_REPORTS_DIR yet." >&2
    exit 1
  fi
  {
    printf 'NAME\tID\tREPORT_MIN\tSYSTEM_DAYS\tOS\tKERNEL\tUP_DAYS\tLOAD%%\tMEM%%\tROOT%%\tBAT%%\tIPV4\n'
    jq -c -f "$PROST_SUMMARY_JQ" "${files[@]}" \
      | jq -r '[.name, .id, .age, .system_age_days, .os, .kernel, .up, .load, .mem, .disk, .battery, (.ipv4 | join(","))] | @tsv'
  } | column -t -s $'\t'
}

cmd_html() {
  local out=${1:-$PROST_STATE_DIR/overview.html} tmp
  shopt -s nullglob
  files=("$PROST_REPORTS_DIR"/*.json)
  if [ ${#files[@]} -eq 0 ]; then
    echo "No reports in $PROST_REPORTS_DIR yet." >&2
    exit 1
  fi
  tmp=$(mktemp "$out.XXXXXX")
  trap 'rm -f "$tmp"' EXIT
  {
    jq -c -f "$PROST_SUMMARY_JQ" "${files[@]}" \
      | jq -r -s --arg generated "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg host "$(uname -n)" -f "$PROST_HTML_JQ"
    for f in "${files[@]}"; do
      printf '<details><summary>%s</summary><pre>' "$(jq -r '.name | @html' "$f")"
      jq . "$f" | jq -Rr '@html'
      printf '</pre></details>\n'
    done
    printf '</body></html>\n'
  } > "$tmp"
  chmod 0644 "$tmp"
  mv "$tmp" "$out"
  trap - EXIT
}

cmd_add_device() {
  local name=$1 id=$2
  api_setup
  if [ -z "$name" ]; then
    name=$(api cluster/pending/devices | jq -r --arg id "$id" '.[$id].name // empty')
    name=${name:-$id}
  fi
  api config/devices -X POST --json "$(jq -n --arg id "$id" --arg name "$name" \
    '{deviceID: $id, name: $name, introducer: true}')" >/dev/null
  api "config/folders/$PROST_FOLDER_ID" \
    | jq --arg id "$id" '.devices |= (map(select(.deviceID != $id)) + [{deviceID: $id}])' \
    | api "config/folders/$PROST_FOLDER_ID" -X PUT --json @- >/dev/null
  echo "Paired with $name ($id). Run 'sudo prost add-device' for this device on $name too if it has not been done."
}

cmd_remove_device() {
  local target=$1 id
  api_setup
  id=$(api config/devices | jq -r --arg t "$target" '.[] | select(.name == $t or .deviceID == $t) | .deviceID' | head -n1)
  if [ -z "$id" ]; then
    echo "prost: no paired device named '$target'" >&2
    exit 1
  fi
  api "config/devices/$id" -X DELETE >/dev/null
  echo "Removed $target ($id)."
}

cmd_status() {
  local status version folder conns stats devices my_id
  api_setup
  status=$(api system/status)
  version=$(api system/version | jq -r .version)
  folder=$(api "db/status?folder=$PROST_FOLDER_ID")
  conns=$(api system/connections)
  stats=$(api stats/device)
  devices=$(api config/devices)
  my_id=$(jq -r .myID <<<"$status")

  printf 'Syncthing %s, device ID %s, up %s\n' "$version" "$my_id" \
    "$(jq -r '.uptime | "\(. / 86400 | floor)d \((. % 86400) / 3600 | floor)h"' <<<"$status")"
  jq -r --arg folder "$PROST_FOLDER_ID" '"Folder \($folder): \(.state), \(.localFiles) local files, \(.globalFiles) global, \(.needFiles) needed, \((.errors // 0) + (.pullErrors // 0)) errors"' <<<"$folder"
  echo
  {
    printf 'NAME\tCONNECTED\tADDRESS\tLAST_SEEN\tSYNC%%\tVERSION\n'
    jq -r --arg me "$my_id" '.[] | select(.deviceID != $me) | .deviceID' <<<"$devices" | while IFS= read -r id; do
      completion=$(api "db/completion?folder=$PROST_FOLDER_ID&device=$id" | jq -r '.completion | round')
      jq -r --arg id "$id" --arg comp "$completion" --argjson conns "$conns" --argjson stats "$stats" '
        def dash: if . == null or . == "" then "-" else . end;
        .[] | select(.deviceID == $id)
        | $conns.connections[$id] as $conn | $stats[$id] as $stat
        | [ .name,
            (if $conn.connected then "yes" else "no" end),
            ($conn.address | dash),
            (($stat.lastSeen // "") | if . == "" or startswith("1970") then "never" else .[0:16] | sub("T"; " ") end),
            $comp,
            ($conn.clientVersion | dash) ] | @tsv' <<<"$devices"
    done
  } | column -t -s $'\t'
}

cmd_device_id() {
  api_setup
  api system/status | jq -r .myID
}

cmd_discover_device() {
  local discoveries
  api_setup
  discoveries=$(api system/discovery)
  if [ "$(jq 'length' <<<"$discoveries")" -eq 0 ]; then
    echo "No devices in the local discovery cache."
    return
  fi
  {
    printf 'DEVICE_ID\tADDRESSES\n'
    jq -r '
      def addresses:
        (if type == "object" then (.addresses // [])
         elif type == "array" then .
         else []
         end)
        | map(select(type == "string" and . != ""));
      to_entries[] | [.key, (.value | addresses | join(", "))] | @tsv
    ' <<<"$discoveries"
  } | column -t -s $'\t'
}

case "${1:-}" in
  overview)      cmd_overview ;;
  html)          cmd_html "${2:-}" ;;
  report)        cmd_report ;;
  device-id)     cmd_device_id ;;
  discover-device) cmd_discover_device ;;
  add-device)
    case $# in
      2) cmd_add_device "" "$2" ;;
      3) cmd_add_device "$2" "$3" ;;
      *) usage >&2; exit 2 ;;
    esac
    ;;
  remove-device) [ $# -eq 2 ] || { usage >&2; exit 2; }; cmd_remove_device "$2" ;;
  status)        cmd_status ;;
  syncthing)     shift; syncthing cli "--home=$PROST_SYNCTHING_DIR" "--gui-address=unix://$PROST_GUI_SOCKET" "$@" ;;
  -h|--help|help|"") usage ;;
  *) usage >&2; exit 2 ;;
esac
