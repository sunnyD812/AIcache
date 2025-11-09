#!/bin/bash

WORK_DIR=$(dirname "$(readlink -f "$0")")
cd "$WORK_DIR"

TEST_DIR="cache_tests/$(date +%Y%m%d_%H%M%S)"
mkdir -p "$TEST_DIR"

echo "=========================================="
echo "JuiceFS 缓存命中率测试"
echo "测试目录: $TEST_DIR"
echo "=========================================="

# 启动缓存监控
./monitor_cache.sh &
MONITOR_PID=$!
echo "监控进程 PID: $MONITOR_PID"
sleep 2

# 辅助函数：清理缓存
clear_cache() {
  echo ""
  echo ">>> 清理缓存..."
  # 方法1: 删除缓存文件
  rm -rf ./cache/*
  # 方法2: 使用JuiceFS命令
  juicefs warmup -p 0 ./mount/workloads/ 2>/dev/null
  sync
  sleep 3
  echo ">>> 缓存已清理"
}

# 辅助函数：预热特定数据集
warmup_dataset() {
  local dataset=$1
  echo ">>> 预热 $dataset 数据集..."
  find ./mount/workloads/$dataset -type f -exec cat {} > /dev/null \;
  echo ">>> 预热完成"
}

# ============================================================
# 场景1: 冷启动 - ResNet50 (测试缓存Miss)
# ============================================================
echo ""
echo "=== 场景1: 冷启动 - ResNet50 ==="
clear_cache

echo "开始时间: $(date)"
START=$(date +%s)

dlio_benchmark \
  --config-file configs/resnet50_small.yaml \
  > "$TEST_DIR/scenario1_cold_resnet50.log" 2>&1

END=$(date +%s)
echo "结束时间: $(date)"
echo "耗时: $((END - START)) 秒"
sleep 3

# ============================================================
# 场景2: 热启动 - ResNet50 (测试缓存Hit)
# ============================================================
echo ""
echo "=== 场景2: 热启动 - ResNet50 (立即重复) ==="
echo "不清理缓存，直接重新运行"

echo "开始时间: $(date)"
START=$(date +%s)

dlio_benchmark \
  --config-file configs/resnet50_small.yaml \
  > "$TEST_DIR/scenario2_hot_resnet50.log" 2>&1

END=$(date +%s)
echo "结束时间: $(date)"
echo "耗时: $((END - START)) 秒"
sleep 3

# ============================================================
# 场景3: 缓存驱逐测试 - 混合负载
# ============================================================
echo ""
echo "=== 场景3: 缓存驱逐测试 ==="
echo "先加载ResNet50，再加载UNet3D（大文件），观察ResNet50被驱逐"

clear_cache

# 先加载ResNet50到缓存
echo ">>> 步骤1: 加载ResNet50"
dlio_benchmark \
  --config-file configs/resnet50_small.yaml \
  > "$TEST_DIR/scenario3_step1_resnet50.log" 2>&1

sleep 2

# 加载UNet3D（大文件）触发驱逐
echo ">>> 步骤2: 加载UNet3D (应触发缓存驱逐)"
dlio_benchmark \
  --config-file configs/unet3d_small.yaml \
  > "$TEST_DIR/scenario3_step2_unet3d.log" 2>&1

sleep 2

# 再次访问ResNet50，观察命中率下降
echo ">>> 步骤3: 再次访问ResNet50 (观察驱逐影响)"
dlio_benchmark \
  --config-file configs/resnet50_small.yaml \
  > "$TEST_DIR/scenario3_step3_resnet50_again.log" 2>&1

sleep 3

# ============================================================
# 场景4: 并发访问 - 缓存竞争
# ============================================================
echo ""
echo "=== 场景4: 并发访问测试 ==="
clear_cache

echo "开始时间: $(date)"
START=$(date +%s)

# 同时运行ResNet50和CosmoFlow
dlio_benchmark --config-file configs/resnet50_small.yaml \
  > "$TEST_DIR/scenario4_concurrent_resnet50.log" 2>&1 &
PID1=$!

dlio_benchmark --config-file configs/cosmoflow_small.yaml \
  > "$TEST_DIR/scenario4_concurrent_cosmoflow.log" 2>&1 &
PID2=$!

wait $PID1 $PID2

END=$(date +%s)
echo "结束时间: $(date)"
echo "耗时: $((END - START)) 秒"
sleep 3

# ============================================================
# 场景5: 顺序访问模式 - 预取测试
# ============================================================
echo ""
echo "=== 场景5: 顺序访问模式 ==="
clear_cache

echo "运行ResNet50（顺序读取文件）"
# 增加epochs观察顺序访问
dlio_benchmark \
  --config-file configs/resnet50_small.yaml \
  ++train.epochs=3 \
  > "$TEST_DIR/scenario5_sequential_resnet50.log" 2>&1

sleep 3

# ============================================================
# 场景6: 随机访问模式
# ============================================================
echo ""
echo "=== 场景6: 小文件随机访问 ==="
clear_cache

echo "运行CosmoFlow（小文件随机读）"
dlio_benchmark \
  --config-file configs/cosmoflow_small.yaml \
  ++reader.read_threads=4 \
  ++train.epochs=2 \
  > "$TEST_DIR/scenario6_random_cosmoflow.log" 2>&1

sleep 3

# 停止监控
echo ""
echo ">>> 停止监控进程..."
kill $MONITOR_PID 2>/dev/null
wait $MONITOR_PID 2>/dev/null

echo ""
echo "=========================================="
echo "所有测试场景完成！"
echo "=========================================="
echo "测试结果: $TEST_DIR"
echo "缓存监控: cache_monitor/"
