# 容器化环境陷阱

## 问题

Go 对 cgroup 的感知能力取决于版本。在 Docker/K8S 中：

- Go 1.25+ 在 Linux 上默认按容器 cgroup 的 CPU 带宽限制设置 `GOMAXPROCS`，并会随限制变化更新；Go <1.25 的 `GOMAXPROCS` 默认等于 `runtime.NumCPU()`，可能远超容器配额
- `runtime.NumCPU()` 返回宿主机的 CPU 核数，不是容器的限制
- GC 仍不感知 cgroup 内存限制：`GOGC` 目标基于系统内存

结果：Go 程序在容器中可能过度使用 CPU（被 throttle）或内存（被 OOM kill）。

## 防法

### GOMAXPROCS

Go 1.25+ 已内置容器感知，无需额外配置；手动设置会关闭动态更新。Go <1.25 可以用 uber 的 automaxprocs：

```go
// Go <1.25：自动感知 cgroup CPU 限制
import _ "go.uber.org/automaxprocs"

func main() {
    // automaxprocs 会在 init 中设置 GOMAXPROCS
    // ...
}
```

需要固定并发度时，才在 Dockerfile 中手动设置：

```dockerfile
ENV GOMAXPROCS=4
```

### GOMEMLIMIT

Go 1.19+ 支持 `GOMEMLIMIT` 环境变量，告诉 GC 内存上限。

```dockerfile
ENV GOMEMLIMIT=1GiB
```

或用 `automemlimit`：

```go
import _ "go.uber.org/automemlimit"
```

### Dockerfile 示例

```dockerfile
FROM golang:1.25-alpine AS builder
WORKDIR /app
COPY . .
RUN go build -o server .

FROM alpine:3.20
COPY --from=builder /app/server /server
# Go 1.25+ 自动跟随 cgroup CPU limit；这里只需设置内存上限
ENV GOMEMLIMIT=512MiB
ENTRYPOINT ["/server"]
```

### K8S 部署

```yaml
resources:
  requests:
    cpu: "500m"
    memory: "512Mi"
  limits:
    cpu: "4"
    memory: "1Gi"
```

Go 1.25+ 会自动让 `GOMAXPROCS` ≈ CPU limit；`GOMEMLIMIT` 仍应设为 memory limit 的 70-80%（留余量给非堆内存）。

## 检测模式

1. 看到 `Dockerfile` 或 K8S deployment YAML → 检查是否设置了 `GOMEMLIMIT`（Go <1.25 或需要固定并发度时再检查 `GOMAXPROCS`）
2. 看到 `runtime.NumCPU()` 在容器中使用 → 提醒可能不准确
3. 看到 `go build` 的 Dockerfile → 建议用多阶段构建减少镜像大小
