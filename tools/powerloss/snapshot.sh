#!/bin/bash
# $1 rounds. A snapshot of the disk while the server writes, as the backup of a volume: under
# LazyFS what was not synced stays in its cache, so the folder below it is what a snapshot takes. Each round: batches of
# 100 records across the saves, at every 1000 records (sync_threshold), after the batches 10 and 20; after the batch $k,
# with the writes going on, that folder copied; the copy started by a second server on a plain folder, and every record
# acknowledged before the copy read back with its embedding.
set -u
. /lazyfs.sh
# With a configuration file, the server writes its log only with stdout_tracing.
printf 'persist_path: "/data"\nstdout_tracing: true\n' > /cfg.yaml; printf 'persist_path: "/snap"\nstdout_tracing: true\n' > /cfg2.yaml
up(){ (cd / && RUST_LOG=info /vecturadb run $1 >>/tmp/srv.log 2>&1 &); for i in $(seq 60); do curl -s 127.0.0.1:8000/api/v2/heartbeat >/dev/null && return 0; sleep 1; done; echo "server not up"; tail -20 /tmp/srv.log; return 1; }
fail=0
for r in $(seq "$1"); do
  rm -rf /real /snap; mkdir -p /real /data; : > /tmp/srv.log
  mount_lz /real || exit 1
  up /cfg.yaml || exit 1
  k=$((8 + RANDOM % 15))
  # Emptied here, before the writer starts: the writer empties it only once it runs, and if it runs late, the first check
  # would read the last batch of the round before.
  : > /tmp/acks
  python3 /client_save.py write 25 > /tmp/acks 2> /tmp/writer.log & w=$!
  until [ "$(tail -1 /tmp/acks 2>/dev/null || echo 0)" -ge "$k" ] 2>/dev/null; do kill -0 $w 2>/dev/null || break; sleep 0.05; done
  n=$(tail -1 /tmp/acks)
  if ! [ "$n" -ge "$k" ] 2>/dev/null; then
    echo "round $r k=$k n=$n: FAIL the writer stopped before the batch $k"; sed 's/^/  /' /tmp/writer.log
    echo "round $r: log of the server"; tail -40 /tmp/srv.log | sed 's/^/  /'; fail=$((fail+1))
    wait $w 2>/dev/null; pkill -9 -f "vecturadb run"; sleep 1; stop_lz || exit 1; continue
  fi
  cp -a /real /snap
  kill $w 2>/dev/null; wait $w 2>/dev/null; pkill -9 -f "vecturadb run"; sleep 1; stop_lz || exit 1
  up /cfg2.yaml || { echo "round $r k=$k n=$n: FAIL server"; fail=$((fail+1)); continue; }
  out=$(python3 /client_save.py read "$n" 2>&1) && echo "round $r k=$k n=$n: ok" || { echo "round $r k=$k n=$n: FAIL"; echo "$out" | sed 's/^/  /'; echo "round $r: log of the server"; tail -40 /tmp/srv.log | sed 's/^/  /'; fail=$((fail+1)); }
  pkill -9 -f "vecturadb run"; sleep 1
done
echo "failed $fail of $1"; [ "$fail" = 0 ]
