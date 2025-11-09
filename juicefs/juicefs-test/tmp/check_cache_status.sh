#!/bin/bash

WORK_DIR=$(dirname "$(readlink -f "$0")")
cd "$WORK_DIR"

echo "=== JuiceFS 实时缓存状态 ==="
echo ""

# JuiceFS info
echo "1. 累积统计:"
juicefs info ./mount 2>/dev/null | grep -iE "(blockcache|object)" | head -10

echo ""
echo "2. 缓存目录:"
echo "  大小: $(du -sh ./cache 2>/dev/null | cut -f1)"
echo "  文件数: $(find ./cache -type f 2>/dev/null | wc -l)"
echo "  容量: 200 MB (配置)"

echo ""
echo "3. 对象存储:"
echo "  大小: $(du -sh ./storage 2>/dev/null | cut -f1)"

echo ""
echo "4. 挂载信息:"
juicefs status sqlite3://metadata.db 2>/dev/null | head -15

echo ""
echo "提示: 运行 './monitor_cache.sh' 开始实时监控"
