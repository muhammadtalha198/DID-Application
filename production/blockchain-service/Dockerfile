# ══════════════════════════════════════════
# DOCKERFILE — GO BLOCKCHAIN API
# Two stage build:
# Stage 1: Compiles Go code (300MB image)
# Stage 2: Runs binary only (20MB image)
# ══════════════════════════════════════════

# ──────────────────────────────────────────
# STAGE 1 — BUILD
# Uses full Go compiler image
# Compiles your API into single binary
# ──────────────────────────────────────────
FROM golang:1.21-alpine AS builder

# Install git
# Needed for go mod download
RUN apk add --no-cache git

WORKDIR /app

# Copy dependency files first
# Docker caches this layer
# If go.mod unchanged → skip re-download
# Makes rebuilds much faster
COPY go.mod go.sum ./

# Download all dependencies
# fabric-gateway-go, gin, grpc etc
RUN go mod download

# Copy all source code
COPY . .

# Compile Go code into single binary
# CGO_ENABLED=0 → static binary
#                 no external C libraries
# GOOS=linux    → build for Linux server
#                 even though you are on Mac
# -ldflags="-w -s" → strip debug info
#                    makes binary smaller
RUN CGO_ENABLED=0 GOOS=linux go build \
    -ldflags="-w -s" \
    -o blockchain-api \
    ./cmd/server/main.go

# ──────────────────────────────────────────
# STAGE 2 — RUNTIME
# Tiny Alpine image
# Only contains compiled binary
# Nothing else — no source code
# no Go compiler, no build tools
# ──────────────────────────────────────────
FROM alpine:latest

# Install CA certificates
# Required for TLS connections to peers
# Without this TLS handshake fails
RUN apk --no-cache add ca-certificates

# Create non-root user for security
# Running as root in containers is
# a security risk
# If container is hacked attacker
# gets limited permissions
RUN addgroup -g 1001 -S appgroup && \
    adduser -u 1001 -S appuser -G appgroup

WORKDIR /app

# Copy ONLY the compiled binary
# from stage 1 builder
# NOT source code
# NOT Go compiler
# Just the final binary file
COPY --from=builder /app/blockchain-api .

# Give ownership to non-root user
RUN chown -R appuser:appgroup /app

# Switch to non-root user
USER appuser

# Document which port API listens on
# Actual port mapping in docker-compose.yaml
EXPOSE 8080

# Health check
# Docker checks this every 30 seconds
# Calls /health endpoint on your API
# If fails 3 times → container marked unhealthy
# You can see status in: docker ps
HEALTHCHECK --interval=30s \
            --timeout=10s \
            --start-period=30s \
            --retries=3 \
  CMD wget -q --spider http://localhost:8080/health || exit 1

# Start the API
# Runs compiled binary
# Gin server starts and listens on port 8080
CMD ["./blockchain-api"]