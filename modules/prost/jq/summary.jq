def row0(q): (q // [])[0] // {};
def num: tonumber? // 0;
def pct(used; total): if total > 0 then ((used / total * 100) | round) else "-" end;
{
  name: .name,
  id: ((.deviceId // "-") | split("-")[0]),
  generatedAt: .generatedAt,
  age: (((now - (.generatedAt | fromdateiso8601)) / 60) | floor),
  system_age_days: (
    if (.systemActivatedAt | type) != "string" then "-"
    else (((now - (.systemActivatedAt | fromdateiso8601)) / 86400) | floor)
    end
  ),
  os: ((row0(.queries.os_version) | "\(.name // "?") \(.version // "")") | gsub("\\s+$"; "")),
  kernel: (row0(.queries.kernel).version // "-"),
  up: (row0(.queries.uptime).days // "-"),
  load: (
    ([.queries.load_average // [] | .[] | select(.period == "1m") | (.average | tonumber?)][0]) as $average
    | (row0(.queries.system_info).cpu_logical_cores | num) as $cores
    | if $average == null or $cores <= 0 then "-" else pct($average; $cores) end
  ),
  mem: (row0(.queries.memory) | pct((.memory_total | num) - (.memory_available | num); (.memory_total | num))),
  disk: (([.queries.disks // [] | .[] | select(.path == "/")][0] // {}) | pct((.size_bytes | num) - (.available_bytes | num); (.size_bytes | num))),
  ipv4: (
    [.queries.interfaces // [] | .[] | select(.address | test("^[0-9.]+$")) | .address]
    + [.externalIpv4 | strings | select(length > 0)]
    | unique
  ),
  ports: [
    .queries.listening_ports // [] | .[] |
    {process: (.process // "?"), port: .port, protocol: .protocol}
  ]
  | group_by(.process)
  | map({
      process: .[0].process,
      ports: ([.[] | "\(.port)/\(.protocol)"] | unique)
    }),
  battery: ((row0(.queries.battery).percent_remaining | tonumber?) // "-")
}
