FROM node:24.19.0-alpine AS build
WORKDIR /srv
ENV CI=true \
    ASTRO_TELEMETRY_DISABLED=1
RUN corepack enable && corepack prepare pnpm@11.22.0 --activate
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml tsconfig.base.json ./
COPY apps/web/package.json apps/web/tsconfig.json apps/web/astro.config.mjs ./apps/web/
RUN pnpm install --frozen-lockfile --filter @displaypilot/hub-web...
COPY apps/web/src ./apps/web/src
RUN pnpm --filter @displaypilot/hub-web build

FROM nginx:1.30.4-alpine
ARG TARGETOS
ARG TARGETARCH
LABEL org.opencontainers.image.title="DisplayPilot Video Hub Web" \
      org.opencontainers.image.version="0.3.0" \
      de.vossmedien.displaypilot.hub.build="3" \
      org.opencontainers.image.vendor="Vossmedien" \
      org.opencontainers.image.description="Self-hosted DisplayPilot Video Hub web app (${TARGETOS}/${TARGETARCH})"
COPY apps/web/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /srv/apps/web/dist /usr/share/nginx/html
EXPOSE 8080
