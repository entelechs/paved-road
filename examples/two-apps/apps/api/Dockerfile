# Built from the repository root (apps.yml: context .), so the shared package is in the image.
FROM node:22-alpine
# Alpine fixes reach its package mirror days before a new base image: take them at build time
RUN apk upgrade --no-cache \
 && rm -rf /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/corepack /opt/yarn-* \
    /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack /usr/local/bin/yarn /usr/local/bin/yarnpkg
WORKDIR /app
ENV NODE_ENV=production PORT=8080
ARG APP_VERSION=dev
ENV APP_VERSION=$APP_VERSION
COPY --chown=node:node packages/greeting packages/greeting
COPY --chown=node:node apps/api apps/api
USER node
EXPOSE 8080
CMD ["node", "apps/api/server.js"]
