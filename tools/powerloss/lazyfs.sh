# Sourced by restore.sh, save.sh and snapshot.sh: LazyFS on /data, mounted and stopped.
cat > /lz.toml <<T
[faults]
fifo_path="/tmp/faults.fifo"
[cache]
apply_eviction=false
[cache.simple]
custom_size="1gb"
blocks_per_page=1
[filesystem]
log_all_operations=false
logfile=""
T
echo "allow_other" >> /etc/fuse.conf
lz=
mounted(){ awk '$2 == "/data" && ($1 ~ /lazyfs/ || $3 ~ /lazyfs/) {f = 1} END {exit !f}' /proc/mounts; }
# mount_lz <folder>: LazyFS on /data over <folder>, in the foreground, so that $! is its process. It mounts /data a while
# after it starts, longer under load: the wait, at most 60 s, keeps the server off the folder below the mount.
mount_lz(){
  if mounted; then echo "/data is still mounted"; return 1; fi
  if [ -n "$(ls -A /data)" ]; then echo "the folder /data below LazyFS is not empty"; return 1; fi
  /lazyfs/lazyfs/build/lazyfs /data --config-path /lz.toml -o allow_other -o modules=subdir -o subdir="$1" -f >>/tmp/lz.log 2>&1 & lz=$!
  for i in $(seq 600); do mounted && return 0; kill -0 $lz 2>/dev/null || break; sleep 0.1; done
  echo "LazyFS did not mount /data within 60 s"; tail -5 /tmp/lz.log; stop_lz; return 1; }
# stop_lz: /data unmounted and LazyFS stopped. After the unmount LazyFS aborts, and the kernel writes its core dump, as
# large as its memory, for seconds, while the next LazyFS starts: kill -9 ends it at once. No other LazyFS may be left.
stop_lz(){
  mounted && fusermount3 -u /data
  if [ -n "$lz" ]; then kill -9 $lz 2>/dev/null; wait $lz 2>/dev/null; lz=; fi
  local n; n=$(pgrep -c -x lazyfs); [ "$n" = 0 ] || { echo "$n processes of LazyFS still running"; return 1; }; }
