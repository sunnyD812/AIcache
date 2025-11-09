#!/usr/bin/env python3
"""
分析JuiceFS缓存命中率测试结果
"""

import sys
import csv
import re
from pathlib import Path
from datetime import datetime
import statistics

def parse_cache_csv(csv_file):
    """解析缓存监控CSV"""
    data = {
        'timestamps': [],
        'cache_hits': [],
        'cache_miss': [],
        'hit_rates': [],
        'cache_sizes': [],
        'object_gets': []
    }
    
    try:
        with open(csv_file, 'r') as f:
            reader = csv.DictReader(f)
            for row in reader:
                data['timestamps'].append(row['timestamp'])
                data['cache_hits'].append(int(row['cache_hits']))
                data['cache_miss'].append(int(row['cache_miss']))
                data['hit_rates'].append(float(row['hit_rate']))
                data['cache_sizes'].append(int(row['cache_size_mb']))
                data['object_gets'].append(int(row.get('object_gets', 0)))
    except FileNotFoundError:
        print(f"错误: 找不到 {csv_file}")
        return None
    
    return data

def analyze_scenario_logs(test_dir):
    """分析各场景的日志"""
    scenarios = {}
    
    for log_file in Path(test_dir).glob("*.log"):
        scenario_name = log_file.stem
        
        with open(log_file, 'r') as f:
            content = f.read()
            
            # 提取性能指标
            throughput_match = re.search(r'throughput[:\s]+([\d.]+)', content, re.IGNORECASE)
            duration_match = re.search(r'duration[:\s]+([\d.]+)', content, re.IGNORECASE)
            
            scenarios[scenario_name] = {
                'throughput': float(throughput_match.group(1)) if throughput_match else None,
                'duration': float(duration_match.group(1)) if duration_match else None,
                'errors': 'error' in content.lower() or 'exception' in content.lower()
            }
    
    return scenarios

def calculate_incremental_stats(data):
    """计算增量统计（每个时间段的新增命中/未命中）"""
    incremental = {
        'intervals': [],
        'new_hits': [],
        'new_misses': [],
        'interval_hit_rates': []
    }
    
    if len(data['cache_hits']) < 2:
        return incremental
    
    for i in range(1, len(data['cache_hits'])):
        new_hits = data['cache_hits'][i] - data['cache_hits'][i-1]
        new_misses = data['cache_miss'][i] - data['cache_miss'][i-1]
        total_new = new_hits + new_misses
        
        if total_new > 0:
            interval_rate = (new_hits / total_new) * 100
        else:
            interval_rate = 0
        
        incremental['intervals'].append(i)
        incremental['new_hits'].append(new_hits)
        incremental['new_misses'].append(new_misses)
        incremental['interval_hit_rates'].append(interval_rate)
    
    return incremental

def generate_report(test_dir):
    """生成缓存测试报告"""
    test_path = Path(test_dir)
    
    print("=" * 80)
    print(" " * 25 + "JuiceFS 缓存命中率分析报告")
    print("=" * 80)
    
    # 1. 查找最新的缓存监控CSV
    monitor_dir = Path("cache_monitor")
    csv_files = sorted(monitor_dir.glob("cache_stats_*.csv"))
    
    if not csv_files:
        print("\n错误: 未找到缓存监控数据")
        return
    
    latest_csv = csv_files[-1]
    print(f"\n监控数据文件: {latest_csv.name}")
    
    # 2. 解析缓存数据
    cache_data = parse_cache_csv(latest_csv)
    if not cache_data:
        return
    
    # 3. 总体统计
    print("\n### 1. 总体缓存统计 ###")
    print(f"  监控时长: {len(cache_data['timestamps'])} 秒")
    
    total_hits = cache_data['cache_hits'][-1] if cache_data['cache_hits'] else 0
    total_miss = cache_data['cache_miss'][-1] if cache_data['cache_miss'] else 0
    total_accesses = total_hits + total_miss
    
    if total_accesses > 0:
        overall_hit_rate = (total_hits / total_accesses) * 100
        print(f"  总缓存命中: {total_hits:,}")
        print(f"  总缓存未命中: {total_miss:,}")
        print(f"  总访问次数: {total_accesses:,}")
        print(f"  总体命中率: {overall_hit_rate:.2f}%")
    else:
        print("  警告: 未检测到缓存访问")
    
    # 4. 缓存使用情况
    print("\n### 2. 缓存空间使用 ###")
    if cache_data['cache_sizes']:
        max_cache = max(cache_data['cache_sizes'])
        avg_cache = statistics.mean(cache_data['cache_sizes'])
        print(f"  配置大小: 200 MB")
        print(f"  峰值使用: {max_cache} MB ({max_cache/200*100:.1f}%)")
        print(f"  平均使用: {avg_cache:.1f} MB ({avg_cache/200*100:.1f}%)")
    
    # 5. 对象存储访问
    print("\n### 3. 对象存储访问统计 ###")
    if cache_data['object_gets']:
        total_gets = cache_data['object_gets'][-1]
        print(f"  总GET请求: {total_gets:,}")
        print(f"  说明: 缓存未命中会触发对象存储GET")
        if total_miss > 0:
            print(f"  平均每次Miss的GET数: {total_gets/total_miss:.2f}")
    
    # 6. 增量分析
    print("\n### 4. 时段分析 ###")
    incremental = calculate_incremental_stats(cache_data)
    
    if incremental['interval_hit_rates']:
        # 找出最高和最低命中率的时段
        max_rate_idx = incremental['interval_hit_rates'].index(max(incremental['interval_hit_rates']))
        min_rate_idx = incremental['interval_hit_rates'].index(min(incremental['interval_hit_rates']))
        
        print(f"  最高命中率时段: {max_rate_idx}秒")
        print(f"    命中率: {incremental['interval_hit_rates'][max_rate_idx]:.2f}%")
        print(f"    新增命中: {incremental['new_hits'][max_rate_idx]}")
        
        print(f"  最低命中率时段: {min_rate_idx}秒")
        print(f"    命中率: {incremental['interval_hit_rates'][min_rate_idx]:.2f}%")
        print(f"    新增未命中: {incremental['new_misses'][min_rate_idx]}")
    
    # 7. 场景对比
    print("\n### 5. 测试场景对比 ###")
    scenarios = analyze_scenario_logs(test_dir)
    
    if scenarios:
        print("\n场景性能对比:")
        print(f"{'场景':<40} {'吞吐量':<15} {'耗时':<10} {'状态'}")
        print("-" * 75)
        
        for name, stats in sorted(scenarios.items()):
            throughput = f"{stats['throughput']:.2f} samples/s" if stats['throughput'] else "N/A"
            duration = f"{stats['duration']:.1f}s" if stats['duration'] else "N/A"
            status = "❌ 错误" if stats['errors'] else "✓"
            print(f"{name:<40} {throughput:<15} {duration:<10} {status}")
    
    # 8. 关键发现
    print("\n### 6. 关键发现 ###")
    
    findings = []
    
    # 检查冷热启动差异
    cold_scenario = next((k for k in scenarios.keys() if 'cold' in k.lower()), None)
    hot_scenario = next((k for k in scenarios.keys() if 'hot' in k.lower()), None)
    
    if cold_scenario and hot_scenario:
        cold_time = scenarios[cold_scenario].get('duration')
        hot_time = scenarios[hot_scenario].get('duration')
        if cold_time and hot_time:
            speedup = (cold_time - hot_time) / cold_time * 100
            findings.append(f"  • 热启动比冷启动快 {speedup:.1f}%")
    
    # 检查缓存满载情况
    if cache_data['cache_sizes'] and max(cache_data['cache_sizes']) >= 190:
        findings.append(f"  • 缓存接近满载 ({max(cache_data['cache_sizes'])}MB/200MB)，可能发生驱逐")
    
    # 检查命中率
    if total_accesses > 0:
        if overall_hit_rate > 80:
            findings.append(f"  • 高缓存命中率 ({overall_hit_rate:.1f}%)，缓存效果良好")
        elif overall_hit_rate < 50:
            findings.append(f"  • 低缓存命中率 ({overall_hit_rate:.1f}%)，建议增加缓存或优化访问模式")
    
    for finding in findings:
        print(finding)
    
    # 9. 建议
    print("\n### 7. 优化建议 ###")
    
    if overall_hit_rate < 70:
        print("  • 缓存命中率较低，建议:")
        print("    - 增加缓存大小（当前200MB）")
        print("    - 实施预取策略（顺序访问文件）")
        print("    - 为不同workload分配专用缓存分区")
    
    if max_cache >= 190:
        print("  • 缓存空间紧张，建议:")
        print("    - 实施智能驱逐策略（基于文件访问模式）")
        print("    - 为小文件和大文件使用不同缓存策略")
    
    print("\n" + "=" * 80)

if __name__ == "__main__":
    if len(sys.argv) < 2:
        # 查找最新的测试目录
        cache_tests = sorted(Path("cache_tests").glob("*"))
        if cache_tests:
            test_dir = cache_tests[-1]
        else:
            print("错误: 未找到测试目录")
            print("用法: python3 analyze_cache.py <test_dir>")
            sys.exit(1)
    else:
        test_dir = sys.argv[1]
    
    generate_report(test_dir)
