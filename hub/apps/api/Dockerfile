FROM node:24.19.0-alpine AS build
WORKDIR /srv
ENV CI=true
RUN corepack enable && corepack prepare pnpm@11.22.0 --activate
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml tsconfig.base.json ./
COPY apps/api/package.json apps/api/tsconfig.json ./apps/api/
RUN pnpm install --frozen-lockfile --filter @displaypilot/hub-api...
COPY apps/api/src ./apps/api/src
COPY apps/api/migrations ./apps/api/migrations
RUN pnpm --filter @displaypilot/hub-api build && pnpm prune --prod

FROM node:24.19.0-alpine AS runtime
ARG TARGETOS
ARG TARGETARCH
LABEL org.opencontainers.image.title="DisplayPilot Video Hub API" \
      org.opencontainers.image.version="0.3.0" \
      de.vossmedien.displaypilot.hub.build="3" \
      org.opencontainers.image.vendor="Vossmedien" \
      org.opencontainers.image.description="Self-hosted DisplayPilot Video Hub API (${TARGETOS}/${TARGETARCH})"
ENV NODE_ENV=production
WORKDIR /srv
RUN apk add --no-cache tini \
    && addgroup -S -g 10001 hub \
    && adduser -S -D -H -u 10001 -G hub hub \
    && mkdir -p /var/lib/displaypilot-hub/media \
    && chown -R hub:hub /var/lib/displaypilot-hub
COPY --from=build --chown=hub:hub /srv/node_modules ./node_modules
COPY --from=build --chown=hub:hub /srv/package.json ./package.json
COPY --from=build --chown=hub:hub /srv/apps/api/package.json ./apps/api/package.json
COPY --from=build --chown=hub:hub /srv/apps/api/node_modules ./apps/api/node_modules
COPY --from=build --chown=hub:hub /srv/apps/api/dist ./apps/api/dist
COPY --from=build --chown=hub:hub /srv/apps/api/migrations ./apps/api/migrations
USER hub
EXPOSE 3000
ENTRYPOINT ["/sbin/tini", "--"]
CMD ["node", "apps/api/dist/server.js"]
