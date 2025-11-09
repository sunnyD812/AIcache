set -euo pipefail
MET="http://127.0.0.1:9567/metrics"
get_counter() {
  local name="$1"
  val=$(curl -s "$MET" | grep -E "^(juicefs_)?${name}" | head -n1 | awk "{print \$2+0}")
  if [ -z "$val" ]; then
    echo 0
  else
    echo "$val"
  fi
}

H1=$(get_counter blockcache_hits || echo 0)
M1=$(get_counter blockcache_miss || echo 0)
HB1=$(get_counter blockcache_hit_bytes || echo 0)
MB1=$(get_counter blockcache_miss_bytes || echo 0)

echo "[metrics before] hits=$H1 miss=$M1 hit_bytes=$HB1 miss_bytes=$MB1"
TS1=$(date +%s)

# Run the DLIO benchmark command
echo "Running: dlio_benchmark --config-dir /home/dzl/juicefs/juicefs-test/configs --config-name resnet50_small"
dlio_benchmark --config-dir /home/dzl/juicefs/juicefs-test/configs --config-name resnet50_small
RC=$?

TS2=$(date +%s)

H2=$(get_counter blockcache_hits || echo 0)
M2=$(get_counter blockcache_miss || echo 0)
HB2=$(get_counter blockcache_hit_bytes || echo 0)
MB2=$(get_counter blockcache_miss_bytes || echo 0)

echo "[metrics after] hits=$H2 miss=$M2 hit_bytes=$HB2 miss_bytes=$MB2"

dH=$((H2 - H1))
dM=$((M2 - M1))
dHB=$((HB2 - HB1))
dMB=$((MB2 - MB1))

dur=$((TS2 - TS1))

echo "Job duration: ${dur}s"
if [ $((dH + dM)) -eq 0 ]; then
  echo "No block read requests observed (hits+miss=0)"
else
  hitrate_req=$(awk -v h="$dH" -v m="$dM" 'BEGIN{printf "%.2f", h/(h+m)*100}')
  echo "Requests delta: hits=$dH miss=$dM total=$((dH+dM)) hit_rate=${hitrate_req}%"
fi
if [ $((dHB + dMB)) -eq 0 ]; then
  echo "No byte transfers observed (hit_bytes+miss_bytes=0)"
else
  hitrate_bytes=$(awk -v h="$dHB" -v m="$dMB" 'BEGIN{printf "%.2f", h/(h+m)*100}')
  echo "Bytes delta: hit_bytes=$dHB miss_bytes=$dMB total_bytes=$((dHB+dMB)) hit_rate_by_bytes=${hitrate_bytes}%"
fi
exit $RC