package vfs

import (
	"fmt"
	"regexp"
	"strconv"
	"sync"
	"sync/atomic"
	"time"

	"github.com/juicedata/juicefs/pkg/meta"
)

// AccessInfo 包含一次文件访问事件的所有必要信息。
type AccessInfo struct {
	Inode    meta.Ino  `json:"inode"`
	Parent   meta.Ino  `json:"parent"`
	Name     string    `json:"name"`
	AccessAt time.Time `json:"access_at"`
}

// Prefetcher 是所有智能预取策略的通用接口。
type Prefetcher interface {
	OnAccess(info *AccessInfo) []string
	GetStats() map[string]interface{}
}

// --- 1. 简单的基于文件名的语义预取器 (纯 Go 实现) ---

type filePattern struct {
	base      string
	ext       string
	numFormat string
	lastNum   int
	step      int
}

// SemanticPrefetcher 是一个基于文件名模式识别的简单预取器。
type SemanticPrefetcher struct {
	sync.RWMutex
	patterns map[meta.Ino]*filePattern
	
	// 统计信息
	totalAccess    atomic.Int64
	totalPredicted atomic.Int64
	lockContentions atomic.Int64
}

func NewSemanticPrefetcher() *SemanticPrefetcher {
	return &SemanticPrefetcher{
		patterns: make(map[meta.Ino]*filePattern),
	}
}

// OnAccess 处理文件访问事件并返回预测的文件名列表
// 修复: 使用读写锁优化并发性能，减少锁竞争
func (p *SemanticPrefetcher) OnAccess(info *AccessInfo) []string {
	p.totalAccess.Add(1)
	
	base, ext, num, numFormat := p.parseName(info.Name)
	if num == -1 {
		return nil
	}

	// 先尝试用读锁获取pattern
	p.RLock()
	pattern, found := p.patterns[info.Parent]
	p.RUnlock()

	var predictions []string
	
	if !found {
		// 需要创建新pattern，获取写锁
		p.Lock()
		// 双重检查，避免并发创建
		pattern, found = p.patterns[info.Parent]
		if !found {
			p.patterns[info.Parent] = &filePattern{
				base: base, ext: ext, numFormat: numFormat,
				lastNum: num, step: 1,
			}
		}
		p.Unlock()
		// 新pattern不做预测
		return nil
	}

	// pattern存在，检查是否需要更新
	if pattern.base == base {
		// 需要更新pattern，获取写锁
		p.Lock()
		// 再次检查pattern是否仍然匹配
		if pattern.base == base {
			pattern.step = num - pattern.lastNum
			if pattern.step <= 0 {
				pattern.step = 1
			}
			pattern.lastNum = num

			// 生成预测（最多2个）
			for i := 1; i <= 2; i++ {
				nextNum := pattern.lastNum + (pattern.step * i)
				predictedName := fmt.Sprintf(pattern.base+pattern.numFormat+pattern.ext, nextNum)
				predictions = append(predictions, predictedName)
			}
			p.totalPredicted.Add(int64(len(predictions)))
		}
		p.Unlock()
	}
	
	return predictions
}

func (p *SemanticPrefetcher) parseName(name string) (string, string, int, string) {
	re := regexp.MustCompile(`^(.*?)(\d+)([^\d]*)$`)
	matches := re.FindStringSubmatch(name)
	if len(matches) != 4 {
		return "", "", -1, ""
	}
	base, numStr, ext := matches[1], matches[2], matches[3]
	num, err := strconv.Atoi(numStr)
	if err != nil {
		return "", "", -1, ""
	}
	numFormat := "%0" + strconv.Itoa(len(numStr)) + "d"
	return base, ext, num, numFormat
}

func (p *SemanticPrefetcher) GetStats() map[string]interface{} {
	p.RLock()
	defer p.RUnlock()
	return map[string]interface{}{
		"implementation":   "Go-based Semantic Prefetcher",
		"patterns_learned": len(p.patterns),
		"total_access":     p.totalAccess.Load(),
		"total_predicted":  p.totalPredicted.Load(),
	}
}

// --- 2. 与 Python 服务交互的预取器 (占位符) ---

// MLPrefetcher 通过与外部机器学习服务通信来实现预取。
type MLPrefetcher struct {
	endpoint string // Python 服务的地址 (例如 gRPC or HTTP)
}

// NewMLPrefetcher 创建一个与外部 ML 服务交互的预取器。
func NewMLPrefetcher(endpoint string) *MLPrefetcher {
	return &MLPrefetcher{
		endpoint: endpoint,
	}
}

// OnAccess 是与外部 Python 服务交互的接口。
// 当前实现为一个占位符，等待后续填充具体的通信逻辑 (gRPC, HTTP, etc.)。
func (p *MLPrefetcher) OnAccess(info *AccessInfo) []string {
	// 在这里，将 info 发送到 p.endpoint 并获取预测结果。
	// 这是一个异步操作，不应阻塞当前流程。
	logger.Debugf("Placeholder: Calling ML service at %s for file %s", p.endpoint, info.Name)

	// 实际实现中，这里会有一个客户端调用，例如：
	// predictions, err := mlClient.Predict(info)
	// if err != nil { ... }

	// 作为占位符，我们总是返回 nil。
	return nil
}

// GetStats 返回 MLPrefetcher 的统计信息。
func (p *MLPrefetcher) GetStats() map[string]interface{} {
	return map[string]interface{}{
		"implementation": "ML Prefetcher (External Python Service)",
		"endpoint":       p.endpoint,
	}
}
