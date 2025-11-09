cd ~/juicefs-test

# 确保JuiceFS已挂载且数据集已生成
if ! mountpoint -q ./mount; then
    echo "错误: JuiceFS未挂载"
    exit 1
fi

# 运行完整的缓存测试
./test_cache_scenarios.sh

# 等待测试完成后，分析结果
echo ""
echo "=== 分析缓存命中率 ==="
python3 analyze_cache.py

# 可视化（可选）
echo ""
echo "=== 可视化缓存趋势 ==="
python3 visualize_cache.py