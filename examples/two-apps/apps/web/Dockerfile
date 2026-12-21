# Two stages from one Dockerfile: `app` runs the site, `tools` runs the migrate command (apps.yml migrate.target).
# Built from the repository root (apps.yml: context .), so the shared package is in both.
FROM node:25-alpine AS base
# Alpine fixes reach its package mirror days before a new base image: take them at build time
RUN apk upgrade --no-cache \
 && rm -rf /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/corepack /opt/yarn-* \
    /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack /usr/local/bin/yarn /usr/local/bin/yarnpkg
WORKDIR /app
ENV NODE_ENV=production PORT=8080
ARG APP_VERSION=dev
ENV APP_VERSION=$APP_VERSION
COPY --chown=node:node packages/greeting packages/greeting
COPY --chown=node:node apps/web apps/web
USER node

FROM base AS tools
CMD ["node", "apps/web/migrate.js"]

FROM base AS app
EXPOSE 8080
CMD ["node", "apps/web/server.js"]
