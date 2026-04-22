#!/bin/bash

# ============================================================
#  AI 对冲基金 — 一键启动脚本
# ============================================================

set -e

# 颜色
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_DIR="$PROJECT_DIR/.logs"
BACKEND_LOG="$LOG_DIR/backend.log"
FRONTEND_LOG="$LOG_DIR/frontend.log"

mkdir -p "$LOG_DIR"

print_info()    { echo -e "${BLUE}[信息]${NC} $1"; }
print_success() { echo -e "${GREEN}[成功]${NC} $1"; }
print_warn()    { echo -e "${YELLOW}[警告]${NC} $1"; }
print_error()   { echo -e "${RED}[错误]${NC} $1"; }

# ── 检查端口是否被占用 ──────────────────────────────────────
port_in_use() {
    lsof -ti tcp:"$1" >/dev/null 2>&1
}

# ── 清理并退出 ──────────────────────────────────────────────
cleanup() {
    echo ""
    print_info "正在停止所有服务..."
    [ -n "$BACKEND_PID" ]  && kill "$BACKEND_PID"  2>/dev/null || true
    [ -n "$FRONTEND_PID" ] && kill "$FRONTEND_PID" 2>/dev/null || true
    print_success "服务已停止，再见！"
    exit 0
}
trap cleanup SIGINT SIGTERM

# ══════════════════════════════════════════════════════════════
echo ""
echo -e "${BOLD}${CYAN}╔══════════════════════════════════════╗${NC}"
echo -e "${BOLD}${CYAN}║     AI 对冲基金  —  启动中           ║${NC}"
echo -e "${BOLD}${CYAN}╚══════════════════════════════════════╝${NC}"
echo ""

# ── 检查 Poetry ─────────────────────────────────────────────
export PATH="$HOME/.local/bin:$PATH"
if ! command -v poetry &>/dev/null; then
    print_error "未找到 Poetry，请先运行安装命令："
    echo "  curl -sSL https://install.python-poetry.org | python3.11 -"
    exit 1
fi

# ── 检查 .env ───────────────────────────────────────────────
if [ ! -f "$PROJECT_DIR/.env" ]; then
    print_error "未找到 .env 文件，请先复制并填写 API Key："
    echo "  cp .env.example .env"
    exit 1
fi

# ── 检查端口 ────────────────────────────────────────────────
if port_in_use 8000; then
    print_warn "端口 8000 已被占用，尝试关闭旧进程..."
    lsof -ti tcp:8000 | xargs kill -9 2>/dev/null || true
    sleep 1
fi
if port_in_use 5173; then
    print_warn "端口 5173 已被占用，尝试关闭旧进程..."
    lsof -ti tcp:5173 | xargs kill -9 2>/dev/null || true
    sleep 1
fi

# ── 启动后端 ─────────────────────────────────────────────────
print_info "启动后端服务 (FastAPI)..."
cd "$PROJECT_DIR"
poetry run uvicorn app.backend.main:app \
    --host 127.0.0.1 \
    --port 8000 \
    --reload \
    > "$BACKEND_LOG" 2>&1 &
BACKEND_PID=$!

# 等待后端就绪
for i in {1..15}; do
    if curl -s http://127.0.0.1:8000/docs >/dev/null 2>&1; then
        print_success "后端已就绪 (PID: $BACKEND_PID)"
        break
    fi
    if [ "$i" -eq 15 ]; then
        print_error "后端启动超时，查看日志："
        tail -20 "$BACKEND_LOG"
        exit 1
    fi
    sleep 1
done

# ── 启动前端 ─────────────────────────────────────────────────
print_info "启动前端服务 (Vite)..."
cd "$PROJECT_DIR/app/frontend"
npm run dev > "$FRONTEND_LOG" 2>&1 &
FRONTEND_PID=$!

# 等待前端就绪
for i in {1..20}; do
    if curl -s http://localhost:5173 >/dev/null 2>&1; then
        print_success "前端已就绪 (PID: $FRONTEND_PID)"
        break
    fi
    if [ "$i" -eq 20 ]; then
        print_error "前端启动超时，查看日志："
        tail -20 "$FRONTEND_LOG"
        cleanup
        exit 1
    fi
    sleep 1
done

# ── 打开浏览器 ───────────────────────────────────────────────
sleep 1
open "http://localhost:5173" 2>/dev/null || true

# ── 启动完成 ─────────────────────────────────────────────────
echo ""
echo -e "${BOLD}${GREEN}✅ 所有服务已启动！${NC}"
echo ""
echo -e "  🌐 Web 界面：  ${CYAN}http://localhost:5173${NC}"
echo -e "  ⚙️  后端 API：  ${CYAN}http://localhost:8000${NC}"
echo -e "  📖 API 文档：  ${CYAN}http://localhost:8000/docs${NC}"
echo ""
echo -e "  📄 后端日志：  $BACKEND_LOG"
echo -e "  📄 前端日志：  $FRONTEND_LOG"
echo ""
echo -e "${YELLOW}按 Ctrl+C 停止所有服务${NC}"
echo ""

# ── 保持运行，监控进程 ───────────────────────────────────────
while true; do
    if ! kill -0 "$BACKEND_PID" 2>/dev/null; then
        print_error "后端进程意外退出，查看日志："
        tail -20 "$BACKEND_LOG"
        cleanup
    fi
    if ! kill -0 "$FRONTEND_PID" 2>/dev/null; then
        print_error "前端进程意外退出，查看日志："
        tail -20 "$FRONTEND_LOG"
        cleanup
    fi
    sleep 2
done
