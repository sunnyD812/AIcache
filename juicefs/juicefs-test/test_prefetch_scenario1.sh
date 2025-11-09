#!/bin/bash
set -e

# =============================================================================
# JuiceFS 语义预取集成测试脚本 (v3 - 借鉴 dlio 脚本的增量测量法)
# =============================================================================

# --- 1. 配置 (请根据您的环境修改) ---
JUICEFS_BIN=".././juicefs"
META_URL="sqlite3:///data/dzl/juicefs/workload/metadata/jfs.db"
MOUNT_POINT="/data/dzl/juicefs/jfs"
CACHE_DIR="/data/dzl/juicefs/cache"
METRICS_ADDR="127.0.0.1:9567" # Prometheus 指标地址

# 测试参数
DATA_DIR="$MOUNT_POINT/workloads/prefetch_test_s1"
NUM_FILES=100
FILE_SIZE="4M"
CACHE_SIZE_MB=50

# --- 2. 辅助函数 ---

info() { echo -e "\033[32m[INFO] $@\033[0m"; }
warn() { echo -e "\033[33m[WARN] $@\033[0m"; }

cleanup_caches() {
    info "清理 Juicefs 缓存和系统页面缓存..."
    if [ -d "$CACHE_DIR/" ]; then
        rm -rf $CACHE_DIR/*
    else
        warn "缓存目录 '$CACHE_DIR/' 未找到, 跳过清理。"
    fi
    # sudo sh -c 'echo 3 > /proc/sys/vm/drop_caches'
}

generate_data() {
    if [ -d "$DATA_DIR" ]; then
        info "数据目录已存在，跳过生成。"
        return
    fi
    info "在 $DATA_DIR 中生成 $NUM_FILES 个大小为 $FILE_SIZE 的文件..."
    mkdir -p "$DATA_DIR"
    for i in $(seq -f "%05g" 1 $NUM_FILES); do
        dd if=/dev/zero of="$DATA_DIR/train_batch_${i}.bin" bs=$FILE_SIZE count=1 &> /dev/null
    done
    info "数据生成完毕。"
}

# 从 metrics 端点获取指定的计数器值
get_counter() {
    local name=$1
    # 使用 curl 获取指标，grep 筛选，awk 提取数值。如果找不到则返回 0。
    val=$(curl -s "http://$METRICS_ADDR/metrics" | grep -E "^juicefs_${name}{" | awk '{print $2}')
    curl -s http://$METRICS_ADDR/metrics > "/data/dzl/juicefs/workload/metrics/metrics_raw_${name}.log"

    echo ${val:-0}
}

run_test() {
    local test_name=$1
    local prefetch_enabled=$2
    local stats_file="/data/dzl/juicefs/workload/stats/stats_${test_name}.log"

    info "--- 开始测试: $test_name ---"

    info "挂载 JuiceFS (预取: $prefetch_enabled)..."
    $JUICEFS_BIN umount "$MOUNT_POINT" &> /dev/null || true
    
    local mount_cmd="$JUICEFS_BIN mount $META_URL $MOUNT_POINT --cache-size=$CACHE_SIZE_MB --cache-dir=$CACHE_DIR --metrics=$METRICS_ADDR --entry-cache=0s --attr-cache=0s"
    
    if [ "$prefetch_enabled" = "true" ]; then
        mount_cmd="$mount_cmd --prefetcher.enabled=true"
    fi
    eval "$mount_cmd -d"
    sleep 5 # 等待挂载完成和 metrics server 启动

    cleanup_caches
    generate_data

    # 1. 执行负载前的指标快照
    info "采集测试前指标..."
    H1=$(get_counter blockcache_hits)
    M1=$(get_counter blockcache_miss)

    info "开始顺序读取 $NUM_FILES 个文件..."
    start_time=$(date +%s.%N)
    # 使用 Python 脚本进行标准的 buffered I/O 读取，模拟真实负载
    python3 read_files.py "$DATA_DIR" 
    end_time=$(date +%s.%N)
    duration=$(awk -v s="$start_time" -v e="$end_time" 'BEGIN{printf "%.2f", e - s}')

    info "读取完成, 耗时: ${duration}s"
    sleep 3 # 等待指标更新

    # 2. 执行负载后的指标快照
    info "采集测试后指标..."
    H2=$(get_counter blockcache_hits)
    M2=$(get_counter blockcache_miss)

    # 3. 计算增量并保存
    dH=$((H2 - H1))
    dM=$((M2 - M1))

    echo "TimeTaken: $duration" > "$stats_file"
    echo "HitsDelta: $dH" >> "$stats_file"
    echo "MissDelta: $dM" >> "$stats_file"

    # 卸载
    $JUICEFS_BIN umount "$MOUNT_POINT"
    info "--- 测试结束: $test_name ---\n"
}

analyze_results() {
    info "==================== 测试结果分析 ===================="
    
    for test_name in "prefetch_disabled" "prefetch_enabled"; do
        local stats_file="/data/dzl/juicefs/workload/stats/stats_${test_name}.log"
        
        local hits=$(grep 'HitsDelta' "$stats_file" | awk -F: '{print $2}')
        local miss=$(grep 'MissDelta' "$stats_file" | awk -F: '{print $2}')
        local time_taken=$(grep 'TimeTaken' "$stats_file" | awk -F: '{print $2}' | xargs)
        
        hits=${hits:-0}
        miss=${miss:-0}

        local total=$(awk -v h="$hits" -v m="$miss" 'BEGIN{print h + m}')
        local hit_rate="0.00"
        if [ $(awk -v t="$total" 'BEGIN{print (t > 0)}') -eq 1 ]; then
            hit_rate=$(awk -v h="$hits" -v t="$total" 'BEGIN{printf "%.2f", (h / t) * 100}')
        fi

        echo -e "\n--- 结果: $test_name ---"
        echo "总耗时: ${time_taken}s"
        echo "块缓存命中: $hits"
        echo "块缓存未命中: $miss"
        echo "块缓存命中率: ${hit_rate}%"
    done

    info "======================================================"
}

# --- 3. 主执行流程 ---

# 确保挂载点存在
mkdir -p "$MOUNT_POINT"

# 运行测试
run_test "prefetch_disabled" "false" # 对照组
run_test "prefetch_enabled" "true"  # 实验组

# 分析结果
analyze_results
