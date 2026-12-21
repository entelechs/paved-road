# A copy of templates/Dockerfile.node, unchanged below this comment, so the template CI tests the real template.
FROM node:25-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build && npm prune --omit=dev

FROM node:25-alpine
# The app needs node, not the package managers: removing them removes their known vulnerabilities from the image
# Alpine fixes reach its package mirror days before a new base image: take them at build time
RUN apk upgrade --no-cache \
 && rm -rf /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/corepack /opt/yarn-* \
    /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack /usr/local/bin/yarn /usr/local/bin/yarnpkg
WORKDIR /app
ENV NODE_ENV=production PORT=8080
ARG APP_VERSION=dev
ENV APP_VERSION=$APP_VERSION
COPY --from=build --chown=node:node /app ./
USER node
EXPOSE 8080
# node directly, not `npm start`: npm is gone, and node receives the stop signal itself. Use your app's start file.
CMD ["node", "server.js"]
