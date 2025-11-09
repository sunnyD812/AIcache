MOUNT_POINT="/data/dzl/juicefs/jfs"
CACHE_DIR="/data/dzl/juicefs/cache"
DATA_DIR="$MOUNT_POINT/workloads/resnet50/train"

echo "================================================"
echo "ResNet50 缓存命中率测试（带监控）"
echo "================================================"

# 获取初始统计
get_juicefs_stats() {
  INFO=$(juicefs info "$MOUNT_POINT" 2>/dev/null)
  HITS=$(echo "$INFO" | grep -oP 'blockcache.*hits[:\s]*\K\d+' || echo "0")
  MISS=$(echo "$INFO" | grep -oP 'blockcache.*miss[:\s]*\K\d+' || echo "0")
  echo "$HITS,$MISS"
}

# 清理缓存
clear_cache() {
  echo ">>> 清理缓存..."
  rm -rf ${CACHE_DIR}/*
  sync
  sleep 2
}

# 记录初始状态
INITIAL=$(get_juicefs_stats)
INITIAL_HITS=$(echo $INITIAL | cut -d',' -f1)
INITIAL_MISS=$(echo $INITIAL | cut -d',' -f2)

echo "初始统计 - 命中: $INITIAL_HITS, 未命中: $INITIAL_MISS"
echo ""

# ============================================
# 测试1: 冷启动
# ============================================
echo "=== 测试1: 冷启动 ==="
clear_cache

START=$(date +%s.%N)
find "$DATA_DIR" -type f -exec cat {} > /dev/null \;
END=$(date +%s.%N)

COLD_TIME=$(echo "$END - $START" | bc)

# 获取冷启动后的统计
COLD_STATS=$(get_juicefs_stats)
COLD_HITS=$(echo $COLD_STATS | cut -d',' -f1)
COLD_MISS=$(echo $COLD_STATS | cut -d',' -f2)

NEW_HITS_COLD=$((COLD_HITS - INITIAL_HITS))
NEW_MISS_COLD=$((COLD_MISS - INITIAL_MISS))
TOTAL_COLD=$((NEW_HITS_COLD + NEW_MISS_COLD))

if [ $TOTAL_COLD -gt 0 ]; then
  HIT_RATE_COLD=$(echo "scale=2; $NEW_HITS_COLD * 100 / $TOTAL_COLD" | bc)
else
  HIT_RATE_COLD=0
fi

echo "✓ 耗时: ${COLD_TIME}秒"
echo "  新增命中: $NEW_HITS_COLD"
echo "  新增未命中: $NEW_MISS_COLD"
echo "  命中率: ${HIT_RATE_COLD}%"

sleep 2

# ============================================
# 测试2: 热启动
# ============================================
echo ""
echo "=== 测试2: 热启动 ==="

BEFORE_HOT=$(get_juicefs_stats)
BEFORE_HOT_HITS=$(echo $BEFORE_HOT | cut -d',' -f1)
BEFORE_HOT_MISS=$(echo $BEFORE_HOT | cut -d',' -f2)

START=$(date +%s.%N)
find "$DATA_DIR" -type f -exec cat {} > /dev/null \;
END=$(date +%s.%N)

HOT_TIME=$(echo "$END - $START" | bc)

# 获取热启动后的统计
HOT_STATS=$(get_juicefs_stats)
HOT_HITS=$(echo $HOT_STATS | cut -d',' -f1)
HOT_MISS=$(echo $HOT_STATS | cut -d',' -f2)

NEW_HITS_HOT=$((HOT_HITS - BEFORE_HOT_HITS))
NEW_MISS_HOT=$((HOT_MISS - BEFORE_HOT_MISS))
TOTAL_HOT=$((NEW_HITS_HOT + NEW_MISS_HOT))

if [ $TOTAL_HOT -gt 0 ]; then
  HIT_RATE_HOT=$(echo "scale=2; $NEW_HITS_HOT * 100 / $TOTAL_HOT" | bc)
else
  HIT_RATE_HOT=0
fi

echo "✓ 耗时: ${HOT_TIME}秒"
echo "  新增命中: $NEW_HITS_HOT"
echo "  新增未命中: $NEW_MISS_HOT"
echo "  命中率: ${HIT_RATE_HOT}%"

# ============================================
# 结果汇总
# ============================================
echo ""
echo "================================================"
echo "测试结果汇总"
echo "================================================"

printf "%-15s %10s %10s %10s %12s\n" "测试场景" "耗时(秒)" "命中" "未命中" "命中率(%)"
echo "----------------------------------------------------------------"
printf "%-15s %10.2f %10d %10d %12.2f\n" "冷启动" "$COLD_TIME" "$NEW_HITS_COLD" "$NEW_MISS_COLD" "$HIT_RATE_COLD"
printf "%-15s %10.2f %10d %10d %12.2f\n" "热启动" "$HOT_TIME" "$NEW_HITS_HOT" "$NEW_MISS_HOT" "$HIT_RATE_HOT"
echo "----------------------------------------------------------------"

SPEEDUP=$(echo "scale=2; ($COLD_TIME - $HOT_TIME) / $COLD_TIME * 100" | bc)
HIT_RATE_IMPROVEMENT=$(echo "scale=2; $HIT_RATE_HOT - $HIT_RATE_COLD" | bc)

echo ""
echo "关键指标:"
echo "  时间加速: ${SPEEDUP}%"
echo "  命中率提升: ${HIT_RATE_IMPROVEMENT} 百分点"
echo ""
echo "缓存效果: $([ $(echo "$HIT_RATE_HOT > 80" | bc) -eq 1 ] && echo '✓ 优秀' || echo '○ 一般')"
echo "================================================"