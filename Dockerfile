# =============================================================
# KlaimCreator - satu image, dua target (app & worker).
#   docker build --target app   -t klaimcreator-app   .
#   docker build --target worker -t klaimcreator-worker .
# Atau cukup `docker compose up -d` (compose memakai target ini).
# =============================================================

# ---------- Stage 1: builder ----------
FROM node:20-alpine AS builder
WORKDIR /build

# Copy manifest workspace dulu agar layer dependency ter-cache
COPY package.json package-lock.json* ./
COPY client/package.json client/
COPY server/package.json server/
RUN npm ci

# Copy source dan build
COPY client/ client/
COPY server/ server/
RUN npm run build

# Rapikan: hanya dependency produksi yang dibawa ke runtime
RUN npm prune --omit=dev

# ---------- Stage 2: app (API + static frontend, TANPA scheduler) ----------
FROM node:20-alpine AS app
ENV NODE_ENV=production
WORKDIR /app

RUN addgroup -S app && adduser -S app -G app \
  && mkdir -p /data /backups && chown -R app:app /data /backups

COPY --from=builder /build/node_modules ./node_modules
COPY --from=builder /build/server/dist ./server/dist
COPY --from=builder /build/server/package.json ./server/package.json
COPY --from=builder /build/client/dist ./client/dist
COPY --from=builder /build/package.json ./package.json

USER app
VOLUME ["/data"]
EXPOSE 4173

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD wget -qO- http://127.0.0.1:4173/api/health || exit 1

CMD ["node", "server/dist/index.js"]

# ---------- Stage 3: worker (pemilik node-cron + eksekusi berat) ----------
FROM node:20-alpine AS worker
ENV NODE_ENV=production
WORKDIR /app

RUN addgroup -S app && adduser -S app -G app \
  && mkdir -p /data /backups && chown -R app:app /data /backups

COPY --from=builder /build/node_modules ./node_modules
COPY --from=builder /build/server/dist ./server/dist
COPY --from=builder /build/server/package.json ./server/package.json
COPY --from=builder /build/client/dist ./client/dist
COPY --from=builder /build/package.json ./package.json

USER app
VOLUME ["/data"]
EXPOSE 3001

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD wget -qO- http://127.0.0.1:3001/health || exit 1

CMD ["node", "server/dist/worker.js"]
