#!/bin/bash
# $1 rounds. Each round on an empty folder: batches of 100 records in one collection, across
# the saves of the index, at every 1000 records (sync_threshold), after the batches 10 and 20; after the batch $k a power
# cut (kill -9, LazyFS drops what was not synced) at a delay 0-400 ms, then every acknowledged record read back with its
# embedding.
set -u
. /lazyfs.sh
# With a configuration file, the server writes its log only with stdout_tracing.
printf 'persist_path: "/data"\nstdout_tracing: true\n' > /cfg.yaml
up(){ (cd / && RUST_LOG=info /vecturadb run /cfg.yaml >>/tmp/srv.log 2>&1 &); for i in $(seq 60); do curl -s 127.0.0.1:8000/api/v2/heartbeat >/dev/null && return 0; sleep 1; done; echo "server not up"; tail -20 /tmp/srv.log; return 1; }

short_read(){ (cd /data && find . -type f) | while read -r f; do [ "$(cat "/data/$f" | wc -c)" -lt "$(stat -c %s "/data/$f")" ] && echo "$f"; done; }
fail=0
for r in $(seq "$1"); do
  mkdir -p /real/$r /data; : > /tmp/srv.log; : > /tmp/lz.log
  k=$((8 + RANDOM % 18)); d=$((RANDOM % 400)); ok=1
  if mount_lz /real/$r && up; then
    python3 /client_save.py write "$k" > /tmp/acks || echo "round $r: write failed"
    sleep "0.$(printf %03d $d)"
    pkill -9 -f "vecturadb run"; sleep 1
    echo "lazyfs::clear-cache" > /tmp/faults.fifo; sleep 1
    stop_lz || ok=0
    if mount_lz /real/$r && up; then
      out=$(python3 /client_save.py read "$(tail -1 /tmp/acks)" 2>&1) || { echo "round $r k=$k d=$d: FAIL"; echo "$out" | sed 's/^/  /'; echo "round $r short read: $(short_read | tr '\n' ' ')"; ok=0; }
    else
      echo "round $r k=$k d=$d: FAIL server; short read: $(short_read | tr '\n' ' ')"; ok=0
    fi
  else
    echo "round $r: start on an empty folder failed"; ok=0
  fi
  pkill -9 -f "vecturadb run"; sleep 1; stop_lz || { pkill -9 -x lazyfs; ok=0; }
  if [ $ok = 1 ]; then echo "round $r k=$k d=$d: ok"; else fail=$((fail+1)); echo "round $r: log of the server"; tail -40 /tmp/srv.log | sed 's/^/  /'; fi
done
echo "failed $fail of $1"; [ "$fail" = 0 ]
