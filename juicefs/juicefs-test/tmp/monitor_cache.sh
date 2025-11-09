#!/bin/bash

WORK_DIR=$(dirname "$(readlink -f "$0")")
MONITOR_DIR="$WORK_DIR/cache_monitor"
mkdir -p "$MONITOR_DIR"

LOG_FILE="$MONITOR_DIR/cache_stats_$(date +%Y%m%d_%H%M%S).csv"

echo "开始监控JuiceFS缓存 - $(date)"
echo "日志文件: $LOG_FILE"

# CSV表头
echo "timestamp,cache_hits,cache_miss,hit_rate,cache_size_mb,cache_blocks,object_gets,object_puts" > "$LOG_FILE"

# 持续监控
while true; do
  TIMESTAMP=$(date +"%Y-%m-%d %H:%M:%S")
  
  # 获取JuiceFS统计信息
  STATS=$(juicefs stats "$WORK_DIR/mount" --interval 1 2>/dev/null | head -5)
  
  # 提取缓存统计（需要根据实际输出格式调整）
  # 这里使用 juicefs info 命令获取累积统计
  INFO=$(juicefs info "$WORK_DIR/mount" 2>/dev/null)
  
  # 从info输出提取数据
  CACHE_HITS=$(echo "$INFO" | grep -i "blockcache.*hits" | grep -oP '\d+' | head -1)
  CACHE_MISS=$(echo "$INFO" | grep -i "blockcache.*miss" | grep -oP '\d+' | head -1)
  OBJECT_GETS=$(echo "$INFO" | grep -i "object.*get" | grep -oP '\d+' | head -1)
  OBJECT_PUTS=$(echo "$INFO" | grep -i "object.*put" | grep -oP '\d+' | head -1)
  
  # 获取缓存目录大小
  CACHE_SIZE=$(du -sm "$WORK_DIR/cache" 2>/dev/null | cut -f1)
  CACHE_BLOCKS=$(find "$WORK_DIR/cache" -type f 2>/dev/null | wc -l)
  
  # 计算命中率
  CACHE_HITS=${CACHE_HITS:-0}
  CACHE_MISS=${CACHE_MISS:-0}
  TOTAL=$((CACHE_HITS + CACHE_MISS))
  
  if [ $TOTAL -gt 0 ]; then
    HIT_RATE=$(awk "BEGIN {printf \"%.2f\", ($CACHE_HITS / $TOTAL) * 100}")
  else
    HIT_RATE=0
  fi
  
  # 写入CSV
  echo "$TIMESTAMP,$CACHE_HITS,$CACHE_MISS,$HIT_RATE,$CACHE_SIZE,$CACHE_BLOCKS,${OBJECT_GETS:-0},${OBJECT_PUTS:-0}" >> "$LOG_FILE"
  
  # 实时显示
  printf "\r[%s] 命中: %6d | 未命中: %6d | 命中率: %6.2f%% | 缓存: %4dMB" \
    "$(date +%H:%M:%S)" "$CACHE_HITS" "$CACHE_MISS" "$HIT_RATE" "$CACHE_SIZE"
  
  sleep 1
done
