import os
import sys
import time

def main():
    if len(sys.argv) != 2:
        print(f"Usage: python3 {sys.argv[0]} <directory_path>")
        sys.exit(1)

    data_dir = sys.argv[1]
    if not os.path.isdir(data_dir):
        print(f"Error: Directory not found at {data_dir}")
        sys.exit(1)

    # 获取并排序文件列表，确保顺序读取
    try:
        files = sorted([f for f in os.listdir(data_dir) if os.path.isfile(os.path.join(data_dir, f))])
    except Exception as e:
        print(f"Error listing files in {data_dir}: {e}")
        sys.exit(1)

    print(f"[PYTHON] Found {len(files)} files to read in {data_dir}")

    # 顺序读取每个文件
    buffer_size = 4 * 1024 * 1024  # 4MB buffer
    for filename in files:
        filepath = os.path.join(data_dir, filename)
        try:
            with open(filepath, 'rb') as f:
                while True:
                    chunk = f.read(buffer_size)
                    if not chunk:
                        break
            # 加入短暂等待，模拟真实的训练负载（CPU/GPU 计算耗时），
            # 并给后台的预取任务留出足够的时间来完成。
            time.sleep(0.10)
        except Exception as e:
            print(f"Error reading file {filepath}: {e}")

    print(f"[PYTHON] Finished reading all files.")

if __name__ == "__main__":
    main()
