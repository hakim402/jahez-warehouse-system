# Multi-stage image for the Jahez server. The API and the background worker share this one image
# and differ only by command, matching the modular monolith with two entry points.
# Build context is the repository root: docker build -f apps/server/Dockerfile .
FROM node:22-bookworm-slim AS build
WORKDIR /app/apps/server
RUN corepack enable
COPY apps/server/package.json apps/server/pnpm-lock.yaml ./
RUN pnpm install --frozen-lockfile
COPY apps/server ./
RUN pnpm build && pnpm prune --prod

FROM node:22-bookworm-slim AS runtime
WORKDIR /app
ENV NODE_ENV=production
ENV CHROME_EXECUTABLE=/usr/bin/chromium
ENV LIBREOFFICE_EXECUTABLE=/usr/bin/libreoffice
# Keep the runtime identity that owns the existing private storage volume.
RUN groupadd -r -g 999 jahez && useradd -r -u 999 -m -d /home/jahez -g jahez jahez
RUN apt-get update && apt-get install -y --no-install-recommends chromium libreoffice-calc fonts-noto-core fonts-noto-cjk \
  && rm -rf /var/lib/apt/lists/*
COPY --from=build --chown=jahez:jahez /app/apps/server ./apps/server
RUN mkdir -p /data/storage && chown jahez:jahez /data/storage
USER jahez
ENV HOME=/home/jahez
EXPOSE 3000
# Default runs migrations then the API; the worker service overrides this with dist/worker.js.
CMD ["sh", "-c", "node apps/server/dist/migrate.js && node apps/server/dist/main.js"]
