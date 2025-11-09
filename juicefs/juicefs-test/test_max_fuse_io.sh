#!/bin/bash
set -e

# =============================================================================
# 最终验证脚本：--max-fuse-io 的作用
# =============================================================================

JUICEFS_BIN=".././juicefs"
META_URL="sqlite3:///data/dzl/juicefs/workload/metadata/jfs.db"
MOUNT_POINT="/data/dzl/juicefs/jfs"
CACHE_DIR="/data/dzl/juicefs/cache"
METRICS_ADDR="127.0.0.1:9567"

NUM_FILES=10
DATA_DIR="$MOUNT_POINT/workloads/final_test"
READ_SCRIPT="read_files_single_read.py"

info() { echo -e "\033[32m[INFO] $@\033[0m"; }

cleanup_caches() {
    info "清理缓存..."
    if [ -d "$CACHE_DIR/" ]; then rm -rf $CACHE_DIR/*; fi
}

get_counter() {
    local name=$1
    val=$(curl -s "http://$METRICS_ADDR/metrics" | grep -E "^juicefs_${name}{" | awk '{print $2}')
    echo ${val:-0}
}

run_test() {
    local test_name=$1
    local mount_options=$2
    
    info "=========================================="
    info "测试: $test_name"
    info "=========================================="
    
    $JUICEFS_BIN umount "$MOUNT_POINT" &> /dev/null || true
    info "挂载 JuiceFS (选项: $mount_options)..."
    $JUICEFS_BIN mount $META_URL $MOUNT_POINT \
        --cache-size=100 \
        --cache-dir=$CACHE_DIR \
        --metrics=$METRICS_ADDR \
        $mount_options -d
    sleep 3
    
    cleanup_caches
    
    H1=$(get_counter blockcache_hits)
    M1=$(get_counter blockcache_miss)
    
    info "使用 $READ_SCRIPT 读取 $NUM_FILES 个文件..."
    python3 "$READ_SCRIPT" "$DATA_DIR"
    sleep 2
    
    H2=$(get_counter blockcache_hits)
    M2=$(get_counter blockcache_miss)
    
    total=$(( (H2 - H1) + (M2 - M1) ))
    avg=$(awk -v t=$total -v n=$NUM_FILES 'BEGIN{printf "%.2f", t/n}')
    
    info "结果:"
    info "  总访问: $total"
    info "  平均每文件: $avg 次"
    
    $JUICEFS_BIN umount "$MOUNT_POINT"
    echo ""
}

# --- 主流程 ---
mkdir -p "$MOUNT_POINT"

# 挂载一次以准备数据
info "首次挂载以准备测试数据..."
$JUICEFS_BIN umount "$MOUNT_POINT" &> /dev/null || true
$JUICEFS_BIN mount $META_URL $MOUNT_POINT -d
sleep 3

info "在JuiceFS中准备 $NUM_FILES 个文件..."
rm -rf "$DATA_DIR"
mkdir -p "$DATA_DIR"
for i in $(seq -f "%05g" 1 $NUM_FILES); do
    dd if=/dev/zero of="$DATA_DIR/file_${i}.bin" bs=7M count=1 &> /dev/null
done

$JUICEFS_BIN umount "$MOUNT_POINT" # 准备好后卸载
sleep 1

info "=============================================="
info "最终验证：Readahead vs --max-fuse-io"
info "=============================================="
echo ""

# 测试1：默认挂载 (VFS预读禁用, FUSE 128K分块)
run_test "默认挂载" "--prefetcher.enabled=false --entry-cache=0s --attr-cache=0s"

# 测试2：设置 --max-readahead=4M (VFS预读启用, FUSE 4M大块IO)
run_test "设置 --max-readahead=4M" "--max-readahead=8M --prefetcher.enabled=false --entry-cache=0s --attr-cache=0s"

info "=============================================="
info "分析最终结果"
info "=============================================="
echo ""
echo "预期结果:"
echo "  - 默认挂载 (VFS预读禁用, FUSE 128K分块): 平均 32.00 次"
echo "  - 设置 --max-readahead=4M (VFS预读启用, FUSE 4M大块IO): 平均 2.00 次 (数据读取 + 预读)"
echo ""
echo "这组测试将完整揭示 JuiceFS 的 I/O 栈行为。"

