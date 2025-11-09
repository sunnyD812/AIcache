import os
import sys
import time

def main():
    """
    修改版的读取脚本：使用单次 read() 调用
    用于验证是否是 EOF 检测导致的额外访问
    """
    if len(sys.argv) != 2:
        print(f"Usage: python3 {sys.argv[0]} <directory_path>")
        sys.exit(1)

    data_dir = sys.argv[1]
    if not os.path.isdir(data_dir):
        print(f"Error: Directory not found at {data_dir}")
        sys.exit(1)

    try:
        files = sorted([f for f in os.listdir(data_dir) if os.path.isfile(os.path.join(data_dir, f))])
    except Exception as e:
        print(f"Error listing files in {data_dir}: {e}")
        sys.exit(1)

    print(f"[PYTHON-SINGLE] Found {len(files)} files to read in {data_dir}")

    # 方法1：使用 os.stat 获取文件大小，然后精确读取
    for filename in files:
        filepath = os.path.join(data_dir, filename)
        try:
            # 获取文件大小
            file_size = os.path.getsize(filepath)
            
            # 只读取一次，精确的文件大小
            with open(filepath, 'rb') as f:
                data = f.read(file_size)  # 单次读取，不会触发EOF检测
                assert len(data) == file_size, f"读取大小不匹配: {len(data)} != {file_size}"
            
            time.sleep(0.10)
        except Exception as e:
            print(f"Error reading file {filepath}: {e}")

    print(f"[PYTHON-SINGLE] Finished reading all files with single read() per file.")

if __name__ == "__main__":
    main()

