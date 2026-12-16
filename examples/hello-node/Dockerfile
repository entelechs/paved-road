# A copy of templates/Dockerfile.node, unchanged below this comment, so the template CI tests the real template.
FROM node:22-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build && npm prune --omit=dev

FROM node:22-alpine
WORKDIR /app
ENV NODE_ENV=production PORT=8080
ARG APP_VERSION=dev
ENV APP_VERSION=$APP_VERSION
COPY --from=build --chown=node:node /app ./
USER node
EXPOSE 8080
CMD ["npm", "start"]
